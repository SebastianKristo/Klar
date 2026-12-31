#pragma once
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <net/if.h>
#include <net/route.h>
#include <sys/sysctl.h>
#include <libproc.h>
#include <stdlib.h>
#include <string.h>

static inline bool klar_pages(uint64_t *a,uint64_t *w,uint64_t *c) {
    vm_statistics64_data_t vm={0};
    mach_msg_type_number_t count=HOST_VM_INFO64_COUNT;
    mach_port_t host=mach_host_self();
    kern_return_t rc=host_statistics64(host,HOST_VM_INFO64,(host_info64_t)&vm,&count);
    mach_port_deallocate(mach_task_self(),host);
    if(rc!=KERN_SUCCESS)return false;
    *a=vm.active_count; *w=vm.wire_count; *c=vm.compressor_page_count;
    return true;
}
static inline bool klar_process(int pid,uint64_t *cpu,uint64_t *ram){
    struct proc_taskinfo info={0};
    if(proc_pidinfo(pid,PROC_PIDTASKINFO,0,&info,sizeof(info))!=sizeof(info))return false;
    mach_timebase_info_data_t timebase;
    if (mach_timebase_info(&timebase)!=KERN_SUCCESS || !timebase.denom) return false;
    // proc_taskinfo reports Mach ticks. Convert before comparing with elapsed seconds.
    __uint128_t ticks=(__uint128_t)info.pti_total_user+info.pti_total_system;
    *cpu=(uint64_t)(ticks*timebase.numer/timebase.denom);
    *ram=info.pti_resident_size;
    return true;
}
static inline bool klar_interfaces(void *context,void(*visit)(void *,const char *,uint64_t,uint64_t)){
    int mib[]={CTL_NET,PF_ROUTE,0,0,NET_RT_IFLIST2,0};
    size_t n=0;
    if(sysctl(mib,6,NULL,&n,NULL,0)!=0 || !n)return false;
    char *buf=(char *)malloc(n);
    if(!buf)return false;
    if(sysctl(mib,6,buf,&n,NULL,0)!=0){free(buf);return false;}
    size_t i=0;
    while(n-i>=4){
        uint16_t len;
        memcpy(&len,buf+i,2);
        if(len<4 || len>n-i)break;
        if(len>=sizeof(struct if_msghdr2) && buf[i+3]==RTM_IFINFO2){
            struct if_msghdr2 msg;
            memcpy(&msg,buf+i,sizeof(msg));
            char name[IF_NAMESIZE]={0};
            if(if_indextoname(msg.ifm_index,name) && name[0]=='e' && name[1]=='n')
                visit(context,name,msg.ifm_data.ifi_ibytes,msg.ifm_data.ifi_obytes);
        }
        i+=len;
    }
    free(buf); return i==n;
}

static inline int64_t klar_free_bytes(void) {
    vm_statistics64_data_t vm={0};
    mach_msg_type_number_t count=HOST_VM_INFO64_COUNT;
    mach_port_t host=mach_host_self();
    kern_return_t rc=host_statistics64(host,HOST_VM_INFO64,(host_info64_t)&vm,&count);
    mach_port_deallocate(mach_task_self(),host);
    if(rc!=KERN_SUCCESS || vm.free_count<vm.speculative_count)return -1;
    return (int64_t)(vm.free_count-vm.speculative_count)*vm_page_size;
}

#include <IOKit/IOKitLib.h>
void klar_fan(int32_t *rpm,int32_t *maximum,int32_t *mode);
uint32_t klar_fan_order(uint32_t profile,uint32_t thermal);
int32_t klar_fan_session(void);
#include <sys/resource.h>
static inline int klar_parents(int32_t *pids,int32_t *parents,int capacity){
    int n=proc_listallpids(pids,capacity*sizeof(int32_t));
    if(n<=0)return 0;
    if(n>capacity)n=capacity;
    for(int i=0;i<n;i++){
        struct proc_bsdshortinfo b={0};
        if(proc_pidinfo(pids[i],PROC_PIDT_SHORTBSDINFO,0,&b,sizeof(b))==sizeof(b))parents[i]=b.pbsi_ppid;
    }
    return n;
}
static inline uint64_t klar_footprint(int pid,uint64_t fallback){
    struct rusage_info_v2 r={0};
    return proc_pid_rusage(pid,RUSAGE_INFO_V2,(rusage_info_t *)&r)==0?r.ri_phys_footprint:fallback;
}

static inline int klar_core_ticks(uint64_t *out,int capacity){
    natural_t cores=0;
    processor_info_array_t list=NULL;
    mach_msg_type_number_t length=0;
    mach_port_t host=mach_host_self();
    kern_return_t status=host_processor_info(host,PROCESSOR_CPU_LOAD_INFO,&cores,&list,&length);
    mach_port_deallocate(mach_task_self(),host);
    if(status!=KERN_SUCCESS || !list)return 0;
    int count=cores<capacity?cores:capacity;
    if(length<cores*CPU_STATE_MAX)count=0;
    for(int i=0;i<count;i++){
        integer_t *v=list+i*CPU_STATE_MAX;
        out[3*i]=(uint32_t)v[CPU_STATE_USER]+(uint64_t)(uint32_t)v[CPU_STATE_NICE];
        out[3*i+1]=(uint32_t)v[CPU_STATE_SYSTEM];
        out[3*i+2]=(uint32_t)v[CPU_STATE_IDLE];
    }
    vm_deallocate(mach_task_self(),(vm_address_t)list,length*sizeof(integer_t));
    return count;
}
int32_t klar_fan_probe(uint32_t profile,uint32_t thermal);
