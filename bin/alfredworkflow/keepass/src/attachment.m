@import AppKit;
#include <fcntl.h>
#include <limits.h>
#include <sys/stat.h>
#include <sys/xattr.h>
#include <time.h>
#include <unistd.h>

#include "attachment.h"
#include "cache.h"
#include "config.h"
#include "display.h"
#include "fields.h"

static BOOL isCreatedFile(int dir, const char *name, const struct stat *made) {
    struct stat st;
    return !fstatat(dir, name, &st, AT_SYMLINK_NOFOLLOW) && S_ISREG(st.st_mode) && st.st_uid == getuid() &&
           st.st_nlink == 1 && sameFile(&st, made);
}

static void safeUnlink(int dir, const char *name, const struct stat *made) {
    sigset_t saved;
    blockSignals(&saved);
    struct stat st, lst;
    BOOL ok = isCreatedFile(dir, name, made);
    for (NSString *key in @[@"database_path", @"keyfile_path"]) {
        if (!ok) break;
        NSString *path = configPath(key);
        if (!path.length || stat(path.fileSystemRepresentation, &st) || lstat(path.fileSystemRepresentation, &lst) ||
            sameFile(made, &st) || sameFile(made, &lst))
            ok = NO;
    }
    char fresh[NAME_MAX + 1];
    int n = ok ? snprintf(fresh, sizeof fresh, "%s.%s", name, NSUUID.UUID.UUIDString.UTF8String) : -1;
    if (ok && n > 0 && (size_t)n < sizeof fresh && !renameatx_np(dir, name, dir, fresh, RENAME_EXCL)) {
        if (isCreatedFile(dir, fresh, made)) unlinkat(dir, fresh, 0);
        else renameatx_np(dir, fresh, dir, name, RENAME_EXCL);
    }
    sigprocmask(SIG_SETMASK, &saved, NULL);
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
    int dir = downloads.length ? open(downloads.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_CLOEXEC) : -1;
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
    if (!haveMade) haveMade = !fstatat(dir, chosen.fileSystemRepresentation, &made, AT_SYMLINK_NOFOLLOW) && !made.st_size;
    if (!ok && haveMade) safeUnlink(dir, chosen.fileSystemRepresentation, &made);
    if (close(fd)) ok = NO;
    close(dir);
    if (!ok) {
        say(@"The attachment couldn't be saved to Downloads.");
        return 0;
    }
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:[downloads stringByAppendingPathComponent:chosen]]]];
    return 0;
}
