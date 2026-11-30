#import <Cocoa/Cocoa.h>
#import "Localization.h"
typedef NS_ENUM(NSInteger, BSSaveState) { BSSaveDisabled, BSSaveBusy, BSSaveNeedsPath, BSSaveClean, BSSaveReady };
BOOL BSIntervalSeconds(NSString *text, NSString *unit, NSTimeInterval *result);
NSDictionary *BSReadSettings(NSString *path);
BOOL BSWriteSettings(NSString *path, NSDictionary *settings, NSError **error);
BOOL BSSetSettingsLanguage(NSString *path, NSString *language, NSError **error);
BOOL BSScheduleChanged(NSDictionary *before, NSDictionary *after);
NSString *BSAutoSaveMenuTitle(NSDictionary *settings);
BSSaveState BSSaveDecision(BOOL enabled, BOOL modal, BOOL editing, BOOL hasPath, BOOL canSave, BOOL dirty);
NSDictionary<NSString *, NSMenuItem *> *BSFindSaveMenuItems(NSMenu *menu);
