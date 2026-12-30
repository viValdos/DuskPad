// SPDX-License-Identifier: GPL-3.0-or-later
#import "DPPanel.h"
#import "DPDevice.h"

static UIColor *ink(void) { return [UIColor colorWithRed:.042 green:.065 blue:.12 alpha:1]; }
static UIColor *tile(void) { return [UIColor colorWithRed:.105 green:.148 blue:.23 alpha:1]; }
static UIColor *mint(void) { return [UIColor colorWithRed:.49 green:.95 blue:.83 alpha:1]; }
static UIColor *quiet(void) { return [UIColor colorWithRed:.7 green:.76 blue:.85 alpha:1]; }

static UILabel *label(UIView *parent, NSString *text, CGFloat pts, BOOL mono) {
    UILabel *l=[[UILabel alloc] init];
    l.font=mono?[UIFont monospacedDigitSystemFontOfSize:pts weight:UIFontWeightMedium]:
                 [UIFont systemFontOfSize:pts weight:UIFontWeightSemibold];
    l.textColor=mono?quiet():UIColor.whiteColor;
    l.adjustsFontSizeToFitWidth=YES;
    l.minimumScaleFactor=.72;
    l.text=text;
    [parent addSubview:l];
    return l;
}

// Settings are isolated from the video. Only the marked touch area sends
// DSU contacts while this panel is on screen.
@interface DPTestPad : UIView
- (void)lift;
@end

@implementation DPTestPad {
    UITouch *_current;
    CGPoint _spot;
}
- (void)drawRect:(CGRect)dirty {
    CGRect b=self.bounds;
    [tile() setFill];
    [[UIBezierPath bezierPathWithRoundedRect:b cornerRadius:9] fill];
    [[quiet() colorWithAlphaComponent:.32] setStroke];
    for (int i=0;i<5;i++) {
        CGPoint p=i==4?CGPointMake(b.size.width/2,b.size.height/2):
            CGPointMake(i&1?b.size.width-9:9,i&2?b.size.height-9:9);
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(p.x-4,p.y-4,8,8)] stroke];
    }
    if (_current) {
        [mint() setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(_spot.x-7,_spot.y-7,14,14)] fill];
    }
}
- (void)updateContact {
    _spot=[_current locationInView:self];
    uint16_t x=0,y=0;
    BOOL inside=dpTouch((DPRect){0,0,self.bounds.size.width,self.bounds.size.height},
                        _spot.x,_spot.y,&x,&y);
    [DPDevice.shared contact:inside x:x y:y];
    [self setNeedsDisplay];
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_current) { _current=touches.anyObject; [self updateContact]; }
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_current) [self updateContact];
}
- (void)lift {
    if (_current) [DPDevice.shared contact:NO x:0 y:0];
    _current=nil;
    [self setNeedsDisplay];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self lift]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self lift]; }
@end

@implementation DPPanel {
    UISegmentedControl *_page, *_defaultScreen, *_order;
    UIButton *_done, *_disconnect, *_reset, *_invert[3];
    UIView *_options, *_live;
    UILabel *_title, *_startTitle, *_gainTitle, *_gainNumber, *_orderTitle, *_invertTitle;
    UILabel *_network, *_link, *_name, *_buttons[19], *_sticks, *_gyro, *_accel, *_touch, *_stats;
    UISlider *_gain;
    UISwitch *_autoConnect;
    UILabel *_autoTitle;
    DPTestPad *_pad;
    NSTimer *_timer;
    NSUInteger _updates;
}

- (UIButton *)button:(NSString *)title in:(UIView *)view action:(SEL)action {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    b.titleLabel.adjustsFontSizeToFitWidth=YES;
    [b setTitleColor:mint() forState:UIControlStateNormal];
    b.backgroundColor=tile();
    b.layer.cornerRadius=10;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [view addSubview:b];
    return b;
}

