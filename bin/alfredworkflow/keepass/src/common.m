@import CommonCrypto;
@import Foundation;
@import zlib;
#include <fcntl.h>
#include <malloc/malloc.h>
#include <sys/stat.h>
#include <unistd.h>

#include "common.h"

NSString *const msgCorrupt = @"The database file is damaged or not a KeePass database.";
NSString *const msgWrongKey = @"Wrong key file.";
NSString *const msgTooLarge = @"The database exceeds this workflow's size limits.";

@implementation KPStrictDelegate
- (void)abort:(NSXMLParser *)parser {
    self.failed = YES;
    [parser abortParsing];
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

void bufferFree(Buffer *b) {
    if (b->p) {
        wipe(b->p, MIN(b->cap, b->n + 64));
        free(b->p);
    }
    *b = (Buffer){0};
}

BOOL bufferReserve(Buffer *b, size_t extra, size_t limit) {
    if (extra > limit || b->n > limit - extra) return NO;
    size_t need = b->n + extra;
    if (need <= b->cap) return YES;
    size_t cap = b->cap ? b->cap : 4096;
    while (cap < need) cap = cap > limit / 2 ? limit : cap * 2;
    uint8_t *p = malloc(cap);
    if (!p) return NO;
    if (b->n) memcpy(p, b->p, b->n);
    if (b->p) {
        wipe(b->p, MIN(b->cap, b->n + 64));
        free(b->p);
    }
    b->p = p;
    b->cap = cap;
    return YES;
}

BOOL bufferAppend(Buffer *b, const void *p, size_t n, size_t limit) {
    if (!bufferReserve(b, n, limit)) return NO;
    if (n) memcpy(b->p + b->n, p, n);
    b->n += n;
    return YES;
}

NSString *hex(const uint8_t *p, size_t n) {
    NSMutableString *s = [NSMutableString stringWithCapacity:n * 2];
    for (size_t i = 0; i < n; i++) [s appendFormat:@"%02x", p[i]];
    return [s copy];
}

__attribute__((noinline)) void scrub(void) {
    uint8_t dead[16384] __attribute__((uninitialized));
    wipe(dead, sizeof dead);
#if defined(__arm64__)
    __asm__ volatile(
        "movi v0.2d, #0\n movi v1.2d, #0\n movi v2.2d, #0\n movi v3.2d, #0\n"
        "movi v4.2d, #0\n movi v5.2d, #0\n movi v6.2d, #0\n movi v7.2d, #0\n"
        "movi v8.2d, #0\n movi v9.2d, #0\n movi v10.2d, #0\n movi v11.2d, #0\n"
        "movi v12.2d, #0\n movi v13.2d, #0\n movi v14.2d, #0\n movi v15.2d, #0\n"
        "movi v16.2d, #0\n movi v17.2d, #0\n movi v18.2d, #0\n movi v19.2d, #0\n"
        "movi v20.2d, #0\n movi v21.2d, #0\n movi v22.2d, #0\n movi v23.2d, #0\n"
        "movi v24.2d, #0\n movi v25.2d, #0\n movi v26.2d, #0\n movi v27.2d, #0\n"
        "movi v28.2d, #0\n movi v29.2d, #0\n movi v30.2d, #0\n movi v31.2d, #0\n"
        "mov x0, #0\n mov x1, #0\n mov x2, #0\n mov x3, #0\n mov x4, #0\n mov x5, #0\n"
        "mov x6, #0\n mov x7, #0\n mov x8, #0\n mov x9, #0\n mov x10, #0\n mov x11, #0\n"
        "mov x12, #0\n mov x13, #0\n mov x14, #0\n mov x15, #0\n mov x16, #0\n mov x17, #0"
        :
        :
        : "v0", "v1", "v2", "v3", "v4", "v5", "v6", "v7", "v8", "v9", "v10", "v11", "v12", "v13", "v14", "v15", "v16",
          "v17", "v18", "v19", "v20", "v21", "v22", "v23", "v24", "v25", "v26", "v27", "v28", "v29", "v30", "v31", "x0",
          "x1", "x2", "x3", "x4", "x5", "x6", "x7", "x8", "x9", "x10", "x11", "x12", "x13", "x14", "x15", "x16", "x17");
#elif defined(__x86_64__)
    __asm__ volatile(
        "pxor %%xmm0, %%xmm0\n pxor %%xmm1, %%xmm1\n pxor %%xmm2, %%xmm2\n pxor %%xmm3, %%xmm3\n"
        "pxor %%xmm4, %%xmm4\n pxor %%xmm5, %%xmm5\n pxor %%xmm6, %%xmm6\n pxor %%xmm7, %%xmm7\n"
        "pxor %%xmm8, %%xmm8\n pxor %%xmm9, %%xmm9\n pxor %%xmm10, %%xmm10\n pxor %%xmm11, %%xmm11\n"
        "pxor %%xmm12, %%xmm12\n pxor %%xmm13, %%xmm13\n pxor %%xmm14, %%xmm14\n pxor %%xmm15, %%xmm15\n"
        "xor %%eax, %%eax\n xor %%ecx, %%ecx\n xor %%edx, %%edx\n xor %%esi, %%esi\n xor %%edi, %%edi\n"
        "xor %%r8d, %%r8d\n xor %%r9d, %%r9d\n xor %%r10d, %%r10d\n xor %%r11d, %%r11d"
        :
        :
        : "xmm0", "xmm1", "xmm2", "xmm3", "xmm4", "xmm5", "xmm6", "xmm7", "xmm8", "xmm9", "xmm10", "xmm11", "xmm12",
          "xmm13", "xmm14", "xmm15", "rax", "rcx", "rdx", "rsi", "rdi", "r8", "r9", "r10", "r11", "cc");
#endif
}

void sha256(const void *p, size_t n, uint8_t out[32]) { CC_SHA256(p, (CC_LONG)n, out); }

#define SIPROUND                                                     \
    do {                                                             \
        v0 += v1;                                                    \
        v1 = v1 << 13 | v1 >> 51;                                    \
        v1 ^= v0;                                                    \
        v0 = v0 << 32 | v0 >> 32;                                    \
        v2 += v3;                                                    \
        v3 = v3 << 16 | v3 >> 48;                                    \
        v3 ^= v2;                                                    \
        v0 += v3;                                                    \
        v3 = v3 << 21 | v3 >> 43;                                    \
        v3 ^= v0;                                                    \
        v2 += v1;                                                    \
        v1 = v1 << 17 | v1 >> 47;                                    \
        v1 ^= v2;                                                    \
        v2 = v2 << 32 | v2 >> 32;                                    \
    } while (0)

static uint64_t sipHash(const uint64_t key[2], const uint8_t *p, size_t n) {
    uint64_t v0 = 0x736f6d6570736575ull ^ key[0], v1 = 0x646f72616e646f6dull ^ key[1];
    uint64_t v2 = 0x6c7967656e657261ull ^ key[0], v3 = 0x7465646279746573ull ^ key[1];
    size_t whole = n & ~(size_t)7;
    for (size_t i = 0; i < whole; i += 8) {
        uint64_t m;
        memcpy(&m, p + i, 8);
        v3 ^= m;
        SIPROUND;
        SIPROUND;
        v0 ^= m;
    }
    uint64_t last = (uint64_t)n << 56;
    for (size_t i = whole; i < n; i++) last |= (uint64_t)p[i] << (8 * (i - whole));
    v3 ^= last;
    SIPROUND;
    SIPROUND;
    v0 ^= last;
    v2 ^= 0xff;
    SIPROUND;
    SIPROUND;
    SIPROUND;
    SIPROUND;
    return v0 ^ v1 ^ v2 ^ v3;
}

static CFHashCode keyedHash(const void *value) {
    static uint64_t key[2];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        arc4random_buf(key, sizeof key);
    });
    if (CFGetTypeID(value) != CFStringGetTypeID()) return CFHash(value);
    CFStringRef string = value;
    CFIndex length = CFStringGetLength(string);
    UniChar chars[256];
    uint64_t h = 0;
    for (CFIndex at = 0; at < length; at += 256) {
        CFIndex n = MIN(length - at, (CFIndex)256);
        CFStringGetCharacters(string, CFRangeMake(at, n), chars);
        h = sipHash((uint64_t[2]){key[0] ^ h, key[1]}, (const uint8_t *)chars, (size_t)n * sizeof(UniChar));
    }
    wipe(chars, sizeof chars);
    return (CFHashCode)h;
}

