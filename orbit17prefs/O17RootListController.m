// Orbit17 - Copyright (C) 2026 stefanncm
// Licensed under the GNU General Public License v3.0 or later. See LICENSE.

// Settings controller for Orbit17.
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
static NSBundle *O17Bundle(void) {
    static NSBundle *b;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Dl_info info;
        if (dladdr((const void *)&O17Bundle, &info) && info.dli_fname)
            b = [NSBundle bundleWithPath:@(info.dli_fname).stringByDeletingLastPathComponent];
    });
    return b;
}

static NSBundle *O17_bundle(id self, SEL _cmd) { return O17Bundle(); }

static NSString *O17PlistName(id self) {
    if ([NSStringFromClass([self class]) isEqualToString:@"O17SubListController"]) {
        id spec = [self respondsToSelector:NSSelectorFromString(@"specifier")] ? ((id (*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"specifier")) : nil;
        id name = spec ? ((id (*)(id, SEL, id))objc_msgSend)(spec, NSSelectorFromString(@"propertyForKey:"), @"plistName") : nil;
        if ([name isKindOfClass:NSString.class]) return name;
    }
    return @"Root";
}

// "Other Apps" page: one switch per installed app (key exclude-<bundle id>)
static id O17Call(id obj, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    if (!obj || ![obj respondsToSelector:sel]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
}

static NSArray *O17AppSpecifiers(id self) {
    Class specCls = objc_getClass("PSSpecifier");
    SEL make = NSSelectorFromString(@"preferenceSpecifierNamed:target:set:get:detail:cell:edit:");
    SEL setProp = NSSelectorFromString(@"setProperty:forKey:");
    NSMutableArray *specs = [NSMutableArray array];
    if (!specCls) return specs;

    // Which apps are already selected (read once)
    NSDictionary *current = nil;
    CFPreferencesAppSynchronize(CFSTR("com.stefanncm.orbit17"));
    CFDictionaryRef all = CFPreferencesCopyMultiple(NULL, CFSTR("com.stefanncm.orbit17"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (all) { current = (__bridge_transfer NSDictionary *)all; }

    id ws = O17Call(objc_getClass("LSApplicationWorkspace"), @"defaultWorkspace");
    NSArray *apps = O17Call(ws, @"allInstalledApplications");
    NSMutableArray *selected = [NSMutableArray array], *others = [NSMutableArray array];
    for (id proxy in apps) {
        NSString *bid = O17Call(proxy, @"applicationIdentifier");
        NSString *name = O17Call(proxy, @"localizedName");
        NSString *type = O17Call(proxy, @"applicationType");
        NSArray *tags = O17Call(proxy, @"appTags");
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
            ((void (*)(id, SEL, id, id))objc_msgSend)(spec, setProp, @"com.stefanncm.orbit17", @"defaults");
            ((void (*)(id, SEL, id, id))objc_msgSend)(spec, setProp, @"com.stefanncm.orbit17/prefs.changed", @"PostNotification");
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


// iPhones with a Home button (SE 2/3, 8...) unlock with Touch ID in the Home button: they have no Face ID padlock,
// no Lock Screen shortcut buttons, no home bar and no widgets swipe we can control.
// Options marked o17HideOnHomeButton in the plists are hidden there.
static BOOL O17HasHomeButton(void) {
    static int cached = -1;
    if (cached >= 0) return cached;
    UIWindow *w = nil;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes)
        if ([sc isKindOfClass:UIWindowScene.class]) for (UIWindow *x in ((UIWindowScene *)sc).windows) { w = x; break; }
    CGFloat h = UIScreen.mainScreen.nativeBounds.size.height;
    BOOL classicScreen = (h == 1136 || h == 1334 || h == 1920 || h == 2208);
    cached = (w && w.safeAreaInsets.bottom > 0) ? 0 : (classicScreen ? 1 : (w ? 1 : 0));
    return cached;
}
static NSArray *O17FilterForDevice(NSArray *specs) {
    if (!O17HasHomeButton()) return specs;
    NSMutableArray *out = [NSMutableArray array];
    BOOL removed = NO;
    for (id sp in specs) {
        NSDictionary *pr = [sp respondsToSelector:@selector(properties)] ? [sp performSelector:@selector(properties)] : nil;
        if ([pr[@"o17HideOnHomeButton"] boolValue]) { removed = YES; continue; }
        [out addObject:sp];
    }
    if (removed) {
        id note = ((id (*)(id, SEL, id))objc_msgSend)(objc_getClass("PSSpecifier"), NSSelectorFromString(@"groupSpecifierWithName:"), nil);
        ((void (*)(id, SEL, id, id))objc_msgSend)(note, NSSelectorFromString(@"setProperty:forKey:"),
            @"Some options are hidden because this iPhone has a Home button.", @"footerText");
        [out addObject:note];
    }
    return out;
}

static id O17_specifiers(id self, SEL _cmd) {
    id specs = [self valueForKey:@"_specifiers"];
    if (!specs) {
        NSString *plist = O17PlistName(self);
        if ([plist isEqualToString:@"AppPicker"]) {
            specs = O17AppSpecifiers(self);
            [(UIViewController *)self setTitle:@"Other Apps"];
            [self setValue:specs forKey:@"_specifiers"];
            return specs;
        }
        SEL withBundle = NSSelectorFromString(@"loadSpecifiersFromPlistName:target:bundle:");
        if ([self respondsToSelector:withBundle])
            specs = ((id (*)(id, SEL, id, id, id))objc_msgSend)(self, withBundle, plist, self, O17Bundle());
        else
            specs = ((id (*)(id, SEL, id, id))objc_msgSend)(self, NSSelectorFromString(@"loadSpecifiersFromPlistName:target:"), plist, self);
        specs = O17FilterForDevice(specs);
        [self setValue:specs forKey:@"_specifiers"];
    }
    return specs;
}

static void O17_respring(UIViewController *self, SEL _cmd) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Respring"
                                                               message:@"Restart SpringBoard now to apply your settings?"
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Respring" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFSTR("com.stefanncm.orbit17/respring"), NULL, NULL, true);
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

// --- Backup & Restore ---
#define O17_DOMAIN CFSTR("com.stefanncm.orbit17")
#define O17_MARKER @"_Orbit17Backup"
static NSString *O17BackupDir(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // backups made under the old name (Jynx17) move to the new folder
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *oldDir = @"/var/mobile/Documents/Jynx17", *newDir = @"/var/mobile/Documents/Orbit17";
        NSArray *files = [fm contentsOfDirectoryAtPath:oldDir error:nil];
        if (!files.count) return;
        [fm createDirectoryAtPath:newDir withIntermediateDirectories:YES attributes:nil error:nil];
        for (NSString *f in files) {
            NSString *to = [newDir stringByAppendingPathComponent:[f stringByReplacingOccurrencesOfString:@"Jynx17" withString:@"Orbit17"]];
            if (![fm fileExistsAtPath:to]) [fm moveItemAtPath:[oldDir stringByAppendingPathComponent:f] toPath:to error:nil];
        }
        if (![fm contentsOfDirectoryAtPath:oldDir error:nil].count) [fm removeItemAtPath:oldDir error:nil];
    });
    return @"/var/mobile/Documents/Orbit17";
}
static __weak UIViewController *gSettingsVC; // the main settings page, reloaded after a restore

// When a backup was taken: stored inside the file (new backups), else the file date.
static NSDate *O17BackupDate(NSString *path, NSDictionary *d) {
    id m = d[O17_MARKER] ?: d[@"_Jynx17Backup"];
    if ([m isKindOfClass:NSNumber.class] && [m doubleValue] > 1e9) return [NSDate dateWithTimeIntervalSince1970:[m doubleValue]];
    return [[[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil] fileModificationDate];
}
static NSString *O17DateString(NSDate *date) {
    return date ? [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterMediumStyle] : @"Unknown date";
}
// Saved backups, newest first: @[@{path, dict, date}]
static NSArray<NSDictionary *> *O17SavedBackups(void) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:O17BackupDir() error:nil]) {
        if (![f.pathExtension.lowercaseString isEqualToString:@"plist"]) continue;
        NSString *path = [O17BackupDir() stringByAppendingPathComponent:f];
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:path];
        if (![d isKindOfClass:NSDictionary.class] || !d.count) continue;
        [out addObject:@{ @"path": path, @"dict": d, @"date": O17BackupDate(path, d) ?: [NSDate distantPast] }];
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [b[@"date"] compare:a[@"date"]]; }];
    return out;
}

