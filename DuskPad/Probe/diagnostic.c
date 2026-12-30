/* SPDX-License-Identifier: GPL-3.0-or-later
 * DuskPad portable diagnostic. Cemu 2.6 HBL ELF, using only the public Wii U
 * homebrew ABI. No file access, networking, saves, assets or system dumps.
 */
typedef unsigned int u32;
typedef unsigned short u16;
typedef unsigned long long u64;
typedef struct { u16 x, y, down, invalid; } Touch;
typedef struct {
    u32 hold, trigger, release;
    float sticks[4], acc[3], magnitude, change, angles[2], rate[3], attitude[3];
    unsigned char err, pad;
    Touch raw;
    unsigned char rest[0xac - 0x5a];
} Sample;
_Static_assert(sizeof(Sample)==0xac && __builtin_offsetof(Sample,raw)==0x52, "Invalid VPAD layout");
typedef int (*Acquire)(const char*, u32*);
typedef int (*Find)(u32, int, const char*, void*);
typedef void* (*Allocate)(u32, int);
static void (*OSReport)(const char*, ...);
static u64 (*OSGetTime)(void);
static void (*OSSleepTicks)(u64);
static void (*OSScreenInit)(void);
static void (*OSScreenSetBufferEx)(int, void*);
static u32 (*OSScreenGetBufferSizeEx)(int);
static void (*OSScreenEnableEx)(int, int);
static void (*OSScreenPutFontEx)(int, int, int, const char*);
static void (*OSScreenFlipBuffersEx)(int);
static void (*OSScreenClearBufferEx)(int, u32);
static int (*VPADRead)(int, Sample*, u32, int*);
static void (*VPADGetTPCalibratedPoint)(int, Touch*, Touch*);
static u32 *base[2], *pix;
static int pitch, width, height, screen;
static Sample state;
static Touch touch;

#define MINT 0x5bf4c8ffU
#define NAVY 0x0b1626ffU
#define GRID 0x182e42ffU
#define BLUE 0x408bffffU
#define GOLD 0xffb457ffU
#define WHITE 0xe7f9ffffU

