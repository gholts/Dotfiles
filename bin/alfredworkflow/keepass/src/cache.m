@import CommonCrypto;
@import Foundation;
#include <dirent.h>
#include <fcntl.h>
#include <sys/acl.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>
#include <uuid/uuid.h>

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

static BOOL privateFile(int fd, struct stat *st) {
    return fd >= 0 && !fstat(fd, st) && S_ISREG(st->st_mode) && st->st_uid == getuid() && st->st_nlink == 1 &&
           !(st->st_mode & 07177) && withoutACL(fd);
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
    blockSignals(&in->signals);
    if (!flock(in->root, LOCK_EX | LOCK_NB)) return YES;
    sigprocmask(SIG_SETMASK, &in->signals, NULL);
    return NO;
}

static void unlockCache(KPInputs *in) {
    flock(in->root, LOCK_UN);
    sigprocmask(SIG_SETMASK, &in->signals, NULL);
}

static BOOL isFile(KPInputs *in, const char *name, const struct stat *seen) {
    struct stat st;
    return !fstatat(in->slot, name, &st, AT_SYMLINK_NOFOLLOW) && S_ISREG(st.st_mode) && st.st_nlink == 1 && sameFile(&st, seen);
}

static BOOL replaceable(KPInputs *in, const char *name, const struct stat *seen) {
    struct stat st;
    return stable(in) && !fstatat(in->slot, name, &st, AT_SYMLINK_NOFOLLOW) && S_ISREG(st.st_mode) && st.st_nlink == 1 &&
           st.st_uid == getuid() && sameFile(&st, seen) && !sameFile(&st, &in->stats[0]) && !sameFile(&st, &in->stats[1]);
}

static void freshName(char name[48]) { snprintf(name, 48, ".tmp.%s", NSUUID.UUID.UUIDString.UTF8String); }

static BOOL isFreshName(const char *name) {
    uuid_t uuid;
    uuid_string_t text;
    if (strncmp(name, ".tmp.", 5) || uuid_parse(name + 5, uuid)) return NO;
    uuid_unparse_upper(uuid, text);
    return !strcmp(name + 5, text);
}

static void discard(KPInputs *in, const char *name, const struct stat *seen) {
    char moved[48];
    freshName(moved);
    if (!replaceable(in, name, seen) || renameatx_np(in->slot, name, in->slot, moved, RENAME_EXCL)) return;
    if (isFile(in, moved, seen)) unlinkat(in->slot, moved, 0);
    else renameatx_np(in->slot, moved, in->slot, name, RENAME_EXCL);
}

static void removeIndex(KPInputs *in) {
    if (!lockCache(in)) return;
    discard(in, "index", &in->index);
    unlockCache(in);
}

