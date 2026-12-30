// SPDX-License-Identifier: GPL-3.0-or-later
#import "DPOverlay.h"
#import "DPDevice.h"
#import "DPPanel.h"
#import "StreamView.h"
#import <Limelight.h>
#import <math.h>

typedef NS_ENUM(NSInteger, DPAction) {
    ModeAction, HomeAction, BlowAction, ScreenAction,
    DisplayAction, KeyboardAction, RecenterAction, SettingsAction
};

static UIColor *highlight(void) { return [UIColor colorWithRed:.49 green:.95 blue:.83 alpha:1]; }

@implementation DPOverlay {
    __weak StreamView *_stream;
    NSString *_host;
    UIButton *_controls[8];
    UILabel *_toast;
    DPPanel *_panel;
    BOOL _windows, _primary, _right, _live, _paused, _switching;
    UITouch *_first, *_second;
    CGPoint _origin, _lastScroll;
    BOOL _scrolling, _dragging, _rightDown;
    NSTimer *_hold;
    NSUInteger _toastGeneration, _switchGeneration;
}

+ (CGRect)videoInBounds:(CGRect)bounds {
    DPRect r=dpVideoRect(bounds.size.width,bounds.size.height);
    return CGRectMake(bounds.origin.x+r.x,bounds.origin.y+r.y,r.width,r.height);
}

