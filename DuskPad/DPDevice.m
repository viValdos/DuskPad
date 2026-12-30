// SPDX-License-Identifier: GPL-3.0-or-later
#import "DPDevice.h"
#import "DSU/DPTransport.h"
#import <CoreMotion/CoreMotion.h>
#import <GameController/GameController.h>
#import <arpa/inet.h>
#import <ifaddrs.h>
#import <net/if.h>
#import <time.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>

static uint64_t dpNow(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000 + (uint64_t)ts.tv_nsec / 1000;
}

static DPVector dpAcceleration(CMAcceleration v) {
    return (DPVector){(float)v.x,(float)v.y,(float)v.z};
}

// Sunshine on the paired PC uses IPv4. Bind only the local Wi-Fi address,
// and never allow a controller subscription from an arbitrary LAN device.
static NSString *dpOpenWiFi(DPTransport *transport, NSString *address) {
    struct in_addr remote;
    if (!address.length || inet_pton(AF_INET,address.UTF8String,&remote)!=1)
        return @"Use the PC’s Wi-Fi LAN IPv4 address in DuskPad";
    struct ifaddrs *list=NULL;
    if (getifaddrs(&list)!=0) return @"Wi-Fi address unavailable";
    NSString *status=@"Connect iPhone and PC to the same LAN";
    for (struct ifaddrs *i=list;i;i=i->ifa_next) {
        if (!i->ifa_addr || !i->ifa_netmask || i->ifa_addr->sa_family!=AF_INET ||
            !(i->ifa_flags & IFF_UP) || strcmp(i->ifa_name,"en0")) continue;
        struct in_addr local=((struct sockaddr_in *)i->ifa_addr)->sin_addr;
        uint32_t mask=((struct sockaddr_in *)i->ifa_netmask)->sin_addr.s_addr;
        if (!mask || local.s_addr==remote.s_addr ||
            ((local.s_addr ^ remote.s_addr) & mask)!=0) continue;
        if (!dpTransportOpen(transport,local.s_addr,remote.s_addr,26760,arc4random())) {
            status=@"UDP 26760 unavailable";
            break;
        }
        char buffer[INET_ADDRSTRLEN]={0};
        inet_ntop(AF_INET,&local,buffer,sizeof(buffer));
        status=[NSString stringWithFormat:@"%s  ·  UDP 26760",buffer];
        break;
    }
    freeifaddrs(list);
    return status;
}

@implementation DPDevice {
    dispatch_queue_t _io;
    dispatch_source_t _timer;
    CMMotionManager *_motion;
    GCController *_controller;
    DPTransport _transport;
    DPReference _reference;
    DPAdjustment _adjustment;
    DPReadout _sample;
    DPInput _hardware, _overlay;
    uint32_t _latched;
    BOOL _latchedTouch, _right, _active;
    uint64_t _rateStart, _lastMotion;
    NSTimeInterval _motionStamp;
    unsigned _motionCount, _lastPackets;
    NSString *_networkLabel;
    NSString *_address;
    uint64_t _recheck;
}

+ (instancetype)shared {
    static DPDevice *device;
    static dispatch_once_t once;
    dispatch_once(&once,^{ device=[[DPDevice alloc] init]; });
    return device;
}

- (instancetype)init {
    if ((self=[super init])) {
        dispatch_queue_attr_t attr=dispatch_queue_attr_make_with_qos_class(
            DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INTERACTIVE,0);
        _io=dispatch_queue_create("DuskPad.DSU",attr);
        _motion=[[CMMotionManager alloc] init];
        _networkLabel=@"Waiting for Sunshine";
        NSUserDefaults *d=NSUserDefaults.standardUserDefaults;
        _adjustment.sensitivity=[d floatForKey:@"DPSensitivity"];
        if (!(_adjustment.sensitivity>=0.25f && _adjustment.sensitivity<=3))
            _adjustment.sensitivity=1;
        _adjustment.order=(uint8_t)[d integerForKey:@"DPAxisOrder"];
        if (_adjustment.order>=6) _adjustment.order=0;
        _adjustment.inverted=[d integerForKey:@"DPInvert"] & 7;
        dpReferenceDefault(&_reference);
    }
    return self;
}

