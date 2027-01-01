// Darwin ancillary data layout lives in the system headers.
#include <sys/socket.h>
#include <fcntl.h>
#include <unistd.h>
#include <string.h>
#include <errno.h>

int klar_rights(int channel, int *fds, int sending) {
    union { struct cmsghdr align; char bytes[CMSG_SPACE(2*sizeof(int))]; } buf = {0};
    char tag = 'K';
    struct iovec data = {&tag, 1};
    struct msghdr msg = {.msg_iov=&data, .msg_iovlen=1,
        .msg_control=buf.bytes, .msg_controllen=sizeof(buf.bytes)};
    struct cmsghdr *c = CMSG_FIRSTHDR(&msg);
    if (sending) {
        c->cmsg_level=SOL_SOCKET;
        c->cmsg_type=SCM_RIGHTS;
        c->cmsg_len=CMSG_LEN(2*sizeof(int));
        memcpy(CMSG_DATA(c), fds, 2*sizeof(int));
        return sendmsg(channel,&msg,MSG_NOSIGNAL)==1 ? 1 : -1;
    }
    ssize_t n;
    do { n=recvmsg(channel,&msg,0); } while(n<0 && errno==EINTR);
    if (n<=0) return (int)n;
    int count=0, valid=tag=='K' && !(msg.msg_flags & (MSG_CTRUNC|MSG_TRUNC));
    for(c=CMSG_FIRSTHDR(&msg); c; c=CMSG_NXTHDR(&msg,c)) {
        if(c->cmsg_level!=SOL_SOCKET || c->cmsg_type!=SCM_RIGHTS ||
           c->cmsg_len<CMSG_LEN(0)) { valid=0; continue; }
        size_t size=c->cmsg_len-CMSG_LEN(0);
        for(size_t i=0;i+sizeof(int)<=size;i+=sizeof(int)) {
            int fd;
            memcpy(&fd,(char *)CMSG_DATA(c)+i,sizeof(fd));
            if(count==2) { close(fd); valid=0; continue; }
            fds[count++]=fd;
            if(fcntl(fd,F_SETFD,FD_CLOEXEC)<0) valid=0;
        }
    }
    if(valid && count==2 && (fcntl(fds[0],F_GETFL)&O_ACCMODE)==O_RDONLY) return 1;
    while(count) close(fds[--count]);
    return -1;
}