- (instancetype)initWithStream:(StreamView *)view address:(NSString *)address {
    if ((self=[super initWithFrame:CGRectZero])) {
        self.multipleTouchEnabled=YES;
        self.opaque=NO;
        self.backgroundColor=UIColor.clearColor;
        self.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        _stream=view;
        _host=[address copy];
        _primary=[NSUserDefaults.standardUserDefaults boolForKey:@"DPStartPrimary"];
        NSArray *labels=@[@"Touch mode",@"Home",@"Hold to blow",@"Hold for GamePad screen",
                          @"Switch streamed display",@"Windows keyboard",@"Recenter gyro",@"Settings and live test"];
        for (NSInteger i=0;i<8;i++) {
            UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
            _controls[i]=b;
            b.tag=i;
            b.accessibilityLabel=labels[i];
            b.accessibilityIdentifier=[NSString stringWithFormat:@"DuskPad.%ld",(long)i];
            if (i==HomeAction || i==BlowAction || i==ScreenAction) {
                [b addTarget:self action:@selector(held:) forControlEvents:UIControlEventTouchDown|UIControlEventTouchDragEnter];
                [b addTarget:self action:@selector(lifted:) forControlEvents:UIControlEventTouchUpInside|
                  UIControlEventTouchUpOutside|UIControlEventTouchCancel|UIControlEventTouchDragExit];
            } else {
                [b addTarget:self action:@selector(activate:) forControlEvents:UIControlEventTouchUpInside];
            }
            [self addSubview:b];
        }
        _toast=[[UILabel alloc] init];
        _toast.backgroundColor=[UIColor colorWithWhite:.025 alpha:.88];
        _toast.textColor=UIColor.whiteColor;
        _toast.font=[UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        _toast.layer.cornerRadius=16;
        _toast.clipsToBounds=YES;
        _toast.textAlignment=NSTextAlignmentCenter;
        _toast.alpha=0;
        _toast.userInteractionEnabled=NO;
        [self addSubview:_toast];
        [self style];
    }
    return self;
}

- (void)style {
    NSArray *icons=@[_windows?@"cursorarrow":@"gamecontroller.fill",@"house.fill",@"wind",@"rectangle.on.rectangle",
                     _primary?@"display":@"tv",@"keyboard",@"scope",@"gearshape.fill"];
    NSArray *titles=@[_windows?@"Win":@"Pad",@"Home",@"Blow",@"Screen",
                      _primary?@"PC 1":@"TV 2",@"Keys",@"Center",@"Setup"];
    for (NSInteger i=0;i<8;i++) {
        UIButtonConfiguration *c=UIButtonConfiguration.plainButtonConfiguration;
        c.image=[UIImage systemImageNamed:icons[i] withConfiguration:
                 [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightMedium]];
        c.imagePlacement=NSDirectionalRectEdgeTop;
        c.imagePadding=3;
        c.contentInsets=NSDirectionalEdgeInsetsMake(1,0,1,0);
        c.attributedTitle=[[NSAttributedString alloc] initWithString:titles[i]
                attributes:@{NSFontAttributeName:[UIFont systemFontOfSize:10 weight:UIFontWeightSemibold]}];
        c.baseForegroundColor=i==ModeAction?highlight():[UIColor colorWithWhite:.86 alpha:.68];
        _controls[i].configuration=c;
        _controls[i].enabled=_live && !_paused && (i!=KeyboardAction || _windows) &&
                             (i!=DisplayAction || !_switching);
        _controls[i].hidden=!_live || (i==KeyboardAction && !_windows);
    }
    _controls[ModeAction].accessibilityValue=_windows?@"Windows":@"GamePad";
    _controls[DisplayAction].accessibilityValue=_primary?@"Monitor one":@"TV two";
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect v=[DPOverlay videoInBounds:self.bounds];
    CGFloat width=self.bounds.size.width,height=self.bounds.size.height;
    CGFloat bar=v.origin.x;
    CGFloat w=MAX(0,MIN(64,bar-2)),h=MIN(50,MAX(44,height*.125));
    CGFloat top=MAX(6,height*.049);
    // Two pairs leave a clear center gap for a notch or Dynamic Island.
    CGFloat centers[4]={top+h*.5,top+h*1.5+3,height-top-h*1.5-3,height-top-h*.5};
    for (int i=0;i<8;i++) {
        CGFloat cx=i<4?bar*.55:width-bar*.55;
        cx=i<4?MIN(bar-w/2,cx):MAX(width-bar+w/2,cx);
        _controls[i].frame=CGRectMake(cx-w/2,centers[i%4]-h/2,w,h);
    }
    CGFloat toastWidth=MIN(312,MAX(0,v.size.width-20));
    _toast.frame=CGRectMake((width-toastWidth)/2,MAX(16,v.origin.y+14),toastWidth,33);
    _panel.frame=CGRectMake(v.origin.x+3,6,MAX(0,v.size.width-6),MAX(0,height-12));
}

- (void)notice:(NSString *)message {
    _toast.text=message;
    [_toast.layer removeAllAnimations];
    _toast.alpha=1;
    [self bringSubviewToFront:_toast];
    NSUInteger generation=++_toastGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,1200*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (generation==self->_toastGeneration)
            [UIView animateWithDuration:.18 animations:^{ self->_toast.alpha=0; }];
    });
}

- (void)start:(UIInterfaceOrientation)orientation {
    if (_live || !self.superview) return;
    _right=orientation==UIInterfaceOrientationLandscapeRight;
    _live=YES;
    _paused=YES;
    if (UIApplication.sharedApplication.applicationState==UIApplicationStateActive) [self resume];
    if (_primary && !_paused) [self requestDisplay];
}

- (void)pause {
    if (!_live || _paused) return;
    [self cancelTouches];
    [_stream dpCloseKeyboard];
    ++_switchGeneration;
    _switching=NO;
    _paused=YES;
    [DPDevice.shared stop];
    [self style];
}

- (void)resume {
    if (!_live || !_paused) return;
    _paused=NO;
    [DPDevice.shared startWithPC:_host landscapeRight:_right];
    [self style];
}

- (void)close {
    [self pause];
    _live=NO;
    [_panel shutdown];
    [_panel removeFromSuperview];
    _panel=nil;
    [self style];
    [self removeFromSuperview];
}