NSMutableDictionary *keyedDictionary(void) {
    CFDictionaryKeyCallBacks callbacks = kCFTypeDictionaryKeyCallBacks;
    callbacks.hash = keyedHash;
    return (__bridge_transfer NSMutableDictionary *)CFDictionaryCreateMutable(NULL, 0, &callbacks,
                                                                              &kCFTypeDictionaryValueCallBacks);
}

NSMutableSet *keyedSet(void) {
    CFSetCallBacks callbacks = kCFTypeSetCallBacks;
    callbacks.hash = keyedHash;
    return (__bridge_transfer NSMutableSet *)CFSetCreateMutable(NULL, 0, &callbacks);
}

static voidpf zAlloc(voidpf opaque, uInt items, uInt size) { return calloc(items, size); }

static void zFree(voidpf opaque, voidpf p) {
    wipe(p, malloc_size(p));
    free(p);
}

BOOL gunzip(const uint8_t *p, size_t n, Buffer *out, BOOL *tooLarge) {
    if (n > UINT_MAX) return NO;
    z_stream z = {.zalloc = zAlloc, .zfree = zFree};
    if (inflateInit2(&z, 16 + MAX_WBITS) != Z_OK) return NO;
    z.next_in = (Bytef *)p;
    z.avail_in = (uInt)n;
    int status = Z_OK;
    while (status == Z_OK) {
        size_t want = MIN((size_t)1 << 20, maxPayloadSize - out->n);
        if (!want) {
            if (tooLarge) *tooLarge = YES;
            break;
        }
        if (!bufferReserve(out, want, maxPayloadSize)) break;
        size_t room = MIN(out->cap - out->n, (size_t)UINT_MAX);
        z.next_out = out->p + out->n;
        z.avail_out = (uInt)room;
        status = inflate(&z, Z_NO_FLUSH);
        out->n += room - z.avail_out;
        if (status == Z_BUF_ERROR && z.avail_in == 0) break;
    }
    inflateEnd(&z);
    return status == Z_STREAM_END;
}

