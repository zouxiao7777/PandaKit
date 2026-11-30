#import "AutosaveCore.h"
static int checks = 0;
#define CHECK(x) do { checks++; if (!(x)) { fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x); return 1; } } while(0)
int main(void) { @autoreleasepool {
    double seconds = 0;
    CHECK(BSIntervalSeconds(@"3", @"minutes", &seconds) && seconds == 180);
    CHECK(BSIntervalSeconds(@"2", @"hours", &seconds) && seconds == 7200);
    CHECK(BSIntervalSeconds(@"0.5", @"hours", &seconds) && seconds == 1800);
    for (NSString *bad in @[@"0", @"-3", @"nan", @"inf", @"3abc", @"", @"0.5", @"99999999999999999"]) CHECK(!BSIntervalSeconds(bad, @"minutes", &seconds));
    CHECK(!BSIntervalSeconds(@"3", @"days", &seconds));
    NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    CHECK([BSReadSettings(tmp)[@"seconds"] doubleValue] == 180);
    CHECK([BSReadSettings(tmp)[@"enabled"] boolValue]);
    [@"{\"amount\":2,\"unit\":\"hours\",\"enabled\":false}" writeToFile:tmp atomically:YES encoding:NSUTF8StringEncoding error:nil];
    CHECK([BSReadSettings(tmp)[@"seconds"] doubleValue] == 7200);
    CHECK(![BSReadSettings(tmp)[@"enabled"] boolValue]);
    [@"{\"amount\":0,\"unit\":\"hours\",\"enabled\":true}" writeToFile:tmp atomically:YES encoding:NSUTF8StringEncoding error:nil];
    CHECK([BSReadSettings(tmp)[@"seconds"] doubleValue] == 180);
    CHECK(![BSReadSettings(tmp)[@"enabled"] boolValue]);
    [@"{\"amount\":{},\"unit\":[],\"enabled\":\"oops\"}" writeToFile:tmp atomically:YES encoding:NSUTF8StringEncoding error:nil];
    CHECK([BSReadSettings(tmp)[@"seconds"] doubleValue] == 180);
    CHECK(BSSaveDecision(NO,NO,NO,YES,YES,YES) == BSSaveDisabled);
    CHECK(BSSaveDecision(YES,YES,NO,YES,YES,YES) == BSSaveBusy);
    CHECK(BSSaveDecision(YES,NO,YES,YES,YES,YES) == BSSaveBusy);
    CHECK(BSSaveDecision(YES,NO,NO,NO,YES,YES) == BSSaveNeedsPath);
    CHECK(BSSaveDecision(YES,NO,NO,YES,YES,NO) == BSSaveClean);
    CHECK(BSSaveDecision(YES,NO,NO,YES,NO,YES) == BSSaveBusy);
    CHECK(BSSaveDecision(YES,NO,NO,YES,YES,YES) == BSSaveReady);
    NSMenu *root = [[NSMenu alloc] initWithTitle:@"root"];
    NSMenuItem *file = [[NSMenuItem alloc] initWithTitle:@"文件" action:nil keyEquivalent:@""];
    file.submenu = [[NSMenu alloc] initWithTitle:@"file"]; [root addItem:file];
    NSMenuItem *save = [[NSMenuItem alloc] initWithTitle:@"保存项目" action:@selector(description) keyEquivalent:@"s"];
    NSMenuItem *saveAs = [[NSMenuItem alloc] initWithTitle:@"项目另存为" action:@selector(description) keyEquivalent:@"s"];
    save.keyEquivalentModifierMask = NSEventModifierFlagCommand;
    saveAs.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    NSMenuItem *reveal = [[NSMenuItem alloc] initWithTitle:@"在文件夹中显示项目" action:@selector(description) keyEquivalent:@""];
    [file.submenu addItem:save]; [file.submenu addItem:saveAs]; [file.submenu addItem:reveal];
    CHECK(BSFindSaveMenuItems(root)[@"save"] == save);
    CHECK(BSFindSaveMenuItems(root)[@"reveal"] == reveal);
    [file.submenu removeItem:reveal];
    CHECK(BSFindSaveMenuItems(root).count == 0);
    [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
    printf("PASS %d core checks\n",checks); return 0;
} }
