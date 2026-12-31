// Standalone macOS benchmark. No files scanned, no engine settings persisted.
// Compile against the same libclamav as KlarAV. Pass the database directory.
#include <clamav.h>
#include <stdio.h>
#include <time.h>
static double now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}
#define CHECK(expr) do { cl_error_t rc=(expr); if(rc!=CL_SUCCESS){fprintf(stderr,"%s: %s\n",#expr,cl_strerror(rc));return 1;} } while(0)
int main(int argc, char **argv) {
    if (argc!=2) return 2;
    double start=now();
    CHECK(cl_init(CL_INIT_DEFAULT));
    struct cl_engine *engine=cl_engine_new();
    if (!engine) return 1;
    CHECK(cl_engine_set_num(engine,CL_ENGINE_MAX_SCANSIZE,1073741824));
    CHECK(cl_engine_set_num(engine,CL_ENGINE_AC_MAXDEPTH,5));
    CHECK(cl_engine_set_num(engine,CL_ENGINE_MAX_FILESIZE,419430400));
    CHECK(cl_engine_set_num(engine,CL_ENGINE_MAX_SCANTIME,180000));
    unsigned int signatures=0;
    double loading=now();
    CHECK(cl_load(argv[1],engine,&signatures,CL_DB_STDOPT));
    if (!signatures) return 1;
    double compiling=now();
    printf("init=%.3f load=%.3f signatures=%u\n",loading-start,compiling-loading,signatures);
    fflush(stdout);
    CHECK(cl_engine_compile(engine));
    double ready=now();
    printf("compile=%.3f total=%.3f\n",ready-compiling,ready-start);
    fflush(stdout);
    CHECK(cl_engine_free(engine));
    return 0;
}