static void removeLeftovers(KPInputs *in) {
    int fd = in->slot < 0 ? -1 : openat(in->slot, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    DIR *dir = fd < 0 ? NULL : fdopendir(fd);
    if (!dir) {
        if (fd >= 0) close(fd);
        return;
    }
    BOOL locked = NO;
    struct dirent *item;
    while ((item = readdir(dir))) {
        if (item->d_type != DT_REG || !isFreshName(item->d_name)) continue;
        if (!locked && !(locked = lockCache(in))) break;
        struct stat st;
        uint8_t magic[sizeof indexMagic];
        int file = openat(in->slot, item->d_name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
        if (privateFile(file, &st) && (!st.st_size || (readAt(file, magic, sizeof magic, 0) && !memcmp(magic, indexMagic, sizeof magic))))
            discard(in, item->d_name, &st);
        if (file >= 0) close(file);
    }
    if (locked) unlockCache(in);
    closedir(dir);
}

static BOOL hasValue(KPEntry *e, NSString *key) { return [e.strings lengthOf:key] > 0; }

NSMutableDictionary *indexEntry(KPEntry *e) {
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

static BOOL validNames(id list) {
    if (!isKind(list, NSArray.class) || [list count] > 256) return NO;
    for (id a in list)
        if (!isKind(a, NSDictionary.class) || [a count] != 2 || !isText(a[@"name"], 256) || !isHexID(a[@"id"], 64)) return NO;
    return YES;
}

static BOOL validEntry(id e, NSMutableSet *seen) {
    if (!isKind(e, NSDictionary.class) || [e count] != 12) return NO;
    for (NSString *key in @[@"title", @"username", @"tags", @"host"])
        if (!isText(e[key], maxIndexedLength)) return NO;
    for (NSString *key in @[@"password", @"notes", @"hasUrl"])
        if (!isFlag(e[key])) return NO;
    if (!isHexID(e[@"uuid"], 32) || [seen containsObject:e[@"uuid"]]) return NO;
    [seen addObject:e[@"uuid"]];
    if (!isKind(e[@"group"], NSArray.class) || [e[@"group"] count] > 32 || !isKind(e[@"hidden"], NSArray.class) || [e[@"hidden"] count] > 3)
        return NO;
    for (id name in e[@"group"])
        if (!isText(name, 256)) return NO;
    for (id name in e[@"hidden"]) {
        if (!isKind(name, NSString.class) || ![@[@"title", @"username", @"url"] containsObject:name]) return NO;
        if ([e[[name isEqualToString:@"url"] ? @"host" : name] length]) return NO;
    }
    if ([e[@"host"] length] && e[@"hasUrl"] != (id)kCFBooleanTrue) return NO;
    return validNames(e[@"attributes"]) && validNames(e[@"attachments"]);
}

static BOOL validEntries(id entries) {
    if (!isKind(entries, NSArray.class) || [entries count] > maxEntries) return NO;
    NSMutableSet *seen = keyedSet();
    for (id e in entries)
        if (!validEntry(e, seen)) return NO;
    return YES;
}

static NSUInteger indexCost(NSDictionary *e) {
    NSUInteger cost = 192 + [e[@"title"] length] + [e[@"username"] length] + [e[@"host"] length] + [e[@"tags"] length];
    for (NSString *name in e[@"group"]) cost += name.length + 4;
    for (NSDictionary *a in e[@"attributes"]) cost += [a[@"name"] length] + 90;
    for (NSDictionary *a in e[@"attachments"]) cost += [a[@"name"] length] + 90;
    return cost;
}

static NSUInteger dropDetails(NSArray<NSMutableDictionary *> *entries) {
    NSUInteger cost = 0;
    for (NSMutableDictionary *e in entries) {
        e[@"attributes"] = e[@"attachments"] = @[];
        cost += indexCost(e);
    }
    return cost;
}

static NSArray<NSMutableDictionary *> *buildIndex(KPDatabase *db, NSString **error) {
    NSMutableArray *entries = [NSMutableArray array];
    NSUInteger budget = 0;
    BOOL detailed = YES;
    for (KPEntry *e in db.entries) {
        if (e.recycled) continue;
        @autoreleasepool {
            NSMutableDictionary *entry = indexEntry(e);
            budget += detailed ? indexCost(entry) : dropDetails(@[entry]);
            [entries addObject:entry];
            if (detailed && budget > maxCacheSize) {
                detailed = NO;
                budget = dropDetails(entries);
            }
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
        int64_t values[7] = {st->st_dev, (int64_t)st->st_ino, st->st_size, st->st_mtimespec.tv_sec, st->st_mtimespec.tv_nsec,
                             st->st_ctimespec.tv_sec, st->st_ctimespec.tv_nsec};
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
    BOOL found = privateFile(fd, &st) && (uint64_t)st.st_size >= indexOverhead && (uint64_t)st.st_size <= maxCacheSize &&
                 readAll(fd, b, maxCacheSize) && b->n == (size_t)st.st_size && !memcmp(b->p, indexMagic, sizeof indexMagic);
    if (fd >= 0) close(fd);
    BOOL ok = found && in->hasHeader && indexCrypt(in, b, whole ? b->n - 84 : 1, NO);
    in->index = st;
    in->stale = found && !ok;
    return ok && b->p[52] <= 1 && (!whole || (b->n > indexOverhead + 1 && b->p[53] == '[' && b->p[54]));
}

static BOOL writeIndex(KPInputs *in, BOOL emptyPassword, NSArray *entries) {
    if (in->slot < 0 || !in->hasHeader || !validEntries(entries)) return YES;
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
    freshName(name);
    if (lockCache(in)) {
        struct stat made, st;
        uint8_t magic[sizeof indexMagic];
        int old = openat(in->slot, "index", O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC), code = errno;
        BOOL absent = old < 0 && code == ENOENT;
        BOOL ok = stable(in) && (absent || (privateFile(old, &st) && readAt(old, magic, sizeof magic, 0) &&
                                            !memcmp(magic, indexMagic, sizeof magic)));
        int fd = ok ? openat(in->slot, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600) : -1;
        if (fd >= 0 && !fstat(fd, &made)) {
            ok = writeAll(fd, b.p, b.n) && !fsync(fd) && replaceable(in, name, &made) && (absent || replaceable(in, "index", &st)) &&
                 !renameatx_np(in->slot, name, in->slot, "index", absent ? RENAME_EXCL : RENAME_SWAP);
            BOOL swapped = ok && !absent && isFile(in, name, &st);
            if (ok && !absent && !swapped) renameatx_np(in->slot, name, in->slot, "index", RENAME_SWAP);
            if (isFile(in, name, swapped ? &st : &made)) unlinkat(in->slot, name, 0);
        }
        if (fd >= 0) close(fd);
        if (old >= 0) close(old);
        unlockCache(in);
    }
    bufferFree(&b);
    return YES;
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
    return in;
}

static KPDatabase *unlock(KPInputs *in, BOOL preferEmpty, NSString **error) {
    KPDatabase *db = openDatabase(in->fds[0], in->key, preferEmpty, error);
    if (!db && in->stale) removeIndex(in);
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
            if (!validEntries(entries)) entries = nil;
        }
        bufferFree(&b);
        if (!entries) {
            KPDatabase *db = unlock(in, NO, &failure);
            NSArray *built = db ? buildIndex(db, &failure) : nil;
            if (built && !writeIndex(in, db.emptyPassword, built)) {
                dropDetails(built);
                writeIndex(in, db.emptyPassword, built);
            }
            entries = built;
        }
        removeLeftovers(in);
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