- (void)startWithPC:(NSString *)host landscapeRight:(BOOL)right {
    if (_active) return;
    _active=YES;
    _address=[host copy];
    _right=right;
    if (_motion.deviceMotionAvailable) {
        _motion.deviceMotionUpdateInterval=0.01;
        [_motion startDeviceMotionUpdatesUsingReferenceFrame:CMAttitudeReferenceFrameXArbitraryZVertical];
    }
    NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(connected:) name:GCControllerDidConnectNotification object:nil];
    [center addObserver:self selector:@selector(disconnected:) name:GCControllerDidDisconnectNotification object:nil];
    [self selectController];
    dispatch_sync(_io,^{
        self->_networkLabel=dpOpenWiFi(&self->_transport,self->_address);
        self->_sample=(DPReadout){0};
        self->_lastPackets=self->_motionCount=0;
        self->_rateStart=dpNow();
        self->_recheck=self->_rateStart+2000000;
        self->_lastMotion=0;
        self->_motionStamp=0;
        dpReferenceDefault(&self->_reference);
        self->_timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,self->_io);
        dispatch_source_set_timer(self->_timer,DISPATCH_TIME_NOW,
                                  DP_PERIOD_US*NSEC_PER_USEC,250*NSEC_PER_USEC);
        __weak typeof(self) weakSelf=self;
        dispatch_source_set_event_handler(self->_timer,^{ @autoreleasepool { [weakSelf sampleNow]; } });
        dispatch_resume(self->_timer);
    });
}

- (void)stop {
    if (!_active) return;
    _active=NO;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self releaseController];
    dispatch_sync(_io,^{
        if (self->_timer) dispatch_source_cancel(self->_timer);
        self->_timer=nil;
        dpTransportClose(&self->_transport,dpNow());
        self->_hardware=(DPInput){0};
        self->_overlay=(DPInput){0};
        self->_latched=0;
        self->_latchedTouch=NO;
        self->_networkLabel=@"Waiting for Sunshine";
        self->_sample=(DPReadout){0};
    });
    [_motion stopDeviceMotionUpdates];
}

- (void)sampleNow {
    uint64_t now=dpNow();
    if (!_transport.opened && now>=_recheck) {
        _networkLabel=dpOpenWiFi(&_transport,_address);
        _recheck=now+2000000;
    }
    DPInput state=_hardware;
    state.buttons|=_overlay.buttons|_latched;
    state.touching=_overlay.touching || _latchedTouch;
    state.x=_overlay.x;
    state.y=_overlay.y;
    state.touchID=_overlay.touchID;
    CMDeviceMotion *sample=_motion.deviceMotion;
    if (sample && sample.timestamp!=_motionStamp) {
        _lastMotion=now;
        _motionStamp=sample.timestamp;
        ++_motionCount;
    }
    _sample.motionReady=(sample && _lastMotion && now-_lastMotion<100000);
    if (_sample.motionReady) {
        CMRotationRate g=sample.rotationRate;
        dpMotion(&state,&_reference,_adjustment,dpAcceleration(sample.gravity),
                 dpAcceleration(sample.userAcceleration),
                 (DPVector){(float)g.x,(float)g.y,(float)g.z},_right);
    } else {
        state.accel[1]=-1;
    }
    _sample.input=state;
    if (dpTransportPump(&_transport,&state,now) || !_transport.opened) {
        _latched=0;
        _latchedTouch=NO;
    }
    _sample.slots=dpSubscriptions(&_transport.server,now);
    _sample.recentlyActive=_sample.slots && now-_transport.lastRequest<750000;
    _sample.errors=_transport.failures;
    if (now-_rateStart>=1000000) {
        double seconds=(now-_rateStart)/1000000.0;
        _sample.packetsPerSecond=(unsigned)lround((_transport.packets-_lastPackets)/seconds);
        _sample.motionSamplesPerSecond=(unsigned)lround(_motionCount/seconds);
        _lastPackets=_transport.packets;
        _motionCount=0;
        _rateStart=now;
    }
}

- (void)selectController {
    if (!_active || _controller) return;
    for (GCController *gc in GCController.controllers) {
        GCExtendedGamepad *pad=gc.extendedGamepad;
        if (!pad) continue;
        _controller=gc;
        pad.buttonHome.preferredSystemGestureState=GCSystemGestureStateDisabled;
        pad.buttonMenu.preferredSystemGestureState=GCSystemGestureStateDisabled;
        pad.buttonOptions.preferredSystemGestureState=GCSystemGestureStateDisabled;
        __weak typeof(self) weakSelf=self;
        pad.valueChangedHandler=^(GCExtendedGamepad *gamepad, GCControllerElement *element) {
            [weakSelf capture:gamepad];
        };
        [self capture:pad];
        break;
    }
}

