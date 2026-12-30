// SPDX-License-Identifier: GPL-3.0-or-later
#import <Foundation/Foundation.h>
#import "DSU/DPMapper.h"

typedef struct {
    DPInput input;
    unsigned slots, packetsPerSecond, motionSamplesPerSecond, errors;
    BOOL motionReady, recentlyActive;
} DPReadout;

@interface DPDevice : NSObject
+ (instancetype)shared;
@property(nonatomic,readonly) NSString *networkLabel;
@property(nonatomic,readonly) NSString *controllerLabel;
@property(nonatomic) DPAdjustment adjustment;
- (void)startWithPC:(NSString *)host landscapeRight:(BOOL)right;
- (void)stop;
- (void)press:(uint32_t)button down:(BOOL)down;
- (void)contact:(BOOL)active x:(uint16_t)x y:(uint16_t)y;
- (void)clearOverlay;
- (BOOL)recenter;
- (void)resetReference;
- (DPReadout)readout;
@end
