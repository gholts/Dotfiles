@import CommonCrypto;
@import Foundation;
#include <dirent.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/acl.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

#include "cache.h"
#include "config.h"
#include "display.h"
#include "fields.h"
#include "kdbx.h"
#include "keyfile.h"

static const uint8_t indexMagic[8] = {'K', 'P', 'I', 'X', 5, 0, 0, 0};
static const size_t indexOverhead = 85;

@interface KPInputs : NSObject {
@public
    int fds[2], root, slot;
    struct stat stats[2], index;
    NSString *paths[2];
    uint8_t key[32], header[32];
    BOOL hasHeader, stale;
    sigset_t signals;
}
@end

@implementation KPInputs

- (instancetype)init {
    if ((self = [super init])) fds[0] = fds[1] = root = slot = -1;
    return self;
}

- (void)dealloc {
    for (int i = 0; i < 2; i++)
        if (fds[i] >= 0) close(fds[i]);
    if (root >= 0) close(root);
    if (slot >= 0) close(slot);
    wipe(key, sizeof key);
}

@end

static BOOL sameFile(const struct stat *a, const struct stat *b) { return a->st_dev == b->st_dev && a->st_ino == b->st_ino; }

static BOOL unchanged(const struct stat *a, const struct stat *b) {
    return sameFile(a, b) && a->st_size == b->st_size && a->st_mtimespec.tv_sec == b->st_mtimespec.tv_sec &&
           a->st_mtimespec.tv_nsec == b->st_mtimespec.tv_nsec && a->st_ctimespec.tv_sec == b->st_ctimespec.tv_sec &&
           a->st_ctimespec.tv_nsec == b->st_ctimespec.tv_nsec;
}

static BOOL stable(KPInputs *in) {
    for (int i = 0; i < 2; i++) {
        struct stat open, named;
        if (fstat(in->fds[i], &open) || stat(in->paths[i].fileSystemRepresentation, &named) || !unchanged(&open, &in->stats[i]) ||
            !unchanged(&named, &in->stats[i]))
            return NO;
    }
    return YES;
}

static BOOL withoutACL(int fd) {
    errno = 0;
    acl_t acl = acl_get_fd_np(fd, ACL_TYPE_EXTENDED);
    if (acl) acl_free(acl);
    return !acl && errno == ENOENT;
}

static BOOL privateFile(int fd, struct stat *st, mode_t mode) {
    return fd >= 0 && !fstat(fd, st) && S_ISREG(st->st_mode) && st->st_uid == getuid() && st->st_nlink == 1 &&
           !(st->st_mode & 07777 & ~mode) && withoutACL(fd);
}

static BOOL ownedDirectory(int fd, struct stat *st, mode_t forbidden) {
    return fd >= 0 && !fstat(fd, st) && S_ISDIR(st->st_mode) && st->st_uid == getuid() && !(st->st_mode & forbidden) && withoutACL(fd);
}

static int openDirectory(int parent, NSString *name, BOOL create) {
    const char *part = name.fileSystemRepresentation;
    int flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC;
    int fd = openat(parent, part, flags);
    if (fd < 0 && errno == ENOENT && create && (!mkdirat(parent, part, 0700) || errno == EEXIST)) fd = openat(parent, part, flags);
    return fd;
}

static BOOL insideCache(KPInputs *in, const struct stat *root) {
    for (int i = 0; i < 2; i++) {
        char resolved[PATH_MAX];
        NSString *path = in->paths[i];
        if (!realpath(path.fileSystemRepresentation, resolved)) return YES;
        if (!path.isAbsolutePath) path = [NSFileManager.defaultManager.currentDirectoryPath stringByAppendingPathComponent:path];
        NSString *real = [NSFileManager.defaultManager stringWithFileSystemRepresentation:resolved length:strlen(resolved)];
        if (!path || !real) return YES;
        for (NSString *dir in @[path, real]) {
            NSString *parent = dir;
            do {
                struct stat st;
                parent = parent.stringByDeletingLastPathComponent;
                if (!parent.length || stat(parent.fileSystemRepresentation, &st) || sameFile(&st, root)) return YES;
            } while (parent.length > 1);
        }
    }
    return NO;
}

