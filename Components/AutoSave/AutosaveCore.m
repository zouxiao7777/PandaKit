#import "AutosaveCore.h"
#include <math.h>
#include <sys/stat.h>
BOOL BSWriteSettings(NSString *path, NSDictionary *settings, NSError **error) {
    NSData *data=[NSJSONSerialization dataWithJSONObject:settings options:NSJSONWritingPrettyPrinted error:error];
    if (!data || ![data writeToFile:path options:NSDataWritingAtomic error:error]) return NO;
    chmod(path.fileSystemRepresentation,0600);return YES;
}
BOOL BSSetSettingsLanguage(NSString *path, NSString *language, NSError **error) {
    NSString *normalized=BSNormalizeLanguage(language);
    if (!normalized) {
        if(error)*error=[NSError errorWithDomain:@"BSAutoSaveSettings" code:1 userInfo:@{NSLocalizedDescriptionKey:BSL(@"不支持的界面语言。")}];
        return NO;
    }
    NSMutableDictionary *settings=[BSReadSettings(path) mutableCopy];settings[@"language"]=normalized;
    return BSWriteSettings(path,settings,error);
}
BOOL BSScheduleChanged(NSDictionary *before, NSDictionary *after) {
    return ![before[@"seconds"] isEqual:after[@"seconds"]] || [before[@"enabled"] boolValue]!=[after[@"enabled"] boolValue];
}
NSString *BSAutoSaveMenuTitle(NSDictionary *settings) {
    BOOL hours=[settings[@"unit"] isEqual:@"hours"];
    NSString *unit=hours ? @"小时" : @"分钟";
    if ([BSCurrentUILanguage() isEqual:@"en"]) unit=hours ? @"hours" : @"minutes";
    if ([BSCurrentUILanguage() isEqual:@"en"] && [settings[@"amount"] doubleValue]==1) unit=hours ? @"hour" : @"minute";
    return [NSString stringWithFormat:BSL(@"自动保存（每 %@ %@）"),settings[@"amount"],unit];
}

BOOL BSIntervalSeconds(NSString *text, NSString *unit, NSTimeInterval *result) {
    if (![text isKindOfClass:NSString.class] || ![unit isKindOfClass:NSString.class]) return NO;
    double factor = [unit isEqual:@"minutes"] ? 60 : [unit isEqual:@"hours"] ? 3600 : 0;
    NSScanner *scanner = [NSScanner scannerWithString:text];
    scanner.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    double amount = 0;
    if (!factor || ![scanner scanDouble:&amount] || !scanner.isAtEnd) return NO;
    double seconds = amount * factor;
    if (!isfinite(seconds) || seconds < 60 || seconds > 2592000) return NO;
    if (result) *result = seconds;
    return YES;
}

NSDictionary *BSReadSettings(NSString *path) {
    BOOL exists = [[NSFileManager defaultManager] fileExistsAtPath:path];
    NSData *data = [NSData dataWithContentsOfFile:path];
    id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    NSString *language=BSNormalizeLanguage([json isKindOfClass:NSDictionary.class] ? json[@"language"] : nil) ?: BSLanguageForPreferredLanguages(NSLocale.preferredLanguages);
    if (![json isKindOfClass:NSDictionary.class]) return @{@"amount":@3, @"unit":@"minutes", @"seconds":@180, @"enabled":@(!exists),@"language":language};
    id amount = json[@"amount"], unit = json[@"unit"], enabled = json[@"enabled"];
    double seconds = 0;
    if (![amount isKindOfClass:NSNumber.class] || ![enabled isKindOfClass:NSNumber.class] ||
        !BSIntervalSeconds([amount stringValue], unit, &seconds))
        return @{@"amount":@3, @"unit":@"minutes", @"seconds":@180, @"enabled":@NO,@"language":language};
    return @{@"amount":amount, @"unit":unit, @"seconds":@(seconds), @"enabled":@([enabled boolValue]),@"language":language};
}

BSSaveState BSSaveDecision(BOOL enabled, BOOL modal, BOOL editing, BOOL hasPath, BOOL canSave, BOOL dirty) {
    if (!enabled) return BSSaveDisabled;
    if (modal || editing) return BSSaveBusy;
    if (!hasPath) return BSSaveNeedsPath;
    if (!dirty) return BSSaveClean;
    return canSave ? BSSaveReady : BSSaveBusy;
}

NSDictionary *BSFindSaveMenuItems(NSMenu *menu) {
    NSMenuItem *save = nil, *saveAs = nil;
    for (NSMenuItem *item in menu.itemArray) {
        if ([item.keyEquivalent.lowercaseString isEqual:@"s"]) {
            NSEventModifierFlags flags = item.keyEquivalentModifierMask & NSEventModifierFlagDeviceIndependentFlagsMask;
            if (flags == NSEventModifierFlagCommand) save = item;
            if (flags == (NSEventModifierFlagCommand | NSEventModifierFlagShift)) saveAs = item;
        }
    }
    if (save && saveAs && save.action && saveAs.action) {
        NSInteger index = [menu indexOfItem:saveAs] + 1;
        if (index < menu.numberOfItems) {
            NSMenuItem *reveal = [menu itemAtIndex:index];
            // Exact supported host version puts Show Project in Folder immediately after Save As.
            if (!reveal.isSeparatorItem && !reveal.submenu && reveal.action && !reveal.keyEquivalent.length)
                return @{@"save":save, @"reveal":reveal};
        }
    }
    for (NSMenuItem *item in menu.itemArray) if (item.submenu) {
        NSDictionary *found = BSFindSaveMenuItems(item.submenu);
        if (found.count) return found;
    }
    return @{};
}