- (void)requestDisplay {
    if (!_live || _paused || _switching) return;
    [self cancelTouches];
    [_stream dpCloseKeyboard];
    _switching=YES;
    [self style];
    // Sunshine tests the held modifier key state, not just the flags on Fn.
    // Send a complete chord and release every key, even on queue failure.
    short keys[]={0xA2,0xA4,0xA0,(short)(_primary?0x70:0x71)};
    int failed=0;
    for (int i=0;i<4;i++) failed|=LiSendKeyboardEvent(keys[i],KEY_ACTION_DOWN,0);
    for (int i=3;i>=0;i--) failed|=LiSendKeyboardEvent(keys[i],KEY_ACTION_UP,0);
    [self notice:failed?@"Couldn’t send display shortcut":(_primary?@"Switching to monitor 1":@"Switching to TV 2")];
    NSUInteger generation=++_switchGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,900*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (generation!=self->_switchGeneration) return;
        self->_switching=NO;
        [self style];
    });
}

- (void)activate:(UIButton *)b {
    if (!_live || _paused) return;
    switch (b.tag) {
        case ModeAction:
            [self cancelTouches];
            [_stream dpCloseKeyboard];
            _windows=!_windows;
            [self style];
            [self notice:_windows?@"Windows · absolute touch":@"GamePad · DSU touch"];
            break;
        case DisplayAction:
            if (!_switching) { _primary=!_primary; [self requestDisplay]; }
            break;
        case KeyboardAction:
            if (_windows && !_panel && !_switching) {
                [self cancelTouches];
                [_stream dpToggleKeyboard];
            }
            break;
        case RecenterAction:
            [self notice:[DPDevice.shared recenter]?@"Neutral grip saved":@"Hold still in landscape and retry"];
            break;
        case SettingsAction:
            [self settings];
            break;
        default: break;
    }
}

- (void)settings {
    [self cancelTouches];
    [_stream dpCloseKeyboard];
    if (_panel) {
        [_panel shutdown];
        [_panel removeFromSuperview];
        _panel=nil;
        return;
    }
    _panel=[[DPPanel alloc] initWithFrame:CGRectZero];
    _panel.streamStatistics=self.streamStatistics;
    __weak typeof(self) weakSelf=self;
    _panel.finish=^(BOOL disconnect){
        typeof(self) strongSelf=weakSelf;
        if (!strongSelf) return;
        [strongSelf settings];
        if (disconnect && strongSelf.disconnect) strongSelf.disconnect();
    };
    [self addSubview:_panel];
    [self setNeedsLayout];
}

- (uint32_t)buttonFor:(UIButton *)b {
    return b.tag==HomeAction?DPHome:b.tag==BlowAction?DPMic:DPScreen;
}
- (void)held:(UIButton *)b {
    if (!_live || _paused) return;
    b.backgroundColor=[highlight() colorWithAlphaComponent:.22];
    b.layer.cornerRadius=12;
    [DPDevice.shared press:[self buttonFor:b] down:YES];
}
- (void)lifted:(UIButton *)b {
    b.backgroundColor=UIColor.clearColor;
    [DPDevice.shared press:[self buttonFor:b] down:NO];
}

- (void)endPointer {
    [_hold invalidate]; _hold=nil;
    if (_dragging) LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE,BUTTON_LEFT);
    if (_rightDown) LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE,BUTTON_RIGHT);
    _rightDown=_dragging=NO;
}
- (void)cancelTouches {
    [self endPointer];
    _first=nil; _second=nil; _scrolling=NO;
    [DPDevice.shared clearOverlay];
    for (NSInteger i=HomeAction;i<=ScreenAction;i++) _controls[i].backgroundColor=UIColor.clearColor;
}