static NSDictionary *O17CurrentPrefs(void) {
    CFPreferencesAppSynchronize(O17_DOMAIN);
    CFArrayRef keys = CFPreferencesCopyKeyList(O17_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (!keys) return @{};
    CFDictionaryRef d = CFPreferencesCopyMultiple(keys, O17_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFRelease(keys);
    return d ? (__bridge_transfer NSDictionary *)d : @{};
}

static void O17Alert(UIViewController *vc, NSString *title, NSString *msg) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}


// Userspace reboot through the setuid helper installed with the tweak.
static NSString *O17HelperPath(void) {
    Dl_info info;
    if (dladdr((const void *)&O17HelperPath, &info) && info.dli_fname) {
        NSString *me = @(info.dli_fname);
        NSRange r = [me rangeOfString:@"/Library/PreferenceBundles/"];
        if (r.location != NSNotFound) return [[me substringToIndex:r.location] stringByAppendingString:@"/usr/libexec/orbit17helper"];
    }
    return @"/usr/libexec/orbit17helper";
}
static void O17UserspaceReboot(UIViewController *self) {
    NSString *path = O17HelperPath();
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
                O17Alert(self, @"Userspace Reboot Failed",
                         [NSString stringWithFormat:@"The reboot helper couldn't do it (code %d). Open the Dopamine app and use Reboot Userspace instead.", WIFEXITED(st) ? WEXITSTATUS(st) : -1]);
            });
        });
    } else {
        O17Alert(self, @"Userspace Reboot Failed", @"The reboot helper couldn't start. Open the Dopamine app and use Reboot Userspace instead.");
    }
}
static void O17AskUserspaceReboot(UIViewController *self, NSString *title, NSString *msg) {
    UIAlertController *done = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [done addAction:[UIAlertAction actionWithTitle:@"Later" style:UIAlertActionStyleCancel handler:nil]];
    [done addAction:[UIAlertAction actionWithTitle:@"Userspace Reboot" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *y) { O17UserspaceReboot(self); }]];
    [self presentViewController:done animated:YES completion:nil];
}

