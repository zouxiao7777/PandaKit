// macOS File menu for a Studio source build.
#import <AppKit/AppKit.h>

@interface PKStudioFileMenuController : NSObject
@property(nonatomic, copy) NSArray<NSMenuItem *> *layout;
@property(nonatomic, strong) NSMenuItem *existingAnchor;
@property(nonatomic, strong) NSMenuItem *fallbackAutoSave;
@property(nonatomic, strong) NSURL *assistant;
@property(nonatomic) NSTimeInterval nextLookup;
@property(nonatomic) BOOL chinese;
- (void)refresh;
@end

@implementation PKStudioFileMenuController

- (NSURL *)findAssistant {
    NSString *identifier = @"local.pandakit.launcher";
    for (NSRunningApplication *app in [NSRunningApplication runningApplicationsWithBundleIdentifier:identifier]) {
        if (app.bundleURL && !app.terminated) return app.bundleURL;
    }
    return [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:identifier];
}

- (void)openTool:(NSMenuItem *)item {
    NSURL *assistant = [self findAssistant];
    if (!assistant) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = self.chinese ? @"请先安装并打开 PandaKit。" : @"Install PandaKit and open it once.";
        [alert runModal];
        return;
    }
    NSURLComponents *url = [[NSURLComponents alloc] init];
    url.scheme = @"pandakit";
    url.host = item.representedObject;
    url.queryItems = @[[NSURLQueryItem queryItemWithName:@"pid" value:@(NSProcessInfo.processInfo.processIdentifier).stringValue]];
    [NSWorkspace.sharedWorkspace openURLs:@[url.URL] withApplicationAtURL:assistant
        configuration:[NSWorkspaceOpenConfiguration configuration]
        completionHandler:^(NSRunningApplication *app, NSError *error) {
            if (error) dispatch_async(dispatch_get_main_queue(), ^{ [NSApp presentError:error]; });
        }];
}

- (NSMenuItem *)command:(NSString *)title route:(NSString *)route {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:@selector(openTool:) keyEquivalent:@""];
    item.target = self;
    item.representedObject = route;
    return item;
}

- (NSMenuItem *)existingAutoSave:(NSMenu *)file {
    for (NSMenuItem *item in file.itemArray) {
        if (!item.submenu || item == self.fallbackAutoSave) continue;
        NSString *name = item.title;
        if ([@[@"自动保存", @"自動保存", @"AutoSave"] containsObject:item.submenu.title] ||
            [name hasPrefix:@"自动保存（"] || [name hasPrefix:@"自動保存（"] || [name hasPrefix:@"AutoSave ("]) return item;
    }
    return nil;
}

- (void)removeInserted {
    for (NSMenuItem *item in self.layout) {
        if (item != self.existingAnchor) [item.menu removeItem:item];
    }
    self.layout = nil;
    self.existingAnchor = nil;
    self.fallbackAutoSave = nil;
}

- (NSMenuItem *)sectionHeader:(NSString *)title {
    if (@available(macOS 14.0, *)) return [NSMenuItem sectionHeaderWithTitle:title];
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
    item.enabled = NO;
    return item;
}

- (NSArray<NSMenuItem *> *)layoutWithExistingAutoSave:(NSMenuItem *)autoSave {
    BOOL zh = self.chinese;
    NSMutableArray *items = [NSMutableArray array];
    if (!autoSave) {
        [items addObject:NSMenuItem.separatorItem];
        NSString *title = zh ? @"自动保存" : @"AutoSave";
        autoSave = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
        autoSave.submenu = [[NSMenu alloc] initWithTitle:title];
        [autoSave.submenu addItem:[self command:(zh ? @"设置与立即保存…" : @"Settings and Save Now…") route:@"autosave"]];
        self.fallbackAutoSave = autoSave;
    }
    [items addObject:[self sectionHeader:(zh ? @"PandaKit-配色管理" : @"PandaKit - Color Management")]];
    [items addObject:[self command:(zh ? @"导入并配色…" : @"Import and Match Colors…") route:@"import"]];
    [items addObject:[self command:(zh ? @"调整所选对象配色…" : @"Recolor Selected Object…") route:@"edit"]];
    [items addObject:NSMenuItem.separatorItem];
    [items addObject:[self sectionHeader:(zh ? @"PandaKit-实用功能" : @"PandaKit - Utilities")]];
    [items addObject:autoSave];
    [items addObject:[self command:(zh ? @"打印配色核对" : @"Print Color Check") route:@"check"]];
    return items;
}

- (void)refresh {
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (now >= self.nextLookup) {
        self.assistant = [self findAssistant];
        self.nextLookup = now + 5;
    }
    NSMenu *file = nil;
    BOOL zh = NO;
    for (NSMenuItem *item in NSApp.mainMenu.itemArray) {
        NSString *name = item.submenu.title ?: item.title;
        if ([@[@"文件", @"檔案", @"File"] containsObject:name]) {
            file = item.submenu;
            zh = ![name isEqualToString:@"File"];
            break;
        }
    }
    if (!file || !self.assistant) {
        [self removeInserted];
        return;
    }

    NSMenuItem *existing = [self existingAutoSave:file];
    NSInteger count = self.layout.count;
    NSInteger start = existing && count ? [file indexOfItem:self.layout.firstObject] : file.numberOfItems - count;
    if (count && self.chinese == zh && self.existingAnchor == existing &&
        start >= 0 && start + count <= file.numberOfItems &&
        [[file.itemArray subarrayWithRange:NSMakeRange(start, count)] isEqualToArray:self.layout]) return;

    [self removeInserted];
    self.chinese = zh;
    self.existingAnchor = existing;
    NSInteger index = existing ? [file indexOfItem:existing] : file.numberOfItems;
    self.layout = [self layoutWithExistingAutoSave:existing];
    for (NSMenuItem *item in self.layout) {
        if (item != existing) [file insertItem:item atIndex:index];
        ++index;
    }
}
@end

extern "C" void PandaKitStartStudioMenu(void) {
    static PKStudioFileMenuController *controller;
    static NSTimer *timer;
    if (!controller) controller = [[PKStudioFileMenuController alloc] init];
    [controller refresh];
    if (!timer) {
        timer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *) { [controller refresh]; }];
    }
}