- (BOOL)containsVideo:(CGPoint)point {
    CGRect video=[DPOverlay videoInBounds:self.bounds];
    return CGRectContainsPoint(video,point);
}
- (void)sendGamePadPoint {
    CGPoint p=[_first locationInView:self];
    uint16_t x=0,y=0;
    BOOL inside=dpTouch(dpVideoRect(self.bounds.size.width,self.bounds.size.height),p.x,p.y,&x,&y);
    [DPDevice.shared contact:inside x:x y:y];
}
- (void)pointer:(CGPoint)p {
    [_stream updateCursorLocation:[self convertPoint:p toView:_stream] isMouse:NO];
}
- (CGPoint)centroid {
    CGPoint a=[_first locationInView:self],b=[_second locationInView:self];
    return CGPointMake((a.x+b.x)*.5,(a.y+b.y)*.5);
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_live || _paused || _switching || _panel || _scrolling) return;
    for (UITouch *t in touches) {
        CGPoint p=[t locationInView:self];
        if (![self containsVideo:p]) continue;
        if (!_first) {
            _first=t;
            _origin=p;
            if (!_windows) {
                [self sendGamePadPoint];
                continue;
            }
            // Defer a Windows click until release or drag. A second finger
            // can therefore start scrolling without an unwanted left click.
            __weak typeof(self) weakSelf=self;
            _hold=[NSTimer scheduledTimerWithTimeInterval:.55 repeats:NO block:^(NSTimer *timer) {
                typeof(self) s=weakSelf;
                if (!s || timer!=s->_hold || !s->_first || s->_scrolling) return;
                [s pointer:s->_origin];
                LiSendMouseButtonEvent(BUTTON_ACTION_PRESS,BUTTON_RIGHT);
                s->_rightDown=YES;
            }];
        } else if (_windows && !_second) {
            [self endPointer];
            _second=t;
            _scrolling=YES;
            _lastScroll=[self centroid];
        }
    }
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_first || _panel || _paused || _switching) return;
    if (!_windows) {
        if ([touches containsObject:_first]) [self sendGamePadPoint];
        return;
    }
    if (_scrolling) {
        if (!_second) return;
        CGPoint point=[self centroid];
        CGFloat diff=point.y-_lastScroll.y;
        if (fabs(diff)>.2) {
            LiSendHighResScrollEvent((short)lround(MAX(-1800,MIN(1800,diff*4))));
            _lastScroll=point;
        }
        return;
    }
    if (![touches containsObject:_first]) return;
    CGPoint p=[_first locationInView:self];
    if (![self containsVideo:p]) {
        [self endPointer];
        _first=nil;
        return;
    }
    if (!_dragging && !_rightDown && hypot(p.x-_origin.x,p.y-_origin.y)>=4) {
        [_hold invalidate]; _hold=nil;
        [self pointer:_origin];
        LiSendMouseButtonEvent(BUTTON_ACTION_PRESS,BUTTON_LEFT);
        _dragging=YES;
    }
    if (_dragging || _rightDown) [self pointer:p];
}

- (void)finishTouches:(NSSet<UITouch *> *)touches cancelled:(BOOL)cancelled {
    if (_scrolling) {
        if (_first && [touches containsObject:_first]) _first=nil;
        if (_second && [touches containsObject:_second]) _second=nil;
        if (!_first && !_second) _scrolling=NO;
        return;
    }
    if (!_first || ![touches containsObject:_first]) return;
    if (_windows) {
        CGPoint p=[_first locationInView:self];
        if (!cancelled && [self containsVideo:p]) {
            if (!_dragging && !_rightDown) {
                [self pointer:_origin];
                LiSendMouseButtonEvent(BUTTON_ACTION_PRESS,BUTTON_LEFT);
                LiSendMouseButtonEvent(BUTTON_ACTION_RELEASE,BUTTON_LEFT);
            } else [self pointer:p];
        }
        [self endPointer];
    } else {
        [DPDevice.shared contact:NO x:0 y:0];
    }
    _first=nil;
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self finishTouches:touches cancelled:NO];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self finishTouches:touches cancelled:YES];
}
@end
