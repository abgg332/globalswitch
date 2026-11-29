#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <ImageIO/ImageIO.h>
#import <math.h>
#import <objc/runtime.h>
#import "DIVersion.h"

// ==================== 1. 偏好 ====================
static NSString *const kGSAppID      = @"com.abgg332.gsbeautify";
static NSString *const kGSKeyEnabled = @"enabled";
static NSString *const kGSKeyAnimate = @"animate";
static NSString *const kGSKeyRotate  = @"rotate";
static NSString *const kGSKeyRotSec  = @"rotationSeconds";
static NSString *const kGSNotify     = @"com.abgg332.gsbeautify.preferences-changed";

static NSString *const kGSMediaDir = @"/var/mobile/Library/Application Support/GSBeautify/Media";

static BOOL GSPrefBool(NSString *key, BOOL def) {
    CFBooleanRef v = (CFBooleanRef)CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                             (__bridge CFStringRef)kGSAppID);
    BOOL on = v ? CFBooleanGetValue(v) : def;
    if (v) CFRelease(v);
    return on;
}

static double GSPrefDouble(NSString *key, double def) {
    CFNumberRef v = (CFNumberRef)CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                           (__bridge CFStringRef)kGSAppID);
    double d = def;
    if (v) {
        if (!CFNumberGetValue(v, kCFNumberDoubleType, &d)) d = def;
        CFRelease(v);
    }
    return d;
}

// 槽位文件：Media/<slot>.<ext>（导入时统一改名）
static NSString *GSMediaPath(NSString *slot) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *files = [fm contentsOfDirectoryAtPath:kGSMediaDir error:nil];
    for (NSString *f in files) {
        if ([[f stringByDeletingPathExtension] isEqualToString:slot]) {
            return [kGSMediaDir stringByAppendingPathComponent:f];
        }
    }
    return nil;
}

// ==================== 2. 素材序列（GIF/PNG 经 ImageIO 解码） ====================
@interface GSArtSequence : NSObject
@property (nonatomic, strong) NSArray *frames;                 // CGImageRef（桥接持有）
@property (nonatomic, strong) NSArray<NSNumber *> *durations;  // 每帧秒数
@end

@implementation GSArtSequence
@end

static GSArtSequence *GSLoadSequence(NSString *slot) {
    NSString *path = GSMediaPath(slot);
    if (!path) return nil;

    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!src) return nil;

    size_t count = CGImageSourceGetCount(src);
    if (count == 0) { CFRelease(src); return nil; }

    NSMutableArray *frames = [NSMutableArray array];
    NSMutableArray<NSNumber *> *durs = [NSMutableArray array];
    for (size_t i = 0; i < count; i++) {
        float d = 0.0;
        NSDictionary *props = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src, i, NULL));
        NSDictionary *gif = props[(id)kCGImagePropertyGIFDictionary];
        if (gif) d = [gif[(id)kCGImagePropertyGIFDelayTime] floatValue];
        if (d < 0.02) d = 0.1;   // 修正浏览器兼容的 0 延时帧
        CGImageRef img = CGImageSourceCreateImageAtIndex(src, i, NULL);
        if (img) {
            [frames addObject:CFBridgingRelease(img)];
            [durs addObject:@(d)];
        }
    }
    CFRelease(src);
    if (frames.count == 0) return nil;

    GSArtSequence *seq = [[GSArtSequence alloc] init];
    seq.frames = frames;
    seq.durations = durs;
    return seq;
}

// ==================== 3. 播放器（每层一个，displayLink 统一驱动） ====================
@interface GSPlayer : NSObject
@property (nonatomic, strong) GSArtSequence *seq;
@property (nonatomic) NSInteger idx;
@property (nonatomic) double acc;
- (BOOL)applyToLayer:(CALayer *)layer advance:(double)dt;
@end

@implementation GSPlayer

- (BOOL)applyToLayer:(CALayer *)layer advance:(double)dt {
    if (!self.seq || self.seq.frames.count == 0) return NO;

    BOOL animate = GSPrefBool(kGSKeyAnimate, YES);
    if (self.seq.frames.count < 2 || !animate) {
        // 静态：始终显示首帧
        id first = self.seq.frames[0];
        if (layer.contents != first)
            layer.contents = first;
        return YES;
    }

    self.acc += dt;
    double dur = [self.seq.durations[self.idx] doubleValue];
    if (dur <= 0) dur = 0.1;
    int guard = 0;
    while (self.acc >= dur && guard++ < 240) {
        self.acc -= dur;
        self.idx = (self.idx + 1) % self.seq.frames.count;
        dur = [self.seq.durations[self.idx] doubleValue];
        if (dur <= 0) dur = 0.1;
    }
    layer.contents = self.seq.frames[self.idx];
    return YES;
}

@end

// ==================== 4. 双层素材开关视图 ====================
// 轨道层（铺满、圆角裁剪）+ 滑块层（圆形、随开/关左右滑动、可旋转）
// 未导入素材的槽位使用内置简洁配色
@interface GSArtView : UIView
- (void)gsReloadAll;
- (void)gsApplyState:(BOOL)on animated:(BOOL)animated;
- (void)gsTick:(CADisplayLink *)link;
@end

