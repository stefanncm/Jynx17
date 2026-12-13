// Settings controller for Jynx17.
// Built at runtime as a subclass of PSListController, so the build doesn't need
// the private Preferences framework (Settings has already loaded it).
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <spawn.h>
#import <sys/wait.h>

static IMP sSuperViewDidLoad;

// The bundle this code was loaded from (a runtime-made class would otherwise
// resolve to the Settings app's own bundle, which has no Root.plist).
static NSBundle *J17Bundle(void) {
    static NSBundle *b;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Dl_info info;
        if (dladdr((const void *)&J17Bundle, &info) && info.dli_fname)
            b = [NSBundle bundleWithPath:@(info.dli_fname).stringByDeletingLastPathComponent];
    });
    return b;
}

static NSBundle *J17_bundle(id self, SEL _cmd) { return J17Bundle(); }

static NSString *J17PlistName(id self) {
    if ([NSStringFromClass([self class]) isEqualToString:@"J17SubListController"]) {
        id spec = [self respondsToSelector:NSSelectorFromString(@"specifier")] ? ((id (*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"specifier")) : nil;
        id name = spec ? ((id (*)(id, SEL, id))objc_msgSend)(spec, NSSelectorFromString(@"propertyForKey:"), @"plistName") : nil;
        if ([name isKindOfClass:NSString.class]) return name;
    }
    return @"Root";
}

// "Other Apps" page: one switch per installed app (key exclude-<bundle id>)
static id J17Call(id obj, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    if (!obj || ![obj respondsToSelector:sel]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
}

static NSArray *J17AppSpecifiers(id self) {
    Class specCls = objc_getClass("PSSpecifier");
    SEL make = NSSelectorFromString(@"preferenceSpecifierNamed:target:set:get:detail:cell:edit:");
    SEL setProp = NSSelectorFromString(@"setProperty:forKey:");
    NSMutableArray *specs = [NSMutableArray array];
    if (!specCls) return specs;

    // Which apps are already selected (read once)
    NSDictionary *current = nil;
    CFPreferencesAppSynchronize(CFSTR("com.local.jynx17"));
    CFDictionaryRef all = CFPreferencesCopyMultiple(NULL, CFSTR("com.local.jynx17"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (all) { current = (__bridge_transfer NSDictionary *)all; }

    id ws = J17Call(objc_getClass("LSApplicationWorkspace"), @"defaultWorkspace");
    NSArray *apps = J17Call(ws, @"allInstalledApplications");
    NSMutableArray *selected = [NSMutableArray array], *others = [NSMutableArray array];
    for (id proxy in apps) {
        NSString *bid = J17Call(proxy, @"applicationIdentifier");
        NSString *name = J17Call(proxy, @"localizedName");
        NSString *type = J17Call(proxy, @"applicationType");
        NSArray *tags = J17Call(proxy, @"appTags");
        if (![bid isKindOfClass:NSString.class] || ![name isKindOfClass:NSString.class] || !name.length) continue;
        if ([tags isKindOfClass:NSArray.class] && [tags containsObject:@"hidden"]) continue;
        if (![type isEqual:@"User"] && ![type isEqual:@"System"]) continue;
        id on = current[[@"exclude-" stringByAppendingString:bid]];
        BOOL isOn = [on respondsToSelector:@selector(boolValue)] && [on boolValue];
        [(isOn ? selected : others) addObject:@{@"bid": bid, @"name": name}];
    }
    NSComparator byName = ^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]]; };
    [selected sortUsingComparator:byName];
    [others sortUsingComparator:byName];

    SEL iconSel = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    void (^addSection)(NSString *, NSString *, NSArray *) = ^(NSString *title, NSString *footer, NSArray *rows) {
        id group = ((id (*)(id, SEL, id, id, SEL, SEL, Class, NSInteger, Class))objc_msgSend)(specCls, make, title, nil, NULL, NULL, Nil, 0, Nil);
        if (footer) ((void (*)(id, SEL, id, id))objc_msgSend)(group, setProp, footer, @"footerText");
        [specs addObject:group];
        for (NSDictionary *r in rows) {
            id spec = ((id (*)(id, SEL, id, id, SEL, SEL, Class, NSInteger, Class))objc_msgSend)(specCls, make, r[@"name"], self,
                         NSSelectorFromString(@"setPreferenceValue:specifier:"), NSSelectorFromString(@"readPreferenceValue:"), Nil, 6, Nil);
            ((void (*)(id, SEL, id, id))objc_msgSend)(spec, setProp, [@"exclude-" stringByAppendingString:r[@"bid"]], @"key");
            ((void (*)(id, SEL, id, id))objc_msgSend)(spec, setProp, @"com.local.jynx17", @"defaults");
            ((void (*)(id, SEL, id, id))objc_msgSend)(spec, setProp, @"com.local.jynx17/prefs.changed", @"PostNotification");
            ((void (*)(id, SEL, id, id))objc_msgSend)(spec, setProp, @NO, @"default");
            if ([UIImage respondsToSelector:iconSel]) {
                UIImage *img = ((id (*)(id, SEL, id, int, CGFloat))objc_msgSend)(UIImage.class, iconSel, r[@"bid"], 0, UIScreen.mainScreen.scale);
                if (img) ((void (*)(id, SEL, id, id))objc_msgSend)(spec, setProp, img, @"iconImage");
            }
            [specs addObject:spec];
        }
    };
    NSString *explain = @"Apps switched on here are never closed by Clear All. Newly selected apps move to this section the next time you open this page.";
    if (selected.count) {
        addSection(@"Never Closed", explain, selected);
        addSection(@"All Apps", nil, others);
    } else {
        addSection(@"", explain, @[]);   // explanation at the top when nothing is selected yet
        addSection(@"All Apps", nil, others);
    }
    return specs;
}

static id J17_specifiers(id self, SEL _cmd) {
    id specs = [self valueForKey:@"_specifiers"];
    if (!specs) {
        NSString *plist = J17PlistName(self);
        if ([plist isEqualToString:@"AppPicker"]) {
            specs = J17AppSpecifiers(self);
            [(UIViewController *)self setTitle:@"Other Apps"];
            [self setValue:specs forKey:@"_specifiers"];
            return specs;
        }
        SEL withBundle = NSSelectorFromString(@"loadSpecifiersFromPlistName:target:bundle:");
        if ([self respondsToSelector:withBundle])
            specs = ((id (*)(id, SEL, id, id, id))objc_msgSend)(self, withBundle, plist, self, J17Bundle());
        else
            specs = ((id (*)(id, SEL, id, id))objc_msgSend)(self, NSSelectorFromString(@"loadSpecifiersFromPlistName:target:"), plist, self);
        [self setValue:specs forKey:@"_specifiers"];
    }
    return specs;
}

static void J17_respring(UIViewController *self, SEL _cmd) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Respring"
                                                               message:@"Restart SpringBoard now to apply your settings?"
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Respring" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFSTR("com.local.jynx17/respring"), NULL, NULL, true);
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

// --- Backup & Restore ---
#define J17_DOMAIN CFSTR("com.local.jynx17")
#define J17_MARKER @"_Jynx17Backup"
static NSString *J17BackupPath(void) { return @"/var/mobile/Documents/Jynx17/Jynx17-Backup.plist"; }

static NSDictionary *J17CurrentPrefs(void) {
    CFPreferencesAppSynchronize(J17_DOMAIN);
    CFArrayRef keys = CFPreferencesCopyKeyList(J17_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (!keys) return @{};
    CFDictionaryRef d = CFPreferencesCopyMultiple(keys, J17_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFRelease(keys);
    return d ? (__bridge_transfer NSDictionary *)d : @{};
}

static void J17Alert(UIViewController *vc, NSString *title, NSString *msg) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}


// Userspace reboot through the setuid helper installed with the tweak.
static NSString *J17HelperPath(void) {
    Dl_info info;
    if (dladdr((const void *)&J17HelperPath, &info) && info.dli_fname) {
        NSString *me = @(info.dli_fname);
        NSRange r = [me rangeOfString:@"/Library/PreferenceBundles/"];
        if (r.location != NSNotFound) return [[me substringToIndex:r.location] stringByAppendingString:@"/usr/libexec/jynx17helper"];
    }
    return @"/usr/libexec/jynx17helper";
}
static void J17UserspaceReboot(UIViewController *self) {
    NSString *path = J17HelperPath();
    const char *p = path.fileSystemRepresentation;
    char *argv[] = { (char *)p, "userspace", NULL };
    pid_t pid;
    int err = posix_spawn(&pid, p, NULL, NULL, argv, NULL);
    if (err == 0) {
        // if we're still alive after a few seconds the reboot didn't happen
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            int st = 0;
            waitpid(pid, &st, 0);
            dispatch_async(dispatch_get_main_queue(), ^{
                J17Alert(self, @"Userspace Reboot Failed",
                         [NSString stringWithFormat:@"The reboot helper couldn't do it (code %d). Open the Dopamine app and use Reboot Userspace instead.", WIFEXITED(st) ? WEXITSTATUS(st) : -1]);
            });
        });
    } else {
        J17Alert(self, @"Userspace Reboot Failed", @"The reboot helper couldn't start. Open the Dopamine app and use Reboot Userspace instead.");
    }
}
static void J17AskUserspaceReboot(UIViewController *self, NSString *title, NSString *msg) {
    UIAlertController *done = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [done addAction:[UIAlertAction actionWithTitle:@"Later" style:UIAlertActionStyleCancel handler:nil]];
    [done addAction:[UIAlertAction actionWithTitle:@"Userspace Reboot" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *y) { J17UserspaceReboot(self); }]];
    [self presentViewController:done animated:YES completion:nil];
}