static int base64Digit(uint8_t c) {
    uint32_t v = (inRange(c, 'A', 'Z') & (c - 'A' + 1u)) | (inRange(c, 'a', 'z') & (c - 'a' + 27u)) |
                 (inRange(c, '0', '9') & (c - '0' + 53u)) | (inRange(c, '+', '+') & 63) | (inRange(c, '/', '/') & 64);
    return (int)v - 1;
}

BOOL base64Feed(Base64 *b, NSString *text, NSMutableData *out, NSUInteger limit) {
    unichar chars[1024];
    uint8_t bytes[768];
    NSUInteger n = text.length;
    for (NSUInteger at = 0; at < n && !b->bad && !b->over; at += 1024) {
        NSUInteger len = MIN((NSUInteger)1024, n - at), made = 0;
        [text getCharacters:chars range:NSMakeRange(at, len)];
        for (NSUInteger i = 0; i < len; i++) {
            unichar c = chars[i];
            if (c == ' ' || c == '\t' || c == '\r' || c == '\n') continue;
            if (c == '=') {
                b->padding++;
                continue;
            }
            int v = c < 128 ? base64Digit((uint8_t)c) : -1;
            if (v < 0 || b->padding) {
                b->bad = YES;
                break;
            }
            b->acc = (b->acc << 6 | (uint32_t)v) & 0xFFFFFF;
            b->bits += 6;
            b->symbols++;
            if (b->bits >= 8) {
                b->bits -= 8;
                bytes[made++] = (uint8_t)(b->acc >> b->bits);
            }
        }
        if (made > limit - MIN(limit, out.length)) b->over = YES;
        else [out appendBytes:bytes length:made];
        wipe(bytes, sizeof bytes);
    }
    wipe(chars, sizeof chars);
    return !b->bad && !b->over;
}

