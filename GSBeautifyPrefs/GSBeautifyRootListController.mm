#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSTableCell.h>
#import <UIKit/UIKit.h>

// —— 与 dylib 侧一致 ——
static NSString *const kGSDefaults  = @"com.abgg332.gsbeautify";
static NSString *const kGSMediaDir  = @"/var/mobile/Library/Application Support/GSBeautify/Media";
static NSString *const kGSNotify    = @"com.abgg332.gsbeautify.preferences-changed";

@class GSBeautifyRootListController;

// ==================== 自定义素材条目 Cell（照参考件 MediaCell 的双行布局） ====================
// 主行：槽位名称（滑块 · 开启（ON））
// 副行：当前状态 —— 「内置 · 动态眼睛（开启）」或「已导入：xxx.gif」（点击导入 / 长按重置）
@interface GSBeautifyMediaCell : PSTableCell
@end

@implementation GSBeautifyMediaCell {
    UILabel     *_titleLabel;
    UILabel     *_subtitleLabel;
    NSString    *_slot;
    NSString    *_builtinSub;
    __weak GSBeautifyRootListController *_owner;
}

- (NSString *)gsCurrentSubtitle {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *f in [fm contentsOfDirectoryAtPath:kGSMediaDir error:nil]) {
        if ([[f stringByDeletingPathExtension] isEqualToString:_slot]) {
            return [NSString stringWithFormat:@"已导入：%@", f];
        }
    }
    return _builtinSub ?: @"内置主题素材";
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier specifier:(PSSpecifier *)specifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier specifier:specifier];
    if (!self) return self;

    _slot        = [specifier propertyForKey:@"gs_slot"] ?: @"";
    _builtinSub  = [specifier propertyForKey:@"gs_builtinSubtitle"];
    _owner       = [specifier propertyForKey:@"gs_target"];

    _titleLabel = [UILabel new];
    _titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightRegular];
    _titleLabel.text = specifier.name;
    _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:_titleLabel];

    _subtitleLabel = [UILabel new];
    _subtitleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    _subtitleLabel.textColor = [UIColor secondaryLabelColor];
    _subtitleLabel.text = [self gsCurrentSubtitle];
    _subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:_subtitleLabel];

    [NSLayoutConstraint activateConstraints:@[
        [_titleLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:10],
        [_titleLabel.leadingAnchor constraintEqualToAnchor:self.contentView.layoutMarginsGuide.leadingAnchor],
        [_titleLabel.trailingAnchor lessThanOrEqualToAnchor:self.contentView.layoutMarginsGuide.trailingAnchor],
        [_subtitleLabel.topAnchor constraintEqualToAnchor:_titleLabel.bottomAnchor constant:3],
        [_subtitleLabel.leadingAnchor constraintEqualToAnchor:_titleLabel.leadingAnchor],
        [_subtitleLabel.trailingAnchor lessThanOrEqualToAnchor:self.contentView.layoutMarginsGuide.trailingAnchor],
        [_subtitleLabel.bottomAnchor constraintLessThanOrEqualToAnchor:self.contentView.bottomAnchor constant:-8],
    ]];

    // 点击 → 导入；长按 → 重置
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(gsTap)];
    [self.contentView addGestureRecognizer:tap];
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(gsLongPress:)];
    lp.minimumPressDuration = 0.5;
    [self.contentView addGestureRecognizer:lp];

    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _subtitleLabel.text = [self gsCurrentSubtitle];
}

- (CGFloat)preferredHeightForSpecifier:(PSSpecifier *)specifier {
    return 60.0;
}

- (void)gsTap {
    if ([_owner respondsToSelector:@selector(gsChooseMedia:)]) [_owner gsChooseMedia:self.specifier];
}

- (void)gsLongPress:(UILongPressGestureRecognizer *)gr {
    if (gr.state == UIGestureRecognizerStateBegan && [_owner respondsToSelector:@selector(gsResetMedia:)])
        [_owner gsResetMedia:self.specifier];
}

@end

// ==================== 根列表 Controller：解析 Root.plist 的 items 构建界面 ====================
// Root.plist 采用「title + items」新格式，由本类自行解析（与参考件机制一致）
@interface GSBeautifyRootListController : PSListController <UIDocumentPickerDelegate>
@property (nonatomic, copy) NSString *pendingSlot;
- (NSArray *)specifiers;
- (void)gsChooseMedia:(PSSpecifier *)specifier;
- (void)gsResetMedia:(PSSpecifier *)specifier;
@end

@implementation GSBeautifyRootListController