static void J17_backupPrefs(UIViewController *self, SEL _cmd) {
    NSMutableDictionary *prefs = [J17CurrentPrefs() mutableCopy];
    if (!prefs.count) { J17Alert(self, @"Backup", @"There are no Jynx17 settings to back up yet."); return; }
    prefs[J17_MARKER] = @1;
    NSString *path = J17BackupPath();
    [[NSFileManager defaultManager] createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    void (^save)(void) = ^{
        NSError *err;
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:prefs format:NSPropertyListXMLFormat_v1_0 options:0 error:&err];
        if (!data || ![data writeToFile:path options:NSDataWritingAtomic error:&err]) {
            J17Alert(self, @"Backup Failed", err.localizedDescription ?: @"Could not write the backup file.");
            return;
        }
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Backup Saved"
            message:[NSString stringWithFormat:@"%lu settings saved to\n%@", (unsigned long)prefs.count - 1, path]
            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"Share…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
            share.popoverPresentationController.sourceView = self.view;
            [self presentViewController:share animated:YES completion:nil];
        }]];
        [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
    };
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Backup"
            message:@"Replace the existing backup with your current settings?" preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [a addAction:[UIAlertAction actionWithTitle:@"Replace" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { save(); }]];
        [self presentViewController:a animated:YES completion:nil];
    } else save();
}

