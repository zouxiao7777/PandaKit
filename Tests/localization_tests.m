#import "AutosaveCore.h"
static int checks=0;
#define CHECK(x) do {checks++;if(!(x)){fprintf(stderr,"FAIL line%d: %s\n",__LINE__,#x);return 1;}}while(0)
int main(void){@autoreleasepool{
    CHECK([BSNormalizeLanguage(@"zh_CN") isEqual:@"zh-CN"]);
    CHECK([BSNormalizeLanguage(@"en-US") isEqual:@"en"]);
    CHECK(BSNormalizeLanguage(@"fr")==nil && BSNormalizeLanguage(@7)==nil);
    CHECK([BSLanguageForPreferredLanguages(@[@"fr-FR",@"zh-Hans",@"en"]) isEqual:@"zh-CN"]);
    CHECK([BSLanguageForPreferredLanguages(@[@"en-GB",@"zh-CN"]) isEqual:@"en"]);
    CHECK([BSLanguageForPreferredLanguages(@[@"fr"]) isEqual:@"en"]);
    BSSetUILanguage(@"en");
    CHECK([BSL(@"启用自动保存") isEqual:@"Enable AutoSave"]);
    CHECK([BSL(@"立即保存当前工程") isEqual:@"Save current project now"]);
    CHECK([BSL(@"问题及交流：") isEqual:@"Questions & discussion: "]);
    CHECK([BSAutoSaveMenuTitle(@{@"amount":@1,@"unit":@"minutes"}) isEqual:@"AutoSave (every 1 minute)"]);
    CHECK([BSAutoSaveMenuTitle(@{@"amount":@2,@"unit":@"hours"}) isEqual:@"AutoSave (every 2 hours)"]);
    BSSetUILanguage(@"zh-CN");
    CHECK([BSL(@"启用自动保存") isEqual:@"启用自动保存"]);
    CHECK([BSL(@"立即保存当前工程") isEqual:@"立即保存当前项目"]);
    CHECK([BSL(@"工程样件.3mf") isEqual:@"工程样件.3mf"]);
    CHECK([BSAutoSaveMenuTitle(@{@"amount":@3,@"unit":@"minutes"}) isEqual:@"自动保存（每 3 分钟）"]);
    NSString *path=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    [@"{\"amount\":2,\"unit\":\"hours\",\"enabled\":false}" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    CHECK(BSSetSettingsLanguage(path,@"en",nil));
    NSDictionary *en=BSReadSettings(path);
    CHECK([en[@"language"] isEqual:@"en"] && [en[@"seconds"] doubleValue]==7200 && ![en[@"enabled"] boolValue]);
    CHECK(BSSetSettingsLanguage(path,@"zh-CN",nil));
    NSDictionary *zh=BSReadSettings(path);
    CHECK([zh[@"language"] isEqual:@"zh-CN"] && [zh[@"amount"] doubleValue]==2 && ![zh[@"enabled"] boolValue]);
    CHECK(!BSScheduleChanged(en,zh));
    NSMutableDictionary *changed=zh.mutableCopy;changed[@"seconds"]=@180;
    CHECK(BSScheduleChanged(zh,changed));
    changed=zh.mutableCopy;changed[@"enabled"]=@YES;
    CHECK(BSScheduleChanged(zh,changed));
    NSData *before=[NSData dataWithContentsOfFile:path];
    CHECK(!BSSetSettingsLanguage(path,@"fr",nil));
    CHECK([[NSData dataWithContentsOfFile:path] isEqual:before]);
    [@"broken" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    CHECK(![BSReadSettings(path)[@"enabled"] boolValue]);
    CHECK(BSSetSettingsLanguage(path,@"en",nil));
    CHECK([BSReadSettings(path)[@"language"] isEqual:@"en"] && ![BSReadSettings(path)[@"enabled"] boolValue]);
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    CHECK(BSSetSettingsLanguage(path,@"en",nil));
    CHECK([BSReadSettings(path)[@"seconds"] doubleValue]==180 && [BSReadSettings(path)[@"enabled"] boolValue]);
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    printf("PASS %d localization checks\n",checks);return 0;
}}
