#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <objc/runtime.h>
#import "DIVersion.h"

// ==================== 1. 偏好 ====================
static NSString *const kGSAppID  = @"com.abgg332.globalswitch";
static NSString *const kGSKeyOn  = @"theme_enabled";
static NSString *const kGSKeySty = @"theme_style";
static NSString *const kGSNotify = @"com.abgg332.globalswitch.changed";

static BOOL GSEnabled(void) {
    CFBooleanRef v = (CFBooleanRef)CFPreferencesCopyAppValue((__bridge CFStringRef)kGSKeyOn,
                                                             (__bridge CFStringRef)kGSAppID);
    BOOL on = v ? CFBooleanGetValue(v) : YES;   // 默认开启
    if (v) CFRelease(v);
    return on;
}

// 款式：0 写轮眼·绯红  1 写轮眼·紫电  2 三横杠·蓝  3 写轮眼·月读
static NSInteger GSStyle(void) {
    CFNumberRef v = (CFNumberRef)CFPreferencesCopyAppValue((__bridge CFStringRef)kGSKeySty,
                                                           (__bridge CFStringRef)kGSAppID);
    NSInteger s = 0;
    if (v) {
        if (!CFNumberGetValue(v, kCFNumberNSIntegerType, &s)) s = 0;
        CFRelease(v);
    }
    return s;
}

// 款式配色：背景色 + 特征图形（勾玉/横杠）色
static void GSStyleColors(NSInteger style, BOOL on, UIColor **bg, UIColor **feat) {
    if (style == 2) {          // 三横杠·蓝
        *bg   = on ? [UIColor colorWithRed:0.10 green:0.35 blue:0.80 alpha:0.95]
                   : [UIColor colorWithRed:0.24 green:0.24 blue:0.26 alpha:0.95];
        *feat = on ? [UIColor colorWithWhite:1.00 alpha:1.0]
                   : [UIColor colorWithWhite:0.55 alpha:1.0];
    } else if (style == 1) {   // 写轮眼·紫电
        *bg   = on ? [UIColor colorWithRed:0.29 green:0.13 blue:0.45 alpha:0.95]
                   : [UIColor colorWithRed:0.22 green:0.22 blue:0.24 alpha:0.95];
        *feat = on ? [UIColor colorWithRed:0.08 green:0.02 blue:0.12 alpha:1.0]
                   : [UIColor colorWithWhite:0.50 alpha:1.0];
    } else if (style == 3) {   // 写轮眼·月读（黑底红勾玉）
        *bg   = on ? [UIColor colorWithRed:0.05 green:0.05 blue:0.06 alpha:0.95]
                   : [UIColor colorWithRed:0.20 green:0.20 blue:0.22 alpha:0.95];
        *feat = on ? [UIColor colorWithRed:0.80 green:0.15 blue:0.15 alpha:1.0]
                   : [UIColor colorWithWhite:0.50 alpha:1.0];
    } else {                   // 写轮眼·绯红（默认）
        *bg   = on ? [UIColor colorWithRed:0.62 green:0.11 blue:0.11 alpha:0.95]
                   : [UIColor colorWithRed:0.24 green:0.24 blue:0.26 alpha:0.95];
        *feat = on ? [UIColor colorWithRed:0.06 green:0.04 blue:0.04 alpha:1.0]
                   : [UIColor colorWithWhite:0.55 alpha:1.0];
    }
}

// ==================== 2. 自定义开关视图 ====================
// 写轮眼类款式（0/1/3）：胶囊背景 + 瞳孔 + 三勾玉，开启时缓缓旋转
// 三横杠款式（2）：胶囊背景 + 三条圆头横杠，开启时变亮 + 弹跳
@interface GSCustomSwitchView : UIView
- (void)gsLayoutAndRefresh;
- (void)gsApplyState:(BOOL)on animated:(BOOL)animated;
@end

@implementation GSCustomSwitchView {
    NSInteger _style;
    BOOL _on;
    CAShapeLayer *_bg;       // 胶囊背景
    CALayer      *_group;    // 特征层容器（旋转/弹跳动画加在它身上）
    CAShapeLayer *_pupil;
    CAShapeLayer *_comma0;
    CAShapeLayer *_comma1;
    CAShapeLayer *_comma2;
    CAShapeLayer *_line0;
    CAShapeLayer *_line1;
    CAShapeLayer *_line2;
}

// 勾玉（magatama）：圆头 + 尖尾的逗号形
static UIBezierPath *GSMagatamaPath(CGPoint head, CGFloat r, CGFloat tailDir) {
    UIBezierPath *p = [UIBezierPath bezierPath];
    CGPoint tip = CGPointMake(head.x + r * 2.0 * cos(tailDir),
                              head.y + r * 2.0 * sin(tailDir));
    [p moveToPoint:tip];
    [p addArcWithCenter:head radius:r
             startAngle:tailDir + 1.1
               endAngle:tailDir - 1.1
             clockwise:YES];
    [p closePath];
    return p;
}

