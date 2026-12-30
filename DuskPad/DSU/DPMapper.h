/* SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef DUSKPAD_MAPPER_H
#define DUSKPAD_MAPPER_H

#include "DPWire.h"

/* In screen coordinates, x grows right and y grows down. */
typedef struct { double x, y, width, height; } DPRect;
DPRect dpVideoRect(double width, double height);
int dpTouch(DPRect rect, double x, double y, uint16_t *tx, uint16_t *ty);
uint32_t dpFaceButtons(int east, int south, int north, int west);

/* Core Motion uses fixed portrait device axes. The landscape argument is
 * UIInterfaceOrientationLandscapeRight (bottom connector on the right).
 * The reference is local to this session. No magnetometer is required. */
typedef struct { float x,y,z; } DPVector;
typedef struct { DPVector axis[3]; } DPReference;
typedef struct {
    float sensitivity;
    uint8_t order, inverted;
} DPAdjustment;
void dpReferenceDefault(DPReference *ref);
int dpRecenter(DPReference *ref, DPVector gravity, int landscapeRight);
void dpMotion(DPInput *out, const DPReference *ref, DPAdjustment adjustment,
              DPVector gravity, DPVector userAcceleration, DPVector rotationRate,
              int landscapeRight);

#endif