// —— 解析 items 构建 specifiers ——
- (NSArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *specs = [NSMutableArray array];
        NSURL *url = [[NSBundle bundleForClass:[self class]] URLForResource:@"Root" withExtension:@"plist"];
        NSDictionary *root = [NSDictionary dictionaryWithContentsOfURL:url];
        self.title = root[@"title"] ?: @"开关美化";

        for (NSDictionary *item in root[@"items"]) {
            NSString *cell = item[@"cell"];

            if ([cell isEqualToString:@"PSGroupCell"]) {
                PSSpecifier *g = [PSSpecifier groupSpecifierWithHeader:item[@"label"]
                                                                footer:item[@"footerText"]];
                [specs addObject:g];

            } else if ([cell isEqualToString:@"PSSwitchCell"]) {
                PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:item[@"label"]
                                                                target:self
                                                                   set:@selector(setPreferenceValue:specifier:)
                                                                   get:@selector(readPreferenceValue:)
                                                                detail:nil
                                                                   cell:PSSwitchCell
                                                                   edit:nil];
                [s setProperty:item[@"key"] forKey:@"key"];
                [s setProperty:item[@"default"] ?: @NO forKey:@"default"];
                [s setProperty:item[@"defaults"] ?: kGSDefaults forKey:@"defaults"];
                [specs addObject:s];

            } else if ([cell isEqualToString:@"PSLinkListCell"]) {
                PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:item[@"label"]
                                                                target:self
                                                                   set:@selector(setPreferenceValue:specifier:)
                                                                   get:@selector(readPreferenceValue:)
                                                                detail:NSClassFromString(@"PSListItemsController")
                                                                   cell:PSLinkListCell
                                                                   edit:nil];
                [s setProperty:item[@"key"] forKey:@"key"];
                [s setProperty:item[@"default"] forKey:@"default"];
                [s setProperty:item[@"defaults"] ?: kGSDefaults forKey:@"defaults"];
                [s setProperty:item[@"validValues"] forKey:@"validValues"];
                [s setProperty:item[@"validTitles"] forKey:@"validTitles"];
                [s setProperty:item[@"validValues"] forKey:@"values"];
                [s setProperty:item[@"validTitles"] forKey:@"titles"];
                [specs addObject:s];

            } else if (item[@"cellClass"]) {
                // 自定义素材条目（GSBeautifyMediaCell）
                PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:item[@"label"]
                                                                target:self
                                                                   set:nil
                                                                   get:nil
                                                                detail:nil
                                                                   cell:PSButtonCell
                                                                   edit:nil];
                [s setProperty:NSClassFromString(item[@"cellClass"]) forKey:@"cellClass"];
                [s setProperty:item[@"gs_slot"] forKey:@"gs_slot"];
                [s setProperty:item[@"gs_builtinSubtitle"] forKey:@"gs_builtinSubtitle"];
                [s setProperty:self forKey:@"gs_target"];
                [specs addObject:s];
            }
        }
        _specifiers = specs;
    }
    return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // 从素材选择页回来时刷新副标题
    dispatch_async(dispatch_get_main_queue(), ^{
        for (UITableViewCell *c in self.tableView.visibleCells) {
            [c setNeedsLayout];
            [c layoutIfNeeded];
        }
    });
}

// —— 读写偏好（PSLinkListCell / PSSwitchCell 的 get/set 目标） ——
- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key.length) return nil;
    CFPreferencesAppSynchronize((__bridge CFStringRef)kGSDefaults);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                       (__bridge CFStringRef)kGSDefaults));
    if (v != nil) return v;
    return [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key.length) return;
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFTypeRef)value,
                             (__bridge CFStringRef)kGSDefaults);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kGSDefaults);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kGSNotify, NULL, NULL, true);
}

// —— 素材导入：从“文件”App 选 PNG/JPEG/GIF，复制到 Media 目录并统一改名 ——
- (void)gsChooseMedia:(PSSpecifier *)specifier {
    NSString *slot = [specifier propertyForKey:@"gs_slot"];
    if (!slot.length) return;
    self.pendingSlot = slot;

    UIDocumentPickerViewController *doc =
        [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.image", @"com.compuserve.gif"]
                                                               inMode:UIDocumentPickerModeImport];
    doc.delegate = self;
    [self presentViewController:doc animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller
didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSString *slot = self.pendingSlot;
    if (!slot.length || urls.count == 0) return;
    NSURL *url = urls.firstObject;

    NSString *ext = url.pathExtension.lowercaseString;
    if (!ext.length) ext = @"png";

    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:kGSMediaDir withIntermediateDirectories:YES attributes:nil error:nil];

    NSString *dest = [kGSMediaDir stringByAppendingPathComponent:
                      [NSString stringWithFormat:@"%@.%@", slot, ext]];
    // 参考件行为：为避免读取竞态不删除旧文件，同名直接覆盖
    [fm removeItemAtPath:dest error:nil];
    NSError *err = nil;
    BOOL ok = [fm copyItemAtURL:url toURL:[NSURL fileURLWithPath:dest] error:&err];

    NSString *msg = ok ? @"素材导入成功，已立即生效"
                       : [NSString stringWithFormat:@"导入失败：%@", err.localizedDescription];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"开关美化"
                                                                   message:msg
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];

    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kGSNotify, NULL, NULL, true);
}

// —— 重置：删除槽位文件，恢复内置主题素材 ——
- (void)gsResetMedia:(PSSpecifier *)specifier {
    NSString *slot = [specifier propertyForKey:@"gs_slot"];
    if (!slot.length) return;

    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"开关美化"
                                                                     message:[NSString stringWithFormat:@"重置「%@」？将删除已导入素材并恢复内置主题。", specifier.name]
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [confirm addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [confirm addAction:[UIAlertAction actionWithTitle:@"重置" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSFileManager *fm = [NSFileManager defaultManager];
        for (NSString *f in [fm contentsOfDirectoryAtPath:kGSMediaDir error:nil]) {
            if ([[f stringByDeletingPathExtension] isEqualToString:slot]) {
                [fm removeItemAtPath:[kGSMediaDir stringByAppendingPathComponent:f] error:nil];
            }
        }
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             (__bridge CFStringRef)kGSNotify, NULL, NULL, true);
        [self.tableView reloadData];
    }]];
    [self presentViewController:confirm animated:YES completion:nil];
}

@end