static void openCache(KPInputs *in) {
    NSArray<NSString *> *parts = [env(@"alfred_workflow_cache") componentsSeparatedByString:@"/"];
    if (parts.count < 2 || parts[0].length || ![parts.lastObject isEqualToString:@"com.gholts.keepass"]) return;
    int fd = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    for (NSUInteger i = 1; i < parts.count && fd >= 0; i++) {
        NSString *part = parts[i];
        int next = !part.length || [part isEqualToString:@"."] || [part isEqualToString:@".."] ? -1 : openDirectory(fd, part, i + 1 == parts.count);
        close(fd);
        fd = next;
    }
    struct stat st;
    if (!ownedDirectory(fd, &st, 022) || insideCache(in, &st)) {
        if (fd >= 0) close(fd);
        return;
    }
    in->root = fd;
    int slot = openDirectory(fd, @"search-v5", YES);
    if (ownedDirectory(slot, &st, 077)) in->slot = slot;
    else if (slot >= 0) close(slot);
}

static BOOL lockCache(KPInputs *in) {
    if (in->root < 0) return NO;
    sigset_t block;
    sigemptyset(&block);
    sigaddset(&block, SIGTERM);
    sigaddset(&block, SIGINT);
    sigaddset(&block, SIGHUP);
    sigprocmask(SIG_BLOCK, &block, &in->signals);
    if (!flock(in->root, LOCK_EX | LOCK_NB)) return YES;
    sigprocmask(SIG_SETMASK, &in->signals, NULL);
    return NO;
}

static void unlockCache(KPInputs *in) {
    flock(in->root, LOCK_UN);
    sigprocmask(SIG_SETMASK, &in->signals, NULL);
}

static BOOL replaceable(KPInputs *in, int dir, const char *name, const struct stat *seen) {
    struct stat st;
    return stable(in) && !fstatat(dir, name, &st, AT_SYMLINK_NOFOLLOW) && S_ISREG(st.st_mode) && st.st_nlink == 1 &&
           st.st_uid == getuid() && (!seen || sameFile(&st, seen)) && !sameFile(&st, &in->stats[0]) && !sameFile(&st, &in->stats[1]);
}

static BOOL isFile(int dir, const char *name, const struct stat *seen) {
    struct stat st;
    return !fstatat(dir, name, &st, AT_SYMLINK_NOFOLLOW) && S_ISREG(st.st_mode) && st.st_nlink == 1 && sameFile(&st, seen);
}

static void freshName(char name[48], const char *prefix) { snprintf(name, 48, "%s%s", prefix, NSUUID.UUID.UUIDString.UTF8String); }

static void removeFile(KPInputs *in, int dir, const char *name, const struct stat *seen) {
    if (!lockCache(in)) return;
    char moved[48];
    freshName(moved, dir == in->root ? ".index." : ".tmp.");
    if (replaceable(in, dir, name, seen) && !renameatx_np(dir, name, dir, moved, RENAME_EXCL)) {
        if (isFile(dir, moved, seen)) unlinkat(dir, moved, 0);
        else renameatx_np(dir, moved, dir, name, RENAME_EXCL);
    }
    unlockCache(in);
}

static BOOL hasValue(KPEntry *e, NSString *key) { return [e.strings lengthOf:key] > 0; }

NSDictionary *indexEntry(KPEntry *e) {
    NSMutableArray *hidden = [NSMutableArray array];
    NSMutableDictionary *entry = [NSMutableDictionary dictionary];
    for (NSArray *pair in @[@[@"title", @"Title", @"title"], @[@"username", @"UserName", @"username"], @[@"host", @"URL", @"url"]]) {
        BOOL secret = isSecretKey(e, pair[1]);
        if (secret && hasValue(e, pair[1])) [hidden addObject:pair[2]];
        NSString *value = secret ? @"" : e.strings[pair[1]] ?: @"";
        entry[pair[0]] = clip([pair[2] isEqualToString:@"url"] ? hostOf(value) : value, maxIndexedLength);
    }
    NSMutableArray *attributes = [NSMutableArray array];
    for (NSString *name in customKeys(e)) [attributes addObject:@{@"name": clip(name, 256), @"id": fieldID(name)}];
    NSMutableArray *attachments = [NSMutableArray array];
    for (NSString *name in e.attachmentNames) {
        if (attachments.count >= 256) break;
        [attachments addObject:@{@"name": safeFilename(name), @"id": fieldID(name)}];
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
        @"hasUrl": @(hasValue(e, @"URL")),
        @"attributes": attributes,
        @"attachments": attachments,
    }];
    return entry;
}