- (void)capture:(GCExtendedGamepad *)pad {
    if (!_active || pad!=_controller.extendedGamepad) return;
    DPInput state={0};
    // Apple's extended profile is positional. B = east, A = south,
    // Y = north, X = west, regardless of Nintendo or Xbox button legends.
    state.buttons=dpFaceButtons(pad.buttonB.pressed,pad.buttonA.pressed,
                               pad.buttonY.pressed,pad.buttonX.pressed);
    if (pad.dpad.up.pressed) state.buttons|=DPUp;
    if (pad.dpad.down.pressed) state.buttons|=DPDown;
    if (pad.dpad.left.pressed) state.buttons|=DPLeft;
    if (pad.dpad.right.pressed) state.buttons|=DPRight;
    if (pad.leftShoulder.pressed) state.buttons|=DPL;
    if (pad.rightShoulder.pressed) state.buttons|=DPR;
    if (pad.leftTrigger.pressed) state.buttons|=DPZL;
    if (pad.rightTrigger.pressed) state.buttons|=DPZR;
    if (pad.leftThumbstickButton.pressed) state.buttons|=DPL3;
    if (pad.rightThumbstickButton.pressed) state.buttons|=DPR3;
    if (pad.buttonHome.pressed) state.buttons|=DPHome;
    if (pad.buttonMenu.pressed) state.buttons|=DPPlus;
    if (pad.buttonOptions.pressed) state.buttons|=DPMinus;
    state.sticks[0]=pad.leftThumbstick.xAxis.value;
    state.sticks[1]=pad.leftThumbstick.yAxis.value;
    state.sticks[2]=pad.rightThumbstick.xAxis.value;
    state.sticks[3]=pad.rightThumbstick.yAxis.value;
    state.triggers[0]=pad.leftTrigger.value;
    state.triggers[1]=pad.rightTrigger.value;
    dispatch_async(_io,^{
        // Preserve a quick tap that begins and ends between two clock ticks.
        self->_latched|=state.buttons & ~self->_hardware.buttons;
        self->_hardware=state;
    });
}

- (void)releaseController {
    GCExtendedGamepad *pad=_controller.extendedGamepad;
    pad.valueChangedHandler=nil;
    pad.buttonHome.preferredSystemGestureState=GCSystemGestureStateEnabled;
    pad.buttonMenu.preferredSystemGestureState=GCSystemGestureStateEnabled;
    pad.buttonOptions.preferredSystemGestureState=GCSystemGestureStateEnabled;
    _controller=nil;
}

- (void)connected:(NSNotification *)note { [self selectController]; }

- (void)disconnected:(NSNotification *)note {
    if (_controller!=note.object) return;
    [self releaseController];
    dispatch_sync(_io,^{
        self->_hardware=(DPInput){0};
        self->_overlay=(DPInput){0};
        self->_latched=0;
        self->_latchedTouch=NO;
    });
    dispatch_async(dispatch_get_main_queue(),^{ [self selectController]; });
}

- (void)press:(uint32_t)button down:(BOOL)down {
    dispatch_async(_io,^{
        if (down) {
            self->_latched|=button;
            self->_overlay.buttons|=button;
        } else self->_overlay.buttons&=~button;
    });
}

- (void)contact:(BOOL)active x:(uint16_t)x y:(uint16_t)y {
    dispatch_async(_io,^{
        if (active) {
            if (!self->_overlay.touching) {
                ++self->_overlay.touchID;
                self->_latchedTouch=YES;
            }
            self->_overlay.x=x;
            self->_overlay.y=y;
        }
        self->_overlay.touching=active;
    });
}

- (void)clearOverlay {
    dispatch_async(_io,^{
        self->_overlay.buttons=0;
        self->_overlay.touching=0;
        self->_latched&=~(DPHome|DPMic|DPScreen);
        self->_latchedTouch=NO;
    });
}

- (void)resetReference {
    dispatch_async(_io,^{ dpReferenceDefault(&self->_reference); });
}

- (BOOL)recenter {
    __block BOOL ok=NO;
    dispatch_sync(_io,^{
        CMDeviceMotion *sample=self->_motion.deviceMotion;
        if (sample && self->_sample.motionReady)
            ok=dpRecenter(&self->_reference,dpAcceleration(sample.gravity),self->_right);
    });
    return ok;
}

- (DPReadout)readout {
    __block DPReadout result;
    dispatch_sync(_io,^{ result=self->_sample; });
    return result;
}

- (NSString *)networkLabel {
    __block NSString *label=nil;
    dispatch_sync(_io,^{ label=self->_networkLabel; });
    return label;
}

- (NSString *)controllerLabel {
    if (!_controller) return @"Connect an extended gamepad";
    return _controller.vendorName ?: @"Extended gamepad";
}

- (DPAdjustment)adjustment {
    __block DPAdjustment a;
    dispatch_sync(_io,^{ a=self->_adjustment; });
    return a;
}

- (void)setAdjustment:(DPAdjustment)a {
    dispatch_async(_io,^{ self->_adjustment=a; });
    NSUserDefaults *d=NSUserDefaults.standardUserDefaults;
    [d setFloat:a.sensitivity forKey:@"DPSensitivity"];
    [d setInteger:a.order forKey:@"DPAxisOrder"];
    [d setInteger:a.inverted forKey:@"DPInvert"];
}
@end
