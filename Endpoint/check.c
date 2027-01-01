// Offline test only. Do not create a system client in CI.
#include <assert.h>
#include <sys/stat.h>
#include <stdbool.h>
#include <stdint.h>
extern bool klar_verified_file(const struct stat *,const struct stat *,int32_t);
extern bool klar_deny_exec(const uint64_t stamp[5]);
extern uint64_t klar_budget_ns(uint64_t,uint64_t,uint32_t,uint32_t);
#include <dispatch/dispatch.h>
extern void klar_dispatch_pair(uint64_t,int32_t (^)(void),int32_t (^)(void),void (^)(int32_t),void (^)(void));
static void check_reply(bool timeout){
    dispatch_semaphore_t release=dispatch_semaphore_create(0);
    dispatch_semaphore_t done=dispatch_semaphore_create(0);
    __block int replies=0;
    klar_dispatch_pair(timeout ? 1000000 : 8000000000ULL, ^{
        if(timeout)assert(!dispatch_semaphore_wait(release,dispatch_time(DISPATCH_TIME_NOW,3000000000)));
        return 1;
    }, NULL, ^(int32_t result){
        assert(result==(timeout ? 3 : 1));
        replies++;
        dispatch_semaphore_signal(release);
    }, ^{
        dispatch_semaphore_signal(done);
    });
    assert(!dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,4000000000)));
    assert(replies==1);
    dispatch_release(done);
    dispatch_release(release);
}
static void check_pair(bool slowScript){
    dispatch_semaphore_t allowFinish=dispatch_semaphore_create(0);
    dispatch_semaphore_t done=dispatch_semaphore_create(0);
    __block int replies=0;
    int32_t (^slow)(void)=^{
        assert(!dispatch_semaphore_wait(allowFinish,dispatch_time(DISPATCH_TIME_NOW,3000000000)));
        return 0;
    };
    int32_t (^alert)(void)=^{return 1;};
    klar_dispatch_pair(2000000000,slowScript?alert:slow,slowScript?slow:alert,^(int32_t result){
        assert(result==1);
        replies++;
        dispatch_semaphore_signal(allowFinish);
    },^{dispatch_semaphore_signal(done);});
    assert(!dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,4000000000)));
    assert(replies==1);
    dispatch_release(done);
    dispatch_release(allowFinish);
}
int main(void){
    check_pair(true);
    check_pair(false);
    check_reply(false);
    check_reply(true);
    assert(klar_budget_ns(1,0,1,1)==0);
    assert(klar_budget_ns(0,100000000,1,1)==0);
    assert(klar_budget_ns(0,6000000,125,3)==150000000);
    assert(klar_budget_ns(0,UINT64_MAX,125,3)==750000000);
    struct stat old={.st_mode=S_IFREG,.st_dev=2,.st_ino=30,.st_size=65,.st_ctimespec={10,20}};
    struct stat changed=old;
    changed.st_ctimespec.tv_nsec++;
    uint64_t key[5]={2,30,65,10,20};
    assert(!klar_verified_file(&old,&changed,1));
    assert(!klar_verified_file(&old,&old,4));
    assert(!klar_deny_exec(key));
    assert(klar_verified_file(&old,&old,1));
    assert(klar_deny_exec(key));
    assert(klar_verified_file(&old,&old,0));
    assert(!klar_deny_exec(key));
}
