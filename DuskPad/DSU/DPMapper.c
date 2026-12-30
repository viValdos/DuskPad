/* SPDX-License-Identifier: GPL-3.0-or-later */
#include "DPMapper.h"
#include <math.h>

DPRect dpVideoRect(double width,double height) {
    // All supported iPhones have room for two 44pt controls in landscape.
    double w=fmax(0,fmin(width-96.0,height*16.0/9.0));
    double h=w*9.0/16.0;
    return (DPRect){(width-w)/2.0,(height-h)/2.0,w,h};
}

int dpTouch(DPRect r,double x,double y,uint16_t *tx,uint16_t *ty) {
    x-=r.x; y-=r.y;
    if(!(r.width>0 && r.height>0 && x>=0 && y>=0 && x<=r.width && y<=r.height))return 0;
    *tx=(uint16_t)lround(x/r.width*1920);
    *ty=(uint16_t)lround(y/r.height*942);
    return 1;
}

uint32_t dpFaceButtons(int east,int south,int north,int west) {
    return (east?DPA:0)|(south?DPB:0)|(north?DPX:0)|(west?DPY:0);
}

static DPVector orient(DPVector p,int right) {
    return right ? (DPVector){-p.y,p.x,p.z} : (DPVector){p.y,-p.x,p.z};
}
static float dot(DPVector a,DPVector b) { return a.x*b.x+a.y*b.y+a.z*b.z; }
static DPVector scaled(DPVector a,float s) { return (DPVector){a.x*s,a.y*s,a.z*s}; }
static DPVector cross(DPVector a,DPVector b) {
    return (DPVector){a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x};
}
void dpReferenceDefault(DPReference *r) {
    *r=(DPReference){.axis={{1,0,0},{0,1,0},{0,0,1}}};
}
int dpRecenter(DPReference *r,DPVector gravity,int right) {
    // Align vertical with the opposite of gravity at the user's neutral grip.
    DPVector down=orient(gravity,right);
    float len=sqrtf(dot(down,down));
    if(!(len>0.8f && len<1.2f))return 0;
    DPVector up=scaled(down,-1.0f/len);
    DPVector forward=cross((DPVector){1,0,0},up);
    float span=sqrtf(dot(forward,forward));
    if(!(span>0.25f))return 0;
    DPVector z=scaled(forward,1.0f/span);
    *r=(DPReference){.axis={cross(up,z),up,z}};
    return 1;
}
void dpMotion(DPInput *out,const DPReference *ref,DPAdjustment a,
              DPVector gravity,DPVector user,DPVector rate,int right) {
    DPVector total={gravity.x+user.x,gravity.y+user.y,gravity.z+user.z};
    DPVector accel=orient(total,right),rotation=orient(rate,right);
    float gyro[3];
    for(unsigned i=0;i<3;i++) {
        // Acceleration stays in g. Cemu converts Y and Z itself. Gyro signs
        // mirror its SDL controller path with X right, Y up, Z toward player.
        out->accel[i]=dot(accel,ref->axis[i]);
        gyro[i]=dot(rotation,ref->axis[i])*(i==0?1.0f:-1.0f)*57.29577951308232f;
    }
    const unsigned order[6][3]={{0,1,2},{0,2,1},{1,0,2},{1,2,0},{2,0,1},{2,1,0}};
    for(unsigned i=0;i<3;i++)
        out->gyro[i]=gyro[order[a.order<6?a.order:0][i]]*
                     ((a.inverted&(1u<<i))?-1:1)*a.sensitivity;
}