- (UISegmentedControl *)segments:(NSArray<NSString *> *)items in:(UIView *)view action:(SEL)action {
    UISegmentedControl *s=[[UISegmentedControl alloc] initWithItems:items];
    [s addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    s.selectedSegmentTintColor=mint();
    [s setTitleTextAttributes:@{NSForegroundColorAttributeName:ink()} forState:UIControlStateSelected];
    [s setTitleTextAttributes:@{NSForegroundColorAttributeName:UIColor.whiteColor} forState:UIControlStateNormal];
    [view addSubview:s];
    return s;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.backgroundColor=ink();
        self.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
        self.layer.cornerRadius=15;
        self.clipsToBounds=YES;
        _title=label(self,@"DuskPad",19,NO);
        _title.textColor=mint();
        _page=[self segments:@[@"Settings",@"Live test"] in:self action:@selector(changePage)];
        _page.selectedSegmentIndex=0;
        _done=[self button:@"Done" in:self action:@selector(done)];
        _network=label(self,@"",13,YES);
        _network.textColor=UIColor.whiteColor;
        _link=label(self,@"",13,YES);
        _link.textAlignment=NSTextAlignmentRight;
        _options=[[UIView alloc] init];
        _live=[[UIView alloc] init];
        [self addSubview:_options];
        [self addSubview:_live];
        _startTitle=label(_options,@"Start on",14,NO);
        _defaultScreen=[self segments:@[@"Monitor 1",@"TV 2"] in:_options action:@selector(saveScreen)];
        _defaultScreen.selectedSegmentIndex=[NSUserDefaults.standardUserDefaults boolForKey:@"DPStartPrimary"]?0:1;
        _autoTitle=label(_options,@"Auto-connect",14,NO);
        _autoConnect=[[UISwitch alloc] init];
        _autoConnect.on=![NSUserDefaults.standardUserDefaults boolForKey:@"DPManualConnect"];
        _autoConnect.onTintColor=mint();
        [_autoConnect addTarget:self action:@selector(saveAuto) forControlEvents:UIControlEventValueChanged];
        [_options addSubview:_autoConnect];
        _gainTitle=label(_options,@"Gyro sensitivity",14,NO);
        _gainNumber=label(_options,@"",14,YES);
        _gain=[[UISlider alloc] init];
        _gain.minimumValue=.25;
        _gain.maximumValue=3;
        _gain.minimumTrackTintColor=mint();
        [_gain addTarget:self action:@selector(saveMotion) forControlEvents:UIControlEventValueChanged];
        [_options addSubview:_gain];
        _orderTitle=label(_options,@"Gyro axes",14,NO);
        _order=[self segments:@[@"XYZ",@"XZY",@"YXZ",@"YZX",@"ZXY",@"ZYX"] in:_options action:@selector(saveMotion)];
        _invertTitle=label(_options,@"Invert gyro",14,NO);
        for (NSInteger i=0;i<3;i++) {
            _invert[i]=[self button:@[@"X  Pitch",@"Y  Yaw",@"Z  Roll"][i] in:_options action:@selector(flip:)];
            _invert[i].tag=i;
        }
        _reset=[self button:@"Reset motion" in:_options action:@selector(reset)];
        _disconnect=[self button:@"Disconnect" in:_options action:@selector(disconnect)];
        [_disconnect setTitleColor:[UIColor colorWithRed:1 green:.68 blue:.58 alpha:1] forState:UIControlStateNormal];
        [self showAdjustment];

        _name=label(_live,@"",13,NO);
        NSArray *names=@[@"−",@"L3",@"R3",@"+",@"↑",@"→",@"↓",@"←",@"ZL",@"ZR",
                         @"L",@"R",@"X",@"A",@"B",@"Y",@"Home",@"Mic",@"Screen"];
        for (int i=0;i<19;i++) {
            UILabel *l=label(_live,names[i],12,NO);
            l.textAlignment=NSTextAlignmentCenter;
            l.layer.cornerRadius=6;
            l.clipsToBounds=YES;
            _buttons[i]=l;
        }
        _sticks=label(_live,@"",13,YES);
        _gyro=label(_live,@"",13,YES);
        _accel=label(_live,@"",13,YES);
        _touch=label(_live,@"",13,YES);
        _stats=label(_live,@"Waiting for stream stats",12,YES);
        _stats.numberOfLines=4;
        _pad=[[DPTestPad alloc] init];
        _pad.opaque=NO;
        _pad.contentMode=UIViewContentModeRedraw;
        _pad.accessibilityLabel=@"Test GamePad touch";
        [_live addSubview:_pad];
        [self changePage];
        __weak typeof(self) weakSelf=self;
        _timer=[NSTimer timerWithTimeInterval:.0667 repeats:YES block:^(NSTimer *t){
            if (!weakSelf) { [t invalidate]; return; }
            [weakSelf update];
        }];
        [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w=self.bounds.size.width-36,h=self.bounds.size.height;
    _title.frame=CGRectMake(18,9,w*.27,38);
    _page.frame=CGRectMake(18+w*.29,11,w*.42,34);
    _done.frame=CGRectMake(w-58,8,76,40);
    _network.frame=CGRectMake(18,51,w*.54,22);
    _link.frame=CGRectMake(18+w*.54,51,w*.46,22);
    _options.frame=_live.frame=CGRectMake(18,78,w,h-89);
    CGFloat row=(h-89)/5, left=w*.245, mid=w*.59;
    _startTitle.frame=CGRectMake(0,0,w*.155,row);
    _defaultScreen.frame=CGRectMake(w*.16,(row-32)/2,w*.375,32);
    _autoTitle.frame=CGRectMake(mid,0,w-mid-58,row);
    _autoConnect.frame=CGRectMake(w-51,(row-31)/2,51,31);
    _gainTitle.frame=CGRectMake(0,row,left-4,row);
    _gain.frame=CGRectMake(left,row,w-left-68,row);
    _gainNumber.frame=CGRectMake(w-55,row,55,row);
    _orderTitle.frame=CGRectMake(0,row*2,left-4,row);
    _order.frame=CGRectMake(left,row*2+(row-32)/2,w-left,32);
    _invertTitle.frame=CGRectMake(0,row*3,left-4,row);
    for (int i=0;i<3;i++)
        _invert[i].frame=CGRectMake(left+(w-left+6)*i/3,row*3+(row-36)/2,(w-left-12)/3,36);
    _reset.frame=CGRectMake(0,row*4+(row-38)/2,w*.35,38);
    _disconnect.frame=CGRectMake(w*.65,row*4+(row-38)/2,w*.35,38);

    CGFloat ht=_live.bounds.size.height;
    CGFloat keyH=MIN(29,(ht-150)*.31);
    _name.frame=CGRectMake(0,0,w,18);
    for (int i=0;i<19;i++) {
        int count=i<10?10:9;
        _buttons[i].frame=CGRectMake((i%10)*(w+4)/count,21+(i/10)*(keyH+4),(w+4)/count-4,keyH);
    }
    CGFloat y=29+2*keyH, line=(ht-y-64)/4;
    _sticks.frame=CGRectMake(0,y,w*.67,line);
    _gyro.frame=CGRectMake(0,y+line,w*.67,line);
    _accel.frame=CGRectMake(0,y+line*2,w*.67,line);
    _touch.frame=CGRectMake(0,y+line*3,w*.67,line);
    CGFloat padW=MIN(w*.32,(line*4-4)*16/9);
    _pad.frame=CGRectMake(w-padW,y+line*2-padW*9/32,padW,padW*9/16);
    _stats.frame=CGRectMake(0,ht-64,w,64);
}

- (void)shutdown {
    [_pad lift];
    [_timer invalidate];
    _timer=nil;
}
- (void)done { if (self.finish) self.finish(NO); }
- (void)disconnect { if (self.finish) self.finish(YES); }
- (void)changePage {
    [_pad lift];
    _options.hidden=_page.selectedSegmentIndex!=0;
    _live.hidden=!_options.hidden;
    _updates=0;
    [self update];
}
- (void)saveScreen {
    [NSUserDefaults.standardUserDefaults setBool:_defaultScreen.selectedSegmentIndex==0 forKey:@"DPStartPrimary"];
}
- (void)saveAuto {
    [NSUserDefaults.standardUserDefaults setBool:!_autoConnect.on forKey:@"DPManualConnect"];
}
- (void)showAdjustment {
    DPAdjustment a=DPDevice.shared.adjustment;
    _gain.value=a.sensitivity;
    _gainNumber.text=[NSString stringWithFormat:@"%.2f×",a.sensitivity];
    _order.selectedSegmentIndex=a.order;
    for (int i=0;i<3;i++) {
        BOOL on=(a.inverted&(1u<<i))!=0;
        _invert[i].backgroundColor=on?mint():tile();
        [_invert[i] setTitleColor:on?ink():quiet() forState:UIControlStateNormal];
        _invert[i].accessibilityValue=on?@"Inverted":@"Normal";
    }
}
- (void)flip:(UIButton *)b {
    DPAdjustment a=DPDevice.shared.adjustment;
    a.inverted^=1u<<b.tag;
    DPDevice.shared.adjustment=a;
    [self showAdjustment];
}
- (void)saveMotion {
    DPAdjustment a=DPDevice.shared.adjustment;
    a.sensitivity=roundf(_gain.value*20.0f)/20.0f;
    a.order=(uint8_t)_order.selectedSegmentIndex;
    DPDevice.shared.adjustment=a;
    [self showAdjustment];
}
- (void)reset {
    DPDevice.shared.adjustment=(DPAdjustment){1,0,0};
    [DPDevice.shared resetReference];
    [self showAdjustment];
}
- (void)update {
    DPReadout r=DPDevice.shared.readout;
    _network.text=DPDevice.shared.networkLabel;
    NSString *status=r.recentlyActive?@"Cemu live":r.slots?@"No reply":@"Waiting for Cemu";
    _link.text=[NSString stringWithFormat:@"%@  ·  %u/2  ·  %u pkt/s",status,r.slots,r.packetsPerSecond];
    _link.textColor=r.recentlyActive?mint():quiet();
    if (_live.hidden) return;
    _name.text=[NSString stringWithFormat:@"%@     ·     Motion %@     ·     %u send errors",
        DPDevice.shared.controllerLabel,
        r.motionReady?[NSString stringWithFormat:@"%u Hz",r.motionSamplesPerSecond]:@"unavailable",r.errors];
    DPInput p=r.input;
    for (int i=0;i<19;i++) {
        BOOL on=(p.buttons&(1u<<i))!=0;
        _buttons[i].backgroundColor=on?mint():tile();
        _buttons[i].textColor=on?ink():quiet();
    }
    _sticks.text=[NSString stringWithFormat:@"L  %+.2f  %+.2f     R  %+.2f  %+.2f     ZL/R  %.0f / %.0f%%",
        p.sticks[0],p.sticks[1],p.sticks[2],p.sticks[3],100*p.triggers[0],100*p.triggers[1]];
    _gyro.text=[NSString stringWithFormat:@"Gyro   %+.1f    %+.1f    %+.1f  °/s",p.gyro[0],p.gyro[1],p.gyro[2]];
    _accel.text=[NSString stringWithFormat:@"Accel   %+.2f    %+.2f    %+.2f  g",p.accel[0],p.accel[1],p.accel[2]];
    _touch.text=p.touching?[NSString stringWithFormat:@"Touch   %u, %u   ·   ID %u",p.x,p.y,p.touchID]:
                          @"Touch   Try the five targets →";
    if ((_updates++%15)==0 && self.streamStatistics)
        _stats.text=self.streamStatistics() ?: @"Waiting for stream stats";
}
@end