static void O17_backupPrefs(UIViewController *self, SEL _cmd) {
    NSMutableDictionary *prefs = [O17CurrentPrefs() mutableCopy];
    if (!prefs.count) { O17Alert(self, @"Backup", @"There are no Orbit17 settings to back up yet."); return; }
    NSUInteger count = prefs.count;
    NSDate *now = [NSDate date];
    prefs[O17_MARKER] = @((long long)now.timeIntervalSince1970);
    NSDateFormatter *f = [NSDateFormatter new];
    f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    f.dateFormat = @"yyyy-MM-dd_HH-mm-ss";
    NSString *path = [O17BackupDir() stringByAppendingPathComponent:[NSString stringWithFormat:@"Orbit17-Backup_%@.plist", [f stringFromDate:now]]];
    [[NSFileManager defaultManager] createDirectoryAtPath:O17BackupDir() withIntermediateDirectories:YES attributes:nil error:nil];
    NSError *err;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:prefs format:NSPropertyListXMLFormat_v1_0 options:0 error:&err];
    if (!data || ![data writeToFile:path options:NSDataWritingAtomic error:&err]) {
        O17Alert(self, @"Backup Failed", err.localizedDescription ?: @"Could not write the backup file.");
        return;
    }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Backup Saved"
        message:[NSString stringWithFormat:@"%@\n%lu settings saved to\n%@", O17DateString(now), (unsigned long)count, path]
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Share…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
        share.popoverPresentationController.sourceView = self.view;
        [self presentViewController:share animated:YES completion:nil];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

