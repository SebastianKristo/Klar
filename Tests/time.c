#include <stdio.h>
#include <unistd.h>
#include <time.h>
#include "../Core/scan.h"
int main(void){
    uint64_t a,b,r;
    if(!klar_process(getpid(),&a,&r))return 1;
    clock_t start=clock();
    volatile int x=0;
    for (int i=0;i<180000000;i++)x^=i;
    double s=(clock()-start)/(double)CLOCKS_PER_SEC;
    if(!klar_process(getpid(),&b,&r))return 1;
    printf("process CPU %.4fs / %.4fs\n",(double)(b-a)/1e9,s);
    double ratio=(double)(b-a)/1e9/s;
    return !(ratio>0.7 && ratio<1.3);
}
