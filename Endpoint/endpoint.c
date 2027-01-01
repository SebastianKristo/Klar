// Development adapter for an entitled Endpoint Security host. Do not start
// this from an unsigned GUI or load user-writable libraries into a service.
#include <EndpointSecurity/EndpointSecurity.h>
#include <stdint.h>
#include <stdbool.h>
#include <stdatomic.h>

extern bool klar_deny_exec(const uint64_t stamp[5]);
extern bool klar_verdict(const uint64_t stamp[5], int32_t status);
static atomic_uint failures;
static void identity(const struct stat *st, uint64_t key[5]) {
    key[0]=(uint32_t)st->st_dev;
    key[1]=st->st_ino;
    key[2]=st->st_size;
    key[3]=st->st_ctimespec.tv_sec;
    key[4]=st->st_ctimespec.tv_nsec;
}

bool klar_verified_file(const struct stat *before,const struct stat *after,int32_t status) {
    if (!before || !after || !S_ISREG(before->st_mode) || !S_ISREG(after->st_mode)) return false;
    uint64_t original[5],current[5];
    identity(before,original);
    identity(after,current);
    for(int i=0;i<5;i++) if(original[i]!=current[i])return false;
    return klar_verdict(original,status);
}
unsigned klar_response_failures(void){return atomic_load(&failures);}

#include <dispatch/dispatch.h>
#include <mach/mach_time.h>

typedef int32_t (*scan_fd)(int,const char *);
extern int32_t klar_exec_inspect(const char *, size_t, const uint64_t *, scan_fd);
static atomic_uint pending, incomplete, outstanding;
static atomic_bool stopping;
unsigned klar_incomplete_events(void) {return atomic_load(&incomplete);}

static bool known(const es_file_t *file) {
    uint64_t key[5];
    identity(&file->stat,key);
    return klar_deny_exec(key);
}
static int32_t inspect(const es_file_t *file, scan_fd scan) {
    if(file->path_truncated || !S_ISREG(file->stat.st_mode))return 3;
    uint64_t key[5];
    identity(&file->stat,key);
    return klar_exec_inspect(file->path.data,file->path.length,key,scan);
}

static void reply(es_client_t *client,const es_message_t *m,bool deny) {
    if(es_respond_auth_result(client,m,deny ? ES_AUTH_RESULT_DENY : ES_AUTH_RESULT_ALLOW,false)
        !=ES_RESPOND_RESULT_SUCCESS)atomic_fetch_add(&failures,1);
}

extern uint64_t klar_budget_ns(uint64_t,uint64_t,uint32_t,uint32_t);

// Keep the message alive until both paths finish, even if the reply has
// already gone out. Bound pending scans separately from retained messages.
void klar_dispatch_inspection(uint64_t budget,int32_t (^scan)(void),
                              void (^complete)(int32_t),void (^dispose)(void)) {
    __block atomic_bool answered=false;
    dispatch_source_t timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,
        dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE,0));
    dispatch_source_set_timer(timer,dispatch_time(DISPATCH_TIME_NOW,(int64_t)budget),
                              DISPATCH_TIME_FOREVER,0);
    dispatch_source_set_event_handler(timer,^{
        if(!atomic_exchange(&answered,true))complete(3);
    });
    // Cancellation waits for any in-flight timeout handler. No retained
    // message or scheduled wakeup remains after a fast scan has finished.
    dispatch_source_set_cancel_handler(timer,dispose);
    dispatch_resume(timer);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        int32_t code=scan();
        if(!atomic_exchange(&answered,true))complete(code);
        dispatch_source_cancel(timer);
        dispatch_release(timer);
    });
}

// One ES client per host. The registered descriptor scanner must remain
// valid until shutdown completes. It may return 1 only for a named detection.
es_new_client_result_t klar_endpoint_start(es_client_t **out,scan_fd scan) {
    if(!out || !scan)return ES_NEW_CLIENT_RESULT_ERR_INVALID_ARGUMENT;
    *out=NULL;
    atomic_store(&stopping,false);
    mach_timebase_info_data_t timebase={0};
    if(mach_timebase_info(&timebase)!=KERN_SUCCESS)return ES_NEW_CLIENT_RESULT_ERR_INTERNAL;
    es_client_t *client=NULL;
    es_new_client_result_t result=es_new_client(&client,^(es_client_t *c,const es_message_t *m){
        if(m->event_type!=ES_EVENT_TYPE_AUTH_EXEC)return;
        const es_file_t *target=m->event.exec.target->executable;
        const es_file_t *script=m->version>=2 ? m->event.exec.script : NULL;
        if(known(target) || (script && known(script))){ reply(c,m,true); return; }
        uint64_t budget=klar_budget_ns(mach_absolute_time(),m->deadline,timebase.numer,timebase.denom);
        bool busy=!budget || atomic_load(&stopping) || atomic_load(&outstanding)>=128;
        if(!busy && atomic_fetch_add(&pending,1)>=8){
            atomic_fetch_sub(&pending,1);
            busy=true;
        }
        if(busy){
            atomic_fetch_add(&incomplete,1);
            reply(c,m,false);
            return;
        }
        atomic_fetch_add(&outstanding,1);
        es_retain_message(m);
        klar_dispatch_inspection(budget, ^{
            int32_t code=inspect(script ? script : target,scan);
            if(script && code!=1){
                int32_t other=inspect(target,scan);
                if(other!=0)code=other;
            }
            atomic_fetch_sub(&pending,1);
            return code;
        }, ^(int32_t code){
            if(code!=0 && code!=1)atomic_fetch_add(&incomplete,1);
            reply(c,m,code==1);
        }, ^{
            es_release_message(m);
            atomic_fetch_sub(&outstanding,1);
        });
    });
    if(result!=ES_NEW_CLIENT_RESULT_SUCCESS)return result;
    const es_event_type_t event=ES_EVENT_TYPE_AUTH_EXEC;
    if(es_subscribe(client,&event,1)!=ES_RETURN_SUCCESS){
        es_delete_client(client);
        return ES_NEW_CLIENT_RESULT_ERR_INTERNAL;
    }
    *out=client;
    return result;
}

// Called by the owner from outside the callback. Keep the client and scanner
// alive until the owner can guarantee exclusive access to es_delete_client.
bool klar_endpoint_drain(es_client_t *client) {
    if(!client)return false;
    if(!atomic_exchange(&stopping,true) && es_unsubscribe_all(client)!=ES_RETURN_SUCCESS){
        atomic_store(&stopping,false);
        return false;
    }
    return !atomic_load(&outstanding) && !atomic_load(&pending);
}