// Copies a backup picked from another location into the backup folder.
// Returns the new path, @"" if an identical copy is already there, nil on failure.
static NSString *O17ImportBackup(NSData *data, NSString *name) {
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:O17BackupDir() withIntermediateDirectories:YES attributes:nil error:nil];
    for (NSString *f in [fm contentsOfDirectoryAtPath:O17BackupDir() error:nil]) {
        NSData *existing = [NSData dataWithContentsOfFile:[O17BackupDir() stringByAppendingPathComponent:f]];
        if ([existing isEqualToData:data]) return @""; // already in the folder
    }
    NSString *base = name.stringByDeletingPathExtension.length ? name.stringByDeletingPathExtension : @"Orbit17-Backup";
    NSString *path = [O17BackupDir() stringByAppendingPathComponent:[base stringByAppendingPathExtension:@"plist"]];
    for (int i = 2; [fm fileExistsAtPath:path] && i < 1000; i++)
        path = [O17BackupDir() stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%d.plist", base, i]];
    return [data writeToFile:path atomically:YES] ? path : nil;
}

static void O17ApplyBackup(UIViewController *self, NSDictionary *backup, NSString *source, NSData *importData, BOOL askFirst) {
    BOOL looksRight = backup[O17_MARKER] != nil || backup[@"_Jynx17Backup"] != nil;
    NSMutableDictionary *values = [backup mutableCopy];
    [values removeObjectForKey:O17_MARKER];
    [values removeObjectForKey:@"_Jynx17Backup"];
    if (!values.count) { O17Alert(self, @"Restore", @"That file has no settings in it."); return; }
    NSString *msg = looksRight
        ? [NSString stringWithFormat:@"Replace your current settings with the backup from %@?", source]
        : [NSString stringWithFormat:@"%@ doesn't look like a Orbit17 backup. Restore its %lu values anyway?", source, (unsigned long)values.count];
    void (^restore)(void) = ^{
        for (NSString *k in O17CurrentPrefs())
            CFPreferencesSetValue((__bridge CFStringRef)k, NULL, O17_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        for (NSString *k in values)
            CFPreferencesSetValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)values[k], O17_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFPreferencesSynchronize(O17_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR("com.stefanncm.orbit17/prefs.changed"), NULL, NULL, true);
        if (importData) {
            O17ImportBackup(importData, source);
            if ([self respondsToSelector:NSSelectorFromString(@"reload")]) ((void (*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"reload"));
        }
        for (id vc in @[self, gSettingsVC ?: self])
            if ([vc respondsToSelector:NSSelectorFromString(@"reloadSpecifiers")])
                ((void (*)(id, SEL))objc_msgSend)(vc, NSSelectorFromString(@"reloadSpecifiers"));
        O17AskUserspaceReboot(self, @"Settings Restored", @"Some settings (like the camera shutter) only take effect after a userspace reboot. Do it now?");
    };
    if (!askFirst && looksRight) { restore(); return; }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Restore" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Restore" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { restore(); }]];
    [self presentViewController:a animated:YES completion:nil];
}

// Document picker delegate: reads the chosen file and hands it to O17ApplyBackup.
@interface O17PickerDelegate : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController *owner;
@end
@implementation O17PickerDelegate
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
            O17Alert(owner, @"Restore", [NSString stringWithFormat:@"%@ is not a settings file.", url.lastPathComponent]);
            return;
        }
        NSString *name = url.lastPathComponent;
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:name
            message:@"Import this backup into your saved backups, or restore it now and import it too?"
            preferredStyle:UIAlertControllerStyleActionSheet];
        [sheet addAction:[UIAlertAction actionWithTitle:@"Import Only" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            NSString *path = O17ImportBackup(data, name);
            if ([owner respondsToSelector:NSSelectorFromString(@"reload")]) ((void (*)(id, SEL))objc_msgSend)(owner, NSSelectorFromString(@"reload"));
            if (!path) O17Alert(owner, @"Import Failed", @"Could not copy the backup into the backup folder.");
            else if (!path.length) O17Alert(owner, @"Already Imported", @"This backup is already in your saved backups.");
            else O17Alert(owner, @"Backup Imported", [NSString stringWithFormat:@"Saved as %@. Your current settings were not changed.", path.lastPathComponent]);
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"Restore & Import" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
            O17ApplyBackup(owner, plist, name, data, NO);
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        sheet.popoverPresentationController.sourceView = owner.view;
        [owner presentViewController:sheet animated:YES completion:nil];
    });
}
@end