static UIBezierPath *GSCirclePath(CGPoint center, CGFloat r) {
    return [UIBezierPath bezierPathWithArcCenter:center radius:r
                                     startAngle:0.0 endAngle:M_PI * 2.0 clockwise:YES];
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;   // 点击交互仍由 UISwitch 自己处理
        _style = -1;                       // 强制首次重建
        _on = NO;
        [self gsRebuildIfNeeded];
    }
    return self;
}

// 款式变化时重建子层
- (void)gsRebuildIfNeeded {
    NSInteger style = GSStyle();
    if (style == _style && _bg != nil) return;
    _style = style;

    if (!_bg)    { _bg = [CAShapeLayer layer]; [self.layer addSublayer:_bg]; }
    if (!_group) { _group = [CALayer layer];   [self.layer addSublayer:_group]; }

    [_group.sublayers makeObjectsPerformSelector:@selector(removeFromSuperlayer)];
    _pupil = nil; _comma0 = _comma1 = _comma2 = nil;
    _line0 = _line1 = _line2 = nil;

    if (style != 2) {   // 写轮眼类
        _pupil  = [CAShapeLayer layer];
        _comma0 = [CAShapeLayer layer];
        _comma1 = [CAShapeLayer layer];
        _comma2 = [CAShapeLayer layer];
        [_group addSublayer:_pupil];
        [_group addSublayer:_comma0];
        [_group addSublayer:_comma1];
        [_group addSublayer:_comma2];
    } else {            // 三横杠
        _line0 = [CAShapeLayer layer];
        _line1 = [CAShapeLayer layer];
        _line2 = [CAShapeLayer layer];
        _line0.lineCap = kCALineCapRound;
        _line1.lineCap = kCALineCapRound;
        _line2.lineCap = kCALineCapRound;
        [_group addSublayer:_line0];
        [_group addSublayer:_line1];
        [_group addSublayer:_line2];
    }
}

- (void)gsLayoutAndRefresh {
    [self gsRebuildIfNeeded];
    CGRect b = self.bounds;
    CGFloat h = CGRectGetHeight(b);
    if (h <= 0) return;

    _bg.frame = b;
    _bg.path = [UIBezierPath bezierPathWithRoundedRect:b cornerRadius:h / 2.0].CGPath;

    _group.bounds = CGRectMake(0, 0, h, h);
    _group.position = CGPointMake(CGRectGetMidX(b), CGRectGetMidY(b));

    if (_style != 2) {
        CGFloat irisR = h * 0.34;
        CGFloat pr = h * 0.14;
        _pupil.frame = CGRectMake(irisR - pr, irisR - pr, pr * 2.0, pr * 2.0);
        _pupil.path = GSCirclePath(CGPointMake(irisR, irisR), pr).CGPath;

        CGFloat headR = h * 0.11;
        NSArray<CAShapeLayer *> *commas = @[_comma0, _comma1, _comma2];
        for (NSUInteger i = 0; i < commas.count; i++) {
            CAShapeLayer *c = commas[i];
            CGFloat ang = -M_PI / 2.0 + (CGFloat)i * (2.0 * M_PI / 3.0);
            CGPoint head = CGPointMake(irisR + irisR * 0.60 * cos(ang),
                                       irisR + irisR * 0.60 * sin(ang));
            c.frame = CGRectMake(0, 0, irisR * 2.0, irisR * 2.0);
            c.path = GSMagatamaPath(head, headR, ang).CGPath;
        }
    } else {
        CGFloat w = CGRectGetWidth(b);
        CGFloat lineW = w * 0.38;
        CGFloat gap = h * 0.20;
        CGFloat cy = h / 2.0;
        NSArray<CAShapeLayer *> *lines = @[_line0, _line1, _line2];
        for (NSUInteger i = 0; i < lines.count; i++) {
            CAShapeLayer *l = lines[i];
            CGFloat y = cy - gap + (CGFloat)i * gap;
            CGFloat x0 = (w - lineW) / 2.0;
            l.frame = CGRectMake(0, 0, w, h);
            l.lineWidth = h * 0.11;
            UIBezierPath *lp = [UIBezierPath bezierPath];
            [lp moveToPoint:CGPointMake(x0, y)];
            [lp addLineToPoint:CGPointMake(x0 + lineW, y)];
            l.path = lp.CGPath;
        }
    }
    [self gsApplyState:_on animated:NO];
}