BOOL base64Done(Base64 *b) {
    BOOL ok = !b->bad && !b->over && b->symbols % 4 != 1 && b->padding <= 2 && (!b->padding || (b->symbols + b->padding) % 4 == 0);
    *b = (Base64){0};
    return ok;
}

NSData *fromBase64(NSString *text) {
    Base64 b = {0};
    NSMutableData *out = [NSMutableData data];
    BOOL ok = base64Feed(&b, text, out, NSUIntegerMax);
    return base64Done(&b) && ok ? out : nil;
}

BOOL fail(NSString **error, NSString *message) {
    if (error) *error = message;
    return NO;
}

static BOOL tagsWithinLimits(const uint8_t *p, size_t n) {
    size_t i = 0;
    while (i < n) {
        const uint8_t *open = memchr(p + i, '<', n - i);
        if (!open) return YES;
        i = (size_t)(open - p) + 1;
        const char *close = NULL;
        if (n - i >= 8 && !memcmp(p + i, "![CDATA[", 8)) close = "]]>";
        else if (n - i >= 3 && !memcmp(p + i, "!--", 3)) close = "-->";
        else if (i < n && p[i] == '?') close = "?>";
        if (close) {
            const uint8_t *end = memmem(p + i, n - i, close, strlen(close));
            if (!end) return NO;
            i = (size_t)(end - p) + strlen(close);
            continue;
        }
        NSUInteger attributes = 0;
        uint8_t quote = 0;
        for (; i < n; i++) {
            uint8_t c = p[i];
            if (quote) {
                if (c == quote) quote = 0;
            } else if (c == '"' || c == '\'') {
                quote = c;
            } else if (c == '=') {
                if (++attributes > maxXMLAttributes) return NO;
            } else if (c == '>') {
                break;
            }
        }
        if (i >= n) return NO;
        i++;
    }
    return YES;
}

BOOL isSpace(uint8_t c) { return c == ' ' || c == '\t' || c == '\r' || c == '\n'; }

