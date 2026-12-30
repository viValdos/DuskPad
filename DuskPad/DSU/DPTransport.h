/* SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef DUSKPAD_TRANSPORT_H
#define DUSKPAD_TRANSPORT_H
#include "DPWire.h"

/* Single serial owner. IP addresses are in network order, ports in host order.
 * Bind to the phone's Wi-Fi interface and accept only the streaming PC. */
typedef struct {
    DPServer server;
    uintptr_t fd;
    uint32_t host;
    uint16_t port, lastPeer;
    uint64_t nextProbe, due, lastSent, lastRequest;
    unsigned retries, packets, failures;
    int opened, releasing;
} DPTransport;

int dpTransportOpen(DPTransport *t,uint32_t local,uint32_t remote,uint16_t port,uint32_t id);
int dpTransportPump(DPTransport *t,const DPInput *state,uint64_t now);
void dpTransportClose(DPTransport *t,uint64_t now);
#endif
