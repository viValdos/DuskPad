// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>

@interface DPPanel : UIView
@property(nonatomic,copy) void (^finish)(BOOL disconnect);
@property(nonatomic,copy) NSString *(^streamStatistics)(void);
- (void)shutdown;
@end
