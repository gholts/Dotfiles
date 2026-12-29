@import AppKit;
#include <fcntl.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <spawn.h>
#include <time.h>

#include "cache.h"
#include "clipboard.h"
#include "config.h"
#include "display.h"
#include "fields.h"

static NSInteger clearDelay(void) {
    NSString *text = [env(@"clear_delay") stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!text.length) return 30;
    if ([text rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound ||
        text.length > 6)
        return 30;
    return MIN(text.integerValue, (NSInteger)3600);
}

static BOOL scheduleClear(NSInteger changeCount) {
    NSInteger delay = clearDelay();
    if (delay <= 0) return YES;
    char path[PATH_MAX];
    uint32_t size = sizeof path;
    if (_NSGetExecutablePath(path, &size)) return NO;
    char count[32], seconds[32];
    snprintf(count, sizeof count, "%ld", (long)changeCount);
    snprintf(seconds, sizeof seconds, "%ld", (long)delay);
    char *args[] = {path, "clear", count, seconds, NULL};
    char *environment[] = {NULL};
    posix_spawnattr_t attr;
    posix_spawn_file_actions_t actions;
    if (posix_spawnattr_init(&attr)) return NO;
    if (posix_spawn_file_actions_init(&actions)) {
        posix_spawnattr_destroy(&attr);
        return NO;
    }
    sigset_t none, all;
    sigemptyset(&none);
    sigfillset(&all);
    BOOL ok = !posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF |
                                                   POSIX_SPAWN_SETSIGMASK) &&
              !posix_spawnattr_setsigmask(&attr, &none) && !posix_spawnattr_setsigdefault(&attr, &all) &&
              !posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0) &&
              !posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0) &&
              !posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0);
    pid_t pid;
    ok = ok && !posix_spawn(&pid, path, &actions, &attr, args, environment);
    posix_spawn_file_actions_destroy(&actions);
    posix_spawnattr_destroy(&attr);
    return ok;
}

static double continuousSeconds(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (double)now.tv_sec + now.tv_nsec / 1e9;
}

int clearLater(NSString *countText, NSString *delayText) {
    NSCharacterSet *digits = NSCharacterSet.decimalDigitCharacterSet.invertedSet;
    if (!countText.length || !delayText.length || countText.length > 18 || delayText.length > 4 ||
        [countText rangeOfCharacterFromSet:digits].location != NSNotFound ||
        [delayText rangeOfCharacterFromSet:digits].location != NSNotFound)
        return 1;
    NSInteger delay = delayText.integerValue, expected = countText.integerValue;
    if (delay < 1 || delay > 3600) return 1;
    NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
    double deadline = continuousSeconds() + (double)delay;
    for (;;) {
        if (pasteboard.changeCount != expected) return 0;
        double left = deadline - continuousSeconds();
        if (left <= 0) break;
        struct timespec pause = {0, 0};
        double step = MIN(left, 1.0);
        pause.tv_sec = (time_t)step;
        pause.tv_nsec = (long)((step - (double)pause.tv_sec) * 1e9);
        nanosleep(&pause, NULL);
    }
    if (pasteboard.changeCount == expected) [pasteboard clearContents];
    return 0;
}

static NSString *copyToPasteboard(NSString *value, BOOL clear) {
    NSUInteger length = [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *utf8 = length ? [NSMutableData dataWithLength:length] : nil;
    NSUInteger used = 0;
    BOOL encoded = !value.length ? !length
                                 : (utf8 && [value getBytes:utf8.mutableBytes
                                                  maxLength:length
                                                 usedLength:&used
                                                   encoding:NSUTF8StringEncoding
                                                    options:0
                                                      range:NSMakeRange(0, value.length)
                                             remainingRange:NULL] &&
                                    used == length);
    if (!encoded) {
        if (utf8) wipe(utf8.mutableBytes, utf8.length);
        return @"The value couldn't be copied.";
    }
    NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
    BOOL copied = NO;
    NSInteger changeCount = 0;
    @autoreleasepool {
        NSPasteboardItem *item = [NSPasteboardItem new];
        BOOL prepared = [item setData:utf8 ?: NSData.data forType:NSPasteboardTypeString] &&
                        [item setData:NSData.data forType:@"org.nspasteboard.ConcealedType"] &&
                        [item setData:NSData.data forType:@"org.nspasteboard.TransientType"];
        if (prepared) {
            changeCount = [pasteboard prepareForNewContentsWithOptions:NSPasteboardContentsCurrentHostOnly];
            copied = [pasteboard writeObjects:@[item]];
        }
    }
    if (utf8) wipe(utf8.mutableBytes, utf8.length);
    if (!copied) return @"The value couldn't be copied.";
    if (clear && !scheduleClear(changeCount)) {
        if (pasteboard.changeCount == changeCount) [pasteboard clearContents];
        return @"The value couldn't be copied.";
    }
    return nil;
}

static NSString *emptyMessage(NSString *field) {
    return @{@"password": @"The password is empty.", @"username": @"The username is empty.", @"url": @"The URL is empty.",
             @"notes": @"There are no notes."}[field] ?: @"The field is empty.";
}

int copyField(NSString *uuid, NSString *field) {
    NSString *error = nil, *value = nil;
    KPDatabase *db = nil;
    BOOL secret = NO;
    KPEntry *e = findEntry(&db, uuid, &error);
    if (e) value = secretValue(db, e, field, &secret, &error);
    if (!value) {
        say(error);
        return 0;
    }
    if (!value.length) {
        say(emptyMessage(field));
        return 0;
    }
    BOOL clear = secret || [field isEqualToString:@"notes"] || [field hasPrefix:@"attribute:"];
    NSString *failure = copyToPasteboard(value, clear);
    if (failure) say(failure);
    return 0;
}
