@import AppKit;
#include <fcntl.h>
#include <sys/xattr.h>
#include <time.h>
#include <unistd.h>

#include "attachment.h"
#include "cache.h"
#include "display.h"
#include "fields.h"

static NSString *safeFilename(NSString *name) {
    static NSCharacterSet *bad;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSCharacterSet.controlCharacterSet mutableCopy];
        [set addCharactersInString:@"\u2028\u2029/:\\"];
        bad = set;
    });
    if (name.length > 4096) name = [name substringToIndex:4096];
    NSMutableString *clean = [NSMutableString string];
    NSUInteger bytes = 0, at = 0, length = name.length;
    while (at < length) {
        NSRange r = [name rangeOfComposedCharacterSequenceAtIndex:at];
        at = NSMaxRange(r);
        NSString *ch = r.length > 32 ? @"_" : [name substringWithRange:r];
        NSUInteger size = [ch.decomposedStringWithCanonicalMapping lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        if (!size || [ch rangeOfCharacterFromSet:bad].location != NSNotFound) {
            ch = @"_";
            size = 1;
        }
        if (bytes + size > 200) break;
        bytes += size;
        [clean appendString:ch];
    }
    NSString *result = [clean stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@". \t"]];
    return result.length ? result : @"Attachment";
}

static BOOL writeAll(int fd, const uint8_t *p, size_t left) {
    while (left) {
        ssize_t wrote = write(fd, p, left);
        if (wrote < 0 && errno == EINTR) continue;
        if (wrote <= 0) return NO;
        p += wrote;
        left -= (size_t)wrote;
    }
    return YES;
}

int saveAttachment(NSString *uuid, NSString *identifier) {
    NSString *error = nil;
    KPDatabase *db = nil;
    KPEntry *e = findEntry(&db, uuid, &error);
    if (!e) {
        say(error);
        return 0;
    }
    NSString *name = attachmentNamed(e, identifier);
    NSData *data = name ? e.attachments[name] : nil;
    if (!data) {
        say(@"This attachment no longer exists.");
        return 0;
    }
    NSString *downloads = NSSearchPathForDirectoriesInDomains(NSDownloadsDirectory, NSUserDomainMask, YES).firstObject;
    int dir = open(downloads.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (dir < 0) {
        say(@"The Downloads folder can't be opened.");
        return 0;
    }
    NSString *base = safeFilename(name), *stem = base.stringByDeletingPathExtension, *ext = base.pathExtension;
    if (!stem.length) {
        stem = base;
        ext = @"";
    }
    NSString *chosen = nil;
    int fd = -1;
    for (int i = 1; i <= 1000 && fd < 0; i++) {
        chosen = i == 1 ? base : [NSString stringWithFormat:@"%@ %d%@%@", stem, i, ext.length ? @"." : @"", ext];
        fd = openat(dir, chosen.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
        if (fd < 0 && errno != EEXIST) break;
    }
    if (fd < 0) {
        close(dir);
        say(@"The attachment couldn't be saved to Downloads.");
        return 0;
    }
    char quarantine[96];
    int length = snprintf(quarantine, sizeof quarantine, "0081;%08lx;KeePass;", (unsigned long)time(NULL));
    BOOL ok = length > 0 && !fsetxattr(fd, "com.apple.quarantine", quarantine, (size_t)length, 0, 0) &&
              writeAll(fd, data.bytes, data.length);
    ok = !close(fd) && ok;
    if (!ok) {
        unlinkat(dir, chosen.fileSystemRepresentation, 0);
        close(dir);
        say(@"The attachment couldn't be saved to Downloads.");
        return 0;
    }
    close(dir);
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:[downloads stringByAppendingPathComponent:chosen]]]];
    return 0;
}
