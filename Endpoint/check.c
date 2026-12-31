// Offline test only. Do not create a system client in CI.
#include <assert.h>
#include <sys/stat.h>
#include <stdbool.h>
#include <stdint.h>
extern bool klar_verified_file(const struct stat *,const struct stat *,int32_t);
extern bool klar_deny_exec(const uint64_t stamp[5]);
int main(void){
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