static BOOL isKind(id value, Class kind) { return [value isKindOfClass:kind]; }

static BOOL isText(id value, NSUInteger limit) { return isKind(value, NSString.class) && [value length] <= limit; }

static BOOL isFlag(id value) { return value == (id)kCFBooleanTrue || value == (id)kCFBooleanFalse; }

static BOOL isHexID(id value, NSUInteger length) {
    if (!isKind(value, NSString.class) || [value length] != length || length > 64) return NO;
    unichar chars[64];
    [value getCharacters:chars range:NSMakeRange(0, length)];
    for (NSUInteger i = 0; i < length; i++)
        if (!((chars[i] >= '0' && chars[i] <= '9') || (chars[i] >= 'a' && chars[i] <= 'f'))) return NO;
    return YES;
}

static BOOL validNames(id list, NSUInteger keys) {
    if (!isKind(list, NSArray.class) || [list count] > 256) return NO;
    for (id a in list)
        if (!isKind(a, NSDictionary.class) || [a count] != keys || !isText(a[@"name"], 256) || !isHexID(a[@"id"], 64) ||
            (keys == 3 && !isFlag(a[@"protected"])))
            return NO;
    return YES;
}

static BOOL validEntry(id e, NSMutableSet *seen, BOOL legacy) {
    NSString *address = legacy ? @"url" : @"host";
    NSArray *texts = @[@"title", @"username", @"tags", address];
    NSArray *flags = legacy ? @[@"password", @"notes", @"notesProtected", @"totp"] : @[@"password", @"notes", @"hasUrl"];
    if (!isKind(e, NSDictionary.class) || [e count] != texts.count + flags.count + 5) return NO;
    for (NSString *key in texts)
        if (!isText(e[key], maxIndexedLength)) return NO;
    for (NSString *key in flags)
        if (!isFlag(e[key])) return NO;
    if (!isHexID(e[@"uuid"], 32) || [seen containsObject:e[@"uuid"]]) return NO;
    [seen addObject:e[@"uuid"]];
    if (!isKind(e[@"group"], NSArray.class) || [e[@"group"] count] > 32 || !isKind(e[@"hidden"], NSArray.class) || [e[@"hidden"] count] > 3)
        return NO;
    for (id name in e[@"group"])
        if (!isText(name, 256)) return NO;
    for (id name in e[@"hidden"]) {
        if (!isKind(name, NSString.class) || ![@[@"title", @"username", @"url"] containsObject:name]) return NO;
        if ([e[[name isEqualToString:@"url"] ? address : name] length]) return NO;
    }
    if (!legacy && [e[@"host"] length] && e[@"hasUrl"] != (id)kCFBooleanTrue) return NO;
    return validNames(e[@"attributes"], legacy ? 3 : 2) && validNames(e[@"attachments"], 2);
}

static BOOL validEntries(id entries, BOOL legacy) {
    if (!isKind(entries, NSArray.class) || [entries count] > maxEntries) return NO;
    NSMutableSet *seen = keyedSet();
    for (id e in entries)
        if (!validEntry(e, seen, legacy)) return NO;
    return YES;
}

static NSUInteger indexCost(NSDictionary *e) {
    NSUInteger cost = 192 + [e[@"title"] length] + [e[@"username"] length] + [e[@"host"] length] + [e[@"tags"] length];
    for (NSString *name in e[@"group"]) cost += name.length + 4;
    for (NSDictionary *a in e[@"attributes"]) cost += [a[@"name"] length] + 90;
    for (NSDictionary *a in e[@"attachments"]) cost += [a[@"name"] length] + 90;
    return cost;
}

