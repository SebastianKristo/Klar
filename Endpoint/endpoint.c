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

es_new_client_result_t klar_endpoint_start(es_client_t **out) {
    if(!out)return ES_NEW_CLIENT_RESULT_ERR_INVALID_ARGUMENT;
    *out=NULL;
    es_client_t *client=NULL;
    es_new_client_result_t result=es_new_client(&client,^(es_client_t *c,const es_message_t *m){
        if(m->event_type!=ES_EVENT_TYPE_AUTH_EXEC)return;
        uint64_t key[5];
        identity(&m->event.exec.target->executable->stat,key);
        bool deny=klar_deny_exec(key);
        if(!deny && m->version>=2 && m->event.exec.script) {
            identity(&m->event.exec.script->stat,key);
            deny=klar_deny_exec(key);
        }
        if(es_respond_auth_result(c,m,deny ? ES_AUTH_RESULT_DENY : ES_AUTH_RESULT_ALLOW,false)!=ES_RESPOND_RESULT_SUCCESS)
            atomic_fetch_add(&failures,1);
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