// 弱代理：displayLink 持有 proxy（proxy 弱引用 view），避免 retain 循环
@interface GSWeakProxy : NSObject
@property (nonatomic, weak) id target;
+ (instancetype)proxyWithTarget:(id)target;
- (void)gsTickForward:(CADisplayLink *)link;
@end

@implementation GSWeakProxy
+ (instancetype)proxyWithTarget:(id)target {
    GSWeakProxy *p = [[GSWeakProxy alloc] init];
    p.target = target;
    return p;
}
- (void)gsTickForward:(CADisplayLink *)link {
    [self.target gsTick:link];
}
@end

@implementation GSArtView {
    CALayer   *_trackLayer;
    CALayer   *_knobLayer;
    GSPlayer  *_trackPlayer;
    GSPlayer  *_knobPlayer;
    GSArtSequence *_seqTrackOn;
    GSArtSequence *_seqTrackOff;
    GSArtSequence *_seqKnobOn;
    GSArtSequence *_seqKnobOff;
    CADisplayLink *_link;
    CGFloat _lastKnobX;
    BOOL _on;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;   // 交互仍由 UISwitch 处理
        _on = NO;
        _lastKnobX = -1.0;

        _trackLayer = [CALayer layer];
        _trackLayer.masksToBounds = YES;
        [self.layer addSublayer:_trackLayer];

        _knobLayer = [CALayer layer];
        _knobLayer.masksToBounds = YES;
        [self.layer addSublayer:_knobLayer];

        _trackPlayer = [[GSPlayer alloc] init];
        _knobPlayer  = [[GSPlayer alloc] init];

        // 弱代理驱动 displayLink：link 持有 proxy，proxy 弱引用自身，无 retain 循环
        GSWeakProxy *proxy = [GSWeakProxy proxyWithTarget:self];
        _link = [CADisplayLink displayLinkWithTarget:proxy
                                            selector:@selector(gsTickForward:)];
        [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];

        [self gsReloadAll];
    }
    return self;
}

- (void)gsTick:(CADisplayLink *)link {
    double dt = link.duration;
    if (dt <= 0) dt = 1.0 / 60.0;

    BOOL trackOK = [_trackPlayer applyToLayer:_trackLayer advance:dt];
    BOOL knobOK  = [_knobPlayer applyToLayer:_knobLayer advance:dt];

    // 内置 fallback：无素材时简洁配色（原生感）
    if (!trackOK) {
        if (_trackLayer.contents != nil) _trackLayer.contents = nil;
        UIColor *bg = _on ? [UIColor colorWithRed:0.35 green:0.62 blue:0.35 alpha:1.0]
                          : [UIColor colorWithRed:0.82 green:0.82 blue:0.84 alpha:1.0];
        if (_trackLayer.backgroundColor != bg.CGColor) _trackLayer.backgroundColor = bg.CGColor;
    } else {
        if (_trackLayer.backgroundColor != nil) _trackLayer.backgroundColor = nil;
    }
    if (!knobOK) {
        if (_knobLayer.contents != nil) _knobLayer.contents = nil;
        UIColor *kb = [UIColor colorWithWhite:1.0 alpha:1.0];
        if (_knobLayer.backgroundColor != kb.CGColor) _knobLayer.backgroundColor = kb.CGColor;
    } else {
        if (_knobLayer.backgroundColor != nil) _knobLayer.backgroundColor = nil;
    }
}

- (void)gsReloadAll {
    _seqTrackOn  = GSLoadSequence(@"trackOn");
    _seqTrackOff = GSLoadSequence(@"trackOff");
    _seqKnobOn   = GSLoadSequence(@"knobOn");
    _seqKnobOff  = GSLoadSequence(@"knobOff");
    [self gsApplyState:_on animated:NO];
}

- (void)gsLayoutAndRefreshAnimated:(BOOL)animated {
    CGRect b = self.bounds;
    CGFloat h = CGRectGetHeight(b);
    CGFloat w = CGRectGetWidth(b);
    if (h <= 0 || w <= 0) return;

    _trackLayer.frame = b;
    _trackLayer.cornerRadius = h / 2.0;

    CGFloat knobSize = h - 4.0;
    CGFloat y = 2.0;
    CGFloat x = _on ? (w - knobSize - 2.0) : 2.0;
    CGFloat cx = x + knobSize / 2.0;
    CGFloat cy = y + knobSize / 2.0;

    _knobLayer.bounds = CGRectMake(0, 0, knobSize, knobSize);
    _knobLayer.cornerRadius = knobSize / 2.0;

    if (animated && _lastKnobX >= 0 && fabs(cx - _lastKnobX) > 1.0) {
        // 滑块滑动：弹簧动画
        CASpringAnimation *spring = [CASpringAnimation animationWithKeyPath:@"position.x"];
        spring.fromValue = @(_lastKnobX);
        spring.toValue = @(cx);
        spring.mass = 1.0;
        spring.stiffness = 220.0;
        spring.damping = 18.0;
        spring.initialVelocity = 0.4;
        spring.duration = spring.settlingDuration;
        spring.fillMode = kCAFillModeForwards;
        [_knobLayer addAnimation:spring forKey:@"gsSlide"];
        _knobLayer.position = CGPointMake(cx, cy);
    } else {
        [_knobLayer removeAnimationForKey:@"gsSlide"];
        _knobLayer.position = CGPointMake(cx, cy);
    }
    _lastKnobX = cx;
}

