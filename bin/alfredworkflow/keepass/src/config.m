@import Foundation;
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include "common.h"
#include "config.h"

static NSDictionary *preferences(void) {
    NSDictionary *environment = NSProcessInfo.processInfo.environment;
    NSString *root = environment[@"alfred_preferences"], *uid = environment[@"alfred_workflow_uid"];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"\\Auser\\.workflow\\.[0-9A-F-]{36}\\z"
                                                                        options:0
                                                                          error:nil];
    if (!root.isAbsolutePath || !uid || [re numberOfMatchesInString:uid options:0 range:NSMakeRange(0, uid.length)] != 1) return nil;
    NSString *path = [NSString pathWithComponents:@[root, @"workflows", uid, @"prefs.plist"]];
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return nil;
    struct stat st;
    Buffer b = {0};
    id plist = nil;
    if (!fstat(fd, &st) && S_ISREG(st.st_mode) && st.st_uid == getuid() && st.st_size <= 65536 && readAll(fd, &b, 65536) && b.n)
        plist = [NSPropertyListSerialization propertyListWithData:[NSData dataWithBytes:b.p length:b.n] options:0 format:NULL error:nil];
    close(fd);
    bufferFree(&b);
    return [plist isKindOfClass:NSDictionary.class] ? plist : nil;
}

NSString *env(NSString *name) {
    static NSDictionary *prefs;
    static dispatch_once_t once;
    id value = NSProcessInfo.processInfo.environment[name];
    if (!value && [@[@"database_path", @"keyfile_path", @"clear_delay"] containsObject:name]) {
        dispatch_once(&once, ^{
            prefs = preferences();
        });
        value = prefs[name];
    }
    return [value isKindOfClass:NSString.class] ? value : @"";
}

NSString *configPath(NSString *name) {
    NSString *value = [env(name) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return value.length ? value.stringByExpandingTildeInPath : @"";
}
