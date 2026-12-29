@import Foundation;
#include <dirent.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/stat.h>
#include <unistd.h>

#include "cache.h"
#include "config.h"
#include "fields.h"
#include "kdbx.h"
#include "totp.h"

static NSString *cacheDirectory(void) {
    NSString *dir = env(@"alfred_workflow_cache");
    if (!dir.length)
        dir = [@"~/Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/com.gholts.keepass" stringByExpandingTildeInPath];
    while (dir.length > 1 && ([dir hasSuffix:@"/"] || [dir hasSuffix:@"/."])) dir = [dir substringToIndex:dir.length - ([dir hasSuffix:@"/"] ? 1 : 2)];
    return dir;
}

static NSString *indexPath(void) { return [cacheDirectory() stringByAppendingPathComponent:@"index.json"]; }

static NSString *identity(NSString *path) {
    struct stat st;
    if (stat(path.fileSystemRepresentation, &st)) return nil;
    return [NSString stringWithFormat:@"%@|%llu|%llu|%lld|%ld.%09ld", path, (unsigned long long)st.st_dev,
                                      (unsigned long long)st.st_ino, (long long)st.st_size, (long)st.st_mtimespec.tv_sec,
                                      (long)st.st_mtimespec.tv_nsec];
}

static NSString *cacheKey(NSString **error) {
    NSString *db = configPath(@"database_path"), *keyFile = configPath(@"keyfile_path");
    if (!db.length) {
        fail(error, @"Choose a database in Workflow Configuration.");
        return nil;
    }
    NSString *dbID = identity(db);
    if (!dbID) {
        fail(error, @"The database file doesn't exist.");
        return nil;
    }
    NSString *keyID = @"";
    if (keyFile.length && !(keyID = identity(keyFile))) {
        fail(error, @"The key file doesn't exist.");
        return nil;
    }
    return [NSString stringWithFormat:@"4|%@|%@", dbID, keyID];
}

static void removeIndex(void) {
    NSString *dir = cacheDirectory();
    int fd = open(dir.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return;
    unlinkat(fd, "index.json", 0);
    int scan = dup(fd);
    DIR *d = scan < 0 ? NULL : fdopendir(scan);
    if (!d && scan >= 0) close(scan);
    struct dirent *item;
    while (d && (item = readdir(d)))
        if (!strncmp(item->d_name, ".index.", 7)) unlinkat(fd, item->d_name, 0);
    if (d) closedir(d);
    close(fd);
}

static BOOL hasValue(KPEntry *e, NSString *key) { return [e.strings lengthOf:key] > 0; }

NSDictionary *indexEntry(KPEntry *e) {
    NSMutableArray *hidden = [NSMutableArray array];
    NSMutableDictionary *entry = [NSMutableDictionary dictionary];
    for (NSArray *pair in @[@[@"title", @"Title"], @[@"username", @"UserName"], @[@"url", @"URL"]]) {
        BOOL secret = isSecretKey(e, pair[1]);
        if (secret && hasValue(e, pair[1])) [hidden addObject:pair[0]];
        entry[pair[0]] = secret ? @"" : clip(e.strings[pair[1]] ?: @"", maxIndexedLength);
    }
    NSMutableArray *attributes = [NSMutableArray array];
    for (NSString *name in customKeys(e))
        [attributes addObject:@{@"name": clip(name, 256), @"id": fieldID(name),
                                @"protected": @(isSecretKey(e, name))}];
    NSMutableArray *attachments = [NSMutableArray array];
    for (NSString *name in e.attachmentNames) {
        if (attachments.count >= 256) break;
        [attachments addObject:@{@"name": clip(name, 256), @"id": fieldID(name)}];
    }
    NSMutableArray<KPGroup *> *chain = [NSMutableArray array];
    for (KPGroup *g = e.group; g && !g.path && chain.count <= maxXMLDepth; g = g.parent) [chain addObject:g];
    for (KPGroup *g in chain.reverseObjectEnumerator) {
        NSArray *above = g.parent.path ?: @[];
        g.path = !g.parent || above.count >= 32 ? above : [above arrayByAddingObject:clip(g.name ?: @"", 256)];
    }
    NSArray *group = e.group.path ?: @[];
    [entry addEntriesFromDictionary:@{
        @"uuid": e.uuid,
        @"hidden": hidden,
        @"group": group,
        @"tags": clip(e.tags ?: @"", maxIndexedLength),
        @"password": @(hasValue(e, @"Password")),
        @"notes": @(hasValue(e, @"Notes")),
        @"notesProtected": @(isSecretKey(e, @"Notes")),
        @"totp": @(hasTotp(e.strings)),
        @"attributes": attributes,
        @"attachments": attachments,
    }];
    return entry;
}

static NSArray<NSString *> *indexKeys(void) {
    static NSArray *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = @[@"uuid", @"title", @"username", @"url", @"hidden", @"group", @"tags", @"password", @"notes",
                 @"notesProtected", @"totp", @"attributes", @"attachments"];
    });
    return keys;
}

