// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>
@class StreamView;

@interface DPOverlay : UIView
@property(nonatomic,copy) void (^disconnect)(void);
@property(nonatomic,copy) NSString *(^streamStatistics)(void);
+ (CGRect)videoInBounds:(CGRect)bounds;
- (instancetype)initWithStream:(StreamView *)view address:(NSString *)address;
- (void)start:(UIInterfaceOrientation)orientation;
- (void)pause;
- (void)resume;
- (void)close;
@end
