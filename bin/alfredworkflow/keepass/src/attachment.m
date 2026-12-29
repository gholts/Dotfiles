@import AppKit;
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/xattr.h>
#include <time.h>
#include <unistd.h>

#include "attachment.h"
#include "cache.h"
#include "config.h"
#include "display.h"
#include "fields.h"

static BOOL sameFile(const struct stat *a, const struct stat *b) { return a->st_dev == b->st_dev && a->st_ino == b->st_ino; }

static BOOL safeUnlink(int dir, const char *name, const struct stat *made) {
    struct stat current, st, lst;
    if (fstatat(dir, name, &current, AT_SYMLINK_NOFOLLOW) || !S_ISREG(current.st_mode) || current.st_uid != getuid() ||
        current.st_nlink != 1 || !sameFile(&current, made))
        return NO;
    for (NSString *key in @[@"database_path", @"keyfile_path"]) {
        NSString *path = configPath(key);
        if (!path.length || stat(path.fileSystemRepresentation, &st) || lstat(path.fileSystemRepresentation, &lst) ||
            sameFile(&current, &st) || sameFile(&current, &lst))
            return NO;
    }
    return !unlinkat(dir, name, 0);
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
    struct stat dirStat;
    int dir = downloads.length ? open(downloads.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC) : -1;
    if (dir < 0 || fstat(dir, &dirStat) || !S_ISDIR(dirStat.st_mode) || dirStat.st_uid != getuid()) {
        if (dir >= 0) close(dir);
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
    struct stat made;
    BOOL haveMade = !fstat(fd, &made);
    char quarantine[96];
    int length = snprintf(quarantine, sizeof quarantine, "0081;%08lx;KeePass;", (unsigned long)time(NULL));
    BOOL ok = haveMade && length > 0 && !fsetxattr(fd, "com.apple.quarantine", quarantine, (size_t)length, 0, 0) &&
              writeAll(fd, data.bytes, data.length);
    ok = !close(fd) && ok;
    if (!ok) {
        if (haveMade) safeUnlink(dir, chosen.fileSystemRepresentation, &made);
        close(dir);
        say(@"The attachment couldn't be saved to Downloads.");
        return 0;
    }
    close(dir);
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:[downloads stringByAppendingPathComponent:chosen]]]];
    return 0;
}