BOOL plainXML(const uint8_t *p, size_t n) {
    if (!p || !n) return NO;
    static const char *forbidden[] = {"<!DOCTYPE", "<!ENTITY"};
    for (int i = 0; i < 2; i++)
        if (memmem(p, n, forbidden[i], strlen(forbidden[i]))) return NO;
    if (n >= 3 && p[0] == 0xEF && p[1] == 0xBB && p[2] == 0xBF) {
        p += 3;
        n -= 3;
    }
    if (!n || memchr(p, 0, n)) return NO;
    for (; n && isSpace(*p); n--) p++;
    if (!n || *p != '<') return NO;
    if (n < 5 || memcmp(p, "<?xml", 5)) return tagsWithinLimits(p, n);
    const uint8_t *end = memmem(p, MIN(n, (size_t)512), "?>", 2);
    if (!end) return NO;
    NSString *decl = [[NSString alloc] initWithBytes:p length:(NSUInteger)(end - p) encoding:NSASCIIStringEncoding];
    decl = [[decl componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
    if (!decl || !isSpace(p[5]) || !([decl hasPrefix:@"<?xmlversion=\"1.0\""] || [decl hasPrefix:@"<?xmlversion='1.0'"])) return NO;
    NSRange r = [decl rangeOfString:@"encoding="];
    NSString *rest = r.location == NSNotFound ? @"\"utf-8\"" : [decl substringFromIndex:NSMaxRange(r)].lowercaseString;
    return ([rest hasPrefix:@"\"utf-8\""] || [rest hasPrefix:@"'utf-8'"]) && tagsWithinLimits(p, n);
}

int hexDigit(uint8_t c) {
    uint32_t v = (inRange(c, '0', '9') & (c - '0' + 1u)) | (inRange(c, 'a', 'f') & (c - 'a' + 11u)) |
                 (inRange(c, 'A', 'F') & (c - 'A' + 11u));
    return (int)v - 1;
}

BOOL decodeBase64Bytes(const uint8_t *p, size_t n, uint8_t *out, size_t *used) {
    if (n % 4) return NO;
    size_t padding = 0;
    while (padding < 2 && padding < n && p[n - 1 - padding] == '=') padding++;
    uint32_t acc = 0;
    size_t k = 0;
    for (size_t i = 0; i < n - padding; i++) {
        int v = base64Digit(p[i]);
        if (v < 0) return NO;
        acc = acc << 6 | (uint32_t)v;
        if (i % 4 == 3) {
            out[k++] = (uint8_t)(acc >> 16);
            out[k++] = (uint8_t)(acc >> 8);
            out[k++] = (uint8_t)acc;
            acc = 0;
        }
    }
    if (padding == 1) {
        out[k++] = (uint8_t)(acc >> 10);
        out[k++] = (uint8_t)(acc >> 2);
    } else if (padding == 2) {
        out[k++] = (uint8_t)(acc >> 4);
    }
    acc = 0;
    *used = k;
    return YES;
}

BOOL decodeHexBytes(const uint8_t *p, size_t n, uint8_t *out, size_t *used) {
    if (n % 2) return NO;
    for (size_t i = 0; i < n / 2; i++) {
        int hi = hexDigit(p[2 * i]), lo = hexDigit(p[2 * i + 1]);
        if (hi < 0 || lo < 0) return NO;
        out[i] = (uint8_t)(hi << 4 | lo);
    }
    *used = n / 2;
    return YES;
}

int openRegular(NSString *path, struct stat *st) {
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return -1;
    if (fstat(fd, st) || !S_ISREG(st->st_mode)) {
        close(fd);
        errno = EFTYPE;
        return -1;
    }
    return fd;
}

BOOL readAll(int fd, Buffer *b, size_t limit) {
    for (;;) {
        if (b->n == b->cap) {
            if (b->n >= limit) {
                uint8_t probe;
                ssize_t extra;
                do extra = pread(fd, &probe, 1, (off_t)b->n);
                while (extra < 0 && errno == EINTR);
                return extra == 0;
            }
            if (!bufferReserve(b, MIN((size_t)65536, limit - b->n), limit)) return NO;
        }
        ssize_t got = pread(fd, b->p + b->n, b->cap - b->n, (off_t)b->n);
        if (got < 0 && errno == EINTR) continue;
        if (got < 0) return NO;
        if (got == 0) return YES;
        b->n += (size_t)got;
    }
}

BOOL readAt(int fd, uint8_t *p, size_t n, uint64_t offset) {
    size_t done = 0;
    while (done < n) {
        ssize_t got = pread(fd, p + done, n - done, (off_t)(offset + done));
        if (got < 0 && errno == EINTR) continue;
        if (got <= 0) return NO;
        done += (size_t)got;
    }
    return YES;
}

BOOL writeAll(int fd, const uint8_t *p, size_t n) {
    while (n) {
        ssize_t wrote = write(fd, p, n);
        if (wrote < 0 && errno == EINTR) continue;
        if (wrote <= 0) return NO;
        p += wrote;
        n -= (size_t)wrote;
    }
    return YES;
}

void blockSignals(sigset_t *saved) {
    sigset_t block;
    sigemptyset(&block);
    sigaddset(&block, SIGTERM);
    sigaddset(&block, SIGINT);
    sigaddset(&block, SIGHUP);
    sigprocmask(SIG_BLOCK, &block, saved);
}
