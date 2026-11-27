#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import "DIVersion.h"

// ==================== 1. 跨进程共享状态 ====================
static NSString *const kGSAppID  = @"com.example.globalswitch";
static NSString *const kGSKey    = @"enabled";
static NSString *const kGSNotify = @"com.example.globalswitch.changed";
static NSString *const kGSPosKey = @"button_pos";   // v1.1 新增：悬浮球位置（按屏幕比例存储）

static BOOL GSRead(void) {
    CFBooleanRef v = (CFBooleanRef)CFPreferencesCopyAppValue((__bridge CFStringRef)kGSKey,
                                                             (__bridge CFStringRef)kGSAppID);
    BOOL on = v ? CFBooleanGetValue(v) : YES;   // 默认值按需求改
    if (v) CFRelease(v);
    return on;
}

static void GSWrite(BOOL on) {
    CFPreferencesSetAppValue((__bridge CFStringRef)kGSKey,
                             on ? kCFBooleanTrue : kCFBooleanFalse,
                             (__bridge CFStringRef)kGSAppID);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kGSAppID);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kGSNotify, NULL, NULL, true);
}

// v1.1 新增：位置存取（存屏幕比例，旋转/换分辨率后仍能恢复到相对位置）
static CGPoint GSReadPos(CGPoint fallback) {
    NSDictionary *d = CFBridgingRelease(
        CFPreferencesCopyAppValue((__bridge CFStringRef)kGSPosKey,
                                  (__bridge CFStringRef)kGSAppID));
    if (![d isKindOfClass:[NSDictionary class]]) return fallback;
    CGFloat x = [d[@"x"] doubleValue];
    CGFloat y = [d[@"y"] doubleValue];
    if (x <= 0.0 && y <= 0.0) return fallback;
    CGRect sb = UIScreen.mainScreen.bounds;
    return CGPointMake(x * CGRectGetWidth(sb), y * CGRectGetHeight(sb));
}

static void GSWritePos(CGPoint center) {
    CGRect sb = UIScreen.mainScreen.bounds;
    if (CGRectGetWidth(sb) <= 0 || CGRectGetHeight(sb) <= 0) return;
    NSDictionary *d = @{ @"x": @(center.x / CGRectGetWidth(sb)),
                         @"y": @(center.y / CGRectGetHeight(sb)) };
    CFPreferencesSetAppValue((__bridge CFStringRef)kGSPosKey, (__bridge CFTypeRef)d,
                             (__bridge CFStringRef)kGSAppID);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kGSAppID);
}

// ==================== 2. 悬浮球按钮（pan 手势统一处理点击与拖动） ====================
// 类声明必须放在静态变量之前，否则后面引用 GSButton 时是 unknown type
@interface GSButton : UIButton
- (void)gsRefresh;
@end

static UIWindow *gsWindow = nil;      // window 必须静态持有，防止释放后按钮消失
static GSButton *gsButton = nil;

static CGPoint gsPanOriginCenter = CGPointZero;  // 拖动开始时 window 中心
static BOOL gsDidDrag = NO;                       // 本次手势是否发生了拖动（区分点击/拖动）
static const CGFloat GSDragThreshold = 10.0;      // 位移超过此像素视为拖动

@implementation GSButton

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.layer.cornerRadius = frame.size.width / 2.0;
        self.layer.masksToBounds = NO;          // v1.1：放开裁剪让阴影生效
        self.clipsToBounds = NO;
        self.titleLabel.font = [UIFont boldSystemFontOfSize:13];

        // v1.1：阴影提升质感（避免按钮贴在壁纸上没有层次）
        self.layer.shadowColor = UIColor.blackColor.CGColor;
        self.layer.shadowOpacity = 0.35;
        self.layer.shadowOffset = CGSizeMake(0, 1);
        self.layer.shadowRadius = 3.0;

        // v1.1：pan 手势统一处理点击与拖动。
        // 不再用 addTarget/touchUpInside：拖动后松手若仍落在按钮上会误触点击。
        UIPanGestureRecognizer *pan =
            [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(gsPan:)];
        pan.cancelsTouchesInView = NO;
        [self addGestureRecognizer:pan];

        [self gsRefresh];
    }
    return self;
}