static void O17PickFile(UIViewController *self) {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[[UTType typeWithIdentifier:@"com.apple.property-list"], UTTypeData] asCopy:YES];
    O17PickerDelegate *d = [O17PickerDelegate new];
    d.owner = self;
    picker.delegate = d;
    objc_setAssociatedObject(picker, @selector(delegate), d, OBJC_ASSOCIATION_RETAIN_NONATOMIC); // keep the delegate alive
    [self presentViewController:picker animated:YES completion:nil];
}

// Restore page: saved backups (tap to restore, swipe left to delete when there is more than one) + Choose File.
@interface O17BackupsViewController : UITableViewController
@property (nonatomic, strong) NSArray<NSDictionary *> *backups;
@end
@implementation O17BackupsViewController
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Restore Settings"; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reload]; }
- (void)reload { self.backups = O17SavedBackups(); [self.tableView reloadData]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return s == 0 ? (NSInteger)MAX(self.backups.count, 1) : 1; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return s == 0 ? @"Saved Backups" : @"Other Location"; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 1) return @"Pick a backup file from Files, iCloud Drive, On My iPhone or anywhere else. You can import it into your saved backups only, or restore it and import it.";
    if (!self.backups.count) return nil;
    return self.backups.count > 1 ? @"Tap a backup to restore it. Swipe left to delete one." : @"Tap the backup to restore it. Swipe left to delete it.";
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    if (ip.section == 1) { c.textLabel.text = @"Choose File…"; c.textLabel.textColor = c.tintColor; return c; }
    if (!self.backups.count) { c.textLabel.text = @"No saved backups"; c.textLabel.textColor = UIColor.secondaryLabelColor; c.selectionStyle = UITableViewCellSelectionStyleNone; return c; }
    NSDictionary *b = self.backups[ip.row];
    NSDictionary *d = b[@"dict"];
    NSUInteger n = d.count - ((d[O17_MARKER] || d[@"_Jynx17Backup"]) ? 1 : 0);
    c.textLabel.text = O17DateString([b[@"date"] isEqual:[NSDate distantPast]] ? nil : b[@"date"]);
    c.detailTextLabel.text = [NSString stringWithFormat:@"%lu settings · %@", (unsigned long)n, [b[@"path"] lastPathComponent]];
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 1) { O17PickFile(self); return; }
    if (!self.backups.count) return;
    NSDictionary *b = self.backups[ip.row];
    NSMutableDictionary *d = [b[@"dict"] mutableCopy];
    if (!d[O17_MARKER]) d[O17_MARKER] = @1; // saved in our own backup folder
    O17ApplyBackup(self, d, [t cellForRowAtIndexPath:ip].textLabel.text, nil, YES);
}
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)ip { return ip.section == 0 && self.backups.count > 0; }
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    if (style != UITableViewCellEditingStyleDelete || ip.row >= (NSInteger)self.backups.count) return;
    NSString *path = self.backups[ip.row][@"path"];
    NSString *when = [t cellForRowAtIndexPath:ip].textLabel.text ?: path.lastPathComponent;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Delete Backup"
        message:[NSString stringWithFormat:@"Delete the backup from %@? This can't be undone.", when]
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:^(UIAlertAction *x) {
        [t setEditing:NO animated:YES];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        NSError *err;
        if (![[NSFileManager defaultManager] removeItemAtPath:path error:&err]) {
            [t setEditing:NO animated:YES];
            O17Alert(self, @"Delete Failed", err.localizedDescription ?: @"Could not delete the backup.");
            return;
        }
        NSMutableArray *m = [self.backups mutableCopy];
        NSUInteger i = [m indexOfObjectPassingTest:^BOOL(NSDictionary *o, NSUInteger idx, BOOL *stop) { return [o[@"path"] isEqualToString:path]; }];
        if (i != NSNotFound) [m removeObjectAtIndex:i];
        self.backups = m;
        if (m.count && i != NSNotFound)
            [t deleteRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:(NSInteger)i inSection:0]] withRowAnimation:UITableViewRowAnimationAutomatic];
        [t reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:m.count ? UITableViewRowAnimationNone : UITableViewRowAnimationFade];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