static void J17ApplyBackup(UIViewController *self, NSDictionary *backup, NSString *source) {
    BOOL looksRight = backup[J17_MARKER] != nil;
    NSMutableDictionary *values = [backup mutableCopy];
    [values removeObjectForKey:J17_MARKER];
    if (!values.count) { J17Alert(self, @"Restore", @"That file has no settings in it."); return; }
    NSString *msg = looksRight
        ? [NSString stringWithFormat:@"Replace your current settings with the backup from %@?", source]
        : [NSString stringWithFormat:@"%@ doesn't look like a Jynx17 backup. Restore its %lu values anyway?", source, (unsigned long)values.count];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Restore" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Restore" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        for (NSString *k in J17CurrentPrefs())
            CFPreferencesSetValue((__bridge CFStringRef)k, NULL, J17_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        for (NSString *k in values)
            CFPreferencesSetValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)values[k], J17_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFPreferencesSynchronize(J17_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR("com.local.jynx17/prefs.changed"), NULL, NULL, true);
        if ([self respondsToSelector:NSSelectorFromString(@"reloadSpecifiers")])
            ((void (*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"reloadSpecifiers"));
        J17AskUserspaceReboot(self, @"Settings Restored", @"Some settings (like the camera shutter) only take effect after a userspace reboot. Do it now?");
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

// Document picker delegate: reads the chosen file and hands it to J17ApplyBackup.
@interface J17PickerDelegate : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController *owner;
@end
@implementation J17PickerDelegate
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    UIViewController *owner = self.owner;
    if (!url || !owner) return;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (scoped) [url stopAccessingSecurityScopedResource];
    id plist = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:nil] : nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![plist isKindOfClass:NSDictionary.class]) {
            J17Alert(owner, @"Restore", [NSString stringWithFormat:@"%@ is not a settings file.", url.lastPathComponent]);
            return;
        }
        J17ApplyBackup(owner, plist, url.lastPathComponent);
    });
}
@end