- (void)gsSyncRotation {
    BOOL rotate = GSPrefBool(kGSKeyRotate, YES);
    BOOL animate = GSPrefBool(kGSKeyAnimate, YES);
    if (rotate && animate && (_knobPlayer.seq.frames.count > 0)) {
        if (![_knobLayer animationForKey:@"gsSpin"]) {
            CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
            spin.fromValue = @0.0;
            spin.toValue = @(M_PI * 2.0);
            spin.duration = GSPrefDouble(kGSKeyRotSec, 2.4);
            spin.repeatCount = HUGE_VALF;
            [_knobLayer addAnimation:spin forKey:@"gsSpin"];
        }
    } else {
        [_knobLayer removeAnimationForKey:@"gsSpin"];
    }
}

- (void)gsApplyState:(BOOL)on animated:(BOOL)animated {
    _on = on;

    // 当前状态对应的序列
    _trackPlayer.seq = on ? _seqTrackOn : _seqTrackOff;
    _knobPlayer.seq  = on ? _seqKnobOn  : _seqKnobOff;
    _trackPlayer.idx = 0; _trackPlayer.acc = 0;
    _knobPlayer.idx = 0;  _knobPlayer.acc = 0;

    [self gsLayoutAndRefreshAnimated:animated];
    [self gsSyncRotation];
}

@end

// ==================== 5. hook 系统 UISwitch 渲染元素 ====================
// 只 hook 确认存在的方法（initWithFrame:/layoutSubviews/setIsOn:）
static char kGSAssociatedKey;
static NSHashTable *gsLiveViews;   // 弱引用存活视图，偏好变化时统一刷新

static BOOL GSReadSwitchState(UIView *element) {
    id node = element;
    while (node) {
        if ([node isKindOfClass:NSClassFromString(@"UISwitch")] &&
            [(id)node respondsToSelector:@selector(isOn)]) {
            return [(UISwitch *)node isOn];
        }
        node = [(UIView *)node superview];
    }
    return NO;
}

static void GSInstallArt(UIView *element) {
    if (!GSPrefBool(kGSKeyEnabled, NO)) return;
    if (objc_getAssociatedObject(element, &kGSAssociatedKey)) return;   // 防重复

    GSArtView *v = [[GSArtView alloc] initWithFrame:element.bounds];
    v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    v.layer.zPosition = 9999.0;   // 盖住原生渲染，不隐藏原生视图避免破坏内部状态
    [element addSubview:v];
    objc_setAssociatedObject(element, &kGSAssociatedKey, v, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    if (!gsLiveViews) gsLiveViews = [NSHashTable weakObjectsHashTable];
    [gsLiveViews addObject:v];

    [v gsApplyState:GSReadSwitchState(element) animated:NO];
}

// 偏好/素材变化 → 全部刷新，免注销生效
static void GSOnPrefsChanged(CFNotificationCenterRef center, void *observer,
                             CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        for (GSArtView *v in gsLiveViews) {
            if (v.superview == nil) continue;
            [v gsReloadAll];
        }
    });
}

%hook UISwitchModernVisualElement

- (instancetype)initWithFrame:(CGRect)frame {
    id orig = %orig;
    dispatch_async(dispatch_get_main_queue(), ^{
        GSInstallArt((UIView *)orig);
    });
    return orig;
}

- (void)layoutSubviews {
    %orig;
    GSArtView *v = objc_getAssociatedObject(self, &kGSAssociatedKey);
    if (!v) {
        dispatch_async(dispatch_get_main_queue(), ^{
            GSInstallArt((UIView *)self);
        });
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        GSArtView *vv = objc_getAssociatedObject(self, &kGSAssociatedKey);
        if (vv) {
            vv.frame = ((UIView *)self).bounds;
            [vv gsApplyState:GSReadSwitchState((UIView *)self) animated:NO];
        }
    });
}

// 开关状态变化（拨动/程序设置都会走这里）
- (void)setIsOn:(BOOL)on {
    %orig;
    dispatch_async(dispatch_get_main_queue(), ^{
        GSArtView *v = objc_getAssociatedObject(self, &kGSAssociatedKey);
        if (v) [v gsApplyState:on animated:YES];
    });
}

%end

// ==================== 6. 构造：注册偏好变化通知 ====================
%ctor {
    if (!gsLiveViews) gsLiveViews = [NSHashTable weakObjectsHashTable];
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                    NULL, GSOnPrefsChanged,
                                    (__bridge CFStringRef)kGSNotify, NULL,
                                    CFNotificationSuspensionBehaviorCoalesce);
}