static NSArray<NSDictionary *> *buildIndex(KPDatabase *db, NSString **error) {
    NSMutableArray *entries = [NSMutableArray array];
    NSUInteger budget = 0;
    for (KPEntry *e in db.entries) {
        if (e.recycled) continue;
        @autoreleasepool {
            NSDictionary *entry = indexEntry(e);
            budget += indexCost(entry);
            if (budget <= maxCacheSize) [entries addObject:entry];
        }
        if (budget > maxCacheSize) {
            fail(error, msgTooLarge);
            return nil;
        }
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

static void indexKeys(KPInputs *in, const uint8_t salt[32], uint8_t enc[32], uint8_t mac[32]) {
    static const char encLabel[] = "com.gholts.keepass.index.v5.enc\x01", macLabel[] = "com.gholts.keepass.index.v5.mac\x01";
    uint8_t material[64], prk[32];
    memcpy(material, in->key, 32);
    memcpy(material + 32, in->header, 32);
    CCHmac(kCCHmacAlgSHA256, salt, 32, material, sizeof material, prk);
    CCHmac(kCCHmacAlgSHA256, prk, sizeof prk, encLabel, sizeof encLabel - 1, enc);
    CCHmac(kCCHmacAlgSHA256, prk, sizeof prk, macLabel, sizeof macLabel - 1, mac);
    wipe(material, sizeof material);
    wipe(prk, sizeof prk);
}

static void indexTag(KPInputs *in, const uint8_t mac[32], const uint8_t *file, size_t n, uint8_t tag[32]) {
    NSMutableData *associated = [NSMutableData data];
    uint8_t field[8];
    for (int i = 0; i < 2; i++) {
        NSData *path = [in->paths[i] dataUsingEncoding:NSUTF8StringEncoding];
        const struct stat *st = &in->stats[i];
        int64_t values[7] = {st->st_dev,
                             (int64_t)st->st_ino,
                             st->st_size,
                             st->st_mtimespec.tv_sec,
                             st->st_mtimespec.tv_nsec,
                             st->st_ctimespec.tv_sec,
                             st->st_ctimespec.tv_nsec};
        put32(field, (uint32_t)path.length);
        [associated appendBytes:field length:4];
        [associated appendData:path];
        for (int k = 0; k < 7; k++) {
            put64(field, (uint64_t)values[k]);
            [associated appendBytes:field length:8];
        }
    }
    put32(field, (uint32_t)associated.length);
    CCHmacContext hmac;
    CCHmacInit(&hmac, kCCHmacAlgSHA256, mac, 32);
    CCHmacUpdate(&hmac, file, 52);
    CCHmacUpdate(&hmac, field, 4);
    CCHmacUpdate(&hmac, associated.bytes, associated.length);
    CCHmacUpdate(&hmac, file + 52, n - 52);
    CCHmacFinal(&hmac, tag);
    wipe(&hmac, sizeof hmac);
}

static BOOL indexCrypt(KPInputs *in, Buffer *b, size_t length, BOOL sealing) {
    uint8_t enc[32], mac[32], tag[32], *stored = b->p + b->n - 32;
    Stream s;
    indexKeys(in, b->p + 8, enc, mac);
    chachaInit(&s, enc, b->p + 40, 0);
    if (sealing) streamXor(&s, b->p + 52, length);
    indexTag(in, mac, b->p, b->n - 32, tag);
    BOOL ok = sealing || macEqual(tag, stored, 32);
    if (sealing) memcpy(stored, tag, 32);
    else if (ok) streamXor(&s, b->p + 52, length);
    wipe(&s, sizeof s);
    wipe(enc, sizeof enc);
    wipe(mac, sizeof mac);
    return ok;
}

static BOOL readIndex(KPInputs *in, Buffer *b, BOOL whole) {
    if (in->slot < 0) return NO;
    int fd = openat(in->slot, "index", O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    struct stat st = {0};
    BOOL found = privateFile(fd, &st, 0600) && (uint64_t)st.st_size >= indexOverhead && (uint64_t)st.st_size <= maxCacheSize &&
                 readAll(fd, b, maxCacheSize) && b->n == (size_t)st.st_size && !memcmp(b->p, indexMagic, sizeof indexMagic);
    if (fd >= 0) close(fd);
    BOOL ok = found && in->hasHeader && indexCrypt(in, b, whole ? b->n - 84 : 1, NO);
    in->index = st;
    in->stale = found && !ok;
    return ok && b->p[52] <= 1 && (!whole || (b->n > indexOverhead + 1 && b->p[53] == '[' && b->p[54]));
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

static BOOL writeIndex(KPInputs *in, BOOL emptyPassword, NSArray *entries) {
    if (in->slot < 0 || !in->hasHeader || !validEntries(entries, NO)) return YES;
    Buffer b = {0};
    @autoreleasepool {
        NSData *json = [NSJSONSerialization dataWithJSONObject:entries options:0 error:nil];
        if (json.length > maxCacheSize - indexOverhead) return NO;
        if (!json.length || !bufferReserve(&b, json.length + indexOverhead, maxCacheSize)) return YES;
        b.n = json.length + indexOverhead;
        memcpy(b.p, indexMagic, sizeof indexMagic);
        arc4random_buf(b.p + 8, 44);
        b.p[52] = emptyPassword;
        memcpy(b.p + 53, json.bytes, json.length);
    }
    indexCrypt(in, &b, b.n - 84, YES);
    char name[48];
    freshName(name, ".tmp.");
    if (lockCache(in)) {
        struct stat made, st;
        uint8_t magic[sizeof indexMagic];
        int old = openat(in->slot, "index", O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC), code = errno;
        BOOL absent = old < 0 && code == ENOENT;
        BOOL ok = stable(in) && (absent || (privateFile(old, &st, 0600) && readAt(old, magic, sizeof magic, 0) &&
                                            !memcmp(magic, indexMagic, sizeof magic)));
        int fd = ok ? openat(in->slot, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600) : -1;
        if (fd >= 0 && !fstat(fd, &made)) {
            ok = writeAll(fd, b.p, b.n) && !fsync(fd) && replaceable(in, in->slot, name, &made) &&
                 (absent || replaceable(in, in->slot, "index", &st)) &&
                 !renameatx_np(in->slot, name, in->slot, "index", absent ? RENAME_EXCL : RENAME_SWAP);
            BOOL swapped = ok && !absent && isFile(in->slot, name, &st);
            if (ok && !absent && !swapped) renameatx_np(in->slot, name, in->slot, "index", RENAME_SWAP);
            if (isFile(in->slot, name, swapped ? &st : &made)) unlinkat(in->slot, name, 0);
        }
        if (fd >= 0) close(fd);
        if (old >= 0) close(old);
        unlockCache(in);
    }
    bufferFree(&b);
    return YES;
}

static BOOL legacyIndex(int dir, const char *name, struct stat *st) {
    int fd = openat(dir, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    Buffer b = {0};
    struct stat after;
    BOOL ok = privateFile(fd, st, 0700) && st->st_size > 0 && (uint64_t)st->st_size <= maxCacheSize && readAll(fd, &b, maxCacheSize) &&
              b.n == (size_t)st->st_size && !fstat(fd, &after) && unchanged(st, &after);
    if (fd >= 0) close(fd);
    @autoreleasepool {
        NSDictionary *cache = ok ? [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytesNoCopy:b.p length:b.n freeWhenDone:NO]
                                                                     options:0
                                                                       error:nil]
                                 : nil;
        ok = isKind(cache, NSDictionary.class) && cache.count == 3 && isKind(cache[@"key"], NSString.class) &&
             [cache[@"key"] hasPrefix:@"4|"] && isFlag(cache[@"emptyPassword"]) && validEntries(cache[@"entries"], YES);
    }
    bufferFree(&b);
    return ok;
}

static void retireLegacy(KPInputs *in) {
    if (in->root < 0) return;
    NSMutableArray<NSString *> *names = [NSMutableArray arrayWithObject:@"index.json"];
    int scan = openat(in->root, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    DIR *d = scan < 0 ? NULL : fdopendir(scan);
    if (!d && scan >= 0) close(scan);
    struct dirent *item;
    while (d && (item = readdir(d))) {
        NSString *name = @(item->d_name);
        NSString *uuid = name.length == 43 && [name hasPrefix:@".index."] ? [name substringFromIndex:7] : nil;
        if (uuid && [[[NSUUID alloc] initWithUUIDString:uuid].UUIDString isEqualToString:uuid]) [names addObject:name];
    }
    if (d) closedir(d);
    for (NSString *name in names) {
        struct stat st;
        if (legacyIndex(in->root, name.fileSystemRepresentation, &st)) removeFile(in, in->root, name.fileSystemRepresentation, &st);
    }
}

__attribute__((ns_returns_retained)) static KPInputs *openInputs(NSString **error) {
    KPInputs *in = [KPInputs new];
    NSArray<NSArray<NSString *> *> *messages = @[
        @[@"database_path", @"Choose a database in Workflow Configuration.", @"The database file doesn't exist.",
          @"The database path isn't a file.", @"The database file can't be read."],
        @[@"keyfile_path", @"Choose a key file in Workflow Configuration.", @"The key file doesn't exist.", @"The key file can't be used.",
          @"The key file can't be read."],
    ];
    for (int i = 0; i < 2; i++) {
        NSString *path = in->paths[i] = configPath(messages[i][0]);
        if (!path.length) {
            fail(error, messages[i][1]);
            return nil;
        }
        NSCharacterSet *nul = [NSCharacterSet characterSetWithRange:NSMakeRange(0, 1)];
        int code = ENOENT;
        if ([path rangeOfCharacterFromSet:nul].location == NSNotFound && (in->fds[i] = openRegular(path, &in->stats[i])) < 0) code = errno;
        if (in->fds[i] < 0) {
            fail(error, messages[i][code == ENOENT ? 2 : code == EFTYPE ? 3 : 4]);
            return nil;
        }
    }
    if (!keyFileKey(in->fds[1], &in->stats[1], in->key, error)) return nil;
    in->hasHeader = databaseHeader(in->fds[0], in->header);
    openCache(in);
    retireLegacy(in);
    return in;
}

static KPDatabase *unlock(KPInputs *in, BOOL preferEmpty, NSString **error) {
    KPDatabase *db = openDatabase(in->fds[0], in->key, preferEmpty, error);
    if (!db && in->stale) removeFile(in, in->slot, "index", &in->index);
    return db;
}

NSArray<NSDictionary *> *loadIndex(NSString **error) {
    for (int attempt = 0; attempt < 2; attempt++) {
        NSString *failure = nil;
        KPInputs *in = openInputs(&failure);
        if (!in) {
            fail(error, failure);
            return nil;
        }
        NSArray *entries = nil;
        Buffer b = {0};
        if (readIndex(in, &b, YES)) {
            entries = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytesNoCopy:b.p + 53 length:b.n - indexOverhead freeWhenDone:NO]
                                                      options:0
                                                        error:nil];
            if (!validEntries(entries, NO)) entries = nil;
        }
        bufferFree(&b);
        if (!entries) {
            KPDatabase *db = unlock(in, NO, &failure);
            entries = db ? buildIndex(db, &failure) : nil;
            if (entries && !writeIndex(in, db.emptyPassword, entries)) {
                entries = nil;
                failure = msgTooLarge;
            }
        }
        if (!stable(in)) continue;
        if (!entries) fail(error, failure);
        return entries;
    }
    fail(error, @"The database file can't be read.");
    return nil;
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
    KPDatabase *db = nil;
    NSString *failure = nil;
    for (int attempt = 0; attempt < 2 && !db; attempt++) {
        KPInputs *in = openInputs(&failure);
        if (!in) break;
        Buffer b = {0};
        BOOL preferEmpty = readIndex(in, &b, NO) && b.p[52];
        bufferFree(&b);
        db = unlock(in, preferEmpty, &failure);
        if (stable(in)) break;
        db = nil;
        failure = @"The database file can't be read.";
    }
    if (!db) {
        fail(error, failure);
        return nil;
    }
    KPEntry *entry = db.byUUID[uuid];
    if (!entry || entry.recycled) {
        fail(error, @"This entry no longer exists.");
        return nil;
    }
    *dbOut = db;
    return entry;
}