- (void)gsApplyState:(BOOL)on animated:(BOOL)animated {
    _on = on;

    UIColor *bg, *feat;
    GSStyleColors(_style, on, &bg, &feat);

    [CATransaction begin];
    [CATransaction setAnimationDuration:animated ? 0.25 : 0.0];
    _bg.fillColor = bg.CGColor;
    if (_pupil)  _pupil.fillColor  = feat.CGColor;
    if (_comma0) _comma0.fillColor = feat.CGColor;
    if (_comma1) _comma1.fillColor = feat.CGColor;
    if (_comma2) _comma2.fillColor = feat.CGColor;
    if (_line0)  _line0.strokeColor = feat.CGColor;
    if (_line1)  _line1.strokeColor = feat.CGColor;
    if (_line2)  _line2.strokeColor = feat.CGColor;
    [CATransaction commit];

    if (animated) {
        CASpringAnimation *spring = [CASpringAnimation animationWithKeyPath:@"transform.scale"];
        spring.fromValue = @0.75;
        spring.toValue = @1.0;
        spring.mass = 1.0;
        spring.stiffness = 200.0;
        spring.damping = 14.0;
        spring.initialVelocity = 0.4;
        spring.duration = spring.settlingDuration;
        [_group addAnimation:spring forKey:@"gsSpring"];
    }

    if (_style != 2) {
        // 写轮眼类：开启 → 勾玉缓缓旋转；关闭 → 停止
        if (on) {
            if (![_group animationForKey:@"gsSpin"]) {
                CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
                spin.fromValue = @0.0;
                spin.toValue = @(M_PI * 2.0);
                spin.duration = 8.0;
                spin.repeatCount = HUGE_VALF;
                [_group addAnimation:spin forKey:@"gsSpin"];
            }
        } else {
            [_group removeAnimationForKey:@"gsSpin"];
            [_group removeAnimationForKey:@"gsSpring"];
        }
    }
}

@end

// ==================== 3. hook 系统 UISwitch 渲染元素 ====================
// 只 hook 确定存在的方法（initWithFrame:/layoutSubviews 为 UIView 公开方法，
// setIsOn: 经参考插件与真机验证存在）。此前误 hook 的 initWithStyle: 在该类上
// 不存在，MSHookMessageEx 会崩溃——已移除。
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

static void GSInstallSharingan(UIView *element) {
    if (!GSEnabled()) return;
    if (objc_getAssociatedObject(element, &kGSAssociatedKey)) return;   // 防重复

    GSCustomSwitchView *v = [[GSCustomSwitchView alloc] initWithFrame:element.bounds];
    v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    v.layer.zPosition = 9999.0;   // 盖住原生渲染，不隐藏原生视图避免破坏内部状态
    [element addSubview:v];
    objc_setAssociatedObject(element, &kGSAssociatedKey, v, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    if (!gsLiveViews) gsLiveViews = [NSHashTable weakObjectsHashTable];
    [gsLiveViews addObject:v];

    [v gsLayoutAndRefresh];
    [v gsApplyState:GSReadSwitchState(element) animated:NO];
}

// 偏好变化（设置页切换款式/开关）→ 刷新所有存活视图，免注销生效
static void GSOnPrefsChanged(CFNotificationCenterRef center, void *observer,
                             CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        for (GSCustomSwitchView *v in gsLiveViews) {
            if (v.superview == nil) continue;
            [v gsLayoutAndRefresh];
        }
    });
}

%hook UISwitchModernVisualElement

- (instancetype)initWithFrame:(CGRect)frame {
    id orig = %orig;
    dispatch_async(dispatch_get_main_queue(), ^{
        GSInstallSharingan((UIView *)orig);
    });
    return orig;
}

- (void)layoutSubviews {
    %orig;
    GSCustomSwitchView *v = objc_getAssociatedObject(self, &kGSAssociatedKey);
    if (!v) {
        dispatch_async(dispatch_get_main_queue(), ^{
            GSInstallSharingan((UIView *)self);
        });
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        GSCustomSwitchView *vv = objc_getAssociatedObject(self, &kGSAssociatedKey);
        if (vv) {
            vv.frame = ((UIView *)self).bounds;
            [vv gsLayoutAndRefresh];
        }
    });
}

// 开关状态变化（拨动/程序设置都会走这里）
- (void)setIsOn:(BOOL)on {
    %orig;
    dispatch_async(dispatch_get_main_queue(), ^{
        GSCustomSwitchView *v = objc_getAssociatedObject(self, &kGSAssociatedKey);
        if (v) [v gsApplyState:on animated:YES];
    });
}

%end

// ==================== 4. 构造：注册偏好变化通知 ====================
%ctor {
    if (!gsLiveViews) gsLiveViews = [NSHashTable weakObjectsHashTable];
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                    NULL, GSOnPrefsChanged,
                                    (__bridge CFStringRef)kGSNotify, NULL,
                                    CFNotificationSuspensionBehaviorCoalesce);
}