static void box(int x,int y,int w,int h,u32 rgb) {
    if (x<0) { w+=x; x=0; }
    if (y<0) { h+=y; y=0; }
    if (x+w>width) w=width-x;
    if (y+h>height) h=height-y;
    for(int j=0;j<h;j++) for(int i=0;i<w;i++) pix[(j+y)*pitch+x+i]=rgb;
}
static void target(int x,int y, u32 c) {
    box(x-17,y-1,35,3,c); box(x-1,y-17,3,35,c);
    box(x-6,y-6,13,13,NAVY); box(x-3,y-3,7,7,c);
}
static void text(int x,int y,const char *s){OSScreenPutFontEx(screen,x,y,s);}
static char *number(char* p,int n) {
    if(n<0){ *p++='-'; n=-n; }
    if(n>=10) p=number(p,n/10);
    *p++=(char)('0'+n%10); *p=0; return p;
}
static char *append(char*p,const char*s){ while(*s) *p++=*s++; *p=0; return p; }
static char *addInt(char *p, int n) { *p++=' ';return number(p,n); }
static void vline(int x,int y,const char* label,const float *v,int n,int scale) {
    char line[80];char *p=append(line,label);
    for(int i=0;i<n;++i) {
        char *col=p;
        p=addInt(p,(int)(v[i]*scale));
        while(p-col<7)*p++=' ';
    }
    *p=0;text(x,y,line);
}
static int bit(int n) { return (state.hold & (1u<<n))!=0; }
static void draw(int id,u32 frame) {
    screen=id; pitch=id?896:1280; width=id?854:1280; height=id?480:720;
    pix=base[id]+(frame&1)*pitch*height;
    OSScreenClearBufferEx(id,NAVY);
    if(id) {
        for(int i=0;i<=16;i++)box(i*width/16,0,1,height,GRID);
        for(int i=0;i<=9;i++)box(0,i*height/9,width,1,GRID);
        box(80,40,694,64,0x123348ff);box(80,40,5,64,MINT);
        text(7,2,"DUSKPAD     /     GAMEPAD VIEW");
        text(7,3,"Touch the five targets");
        target(24,24,MINT);target(width-25,24,MINT);
        target(24,height-25,MINT);target(width-25,height-25,MINT);
        target(width/2,height/2,MINT);
        box(80,355,694,64,0x123348ff);
        char out[64]; char *p=append(out,"VPAD  ");
        if(touch.down) {p=addInt(p,touch.x);p=append(p," ,");p=addInt(p,touch.y);}
        else p=append(p,"Touch released");
        text(7,15,out);
        text(7,16,"Calibrated range   1280 x 720");
        if(touch.down) {
            int x=touch.x*(width-1)/1280, y=touch.y*(height-1)/720;
            box(x,0,1,height,GOLD);box(0,y,width,1,GOLD);
            target(x,y,GOLD);
        }
        box(80,433,694,3,GRID);box(80+(int)(frame%220)*3,433,36,3,MINT);
    } else {
        const int bits[]={15,14,13,12,5,4,7,6,3,2,18,17,9,8,11,10};
        const char*names[]={"A","B","X","Y","L","R","ZL","ZR","+","-","L3","R3","Up","Down","Left","Right"};
        box(64,58,1152,77,0x16344cff);box(64,58,6,77,MINT);
        text(6,3,"DUSKPAD     /     CEMU INPUT CHECK");
        text(6,4,"PORTABLE    +     VPAD 1");
        text(4,7,"Buttons");
        for (int i=0;i<16;++i) {
            int col=(i%8)*9+4,row=9+(i/8)*3;
            box(col*16,row*24-8,124,44,bit(bits[i])?BLUE:GRID);
            text(col+1,row,names[i]);
        }
        text(4,16,"Sensor                                      Units");
        box(64,417,1152,2,GRID);
        vline(4,18,"Sticks      ",state.sticks,4,100); text(48,18,"Lx  Ly  Rx  Ry   %");
        vline(4,20,"Gyro        ",state.rate,3,360);text(48,20,"deg/s");
        vline(4,22,"Acceleration",state.acc,3,1000);text(48,22,"mg");
        char out[64];char *p=append(out,"Touch        ");
        if(touch.down){p=addInt(p,touch.x);p=addInt(p,touch.y);}
        else p=append(p,"Released");
        text(4,24,out);text(48,24,"1280 x 720");
        box(64,635,1152,3,GRID);box(64+(int)(frame%140)*8,635,40,3,MINT);
        text(4,27,"Use the separate GamePad window for the five-point touch check.");
    }
    OSScreenFlipBuffersEx(id);
}
static void report(void) {
    char out[240];char *p=append(out,"DUSKPAD");
    p=addInt(p,(int)(state.hold&0x7fffffffu));
    for(int i=0;i<4;i++)p=addInt(p,(int)(state.sticks[i]*1000));
    p=addInt(p,touch.down);p=addInt(p,touch.x);p=addInt(p,touch.y);
    for(int i=0;i<3;i++)p=addInt(p,(int)(state.acc[i]*1000));
    for(int i=0;i<3;i++)p=addInt(p,(int)(state.rate[i]*3600));
    append(p,"\n");OSReport("%s",out);
}
__attribute__((section(".entry"))) int _start(void) {
    /* Cemu CafeSystem.cpp initializes both HBL entry points on ELF launch. */
    Acquire acquire=*(Acquire volatile*)0x00801500;
    Find find=*(Find volatile*)0x00801504;
    u32 core=0, pad=0;
    if(acquire("coreinit.rpl",&core) || acquire("vpad.rpl",&pad)) return 1;
    if(find(core,0,"OSReport",&OSReport)) return 2;
    OSReport("DUSKPAD BOOT\n");
#define GET(h,f) if(find(h,0,#f,&f)){OSReport("DUSKPAD MISSING " #f "\n");return 3;}
    GET(core,OSSleepTicks)
    GET(core,OSGetTime)
    GET(core,OSScreenInit)
    GET(core,OSScreenSetBufferEx)
    GET(core,OSScreenGetBufferSizeEx)
    GET(core,OSScreenClearBufferEx)
    GET(core,OSScreenEnableEx)
    GET(core,OSScreenPutFontEx)
    GET(core,OSScreenFlipBuffersEx)
    GET(pad,VPADRead)
    GET(pad,VPADGetTPCalibratedPoint)
    Allocate *alloc;
    if(find(core,1,"MEMAllocFromDefaultHeapEx",&alloc))return 4;
    OSScreenInit();
    for(int i=0;i<2;++i){
        u32 sz=OSScreenGetBufferSizeEx(i);
        base[i]=(*alloc)(sz,256);if(!base[i])return 5;
        OSScreenSetBufferEx(i,base[i]);OSScreenEnableEx(i,1);
    }
    u32 last=0, down=0;
    u64 deadline=OSGetTime();
    for(u32 frame=0;;) {
        int error=0;
        if(VPADRead(0,&state,1,&error)>0) {
            VPADGetTPCalibratedPoint(0,&touch,&state.raw);
            if(last!=state.hold || down!=touch.down || frame%4==0)report();
            last=state.hold;down=touch.down;
            draw(1,frame);draw(0,frame);++frame;
        }
        /* Espresso's timer ticks at 62,156,250 Hz. Avoid a tight loop on ELF
           titles, where Cemu may disable the usual VPADRead pacing. */
        deadline+=1035937u;
        const u64 now=OSGetTime();
        if(deadline>now) OSSleepTicks(deadline-now);
        else deadline=now;
    }
}