static BOOL isKind(id value, Class kind) { return [value isKindOfClass:kind]; }

static BOOL isHexID(id value, NSUInteger length) {
    if (!isKind(value, NSString.class) || [value length] != length || length > 64) return NO;
    unichar chars[64];
    [value getCharacters:chars range:NSMakeRange(0, length)];
    for (NSUInteger i = 0; i < length; i++)
        if (!((chars[i] >= '0' && chars[i] <= '9') || (chars[i] >= 'a' && chars[i] <= 'f'))) return NO;
    return YES;
}

static BOOL stringArray(id value) {
    if (!isKind(value, NSArray.class)) return NO;
    for (id item in value)
        if (!isKind(item, NSString.class)) return NO;
    return YES;
}

static BOOL validEntry(id e, NSMutableSet *seen) {
    if (!isKind(e, NSDictionary.class) || [e count] != indexKeys().count) return NO;
    for (NSString *key in indexKeys())
        if (!e[key]) return NO;
    if (!isHexID(e[@"uuid"], 32) || [seen containsObject:e[@"uuid"]]) return NO;
    [seen addObject:e[@"uuid"]];
    for (NSString *key in @[@"title", @"username", @"url", @"tags"])
        if (!isKind(e[key], NSString.class)) return NO;
    for (NSString *key in @[@"password", @"notes", @"notesProtected", @"totp"])
        if (!isKind(e[key], NSNumber.class)) return NO;
    if (!stringArray(e[@"group"]) || !stringArray(e[@"hidden"])) return NO;
    for (NSString *name in e[@"hidden"])
        if (!([name isEqualToString:@"title"] || [name isEqualToString:@"username"] || [name isEqualToString:@"url"])) return NO;
    if (!isKind(e[@"attributes"], NSArray.class) || !isKind(e[@"attachments"], NSArray.class)) return NO;
    for (id a in e[@"attributes"])
        if (!isKind(a, NSDictionary.class) || [a count] != 3 || !isKind(a[@"name"], NSString.class) ||
            !isHexID(a[@"id"], 64) || !isKind(a[@"protected"], NSNumber.class))
            return NO;
    for (id a in e[@"attachments"])
        if (!isKind(a, NSDictionary.class) || [a count] != 2 || !isKind(a[@"name"], NSString.class) || !isHexID(a[@"id"], 64))
            return NO;
    return YES;
}

static BOOL validEntries(id entries) {
    if (!isKind(entries, NSArray.class)) return NO;
    NSMutableSet *seen = keyedSet();
    for (id e in entries)
        if (!validEntry(e, seen)) return NO;
    return YES;
}

static NSUInteger indexCost(NSDictionary *e) {
    NSUInteger cost = 192 + [e[@"title"] length] + [e[@"username"] length] + [e[@"url"] length] + [e[@"tags"] length];
    for (NSString *name in e[@"group"]) cost += name.length + 4;
    for (NSDictionary *a in e[@"attributes"]) cost += [a[@"name"] length] + 110;
    for (NSDictionary *a in e[@"attachments"]) cost += [a[@"name"] length] + 90;
    return cost;
}

static NSArray<NSDictionary *> *buildIndex(KPDatabase *db, NSString **error) {
    NSMutableArray *entries = [NSMutableArray array];
    NSUInteger budget = 0;
    for (KPEntry *e in db.entries) {
        if (e.recycled) continue;
        NSDictionary *entry = indexEntry(e);
        budget += indexCost(entry);
        if (budget > maxCacheSize) {
            fail(error, msgTooLarge);
            return nil;
        }
        [entries addObject:entry];
    }
    if (db.failed) {
        fail(error, msgCorrupt);
        return nil;
    }
    [entries sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult r = [a[@"title"] localizedStandardCompare:b[@"title"]];
        return r != NSOrderedSame ? r : [[a[@"group"] componentsJoinedByString:@"/"] localizedStandardCompare:[b[@"group"] componentsJoinedByString:@"/"]];
    }];
    return entries;
}

static BOOL ensureDirectory(NSString *dir) {
    if (mkdir(dir.fileSystemRepresentation, 0700) && errno != EEXIST) {
        [NSFileManager.defaultManager createDirectoryAtPath:dir
                                withIntermediateDirectories:YES
                                                 attributes:@{NSFilePosixPermissions: @0700}
                                                      error:nil];
    }
    struct stat st;
    return !lstat(dir.fileSystemRepresentation, &st) && S_ISDIR(st.st_mode) && st.st_uid == getuid();
}

