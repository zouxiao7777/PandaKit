#import <Foundation/Foundation.h>
NSString *BSNormalizeLanguage(id value);
NSString *BSLanguageForPreferredLanguages(NSArray<NSString *> *languages);
NSString *BSCurrentUILanguage(void);
void BSSetUILanguage(NSString *language);
NSString *BSL(NSString *key);
NSString *BSFriendlyError(NSError *error);
