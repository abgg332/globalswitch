#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <objc/runtime.h>
#import "DIVersion.h"

// ==================== 1. 偏好 ====================
// 总开关偏好：删掉该 key 或写 false 可临时禁用主题（后续可接设置页）
static NSString *const kGSAppID = @"com.abgg332.globalswitch";
static NSString *const kGSKey   = @"theme_enabled";

static BOOL GSEnabled(void) {
    CFBooleanRef v = (CFBooleanRef)CFPreferencesCopyAppValue((__bridge CFStringRef)kGSKey,
                                                             (__bridge CFStringRef)kGSAppID);
    BOOL on = v ? CFBooleanGetValue(v) : YES;   // 默认开启
    if (v) CFRelease(v);
    return on;
}

// ==================== 2. 写轮眼开关视图 ====================
// 替换系统 UISwitchModernVisualElement 的渲染：
//   胶囊背景 + 虹膜容器（黑瞳孔 + 三个勾玉，120° 分布）
//   开：红底黑勾玉，勾玉缓缓旋转（无限 linear 旋转动画）
//   关：灰底灰勾玉，旋转停止
@interface GSSharinganView : UIView
- (void)gsApplyState:(BOOL)on animated:(BOOL)animated;
- (void)gsLayoutAndRefresh;
@end

@implementation GSSharinganView {
    CAShapeLayer *_bg;       // 胶囊背景
    CALayer      *_iris;     // 虹膜容器（旋转动画加在它身上）
    CAShapeLayer *_pupil;    // 中心瞳孔
    CAShapeLayer *_comma0;
    CAShapeLayer *_comma1;
    CAShapeLayer *_comma2;
    BOOL _on;
}

// 勾玉（magatama）：圆头 + 尖尾的逗号形
static UIBezierPath *GSMagatamaPath(CGPoint head, CGFloat r, CGFloat tailDir) {
    UIBezierPath *p = [UIBezierPath bezierPath];
    CGPoint tip = CGPointMake(head.x + r * 2.0 * cos(tailDir),
                              head.y + r * 2.0 * sin(tailDir));
    [p moveToPoint:tip];
    // 头部大弧（约 270°），剩余缺口由 closePath 的直线收成尖尾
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
        _on = NO;

        _bg     = [CAShapeLayer layer];
        _iris   = [CALayer layer];
        _pupil  = [CAShapeLayer layer];
        _comma0 = [CAShapeLayer layer];
        _comma1 = [CAShapeLayer layer];
        _comma2 = [CAShapeLayer layer];

        [self.layer addSublayer:_bg];
        [self.layer addSublayer:_iris];
        [_iris addSublayer:_pupil];
        [_iris addSublayer:_comma0];
        [_iris addSublayer:_comma1];
        [_iris addSublayer:_comma2];

        [self gsApplyState:NO animated:NO];
    }
    return self;
}

// 依据 bounds 重新布局（UISwitch 尺寸变化 / 旋转都走这里）
- (void)gsLayoutAndRefresh {
    CGRect b = self.bounds;
    CGFloat h = CGRectGetHeight(b);
    if (h <= 0) return;

    _bg.frame = b;
    _bg.path = [UIBezierPath bezierPathWithRoundedRect:b cornerRadius:h / 2.0].CGPath;

    CGFloat irisR = h * 0.34;    // 虹膜半径（勾玉绕行圈）
    _iris.bounds = CGRectMake(0, 0, irisR * 2.0, irisR * 2.0);
    _iris.position = CGPointMake(CGRectGetMidX(b), CGRectGetMidY(b));
    _iris.cornerRadius = irisR;  // 保持圆形，旋转动画围绕中心

    CGFloat pr = h * 0.14;       // 瞳孔半径
    _pupil.frame = CGRectMake(irisR - pr, irisR - pr, pr * 2.0, pr * 2.0);
    _pupil.path = GSCirclePath(CGPointMake(irisR, irisR), pr).CGPath;

    CGFloat headR = h * 0.11;    // 勾玉头部半径
    NSArray<CAShapeLayer *> *commas = @[_comma0, _comma1, _comma2];
    for (NSUInteger i = 0; i < commas.count; i++) {
        CAShapeLayer *c = commas[i];
        CGFloat ang = -M_PI / 2.0 + (CGFloat)i * (2.0 * M_PI / 3.0);  // 顶部起 120° 分布
        CGPoint head = CGPointMake(irisR + irisR * 0.60 * cos(ang),
                                   irisR + irisR * 0.60 * sin(ang));
        c.frame = CGRectMake(0, 0, irisR * 2.0, irisR * 2.0);
        c.path = GSMagatamaPath(head, headR, ang).CGPath;   // 尾巴朝外
    }
    [self gsApplyState:_on animated:NO];   // 刷新配色
}

