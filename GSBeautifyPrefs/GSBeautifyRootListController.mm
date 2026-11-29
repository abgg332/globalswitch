#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>

// 素材目录（与 dylib 侧一致）
static NSString *const kGSMediaDir = @"/var/mobile/Library/Application Support/GSBeautify/Media";
static NSString *const kGSNotify   = @"com.abgg332.gsbeautify.preferences-changed";

@interface GSBeautifyRootListController : PSListController <UIDocumentPickerDelegate>
@property (nonatomic, copy) NSString *pendingSlot;
@end

@implementation GSBeautifyRootListController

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

    // 同槽位只保留一份素材：先清旧文件
    for (NSString *f in [fm contentsOfDirectoryAtPath:kGSMediaDir error:nil]) {
        if ([[f stringByDeletingPathExtension] isEqualToString:slot]) {
            [fm removeItemAtPath:[kGSMediaDir stringByAppendingPathComponent:f] error:nil];
        }
    }

    NSString *dest = [kGSMediaDir stringByAppendingPathComponent:
                      [NSString stringWithFormat:@"%@.%@", slot, ext]];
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

// —— 重置：删除槽位文件，恢复内置样式 ——
- (void)gsResetMedia:(PSSpecifier *)specifier {
    NSString *slot = [specifier propertyForKey:@"gs_slot"];
    if (!slot.length) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *f in [fm contentsOfDirectoryAtPath:kGSMediaDir error:nil]) {
        if ([[f stringByDeletingPathExtension] isEqualToString:slot]) {
            [fm removeItemAtPath:[kGSMediaDir stringByAppendingPathComponent:f] error:nil];
        }
    }
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kGSNotify, NULL, NULL, true);
}

@end
