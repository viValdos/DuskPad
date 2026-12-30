/* SPDX-License-Identifier: GPL-3.0-or-later
 * Native library surface for the independent Python client and loopback tests.
 */
#include "../DSU/DPMapper.h"
#include "../DSU/DPTransport.h"
#ifdef _WIN32
#define EXPORT __declspec(dllexport)
#else
#define EXPORT __attribute__((visibility("default")))
#endif
EXPORT size_t server_size(void) {return sizeof(DPServer);}
EXPORT size_t transport_size(void) {return sizeof(DPTransport);}
EXPORT uint16_t open_socket(DPTransport *t,uint32_t local,uint32_t remote,uint16_t port) {
    return dpTransportOpen(t,local,remote,port,0x456789ab)?t->port:0;
}
EXPORT int pump_socket(DPTransport *t,DPInput *in,uint64_t now){return dpTransportPump(t,in,now);}
EXPORT void close_socket_test(DPTransport *t,uint64_t now){dpTransportClose(t,now);}
EXPORT unsigned socket_active(DPTransport *t,uint64_t now){return dpSubscriptions(&t->server,now);}
EXPORT unsigned socket_packets(DPTransport *t){return t->packets;}
EXPORT unsigned socket_failures(DPTransport *t){return t->failures;}
EXPORT size_t input_size(void) {return sizeof(DPInput);}
EXPORT void init_server(DPServer *s, uint32_t id){dpInit(s,id);}
EXPORT int receive_packet(DPServer *s,uint64_t key,const uint8_t *p,size_t n,uint64_t time,DPTransmit tx) {
    return dpReceive(s,key,p,n,time,tx,NULL);
}
EXPORT unsigned tick_server(DPServer*s,const DPInput *in,uint64_t t,DPTransmit tx){return dpTick(s,in,t,tx,NULL);}
EXPORT unsigned active_slots(const DPServer*s,uint64_t t){return dpSubscriptions(s,t);}
EXPORT void release_all(DPServer*s,uint64_t t,DPTransmit tx){dpRelease(s,t,tx,NULL);}
EXPORT void wake_server(DPServer*s,uint64_t peer,DPTransmit tx){dpAnnounce(s,peer,tx,NULL);}
EXPORT uint32_t face_bits(int bits) {
    return dpFaceButtons(bits&1,bits&2,bits&4,bits&8);
}
EXPORT int point(double w,double h,double x,double y,DPInput *in) {
    return dpTouch(dpVideoRect(w,h),x,y,&in->x,&in->y);
}
EXPORT int map_reading(DPInput *out, int right, const float *g, const float *u, const float *r,
                       float sensitivity, uint8_t order, uint8_t inverted, int center) {
    DPReference ref;
    dpReferenceDefault(&ref);
    DPVector gravity={g[0],g[1],g[2]};
    if(center && !dpRecenter(&ref,gravity,right))return 0;
    dpMotion(out,&ref,(DPAdjustment){sensitivity,order,inverted},gravity,
             (DPVector){u[0],u[1],u[2]},(DPVector){r[0],r[1],r[2]},right);
    return 1;
}