static void J17PickFile(UIViewController *self) {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[[UTType typeWithIdentifier:@"com.apple.property-list"], UTTypeData] asCopy:YES];
    J17PickerDelegate *d = [J17PickerDelegate new];
    d.owner = self;
    picker.delegate = d;
    objc_setAssociatedObject(picker, @selector(delegate), d, OBJC_ASSOCIATION_RETAIN_NONATOMIC); // keep the delegate alive
    [self presentViewController:picker animated:YES completion:nil];
}

static void J17_restorePrefs(UIViewController *self, SEL _cmd) {
    NSString *path = J17BackupPath();
    NSDictionary *backup = [NSDictionary dictionaryWithContentsOfFile:path];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Restore Settings" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    if ([backup isKindOfClass:NSDictionary.class] && backup.count) {
        NSDate *date = [[[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil] fileModificationDate];
        NSString *when = date ? [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle] : @"unknown date";
        [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"Last Backup (%@)", when] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            NSMutableDictionary *b = [backup mutableCopy];
            if (!b[J17_MARKER]) b[J17_MARKER] = @1; // our own default backup file
            J17ApplyBackup(self, b, when);
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Choose File…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { J17PickFile(self); }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    [self presentViewController:sheet animated:YES completion:nil];
}

static void J17DoReset(UIViewController *self) {
    for (NSString *k in J17CurrentPrefs())
        CFPreferencesSetValue((__bridge CFStringRef)k, NULL, J17_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesSynchronize(J17_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR("com.local.jynx17/prefs.changed"), NULL, NULL, true);
    if ([self respondsToSelector:NSSelectorFromString(@"reloadSpecifiers")])
        ((void (*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"reloadSpecifiers"));
    J17AskUserspaceReboot(self, @"Settings Reset", @"All switches are off and every option is back to its default. Do a userspace reboot now so everything takes effect?");
}

static void J17_resetPrefs(UIViewController *self, SEL _cmd) {
    if (!J17CurrentPrefs().count) { J17Alert(self, @"Reset", @"Everything is already at the default settings."); return; }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Reset All Settings"
        message:@"Turn every switch off and set every option back to its default? This can't be undone unless you have a backup."
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Reset" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { J17DoReset(self); }]];
    [self presentViewController:a animated:YES completion:nil];
}

static void J17_viewDidLoad(UIViewController *self, SEL _cmd) {
    if (sSuperViewDidLoad) ((void (*)(id, SEL))sSuperViewDidLoad)(self, _cmd);
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Respring"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:NSSelectorFromString(@"respring")];
}

static void J17MakeClass(const char *name, Class base) {
    if (objc_getClass(name)) return;
    Class c = objc_allocateClassPair(base, name, 0);
    class_addMethod(c, NSSelectorFromString(@"specifiers"), (IMP)J17_specifiers, "@@:");
    class_addMethod(c, NSSelectorFromString(@"bundle"), (IMP)J17_bundle, "@@:");
    class_addMethod(c, @selector(viewDidLoad), (IMP)J17_viewDidLoad, "v@:");
    class_addMethod(c, NSSelectorFromString(@"respring"), (IMP)J17_respring, "v@:");
    class_addMethod(c, NSSelectorFromString(@"backupPrefs"), (IMP)J17_backupPrefs, "v@:");
    class_addMethod(c, NSSelectorFromString(@"restorePrefs"), (IMP)J17_restorePrefs, "v@:");
    class_addMethod(c, NSSelectorFromString(@"resetPrefs"), (IMP)J17_resetPrefs, "v@:");
    objc_registerClassPair(c);
}

__attribute__((constructor)) static void J17RegisterController(void) {
    Class base = objc_getClass("PSListController");
    if (!base) return;
    sSuperViewDidLoad = class_getMethodImplementation(base, @selector(viewDidLoad));
    J17MakeClass("J17RootListController", base);
    J17MakeClass("J17SubListController", base);
}
