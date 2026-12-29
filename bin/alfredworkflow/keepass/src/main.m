@import Foundation;
#include <stdio.h>
#include <sys/resource.h>
#include <sys/stat.h>

#include "attachment.h"
#include "clipboard.h"
#include "detail.h"
#include "search.h"

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        struct rlimit none = {0, 0};
        setrlimit(RLIMIT_CORE, &none);
        umask(077);
        setvbuf(stdout, NULL, _IONBF, 0);
        NSString *command = argc > 1 ? @(argv[1]) : @"list";
        NSString *uuid = argc > 2 ? [@(argv[2]) lowercaseString] : @"";
        NSString *field = argc > 3 ? @(argv[3]) : @"";
        if ([command isEqualToString:@"list"]) return list(argc > 2 ? @(argv[2]) : @"");
        if ([command isEqualToString:@"copy"]) return copyField(uuid, field);
        if ([command isEqualToString:@"save"])
            return saveAttachment(uuid, [field hasPrefix:@"attachment:"] ? [field substringFromIndex:11] : @"");
        if ([command isEqualToString:@"view"]) return view(uuid);
        if ([command isEqualToString:@"load"]) return load(uuid);
        if ([command isEqualToString:@"reveal"]) return reveal(uuid, field, argc > 4 ? @(argv[4]) : @"0");
        if ([command isEqualToString:@"clear"] && argc == 4) return clearLater(@(argv[2]), @(argv[3]));
        return [command isEqualToString:@"none"] ? 0 : 1;
    }
}