// 状态切换：配色 + 开启时弹簧缩放与无限旋转
- (void)gsApplyState:(BOOL)on animated:(BOOL)animated {
    _on = on;

    UIColor *bgColor   = on ? [UIColor colorWithRed:0.62 green:0.11 blue:0.11 alpha:0.95]
                            : [UIColor colorWithRed:0.24 green:0.24 blue:0.26 alpha:0.95];
    UIColor *irisColor = on ? [UIColor colorWithWhite:0.06 alpha:1.0]
                            : [UIColor colorWithWhite:0.55 alpha:1.0];

    [CATransaction begin];
    [CATransaction setAnimationDuration:animated ? 0.25 : 0.0];
    _bg.fillColor     = bgColor.CGColor;
    _pupil.fillColor  = irisColor.CGColor;
    _comma0.fillColor = irisColor.CGColor;
    _comma1.fillColor = irisColor.CGColor;
    _comma2.fillColor = irisColor.CGColor;
    [CATransaction commit];

    if (animated && on) {
        // 勾玉弹簧弹出
        CASpringAnimation *spring = [CASpringAnimation animationWithKeyPath:@"transform.scale"];
        spring.fromValue = @0.60;
        spring.toValue = @1.0;
        spring.mass = 1.0;
        spring.stiffness = 180.0;
        spring.damping = 12.0;
        spring.initialVelocity = 0.3;
        spring.duration = spring.settlingDuration;
        [_iris addAnimation:spring forKey:@"gsSpring"];

        // 写轮眼开启 → 勾玉缓缓旋转（无限循环）
        CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation"];
        spin.fromValue = @0.0;
        spin.toValue = @(M_PI * 2.0);
        spin.duration = 8.0;
        spin.repeatCount = HUGE_VALF;
        [_iris addAnimation:spin forKey:@"gsSpin"];
    } else if (!on && animated) {
        [_iris removeAnimationForKey:@"gsSpin"];
        [_iris removeAnimationForKey:@"gsSpring"];
    }
}

@end

// ==================== 3. hook 系统 UISwitch 渲染元素 ====================
// 机制参考 SwitchTheme：
//   注入 com.apple.UIKit（所有进程），hook UISwitchModernVisualElement，
//   在初始化后塞入自定义视图并盖住原生渲染，setIsOn: 时驱动动画。
static char kGSAssociatedKey;

// 沿父视图链找到所属 UISwitch，读它当前的开/关状态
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

    GSSharinganView *v = [[GSSharinganView alloc] initWithFrame:element.bounds];
    v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    v.layer.zPosition = 9999.0;   // 盖住原生旋钮/背景（不隐藏原生视图，避免破坏内部状态）
    [element addSubview:v];
    objc_setAssociatedObject(element, &kGSAssociatedKey, v, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    [v gsLayoutAndRefresh];
    [v gsApplyState:GSReadSwitchState(element) animated:NO];
}

%hook UISwitchModernVisualElement

- (instancetype)initWithFrame:(CGRect)frame {
    id orig = %orig;
    dispatch_async(dispatch_get_main_queue(), ^{
        GSInstallSharingan((UIView *)orig);
    });
    return orig;
}

// 部分系统版本走 initWithStyle:，兜底安装
- (instancetype)initWithStyle:(NSInteger)style {
    id orig = %orig;
    dispatch_async(dispatch_get_main_queue(), ^{
        GSInstallSharingan((UIView *)orig);
    });
    return orig;
}

- (void)layoutSubviews {
    %orig;
    GSSharinganView *v = objc_getAssociatedObject(self, &kGSAssociatedKey);
    if (!v) {
        dispatch_async(dispatch_get_main_queue(), ^{
            GSInstallSharingan((UIView *)self);
        });
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        GSSharinganView *vv = objc_getAssociatedObject(self, &kGSAssociatedKey);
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
        GSSharinganView *v = objc_getAssociatedObject(self, &kGSAssociatedKey);
        if (v) [v gsApplyState:on animated:YES];
    });
}

%end
