@import CommonCrypto;
@import Foundation;
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include "keyfile.h"

@interface KPKeyFileParser : NSObject <NSXMLParserDelegate>
@property(strong) NSMutableArray<NSString *> *stack;
@property(strong) NSMutableString *text;
@property(copy) NSString *root, *version, *hashText;
@property NSUInteger elements, dataCount;
@property BOOL failed;
@end

@implementation KPKeyFileParser

- (void)abort:(NSXMLParser *)parser {
    self.failed = YES;
    [parser abortParsing];
}

- (void)parser:(NSXMLParser *)parser
    didStartElement:(NSString *)name
       namespaceURI:(NSString *)namespaceURI
      qualifiedName:(NSString *)qName
         attributes:(NSDictionary<NSString *, NSString *> *)attributes {
    if (self.failed) return;
    if (!self.stack) self.stack = [NSMutableArray array];
    if (++self.elements > 4096 || self.stack.count >= 8 || attributes.count > 16) {
        [self abort:parser];
        return;
    }
    if (!self.stack.count) self.root = name;
    [self.stack addObject:name];
    NSString *path = [self.stack componentsJoinedByString:@"/"];
    self.text = nil;
    if ([path isEqualToString:@"KeyFile/Meta/Version"]) {
        self.text = [NSMutableString string];
    } else if ([path isEqualToString:@"KeyFile/Key/Data"]) {
        self.dataCount++;
        self.hashText = attributes[@"Hash"] ?: @"";
    }
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string {
    if (self.failed || !self.text) return;
    if (self.text.length + string.length > 1024) [self abort:parser];
    else [self.text appendString:string];
}

- (void)parser:(NSXMLParser *)parser foundCDATA:(NSData *)block {
    if ([[self.stack componentsJoinedByString:@"/"] isEqualToString:@"KeyFile/Key/Data"]) [self abort:parser];
}

- (void)parser:(NSXMLParser *)parser
    didEndElement:(NSString *)name
     namespaceURI:(NSString *)namespaceURI
    qualifiedName:(NSString *)qName {
    if (self.failed) return;
    if ([[self.stack componentsJoinedByString:@"/"] isEqualToString:@"KeyFile/Meta/Version"]) self.version = self.text ?: @"";
    self.text = nil;
    [self.stack removeLastObject];
}

- (void)parser:(NSXMLParser *)parser
    foundInternalEntityDeclarationWithName:(NSString *)name
                                     value:(NSString *)value {
    [self abort:parser];
}

- (void)parser:(NSXMLParser *)parser
    foundExternalEntityDeclarationWithName:(NSString *)name
                                  publicID:(NSString *)publicID
                                  systemID:(NSString *)systemID {
    [self abort:parser];
}

- (NSData *)parser:(NSXMLParser *)parser resolveExternalEntityName:(NSString *)name systemID:(NSString *)systemID {
    [self abort:parser];
    return nil;
}

@end

static BOOL locateKeyData(const uint8_t *p, size_t n, size_t *start, size_t *end, NSUInteger *count) {
    static const char *allowed[4][2] = {{"KeyFile", NULL}, {"Meta", "Key"}, {"Version", "Data"}, {NULL, NULL}};
    NSUInteger path[3] = {0}, depth = 0, seen[2][2] = {{0}}, extra = 0;
    BOOL tail = NO;
    *count = 0;
    size_t i = 0;
    while (i < n) {
        const uint8_t *open = memchr(p + i, '<', n - i);
        if (!open) return YES;
        i = (size_t)(open - p) + 1;
        const char *close = NULL;
        if (n - i >= 8 && !memcmp(p + i, "![CDATA[", 8)) {
            if (depth == 3) return NO;
            close = "]]>";
        } else if (n - i >= 3 && !memcmp(p + i, "!--", 3)) close = "-->";
        else if (i < n && p[i] == '?') close = "?>";
        else if (i < n && p[i] == '!') return NO;
        if (close) {
            const uint8_t *stop = memmem(p + i, n - i, close, strlen(close));
            if (!stop) return NO;
            i = (size_t)(stop - p) + strlen(close);
            continue;
        }
        BOOL closing = i < n && p[i] == '/';
        if (closing) i++;
        size_t nameStart = i;
        while (i < n && !isSpace(p[i]) && p[i] != '/' && p[i] != '>') i++;
        size_t nameLength = i - nameStart;
        uint8_t quote = 0;
        for (i = nameStart; i < n; i++) {
            if (quote) {
                if (p[i] == quote) quote = 0;
            } else if (p[i] == '"' || p[i] == '\'') {
                quote = p[i];
            } else if (p[i] == '>') {
                break;
            } else if (p[i] == ':' || (n - i >= 5 && !memcmp(p + i, "xmlns", 5))) {
                return NO;
            }
        }
        if (i >= n) return NO;
        BOOL empty = p[i - 1] == '/';
        i++;
        NSUInteger level = closing ? depth - 1 : depth, kind = 2;
        if (closing && !depth) return NO;
        for (NSUInteger k = 0; k < 2 && level < 3; k++) {
            const char *name = allowed[level][k];
            if (name && strlen(name) == nameLength && !memcmp(name, p + nameStart, nameLength) && (level < 2 || k == path[1])) kind = k;
        }
        if (tail || (!closing && level == 1 && kind == 2 && seen[0][0] && seen[0][1])) {
            static const char *names[] = {"KeyFile", "Meta", "Key", "Version", "Data"};
            BOOL known = NO;
            for (NSUInteger k = 0; k < 5; k++)
                known = known || (strlen(names[k]) == nameLength && !memcmp(names[k], p + nameStart, nameLength));
            if (closing && !extra && depth == 1 && kind == 0) depth = 0;
            else if (known || (closing && !extra)) return NO;
            else extra = closing ? extra - 1 : empty ? extra : extra + 1;
            tail = YES;
            continue;
        }
        if (kind == 2) return NO;
        if (closing) {
            if (path[level] != kind) return NO;
            depth--;
            continue;
        }
        if ((level && seen[level - 1][kind]++) || (level == 1 && kind == 1 && !seen[0][0])) return NO;
        path[level] = kind;
        depth = empty ? level : level + 1;
        if (level != 2) continue;
        if (kind) {
            *count = 1;
            *start = *end = i;
        }
        if (empty) continue;
        const uint8_t *next = memchr(p + i, '<', n - i);
        if (!next) return NO;
        size_t from = i;
        i = (size_t)(next - p);
        for (size_t k = from; k < i; k++)
            if (p[k] >= 0x80 || p[k] == '&' || (!kind && p[k] <= ' ')) return NO;
        if (kind) *end = i;
        const char *tag = kind ? "</Data" : "</Version";
        size_t length = strlen(tag);
        if (n - i <= length || memcmp(p + i, tag, length) || !(p[i + length] == '>' || isSpace(p[i + length]))) return NO;
    }
    return YES;
}

static BOOL keyFileRoot(const uint8_t *p, size_t n) {
    Buffer b = {0};
    size_t width = n >= 4 && (!memcmp(p, "\0\0\xFE\xFF", 4) || !memcmp(p, "\xFF\xFE\0\0", 4) || !memcmp(p, "<\0\0\0", 4) || !memcmp(p, "\0\0\0<", 4)) ? 4
                   : n >= 2 && (!p[0] || !p[1] || (p[0] == 0xFF && p[1] == 0xFE) || (p[0] == 0xFE && p[1] == 0xFF))         ? 2
                                                                                                                             : 1;
    BOOL little = width == 4 ? p[0] != 0 : n >= 2 && (p[1] == 0 || p[0] == 0xFF);
    size_t m = MIN(n, (size_t)65536), i = 0;
    if (width > 1) {
        if (!bufferReserve(&b, m / width + 1, m)) return YES;
        for (size_t k = 0; k + width <= m; k += width) {
            uint32_t unit = 0;
            for (size_t j = 0; j < width; j++) unit |= (uint32_t)p[little ? k + j : k + width - 1 - j] << (8 * j);
            if (unit != 0xFEFF) b.p[b.n++] = unit < 0x80 ? (uint8_t)unit : 0x80;
        }
        p = b.p;
        m = b.n;
    } else if (m >= 3 && !memcmp(p, "\xEF\xBB\xBF", 3)) {
        i = 3;
    }
    BOOL root = NO;
    for (;;) {
        while (i < m && isSpace(p[i])) i++;
        if (m - i < 9 || p[i] != '<') break;
        const char *close = !memcmp(p + i, "<!--", 4) ? "-->" : p[i + 1] == '?' ? "?>" : p[i + 1] == '!' ? ">" : NULL;
        if (!close) {
            size_t start = ++i;
            while (i < m && !isSpace(p[i]) && p[i] != '>' && p[i] != '/')
                if (p[i++] == ':') start = i;
            root = i - start == 7 && !memcmp(p + start, "KeyFile", 7);
            break;
        }
        const uint8_t *gt = *close == '>' ? memchr(p + i, '>', m - i) : NULL;
        const uint8_t *bracket = gt ? memchr(p + i, '[', (size_t)(gt - p) - i) : NULL;
        if (bracket) {
            const uint8_t *subset = memchr(bracket, ']', m - (size_t)(bracket - p));
            if (!subset) break;
            i = (size_t)(subset - p);
        }
        const uint8_t *stop = memmem(p + i, m - i, close, strlen(close));
        if (!stop) break;
        i = (size_t)(stop - p) + strlen(close);
    }
    bufferFree(&b);
    return root;
}

static size_t compactKeyData(const uint8_t *p, size_t n, uint8_t *out) {
    size_t used = 0;
    for (size_t i = 0; i < n; i++)
        if (!isSpace(p[i])) out[used++] = p[i];
    return used;
}

static NSData *xmlKeyFile(const uint8_t *p, size_t n, NSString **error, BOOL *isXML) {
    *isXML = NO;
    if (n > maxXMLKeyFileSize || !plainXML(p, n)) return nil;
    size_t start = 0, end = 0;
    NSUInteger count = 0;
    if (!locateKeyData(p, n, &start, &end, &count)) return nil;
    Buffer blank = {0}, compact = {0}, raw = {0};
    NSData *key = nil;
    do {
        if (!bufferAppend(&blank, p, n, maxXMLKeyFileSize)) {
            fail(error, @"The key file can't be read.");
            break;
        }
        memset(blank.p + start, ' ', end - start);
        NSXMLParser *parser = [[NSXMLParser alloc] initWithData:[NSData dataWithBytesNoCopy:blank.p
                                                                                     length:blank.n
                                                                               freeWhenDone:NO]];
        parser.shouldResolveExternalEntities = NO;
        parser.shouldProcessNamespaces = NO;
        parser.shouldReportNamespacePrefixes = NO;
        KPKeyFileParser *delegate = [KPKeyFileParser new];
        parser.delegate = delegate;
        BOOL parsed = [parser parse];
        parser.delegate = nil;
        parser = nil;
        if (!parsed || delegate.failed || ![delegate.root isEqualToString:@"KeyFile"] || delegate.dataCount != count) break;
        *isXML = YES;
        NSString *version = delegate.version;
        if (version && ![version hasPrefix:@"1.0"] && ![version isEqualToString:@"2.0"]) {
            fail(error, @"The key file uses an unsupported version.");
            break;
        }
        if (!count) break;
        if (!bufferReserve(&compact, end - start + 1, maxXMLKeyFileSize) ||
            !bufferReserve(&raw, end - start + 1, maxXMLKeyFileSize)) {
            fail(error, @"The key file can't be read.");
            break;
        }
        compact.n = compactKeyData(p + start, end - start, compact.p);
        BOOL decoded = NO;
        if ([version hasPrefix:@"1.0"]) {
            decoded = decodeBase64Bytes(compact.p, compact.n, raw.p, &raw.n);
        } else if ([version isEqualToString:@"2.0"]) {
            decoded = decodeHexBytes(compact.p, compact.n, raw.p, &raw.n);
            if (decoded) {
                uint8_t digest[32];
                sha256(raw.p, raw.n, digest);
                NSData *expected = fromHex([delegate.hashText ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
                BOOL match = expected.length == 4 && macEqual(digest, expected.bytes, 4);
                wipe(digest, sizeof digest);
                if (!match) {
                    fail(error, @"The key file's checksum doesn't match.");
                    break;
                }
            }
        }
        if (!decoded) {
            fail(error, @"The key file is damaged.");
            break;
        }
        if (!raw.n) break;
        NSMutableData *result = [NSMutableData dataWithLength:32];
        memcpy(result.mutableBytes, raw.p, MIN(raw.n, (size_t)32));
        key = result;
    } while (0);
    bufferFree(&blank);
    if (compact.p) wipe(compact.p, compact.cap);
    if (raw.p) wipe(raw.p, raw.cap);
    bufferFree(&compact);
    bufferFree(&raw);
    return key;
}

static NSData *hashedKeyFile(int fd) {
    Buffer chunk = {0};
    CC_SHA256_CTX sha;
    memset(&sha, 0, sizeof sha);
    NSMutableData *digest = nil;
    if (bufferReserve(&chunk, 1u << 20, 1u << 20)) {
        CC_SHA256_Init(&sha);
        uint64_t total = 0;
        BOOL ok = YES;
        for (;;) {
            ssize_t got = pread(fd, chunk.p, chunk.cap, (off_t)total);
            if (got < 0 && errno == EINTR) continue;
            if (got < 0 || (total += (uint64_t)got) > maxKeyFileSize) ok = NO;
            if (got <= 0 || !ok) break;
            chunk.n = (size_t)got;
            CC_SHA256_Update(&sha, chunk.p, (CC_LONG)got);
        }
        if (ok && total) {
            digest = [NSMutableData dataWithLength:32];
            CC_SHA256_Final(digest.mutableBytes, &sha);
        }
    }
    wipe(&sha, sizeof sha);
    chunk.n = chunk.cap;
    bufferFree(&chunk);
    return digest;
}

static NSData *normalizedKey(int fd, const struct stat *st, NSString **error) {
    if (st->st_size <= 0 || (uint64_t)st->st_size > maxKeyFileSize) {
        fail(error, @"The key file can't be used.");
        return nil;
    }
    if ((uint64_t)st->st_size > maxXMLKeyFileSize) {
        uint8_t head[4096];
        ssize_t got = pread(fd, head, sizeof head, 0);
        BOOL root = got > 0 && keyFileRoot(head, (size_t)got);
        wipe(head, sizeof head);
        NSData *key = got > 0 && !root ? hashedKeyFile(fd) : nil;
        if (!key) fail(error, root ? @"This key file's format isn't supported." : @"The key file can't be read.");
        return key;
    }
    Buffer b = {0};
    BOOL ok = bufferReserve(&b, (size_t)st->st_size, maxXMLKeyFileSize) && readAll(fd, &b, maxXMLKeyFileSize);
    if (!ok || b.n == 0) {
        bufferFree(&b);
        fail(error, @"The key file can't be read.");
        return nil;
    }
    BOOL isXML = NO;
    NSString *xmlError = nil;
    NSData *key = xmlKeyFile(b.p, b.n, &xmlError, &isXML);
    if (!key && !isXML && keyFileRoot(b.p, b.n)) xmlError = @"This key file's format isn't supported.";
    if (!key && xmlError) {
        bufferFree(&b);
        fail(error, xmlError);
        return nil;
    }
    if (!key && b.n == 32) key = [NSMutableData dataWithBytes:b.p length:32];
    if (!key && b.n == 64) {
        NSMutableData *decoded = [NSMutableData dataWithLength:32];
        size_t used = 0;
        if (decodeHexBytes(b.p, 64, decoded.mutableBytes, &used)) key = decoded;
        else wipe(decoded.mutableBytes, 32);
    }
    if (!key) {
        NSMutableData *digest = [NSMutableData dataWithLength:32];
        sha256(b.p, b.n, digest.mutableBytes);
        key = digest;
    }
    bufferFree(&b);
    return key;
}

BOOL keyFileKey(int fd, const struct stat *st, uint8_t key[32], NSString **error) {
    NSData *data = normalizedKey(fd, st, error);
    if (data.length != 32) return NO;
    memcpy(key, data.bytes, 32);
    wipe((void *)data.bytes, 32);
    return YES;
}