- (void)gsPan:(UIPanGestureRecognizer *)gr {
    CGPoint t = [gr translationInView:gsWindow];
    if (gr.state == UIGestureRecognizerStateBegan) {
        gsPanOriginCenter = gsWindow.center;
        gsDidDrag = NO;
    } else if (gr.state == UIGestureRecognizerStateChanged) {
        if (fabs(t.x) > GSDragThreshold || fabs(t.y) > GSDragThreshold) gsDidDrag = YES;
        if (!gsDidDrag) return;

        // 拖动：移动整个 window（尺寸固定，只改中心），并夹在屏幕范围内
        CGRect sb = UIScreen.mainScreen.bounds;
        CGFloat half = CGRectGetWidth(gsWindow.bounds) / 2.0;
        CGFloat nx = gsPanOriginCenter.x + t.x;
        CGFloat ny = gsPanOriginCenter.y + t.y;
        nx = MIN(MAX(nx, half), CGRectGetWidth(sb) - half);
        ny = MIN(MAX(ny, half), CGRectGetHeight(sb) - half);
        gsWindow.center = CGPointMake(nx, ny);
    } else if (gr.state == UIGestureRecognizerStateEnded ||
               gr.state == UIGestureRecognizerStateCancelled) {
        if (!gsDidDrag) {
            GSWrite(!GSRead());      // 未位移 → 视为点击：切换状态
            [self gsRefresh];
        } else {
            GSWritePos(gsWindow.center);   // 拖动了 → 记住位置
        }
    }
}

- (void)gsRefresh {
    BOOL on = GSRead();
    self.backgroundColor = on ?
        [UIColor colorWithRed:0.20 green:0.78 blue:0.35 alpha:0.92] :  // 开：绿
        [UIColor colorWithRed:0.85 green:0.30 blue:0.30 alpha:0.92];   // 关：红
    [self setTitle:(on ? @"ON" : @"OFF") forState:UIControlStateNormal];
}

@end

// ==================== 3. 悬浮窗 ====================
static void GSOnNotify(CFNotificationCenterRef center, void *observer,
                       CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [gsButton gsRefresh];    // 其他进程改了状态 → 自己刷新
    });
}

static void GSInstallFloatingButton(void) {
    if (gsWindow) return;        // 防重复添加

    CGFloat size = 56.0;
    CGRect sb = UIScreen.mainScreen.bounds;

    // v1.1：默认位置与 v1.0 保持一致（右侧、30% 高度处），若之前拖动过则恢复记忆位置
    CGPoint defaultCenter = CGPointMake(CGRectGetWidth(sb) - size / 2.0 - 16,
                                        CGRectGetHeight(sb) * 0.30 + size / 2.0);
    CGPoint center = GSReadPos(defaultCenter);
    CGRect frame = CGRectMake(center.x - size / 2.0, center.y - size / 2.0, size, size);

    gsWindow = [[UIWindow alloc] initWithFrame:frame];
    gsWindow.windowLevel = UIWindowLevelAlert + 1;
    gsWindow.backgroundColor = UIColor.clearColor;

    UIViewController *vc = [[UIViewController alloc] init];
    vc.view.backgroundColor = UIColor.clearColor;
    gsWindow.rootViewController = vc;

    gsButton = [[GSButton alloc] initWithFrame:vc.view.bounds];
    gsButton.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [vc.view addSubview:gsButton];

    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                    NULL, GSOnNotify,
                                    (__bridge CFStringRef)kGSNotify, NULL,
                                    CFNotificationSuspensionBehaviorCoalesce);

    gsWindow.hidden = NO;
}

// ==================== 4. 挂钩 SpringBoard，延迟添加悬浮球 ====================
%hook SpringBoard

- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        GSInstallFloatingButton();
    });
}

%end

// ==================== 5. 被控功能侧（在其他进程读状态） ====================
// 示例：在你要控制的目标方法里读 GSRead() 决定是否生效
// %hook SomeTargetClass
// - (void)someMethod {
//     if (!GSRead()) return;   // 开关关 → 不执行原逻辑
//     %orig;
// }
// %end
