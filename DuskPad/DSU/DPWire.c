/* SPDX-License-Identifier: GPL-3.0-or-later
 * https://v1993.github.io/cemuhook-protocol/
 * Cemu 2.6 DSUMessages.h has a padded 24-byte VersionResponse.
 */
#include "DPWire.h"
#include <math.h>
#include <string.h>

enum { Version=0x100000, Info=0x100001, Data=0x100002 };
static uint16_t get16(const uint8_t *p) {return (uint16_t)(p[0] | p[1]<<8);}
static uint32_t get32(const uint8_t *p) {return get16(p) | (uint32_t)get16(p+2)<<16;}
static void put16(uint8_t *p, uint16_t x) {p[0]=(uint8_t)x;p[1]=(uint8_t)(x>>8);}
static void put32(uint8_t *p, uint32_t x) {put16(p,(uint16_t)x);put16(p+2,(uint16_t)(x>>16));}
static void putFloat(uint8_t *p, float f) {
    _Static_assert(sizeof(float)==4,"DSU requires IEEE-754 binary32");
    uint32_t u;
    if(!isfinite(f)) f=0;
    memcpy(&u,&f,4);put32(p,u);
}
static uint32_t crc(const uint8_t *p, size_t len) {
    uint32_t c=0xffffffffu;
    for(size_t i=0; i<len; ++i) {
        if(i<8 || i>=12) c ^= p[i];
        for(unsigned b=0;b<8;++b) c=(c>>1) ^ ((0u-(c&1u))&0xedb88320u);
    }
    return ~c;
}
static void header(uint8_t *p, uint32_t type, uint16_t size, uint32_t id) {
    memset(p,0,size);memcpy(p,"DSUS",4);put16(p+4,1001);put16(p+6,(uint16_t)(size-16));
    put32(p+12,id);put32(p+16,type);
}
/* Stable, locally administered synthetic IDs. Never expose a device MAC. */
static const uint8_t ids[2][6]={{2,0x44,0x50,0x41,0x44,1},{2,0x44,0x50,0x41,0x44,2}};
static void port(uint8_t *p, uint8_t slot, int active) {
    p[20]=slot;
    if(slot>=DP_SLOTS) return;
    p[21]=2; p[22]=slot?1:2; p[23]=1;
    memcpy(p+24,ids[slot],6);p[30]=0;p[31]=(uint8_t)active;
}
static void info(const DPServer *s, uint64_t key, uint8_t slot, DPTransmit tx, void *ctx) {
    uint8_t p[32];header(p,Info,sizeof(p),s->id);port(p,slot,0);
    put32(p+8,crc(p,sizeof(p)));tx(ctx,key,p,sizeof(p));
}
void dpInit(DPServer *s,uint32_t id) {memset(s,0,sizeof(*s));s->id=id;}
unsigned dpSubscriptions(const DPServer *s,uint64_t now) {
    unsigned n=0;
    for(unsigned i=0;i<DP_MAX_PEERS;i++)
        for(unsigned j=0;j<DP_SLOTS;++j) n+=(s->peers[i].expires[j]>now);
    return n;
}
int dpReceive(DPServer *s,uint64_t key,const uint8_t *p,size_t n,uint64_t now,DPTransmit tx,void *ctx) {
    if(!p || !key || n<20 || memcmp(p,"DSUC",4) || get16(p+4)!=1001) return 0;
    size_t size=16u+get16(p+6);
    if(size<20 || size>28 || n<size || get32(p+8)!=crc(p,size)) return 0;
    uint32_t type=get32(p+16);
    if(type==Version && size==20) {
        uint8_t v[24];header(v,Version,sizeof(v),s->id);put16(v+20,1001);
        put32(v+8,crc(v,sizeof(v)));tx(ctx,key,v,sizeof(v));return 1;
    }
    if(type==Info && size>=25) {
        uint32_t count=get32(p+20);
        if(count==0 || count>4 || size<24+count) return 0;
        for(unsigned i=0;i<count;++i) if(p[24+i]>3) return 0;
        for(unsigned i=0;i<count;++i) info(s,key,p[24+i],tx,ctx);
        return 1;
    }
    if(type!=Data || size!=28 || p[20]>3) return 0;
    unsigned match=0;
    for(unsigned k=0;k<DP_SLOTS;++k) {
        if((p[20]&1) && p[21]!=k) continue;
        if((p[20]&2) && memcmp(p+22,ids[k],6)) continue;
        match |= 1u<<k;
    }
    if(!match) return 0;
    DPSubscriber *sub=NULL;
    for(unsigned i=0;i<DP_MAX_PEERS;++i) {
        DPSubscriber *it=&s->peers[i];
        if(it->key==key){sub=it;break;}
        if(!sub && it->expires[0]<=now && it->expires[1]<=now) sub=it;
    }
    if(!sub) return 0;
    uint32_t client=get32(p+12);
    if(sub->key!=key || sub->clientID!=client) {
        memset(sub,0,sizeof(*sub));sub->key=key;sub->clientID=client;
    }
    for(unsigned k=0;k<DP_SLOTS;++k) if(match&(1u<<k)) sub->expires[k]=now+DP_LEASE_US;
    /* This is a lease renewal only. Cemu registers again for every data frame. */
    return 1;
}
static uint8_t axis(float x) {
    if(!isfinite(x))return 128;
    if(x<=-1)return 0;
    if(x>=1)return 255;
    return (uint8_t)((x+1)*127.5f+0.5f);
}
static uint8_t trigger(float x,int pressed) {
    if(!isfinite(x)||x<=0)return pressed?255:0;
    return x>=1?255:(uint8_t)(x*255.0f+0.5f);
}
static void sample(uint8_t *p,DPServer *s,const DPInput *in,uint8_t slot,uint64_t stamp) {
    header(p,Data,100,s->id);port(p,slot,1);
    put32(p+32,++s->sequence[slot]);
    uint32_t flags=in->buttons;
    if(slot)flags=((flags&DPMic)?DPB:0) | ((flags&DPScreen)?DPA:0);
    put16(p+36,(uint16_t)flags);
    p[39]=(flags&DPHome)!=0; /* Cemu discards the PS byte at offset 38. */
    for(unsigned i=0;i<4;i++)p[40+i]=slot?128:axis(in->sticks[i]);
    const uint8_t digital[]={7,6,5,4,15,14,13,12,11,10};
    for(unsigned i=0;i<sizeof(digital);i++) p[44+i]=(flags&(1u<<digital[i]))?255:0;
    if(!slot) {
        p[54]=trigger(in->triggers[1],(flags&DPZR)!=0);
        p[55]=trigger(in->triggers[0],(flags&DPZL)!=0);
        if(in->touching) {
            p[56]=1;p[57]=in->touchID;
            put16(p+58,in->x>1920?1920:in->x);put16(p+60,in->y>942?942:in->y);
        }
        put32(p+68,(uint32_t)stamp);put32(p+72,(uint32_t)(stamp>>32));
        for(unsigned i=0;i<3;i++) {
            putFloat(p+76+i*4,in->accel[i]);putFloat(p+88+i*4,in->gyro[i]);
        }
    }
    put32(p+8,crc(p,100));
}
static unsigned publish(DPServer *s,const DPInput *in,uint64_t now,DPTransmit tx,void *ctx) {
    unsigned sent=0;
    uint64_t stamp=now>s->lastStamp?now:s->lastStamp+1;
    s->lastStamp=stamp;
    for(uint8_t slot=0;slot<DP_SLOTS;slot++) {
        uint8_t p[100];int ready=0;
        for(unsigned i=0;i<DP_MAX_PEERS;++i) {
            DPSubscriber *sub=&s->peers[i];
            if(sub->expires[slot]<=now)continue;
            if(!ready){sample(p,s,in,slot,stamp);ready=1;}
            tx(ctx,sub->key,p,sizeof(p));++sent;
        }
    }
    return sent;
}
unsigned dpTick(DPServer *s,const DPInput *in,uint64_t now,DPTransmit tx,void *ctx) {
    /* Bounded even if called in a receive loop. Timer jitter is absorbed by
       keeping the original phase. A stalled thread never emits catch-up bursts. */
    if(s->started && (now<s->lastTick || now-s->lastTick<DP_PERIOD_US)) return 0;
    if(!s->started || now-s->lastTick>=DP_PERIOD_US*2u) s->lastTick=now;
    else s->lastTick+=DP_PERIOD_US;
    s->started=1;
    return publish(s,in,now,tx,ctx);
}
void dpRelease(DPServer *s,uint64_t now,DPTransmit tx,void *ctx) {
    const DPInput neutral={.accel={0,-1,0}};
    publish(s,&neutral,now,tx,ctx);
    memset(s->peers,0,sizeof(s->peers));s->started=0;
}
void dpAnnounce(const DPServer *s,uint64_t peer,DPTransmit tx,void *ctx) {
    if(peer) for(uint8_t slot=0;slot<DP_SLOTS;slot++) info(s,peer,slot,tx,ctx);
}