@end

static void O17_restorePrefs(UIViewController *self, SEL _cmd) {
    gSettingsVC = self;
    [self.navigationController pushViewController:[O17BackupsViewController new] animated:YES];
}

static void O17DoReset(UIViewController *self) {
    for (NSString *k in O17CurrentPrefs())
        CFPreferencesSetValue((__bridge CFStringRef)k, NULL, O17_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesSynchronize(O17_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR("com.stefanncm.orbit17/prefs.changed"), NULL, NULL, true);
    if ([self respondsToSelector:NSSelectorFromString(@"reloadSpecifiers")])
        ((void (*)(id, SEL))objc_msgSend)(self, NSSelectorFromString(@"reloadSpecifiers"));
    O17AskUserspaceReboot(self, @"Settings Reset", @"All switches are off and every option is back to its default. Do a userspace reboot now so everything takes effect?");
}

static void O17_resetPrefs(UIViewController *self, SEL _cmd) {
    if (!O17CurrentPrefs().count) { O17Alert(self, @"Reset", @"Everything is already at the default settings."); return; }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Reset All Settings"
        message:@"Turn every switch off and set every option back to its default? This can't be undone unless you have a backup."
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Reset" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { O17DoReset(self); }]];
    [self presentViewController:a animated:YES completion:nil];
}

static void O17_userspaceReboot(UIViewController *self, SEL _cmd) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Userspace Reboot"
        message:@"Do a userspace reboot now? All apps will close and the jailbreak stays active." preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Reboot" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { O17UserspaceReboot(self); }]];
    [self presentViewController:a animated:YES completion:nil];
}

static void O17_viewDidLoad(UIViewController *self, SEL _cmd) {
    if (sSuperViewDidLoad) ((void (*)(id, SEL))sSuperViewDidLoad)(self, _cmd);
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Respring"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:NSSelectorFromString(@"respring")];
}

static IMP sSuperCellForRow;
static UITableViewCell *O17_cellForRow(id self, SEL _cmd, UITableView *tv, NSIndexPath *ip) {
    UITableViewCell *c = ((UITableViewCell *(*)(id, SEL, id, id))sSuperCellForRow)(self, _cmd, tv, ip);
    if ([c.textLabel.text isEqualToString:@"Reset All Settings"]) c.textLabel.textColor = UIColor.systemRedColor;
    return c;
}


