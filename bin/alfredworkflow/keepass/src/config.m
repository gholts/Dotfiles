@import Foundation;

#include "config.h"

NSString *env(NSString *name) {
    static NSDictionary *prefs;
    static dispatch_once_t once;
    NSDictionary *environment = NSProcessInfo.processInfo.environment;
    dispatch_once(&once, ^{
        NSString *root = environment[@"alfred_preferences"], *uid = environment[@"alfred_workflow_uid"];
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"\\Auser\\.workflow\\.[0-9A-F-]{36}\\z"
                                                                            options:0
                                                                              error:nil];
        if (root.isAbsolutePath && uid && [re numberOfMatchesInString:uid options:0 range:NSMakeRange(0, uid.length)] == 1)
            prefs = [NSDictionary dictionaryWithContentsOfFile:[NSString pathWithComponents:@[root, @"workflows", uid, @"prefs.plist"]]];
    });
    id value = environment[name] ?: prefs[name];
    return [value isKindOfClass:NSString.class] ? value : @"";
}

NSString *configPath(NSString *name) {
    NSString *value = [env(name) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return value.length ? value.stringByExpandingTildeInPath : @"";
}
