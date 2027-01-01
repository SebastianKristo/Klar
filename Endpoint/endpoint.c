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

extern int32_t klar_exec_result(uint32_t *,int32_t,bool);
typedef int32_t (^inspection)(void);
// Never let a slow interpreter delay an already confirmed script finding,
// or vice versa. Hold the message until both scans and the timer are done.
void klar_dispatch_pair(uint64_t budget,inspection target,inspection script,
                        void (^complete)(int32_t),void (^dispose)(void)) {
    __block uint32_t state=script ? 2 : 1;
    dispatch_queue_t queue=dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0);
    dispatch_source_t timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,
        dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE,0));
    dispatch_source_set_timer(timer,dispatch_time(DISPATCH_TIME_NOW,(int64_t)budget),
                              DISPATCH_TIME_FOREVER,0);
    dispatch_source_set_event_handler(timer,^{
        if(klar_exec_result(&state,3,true)==3)complete(3);
    });
    dispatch_source_set_cancel_handler(timer,dispose);
    dispatch_resume(timer);
    void (^run)(inspection)=^(inspection scan){
        int32_t result=klar_exec_result(&state,scan(),false);
        if(result>=0)complete(result);
    };
    dispatch_group_t jobs=dispatch_group_create();
    dispatch_group_async(jobs,queue,^{run(target);});
    if(script)dispatch_group_async(jobs,queue,^{run(script);});
    dispatch_group_notify(jobs,queue,^{
        dispatch_source_cancel(timer);
        dispatch_release(timer);
    });
    dispatch_release(jobs);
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
        unsigned slots=script ? 2 : 1;
        if(!busy && atomic_fetch_add(&pending,slots)>8-slots){
            atomic_fetch_sub(&pending,slots);
            busy=true;
        }
        if(busy){
            atomic_fetch_add(&incomplete,1);
            reply(c,m,false);
            return;
        }
        atomic_fetch_add(&outstanding,1);
        es_retain_message(m);
        inspection second=NULL;
        if(script)second=^{return inspect(script,scan);};
        klar_dispatch_pair(budget,^{return inspect(target,scan);},second,^(int32_t code){
            if(code!=0 && code!=1)atomic_fetch_add(&incomplete,1);
            reply(c,m,code==1);
        }, ^{
            atomic_fetch_sub(&pending,slots);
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

// The host owns the parent end of a private socketpair to the unprivileged
// worker. No subscription is made until that worker confirms compilation.
extern bool klar_engine_connect(int);
extern void klar_engine_disconnect(void);
extern int32_t klar_engine_inspect(int,const char *);
es_new_client_result_t klar_endpoint_start_connected(es_client_t **out,int channel) {
    if(!out)return ES_NEW_CLIENT_RESULT_ERR_INVALID_ARGUMENT;
    *out=NULL;
    if(!klar_engine_connect(channel))return ES_NEW_CLIENT_RESULT_ERR_INTERNAL;
    es_new_client_result_t result=klar_endpoint_start(out,klar_engine_inspect);
    if(result!=ES_NEW_CLIENT_RESULT_SUCCESS)klar_engine_disconnect();
    return result;
}
