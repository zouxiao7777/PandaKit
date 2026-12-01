#import "../PandaKitStudioMenu.mm"

@interface FileFixture : PKStudioFileMenuController
@property BOOL installed;
@end
@implementation FileFixture
- (NSURL *)findAssistant { return self.installed ? [NSURL fileURLWithPath:@"/test/PandaKit.app"] : nil; }
@end

static void require(BOOL condition, NSString *message) {
    if (!condition) { NSLog(@"FAIL %@", message); exit(1); }
}
static NSMenuItem *submenu(NSMenu *parent, NSString *title) {
    NSMenuItem *i = [parent addItemWithTitle:title action:nil keyEquivalent:@""];
    i.submenu = [[NSMenu alloc] initWithTitle:title];
    return i;
}
static NSMenu *installBar(NSString *fileTitle) {
    NSMenu *bar = [[NSMenu alloc] initWithTitle:@"Menu"];
    NSApp.mainMenu = bar;
    submenu(bar, @"Studio");
    NSMenu *file = submenu(bar, fileTitle).submenu;
    [file addItemWithTitle:@"Open" action:nil keyEquivalent:@"o"];
    submenu(bar, @"Edit"); submenu(bar, @"View");
    return file;
}
static void checkSections(NSMenu *file, NSMenuItem *anchor, FileFixture *ctl, BOOL zh) {
    NSInteger at = [file indexOfItem:anchor];
    require(at >= 5 && file.numberOfItems > at + 1, @"color group is missing");
    NSMenuItem *general = [file itemAtIndex:at-1];
    require([general.title isEqual:(zh ? @"PandaKit-实用功能" : @"PandaKit - Utilities")] && !general.action, @"missing General header above AutoSave");
    require([file itemAtIndex:at-2].isSeparatorItem, @"missing separator between groups");
    NSMenuItem *heading = [file itemAtIndex:at-5];
    require([heading.title isEqual:(zh ? @"PandaKit-配色管理" : @"PandaKit - Color Management")] && !heading.action, @"wrong section");
    NSArray *names = zh ? @[@"导入并配色…", @"调整所选对象配色…", @"打印配色核对"]
                        : @[@"Import and Match Colors…", @"Recolor Selected Object…", @"Print Color Check"];
    NSArray *routes = @[@"import", @"edit", @"check"];
    for (NSUInteger i=0; i<routes.count; ++i) {
        NSMenuItem *item = [file itemAtIndex:(i==2 ? at+1 : at-4+(NSInteger)i)];
        require([item.title isEqual:names[i]] && [item.representedObject isEqual:routes[i]], @"label or route");
        require(item.target == ctl && item.action == @selector(openTool:) && !item.submenu, @"command not directly actionable");
    }
    require(![NSApp.mainMenu itemWithTitle:@"PandaKit"], @"unexpected top-level menu");
}
int main() {
    @autoreleasepool {
        [NSApplication sharedApplication];
        FileFixture *ctl = [[FileFixture alloc] init]; ctl.installed=YES;
        for (NSString *name in @[@"文件", @"File"]) {
            BOOL zh = [name isEqual:@"文件"];
            NSMenu *file = installBar(name);
            NSMenuItem *oldSeparator = NSMenuItem.separatorItem;
            [file addItem:oldSeparator];
            NSMenuItem *old = submenu(file, zh ? @"AutoSave (every 3 minutes)" : @"自动保存（每 3 分钟）");
            NSMenu *originalMenu = old.submenu;
            NSMenuItem *toggle = [originalMenu addItemWithTitle:@"Enable AutoSave" action:@selector(toggle:) keyEquivalent:@""];
            toggle.state=NSControlStateValueOn;
            NSMenuItem *other=[file addItemWithTitle:@"Other command" action:nil keyEquivalent:@""];
            NSArray *before=[file.itemArray copy];
            [ctl refresh]; checkSections(file,old,ctl,zh);
            NSArray *once=[file.itemArray copy]; [ctl refresh];
            require([file.itemArray isEqual:once] && [file indexOfItem:old]==7 && [file itemAtIndex:1]==oldSeparator && file.itemArray.lastObject==other, @"order or duplicate");
            require(old.submenu==originalMenu && originalMenu.itemArray.firstObject==toggle &&
                    toggle.state==NSControlStateValueOn && toggle.action==@selector(toggle:), @"existing AutoSave changed");
            ctl.installed=NO; ctl.nextLookup=0; [ctl refresh];
            require([file.itemArray isEqual:before], @"uninstall changed existing commands");
            ctl.installed=YES; ctl.nextLookup=0;
        }
        NSMenu *file = installBar(@"文件");
        [ctl refresh];
        NSMenuItem *fallback=ctl.fallbackAutoSave;
        require(fallback && [fallback.title isEqual:@"自动保存"] &&
                [[fallback.submenu itemAtIndex:0].representedObject isEqual:@"autosave"], @"standalone AutoSave");
        checkSections(file,fallback,ctl,YES);
        NSArray *once=[file.itemArray copy]; [ctl refresh];
        require([file.itemArray isEqual:once], @"duplicated fallback");
        NSMenuItem *old=submenu(file, @"AutoSave (every 1 minute)");
        [ctl refresh]; checkSections(file,old,ctl,YES);
        require(fallback.menu==nil && ctl.fallbackAutoSave==nil, @"late AutoSave duplicated");
        NSMenu *replacement=installBar(@"File"); [ctl refresh];
        require(file.numberOfItems==2 && old.menu==file, @"old menu cleanup");
        checkSections(replacement,ctl.fallbackAutoSave,ctl,NO);
        ctl.installed=NO; ctl.nextLookup=0; [ctl refresh];
        require(replacement.numberOfItems==1, @"fallback cleanup");
        puts("PASS File menu placement, three routes, existing AutoSave identity and state, late registration, two languages, rebuild and removal");
    }
}
