/* SPDX-License-Identifier: GPL-3.0-or-later
 * Small, transport-independent CemuHook server. All calls on one serial queue.
 * The caller resolves the opaque peer key to a validated UDP source endpoint.
 */
#ifndef DP_WIRE_H
#define DP_WIRE_H
#include <stddef.h>
#include <stdint.h>

enum { DP_MAX_PEERS=8, DP_SLOTS=2, DP_PERIOD_US=10000, DP_LEASE_US=5000000 };
enum DPButtons {
    DPMinus=1u<<0, DPL3=1u<<1, DPR3=1u<<2, DPPlus=1u<<3,
    DPUp=1u<<4, DPRight=1u<<5, DPDown=1u<<6, DPLeft=1u<<7,
    DPZL=1u<<8, DPZR=1u<<9, DPL=1u<<10, DPR=1u<<11,
    DPX=1u<<12, DPA=1u<<13, DPB=1u<<14, DPY=1u<<15,
    DPHome=1u<<16, DPMic=1u<<17, DPScreen=1u<<18
};

typedef struct {
    uint32_t buttons;
    float sticks[4];            /* Lx, Ly, Rx, Ry in [-1,1], positive is up */
    float triggers[2];          /* ZL, ZR analog pressure in [0,1] */
    float accel[3], gyro[3];    /* DSU axes, g including gravity, deg/s */
    uint16_t x, y;              /* Cemu touch resolution 1920 x 942 */
    uint8_t touching, touchID;
} DPInput;
typedef struct {
    uint64_t key, expires[DP_SLOTS];
    uint32_t clientID;
} DPSubscriber;
typedef struct {
    DPSubscriber peers[DP_MAX_PEERS];
    uint64_t lastTick, lastStamp;
    uint32_t id, sequence[DP_SLOTS];
    uint8_t started;
} DPServer;
typedef void (*DPTransmit)(void *context, uint64_t peer, const uint8_t *bytes, size_t count);

void dpInit(DPServer *server, uint32_t id);
int dpReceive(DPServer *server, uint64_t peer, const uint8_t *data, size_t count,
              uint64_t now, DPTransmit send, void *context);
unsigned dpTick(DPServer *server, const DPInput *state, uint64_t now, DPTransmit send, void *context);
unsigned dpSubscriptions(const DPServer *server, uint64_t now);
/* Snapshot peers before pausing and send one last neutral sample. */
void dpRelease(DPServer *server, uint64_t now, DPTransmit send, void *context);
/* Port info prompts older Cemu versions to refresh their registration on wake.
 * Requires a new request before any pad data is sent. */
void dpAnnounce(const DPServer *server, uint64_t peer, DPTransmit send, void *context);
#endif
