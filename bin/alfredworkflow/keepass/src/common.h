#pragma once

@import Foundation;
#include <signal.h>
#include <string.h>
#include <sys/stat.h>

static const size_t maxFileSize = 128u << 20;
static const size_t maxPayloadSize = 128u << 20;
static const size_t maxKeyFileSize = 1ull << 30;
static const size_t maxXMLKeyFileSize = 1u << 20;
static const size_t maxCacheSize = 64u << 20;
static const uint64_t maxArgon2Memory = 1ull << 30;
static const uint64_t maxArgon2Work = 1ull << 24;
static const uint64_t maxArgon2Passes = 1ull << 16;
static const uint64_t maxArgon2Lanes = 64;
static const uint64_t maxAesRounds = 200000000ull;
static const NSUInteger maxXMLDepth = 256;
static const NSUInteger maxXMLAttributes = 64;
static const NSUInteger maxEntries = 100000;
static const NSUInteger maxGroups = 100000;
static const NSUInteger maxBinaries = 100000;
static const NSUInteger maxElements = 4000000;
static const NSUInteger maxStrings = 1000000;
static const NSUInteger maxStringsPerEntry = 4096;
static const NSUInteger maxRetainedText = 32u << 20;
static const NSUInteger maxResolvedLength = 1u << 20;
static const NSUInteger maxIndexedLength = 1024;
static const NSUInteger maxReplacements = 256;

extern NSString *const msgCorrupt;
extern NSString *const msgWrongKey;
extern NSString *const msgTooLarge;

typedef struct {
    uint8_t *p;
    size_t n, cap;
} Buffer;

typedef struct {
    uint32_t acc;
    unsigned bits;
    NSUInteger symbols, padding;
    BOOL bad, over;
} Base64;

static inline void wipe(void *p, size_t n) {
    if (p && n) memset_s(p, n, 0, n);
}

static inline uint16_t le16(const uint8_t *p) { return (uint16_t)(p[0] | (uint16_t)p[1] << 8); }
static inline uint32_t le32(const uint8_t *p) {
    return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}
static inline uint64_t le64(const uint8_t *p) { return (uint64_t)le32(p) | (uint64_t)le32(p + 4) << 32; }
static inline void put32(uint8_t *p, uint32_t v) {
    for (int i = 0; i < 4; i++) p[i] = (uint8_t)(v >> (8 * i));
}
static inline void put64(uint8_t *p, uint64_t v) {
    for (int i = 0; i < 8; i++) p[i] = (uint8_t)(v >> (8 * i));
}

static inline BOOL macEqual(const void *a, const void *b, size_t n) { return timingsafe_bcmp(a, b, n) == 0; }
static inline BOOL sameFile(const struct stat *a, const struct stat *b) { return a->st_dev == b->st_dev && a->st_ino == b->st_ino; }

@interface KPStrictDelegate : NSObject <NSXMLParserDelegate>
@property BOOL failed;
- (void)abort:(NSXMLParser *)parser;
@end

void bufferFree(Buffer *b);
BOOL bufferReserve(Buffer *b, size_t extra, size_t limit);
BOOL bufferAppend(Buffer *b, const void *p, size_t n, size_t limit);

NSString *hex(const uint8_t *p, size_t n);
static inline uint32_t inRange(uint32_t c, uint32_t lo, uint32_t hi) { return (((c - lo) | (hi - c)) >> 31) - 1; }
int hexDigit(uint8_t c);
BOOL decodeBase64Bytes(const uint8_t *p, size_t n, uint8_t *out, size_t *used);
BOOL decodeHexBytes(const uint8_t *p, size_t n, uint8_t *out, size_t *used);
BOOL base64Feed(Base64 *b, NSString *text, NSMutableData *out, NSUInteger limit);
BOOL base64Done(Base64 *b);
NSData *fromBase64(NSString *text);

void scrub(void);
void sha256(const void *p, size_t n, uint8_t out[32]);
NSMutableDictionary *keyedDictionary(void);
NSMutableSet *keyedSet(void);
BOOL gunzip(const uint8_t *p, size_t n, Buffer *out, BOOL *tooLarge);
BOOL fail(NSString **error, NSString *message);

BOOL isSpace(uint8_t c);
BOOL plainXML(const uint8_t *p, size_t n);

int openRegular(NSString *path, struct stat *st);
BOOL readAll(int fd, Buffer *b, size_t limit);
BOOL readAt(int fd, uint8_t *p, size_t n, uint64_t offset);
BOOL writeAll(int fd, const uint8_t *p, size_t n);
void blockSignals(sigset_t *saved);
