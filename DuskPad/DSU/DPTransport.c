/* SPDX-License-Identifier: GPL-3.0-or-later */
#include "DPTransport.h"
#include <string.h>
#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
typedef SOCKET Handle;
typedef int AddressLen;
#define close_socket closesocket
#else
#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>
typedef int Handle;
typedef socklen_t AddressLen;
#define close_socket close
#define INVALID_SOCKET (-1)
#endif

static struct sockaddr_in endpoint(uint32_t address,uint16_t port) {
    struct sockaddr_in sa;
    memset(&sa,0,sizeof(sa));
#if defined(__APPLE__)
    sa.sin_len=sizeof(sa);
#endif
    sa.sin_family=AF_INET;
    sa.sin_addr.s_addr=address;
    sa.sin_port=htons(port);
    return sa;
}

static void transmit(void *ctx,uint64_t peer,const uint8_t *p,size_t n) {
    DPTransport *t=ctx;
    struct sockaddr_in to=endpoint(t->host,(uint16_t)peer);
    /* Give the final release a better chance on a lossy Wi-Fi link. */
    unsigned repeats=t->releasing?3:1;
    for(unsigned i=0;i<repeats;i++) {
        if(sendto((Handle)t->fd,(const char*)p,(int)n,0,
                  (struct sockaddr*)&to,sizeof(to))!=(int)n) t->failures++;
        else if(n==100) t->packets++;
    }
}

int dpTransportOpen(DPTransport *t,uint32_t local,uint32_t remote,uint16_t port,uint32_t id) {
    if(t->opened || !local || !remote)return 0;
    Handle fd=socket(AF_INET,SOCK_DGRAM,IPPROTO_UDP);
    if(fd==INVALID_SOCKET)return 0;
    struct sockaddr_in sa=endpoint(local,port);
    AddressLen len=sizeof(sa);
#ifdef _WIN32
    u_long nonblocking=1;
    int err=ioctlsocket(fd,FIONBIO,&nonblocking);
#else
    int err=fcntl(fd,F_SETFL,O_NONBLOCK);
#endif
    if(err || bind(fd,(struct sockaddr*)&sa,sizeof(sa)) ||
       getsockname(fd,(struct sockaddr*)&sa,&len)) {
        close_socket(fd);return 0;
    }
    uint16_t previous=(t->host==remote)?t->lastPeer:0;
    memset(t,0,sizeof(*t));
    t->host=remote;
    t->port=ntohs(sa.sin_port);
    t->lastPeer=previous;
    t->retries=previous?4:0;
    t->fd=(uintptr_t)fd;
    t->opened=1;
    dpInit(&t->server,id);
    return 1;
}

int dpTransportPump(DPTransport *t,const DPInput *state,uint64_t now) {
    if(!t->opened)return 0;
    // The timer is the only sender of pad data. Coalesce missed periods and
    // tolerate a dispatch callback arriving slightly before its nominal phase.
    if(t->lastSent && (now<t->lastSent || now-t->lastSent<6000))return 0;
    if(!t->due || (now>t->due && now-t->due>=DP_PERIOD_US)) t->due=now;
    if(now+4000<t->due)return 0;
    for(int i=0;i<32;i++) {
        struct sockaddr_in from;
        AddressLen n=sizeof(from);
        uint8_t data[128];
        int size=(int)recvfrom((Handle)t->fd,(char*)data,sizeof(data),0,
                               (struct sockaddr*)&from,&n);
        if(size<0)break;
        if(from.sin_family!=AF_INET || from.sin_addr.s_addr!=t->host || !from.sin_port)continue;
        uint16_t peer=ntohs(from.sin_port);
        if(dpReceive(&t->server,peer,data,(size_t)size,now,transmit,t) &&
           data[16]==2 && data[17]==0 && data[18]==16 && data[19]==0) {
            t->lastPeer=peer;
            t->lastRequest=now;
            t->retries=0;
        }
    }
    // Cemu 2.6 waits for an info frame after a suspended phone reconnects.
    // These are bounded port announcements, never unsolicited input data.
    if(t->lastPeer && t->retries && now>=t->nextProbe) {
        dpAnnounce(&t->server,t->lastPeer,transmit,t);
        t->nextProbe=now+750000;
        t->retries--;
    }
    dpTick(&t->server,state,t->due,transmit,t);
    t->lastSent=now;
    t->due+=DP_PERIOD_US;
    return 1;
}

void dpTransportClose(DPTransport *t,uint64_t now) {
    if(!t->opened)return;
    t->releasing=1;
    dpRelease(&t->server,now,transmit,t);
    close_socket((Handle)t->fd);
    t->opened=0;
}