static NSDictionary *readCache(NSString *key) {
    int dir = open(cacheDirectory().fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    struct stat st;
    int fd = dir >= 0 && !fstat(dir, &st) && st.st_uid == getuid() ? openat(dir, "index.json", O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) : -1;
    if (dir >= 0) close(dir);
    if (fd < 0) return nil;
    Buffer b = {0};
    BOOL ok = !fstat(fd, &st) && S_ISREG(st.st_mode) && st.st_uid == getuid() && !(st.st_mode & 077) && st.st_size > 0 &&
              (uint64_t)st.st_size <= maxCacheSize && readAll(fd, &b, maxCacheSize);
    close(fd);
    NSDictionary *cache = nil;
    if (ok && b.n) {
        cache = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytesNoCopy:b.p length:b.n freeWhenDone:NO]
                                                options:0
                                                  error:nil];
        if (!isKind(cache, NSDictionary.class) || cache.count != 3 || !isKind(cache[@"key"], NSString.class) ||
            ![cache[@"key"] isEqualToString:key] || !isKind(cache[@"emptyPassword"], NSNumber.class) ||
            !validEntries(cache[@"entries"]))
            cache = nil;
    }
    bufferFree(&b);
    return cache;
}

static BOOL writeCache(NSString *key, BOOL emptyPassword, NSArray *entries) {
    NSString *dir = cacheDirectory();
    if (!ensureDirectory(dir)) return YES;
    removeIndex();
    if (!validEntries(entries)) return YES;
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"key": key, @"emptyPassword": @(emptyPassword), @"entries": entries}
                                                   options:0
                                                     error:nil];
    if (!data.length) return YES;
    if (data.length > maxCacheSize) return NO;
    NSString *tmp = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@".index.%@", NSUUID.UUID.UUIDString]];
    sigset_t block, previous;
    sigemptyset(&block);
    sigaddset(&block, SIGTERM);
    sigaddset(&block, SIGINT);
    sigaddset(&block, SIGHUP);
    sigprocmask(SIG_BLOCK, &block, &previous);
    int fd = open(tmp.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd >= 0) {
        const uint8_t *p = data.bytes;
        size_t left = data.length;
        BOOL ok = YES;
        while (left && ok) {
            ssize_t wrote = write(fd, p, left);
            if (wrote < 0 && errno == EINTR) continue;
            if (wrote <= 0) ok = NO;
            else {
                p += wrote;
                left -= (size_t)wrote;
            }
        }
        ok = !fsync(fd) && ok;
        ok = !close(fd) && ok;
        if (!ok || rename(tmp.fileSystemRepresentation, indexPath().fileSystemRepresentation)) unlink(tmp.fileSystemRepresentation);
    }
    sigprocmask(SIG_SETMASK, &previous, NULL);
    return YES;
}

static KPDatabase *unlockWith(BOOL preferEmpty, NSString **error) {
    NSString *db = configPath(@"database_path");
    if (!db.length) {
        removeIndex();
        fail(error, @"Choose a database in Workflow Configuration.");
        return nil;
    }
    NSString *failure = nil;
    KPDatabase *result = openDatabase(db, nil, configPath(@"keyfile_path"), preferEmpty, &failure);
    if (!result) {
        removeIndex();
        fail(error, failure);
    }
    return result;
}

static KPDatabase *unlock(NSString **error) {
    BOOL preferEmpty = NO;
    if (configPath(@"keyfile_path").length) {
        NSString *key = cacheKey(NULL);
        preferEmpty = key && [readCache(key)[@"emptyPassword"] boolValue];
    }
    return unlockWith(preferEmpty, error);
}

NSArray<NSDictionary *> *loadIndex(NSString **error) {
    NSString *key = cacheKey(error);
    if (!key) {
        removeIndex();
        return nil;
    }
    NSDictionary *cache = readCache(key);
    if (cache) return cache[@"entries"];
    removeIndex();
    KPDatabase *db = unlockWith(NO, error);
    if (!db) return nil;
    NSArray *entries = buildIndex(db, error);
    if (!entries || !writeCache(key, db.emptyPassword, entries)) {
        removeIndex();
        fail(error, db.failed ? msgCorrupt : msgTooLarge);
        return nil;
    }
    return entries;
}

NSDictionary *findIndexed(NSString *uuid, NSString **error) {
    NSArray *entries = loadIndex(error);
    if (!entries) return nil;
    for (NSDictionary *entry in entries)
        if ([entry[@"uuid"] isEqual:uuid]) return entry;
    fail(error, @"This entry no longer exists.");
    return nil;
}

KPEntry *findEntry(KPDatabase **dbOut, NSString *uuid, NSString **error) {
    KPDatabase *db = unlock(error);
    if (!db) return nil;
    KPEntry *entry = db.byUUID[uuid];
    if (!entry || entry.recycled) {
        fail(error, @"This entry no longer exists.");
        return nil;
    }
    *dbOut = db;
    return entry;
}