// --- Tab order (WhatsApp and Phone) ---
// Drag-to-reorder list; saved as an array of tab keys under prefKey, picked up by the app on its next launch.
@interface O17TabOrderController : UITableViewController
@property (nonatomic, copy) NSString *prefKey, *appName;
@property (nonatomic, copy) NSArray<NSString *> *keys;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *names;
@property (nonatomic, strong) NSMutableArray<NSString *> *order;
@end
@implementation O17TabOrderController
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Tab Order";
    CFPreferencesAppSynchronize(O17_DOMAIN);
    NSArray *saved = (__bridge_transfer NSArray *)CFPreferencesCopyAppValue((__bridge CFStringRef)self.prefKey, O17_DOMAIN);
    NSMutableArray *o = [NSMutableArray array];
    if ([saved isKindOfClass:NSArray.class]) for (id k in saved) if ([self.keys containsObject:k] && ![o containsObject:k]) [o addObject:k];
    for (NSString *k in self.keys) if (![o containsObject:k]) [o addObject:k];
    self.order = o;
    self.tableView.editing = YES;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Reset" style:UIBarButtonItemStylePlain target:self action:@selector(resetOrder)];
}
- (void)notify {
    CFPreferencesAppSynchronize(O17_DOMAIN);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR("com.stefanncm.orbit17/prefs.changed"), NULL, NULL, true);
}
- (void)save { CFPreferencesSetAppValue((__bridge CFStringRef)self.prefKey, (__bridge CFArrayRef)self.order, O17_DOMAIN); [self notify]; }
- (void)resetOrder {
    self.order = [self.keys mutableCopy];
    CFPreferencesSetAppValue((__bridge CFStringRef)self.prefKey, NULL, O17_DOMAIN);
    [self notify];
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return (NSInteger)self.order.count; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return [NSString stringWithFormat:@"Drag the tabs into the order you want, left to right. Hidden tabs keep their place for when you show them again. Close %@ from the App Switcher and reopen it to apply.", self.appName];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    c.textLabel.text = self.names[self.order[ip.row]] ?: self.order[ip.row];
    c.showsReorderControl = YES;
    return c;
}
- (UITableViewCellEditingStyle)tableView:(UITableView *)t editingStyleForRowAtIndexPath:(NSIndexPath *)ip { return UITableViewCellEditingStyleNone; }
- (BOOL)tableView:(UITableView *)t shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)ip { return NO; }
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)ip { return YES; }
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    NSString *k = self.order[from.row];
    [self.order removeObjectAtIndex:from.row];
    [self.order insertObject:k atIndex:to.row];
    [self save];
}
@end
static void O17_showWATabOrder(UIViewController *self, SEL _cmd) {
    O17TabOrderController *c = [O17TabOrderController new];
    c.prefKey = @"waTabOrder"; c.appName = @"WhatsApp";
    c.keys = @[@"chats", @"updates", @"communities", @"calls", @"you"];
    c.names = @{@"chats": @"Chats", @"updates": @"Updates", @"communities": @"Communities", @"calls": @"Calls", @"you": @"You"};
    [self.navigationController pushViewController:c animated:YES];
}
static void O17_showPhoneTabOrder(UIViewController *self, SEL _cmd) {
    O17TabOrderController *c = [O17TabOrderController new];
    c.prefKey = @"phoneTabOrder"; c.appName = @"the Phone app";
    c.keys = @[@"favorites", @"recents", @"contacts", @"keypad", @"voicemail"];
    c.names = @{@"favorites": @"Favorites", @"recents": @"Recents", @"contacts": @"Contacts", @"keypad": @"Keypad", @"voicemail": @"Voicemail"};
    [self.navigationController pushViewController:c animated:YES];
}

static void O17MakeClass(const char *name, Class base) {
    if (objc_getClass(name)) return;
    Class c = objc_allocateClassPair(base, name, 0);
    class_addMethod(c, NSSelectorFromString(@"specifiers"), (IMP)O17_specifiers, "@@:");
    class_addMethod(c, NSSelectorFromString(@"bundle"), (IMP)O17_bundle, "@@:");
    class_addMethod(c, @selector(viewDidLoad), (IMP)O17_viewDidLoad, "v@:");
    class_addMethod(c, NSSelectorFromString(@"respring"), (IMP)O17_respring, "v@:");
    class_addMethod(c, NSSelectorFromString(@"backupPrefs"), (IMP)O17_backupPrefs, "v@:");
    class_addMethod(c, NSSelectorFromString(@"restorePrefs"), (IMP)O17_restorePrefs, "v@:");
    class_addMethod(c, NSSelectorFromString(@"resetPrefs"), (IMP)O17_resetPrefs, "v@:");
    class_addMethod(c, NSSelectorFromString(@"userspaceReboot"), (IMP)O17_userspaceReboot, "v@:");
    class_addMethod(c, NSSelectorFromString(@"showWATabOrder"), (IMP)O17_showWATabOrder, "v@:");
    class_addMethod(c, NSSelectorFromString(@"showPhoneTabOrder"), (IMP)O17_showPhoneTabOrder, "v@:");
    if (sSuperCellForRow) class_addMethod(c, @selector(tableView:cellForRowAtIndexPath:), (IMP)O17_cellForRow, "@@:@@");
    objc_registerClassPair(c);
}

__attribute__((constructor)) static void O17RegisterController(void) {
    Class base = objc_getClass("PSListController");
    if (!base) return;
    sSuperViewDidLoad = class_getMethodImplementation(base, @selector(viewDidLoad));
    if (class_getInstanceMethod(base, @selector(tableView:cellForRowAtIndexPath:)))
        sSuperCellForRow = class_getMethodImplementation(base, @selector(tableView:cellForRowAtIndexPath:));
    O17MakeClass("O17RootListController", base);
    O17MakeClass("O17SubListController", base);
}
