@import CommonCrypto;
@import Foundation;

#include "crypto.h"

typedef struct {
    uint64_t h[8], t[2];
    uint8_t b[128];
    size_t c, outlen;
} Blake2b;

static const uint64_t blakeIV[8] = {
    0x6a09e667f3bcc908ull, 0xbb67ae8584caa73bull, 0x3c6ef372fe94f82bull, 0xa54ff53a5f1d36f1ull,
    0x510e527fade682d1ull, 0x9b05688c2b3e6c1full, 0x1f83d9abfb41bd6bull, 0x5be0cd19137e2179ull,
};

static const uint8_t blakeSigma[12][16] = {
    {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15}, {14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3},
    {11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4}, {7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8},
    {9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13}, {2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9},
    {12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11}, {13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10},
    {6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5}, {10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0},
    {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15}, {14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3},
};

static inline uint64_t rotr64(uint64_t x, unsigned n) { return (x >> n) | (x << (64 - n)); }

static void blakeCompress(Blake2b *s, BOOL last) {
    uint64_t v[16], m[16];
    for (int i = 0; i < 8; i++) {
        v[i] = s->h[i];
        v[i + 8] = blakeIV[i];
    }
    v[12] ^= s->t[0];
    v[13] ^= s->t[1];
    if (last) v[14] = ~v[14];
    for (int i = 0; i < 16; i++) m[i] = le64(s->b + 8 * i);
    for (int r = 0; r < 12; r++) {
        static const uint8_t lanes[8][4] = {{0, 4, 8, 12}, {1, 5, 9, 13}, {2, 6, 10, 14}, {3, 7, 11, 15},
                                            {0, 5, 10, 15}, {1, 6, 11, 12}, {2, 7, 8, 13}, {3, 4, 9, 14}};
        for (int g = 0; g < 8; g++) {
            uint64_t *a = &v[lanes[g][0]], *b = &v[lanes[g][1]], *c = &v[lanes[g][2]], *d = &v[lanes[g][3]];
            uint64_t x = m[blakeSigma[r][2 * g]], y = m[blakeSigma[r][2 * g + 1]];
            *a = *a + *b + x;
            *d = rotr64(*d ^ *a, 32);
            *c = *c + *d;
            *b = rotr64(*b ^ *c, 24);
            *a = *a + *b + y;
            *d = rotr64(*d ^ *a, 16);
            *c = *c + *d;
            *b = rotr64(*b ^ *c, 63);
        }
    }
    for (int i = 0; i < 8; i++) s->h[i] ^= v[i] ^ v[i + 8];
    wipe(v, sizeof v);
    wipe(m, sizeof m);
}

static void blakeInit(Blake2b *s, size_t outlen) {
    *s = (Blake2b){0};
    memcpy(s->h, blakeIV, sizeof s->h);
    s->h[0] ^= 0x01010000ull ^ (uint64_t)outlen;
    s->outlen = outlen;
}

static void blakeUpdate(Blake2b *s, const void *data, size_t n) {
    const uint8_t *p = data;
    while (n) {
        if (s->c == 128) {
            s->t[0] += 128;
            if (s->t[0] < 128) s->t[1]++;
            blakeCompress(s, NO);
            s->c = 0;
        }
        size_t chunk = 128 - s->c < n ? 128 - s->c : n;
        memcpy(s->b + s->c, p, chunk);
        s->c += chunk;
        p += chunk;
        n -= chunk;
    }
}

static void blakeFinal(Blake2b *s, uint8_t *out) {
    s->t[0] += s->c;
    if (s->t[0] < s->c) s->t[1]++;
    memset(s->b + s->c, 0, 128 - s->c);
    blakeCompress(s, YES);
    uint8_t full[64];
    for (int i = 0; i < 8; i++) put64(full + 8 * i, s->h[i]);
    memcpy(out, full, s->outlen);
    wipe(full, sizeof full);
    wipe(s, sizeof *s);
}

static void blakeLong(uint8_t *out, uint32_t outlen, const uint8_t *in, size_t inlen) {
    uint8_t len[4];
    put32(len, outlen);
    Blake2b s;
    if (outlen <= 64) {
        blakeInit(&s, outlen);
        blakeUpdate(&s, len, 4);
        blakeUpdate(&s, in, inlen);
        blakeFinal(&s, out);
        return;
    }
    uint8_t v[64];
    blakeInit(&s, 64);
    blakeUpdate(&s, len, 4);
    blakeUpdate(&s, in, inlen);
    blakeFinal(&s, v);
    memcpy(out, v, 32);
    size_t done = 32;
    while (outlen - done > 64) {
        blakeInit(&s, 64);
        blakeUpdate(&s, v, 64);
        blakeFinal(&s, v);
        memcpy(out + done, v, 32);
        done += 32;
    }
    blakeInit(&s, outlen - done);
    blakeUpdate(&s, v, 64);
    blakeFinal(&s, out + done);
    wipe(v, sizeof v);
}

typedef struct {
    uint64_t v[128];
} Block;

static inline uint64_t blamka(uint64_t x, uint64_t y) { return x + y + 2 * (uint64_t)(uint32_t)x * (uint32_t)y; }

static inline void argonG(uint64_t *a, uint64_t *b, uint64_t *c, uint64_t *d) {
    *a = blamka(*a, *b);
    *d = rotr64(*d ^ *a, 32);
    *c = blamka(*c, *d);
    *b = rotr64(*b ^ *c, 24);
    *a = blamka(*a, *b);
    *d = rotr64(*d ^ *a, 16);
    *c = blamka(*c, *d);
    *b = rotr64(*b ^ *c, 63);
}

static inline void argonRound(uint64_t *v[16]) {
    argonG(v[0], v[4], v[8], v[12]);
    argonG(v[1], v[5], v[9], v[13]);
    argonG(v[2], v[6], v[10], v[14]);
    argonG(v[3], v[7], v[11], v[15]);
    argonG(v[0], v[5], v[10], v[15]);
    argonG(v[1], v[6], v[11], v[12]);
    argonG(v[2], v[7], v[8], v[13]);
    argonG(v[3], v[4], v[9], v[14]);
}

static void fillBlock(const Block *prev, const Block *ref, Block *next, BOOL withXor) {
    Block r, t;
    for (int i = 0; i < 128; i++) r.v[i] = prev->v[i] ^ ref->v[i];
    t = r;
    if (withXor)
        for (int i = 0; i < 128; i++) t.v[i] ^= next->v[i];
    uint64_t *v[16];
    for (int i = 0; i < 8; i++) {
        for (int j = 0; j < 16; j++) v[j] = &r.v[16 * i + j];
        argonRound(v);
    }
    for (int i = 0; i < 8; i++) {
        for (int j = 0; j < 8; j++) {
            v[2 * j] = &r.v[2 * i + 16 * j];
            v[2 * j + 1] = &r.v[2 * i + 16 * j + 1];
        }
        argonRound(v);
    }
    for (int i = 0; i < 128; i++) next->v[i] = t.v[i] ^ r.v[i];
    wipe(&r, sizeof r);
    wipe(&t, sizeof t);
}

typedef struct {
    Block *memory;
    uint32_t lanes, laneLength, segmentLength, passes, type, version, total;
} Argon2;

static void argonSegment(const Argon2 *a, uint32_t pass, uint32_t lane, uint32_t slice) {
    BOOL independent = a->type == 1 || (a->type == 2 && pass == 0 && slice < 2);
    Block zero = {{0}}, input = {{0}}, address = {{0}};
    if (independent) {
        input.v[0] = pass;
        input.v[1] = lane;
        input.v[2] = slice;
        input.v[3] = a->total;
        input.v[4] = a->passes;
        input.v[5] = a->type;
    }
    uint32_t start = 0;
    if (pass == 0 && slice == 0) {
        start = 2;
        if (independent) {
            input.v[6]++;
            fillBlock(&zero, &input, &address, NO);
            fillBlock(&zero, &address, &address, NO);
        }
    }
    uint32_t current = lane * a->laneLength + slice * a->segmentLength + start;
    uint32_t previous = current % a->laneLength == 0 ? current + a->laneLength - 1 : current - 1;
    for (uint32_t i = start; i < a->segmentLength; i++, current++, previous++) {
        if (current % a->laneLength == 1) previous = current - 1;
        uint64_t random;
        if (independent) {
            if (i % 128 == 0) {
                input.v[6]++;
                fillBlock(&zero, &input, &address, NO);
                fillBlock(&zero, &address, &address, NO);
            }
            random = address.v[i % 128];
        } else {
            random = a->memory[previous].v[0];
        }
        uint32_t refLane = (uint32_t)((random >> 32) % a->lanes);
        if (pass == 0 && slice == 0) refLane = lane;
        BOOL sameLane = refLane == lane;
        uint64_t area;
        if (pass == 0) {
            if (slice == 0) area = i - 1;
            else if (sameLane) area = (uint64_t)slice * a->segmentLength + i - 1;
            else area = (uint64_t)slice * a->segmentLength - (i == 0 ? 1 : 0);
        } else {
            if (sameLane) area = (uint64_t)a->laneLength - a->segmentLength + i - 1;
            else area = (uint64_t)a->laneLength - a->segmentLength - (i == 0 ? 1 : 0);
        }
        uint64_t x = (uint32_t)random;
        x = (x * x) >> 32;
        uint64_t relative = area - 1 - ((area * x) >> 32);
        uint64_t startPosition = 0;
        if (pass != 0) startPosition = slice == 3 ? 0 : (uint64_t)(slice + 1) * a->segmentLength;
        uint32_t refIndex = (uint32_t)((startPosition + relative) % a->laneLength);
        const Block *ref = &a->memory[(size_t)a->laneLength * refLane + refIndex];
        BOOL withXor = a->version == 0x13 && pass != 0;
        fillBlock(&a->memory[previous], ref, &a->memory[current], withXor);
    }
    wipe(&input, sizeof input);
    wipe(&address, sizeof address);
}

BOOL argon2(uint32_t type, uint32_t version, const uint8_t *password, size_t passwordLength, NSData *salt,
            NSData *secret, NSData *associated, uint32_t lanes, uint32_t memoryKiB, uint32_t passes, uint8_t out[32]) {
    if (lanes < 1 || passes < 1 || memoryKiB < 8 * lanes) return NO;
    if (salt.length < 8 || salt.length > UINT32_MAX || secret.length > UINT32_MAX || associated.length > UINT32_MAX)
        return NO;
    uint32_t segmentLength = memoryKiB / (4 * lanes);
    Argon2 a = {.lanes = lanes, .segmentLength = segmentLength, .laneLength = segmentLength * 4, .passes = passes,
                .type = type, .version = version};
    a.total = a.laneLength * lanes;
    size_t bytes = (size_t)a.total * sizeof(Block);
    a.memory = calloc(a.total, sizeof(Block));
    if (!a.memory) return NO;

    uint8_t h0[72];
    Blake2b s;
    blakeInit(&s, 64);
    uint8_t word[4];
#define FEED32(value)            \
    put32(word, (uint32_t)(value)); \
    blakeUpdate(&s, word, 4)
    FEED32(lanes);
    FEED32(32);
    FEED32(memoryKiB);
    FEED32(passes);
    FEED32(version);
    FEED32(type);
    FEED32(passwordLength);
    blakeUpdate(&s, password, passwordLength);
    FEED32(salt.length);
    blakeUpdate(&s, salt.bytes, salt.length);
    FEED32(secret.length);
    blakeUpdate(&s, secret.bytes, secret.length);
    FEED32(associated.length);
    blakeUpdate(&s, associated.bytes, associated.length);
#undef FEED32
    blakeFinal(&s, h0);

    uint8_t blockBytes[1024];
    for (uint32_t lane = 0; lane < lanes; lane++) {
        for (uint32_t i = 0; i < 2; i++) {
            put32(h0 + 64, i);
            put32(h0 + 68, lane);
            blakeLong(blockBytes, 1024, h0, sizeof h0);
            Block *b = &a.memory[(size_t)lane * a.laneLength + i];
            for (int k = 0; k < 128; k++) b->v[k] = le64(blockBytes + 8 * k);
        }
    }
    wipe(h0, sizeof h0);
    scrub();

    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
    for (uint32_t pass = 0; pass < passes; pass++) {
        for (uint32_t slice = 0; slice < 4; slice++) {
            dispatch_apply(lanes, queue, ^(size_t lane) {
                argonSegment(&a, pass, (uint32_t)lane, slice);
                scrub();
            });
        }
    }

    Block final = a.memory[a.laneLength - 1];
    for (uint32_t lane = 1; lane < lanes; lane++) {
        const Block *last = &a.memory[(size_t)lane * a.laneLength + a.laneLength - 1];
        for (int k = 0; k < 128; k++) final.v[k] ^= last->v[k];
    }
    for (int k = 0; k < 128; k++) put64(blockBytes + 8 * k, final.v[k]);
    blakeLong(out, 32, blockBytes, sizeof blockBytes);
    wipe(blockBytes, sizeof blockBytes);
    wipe(&final, sizeof final);
    wipe(a.memory, bytes);
    free(a.memory);
    scrub();
    return YES;
}

static inline uint32_t rotl32(uint32_t x, unsigned n) { return (x << n) | (x >> (32 - n)); }

void chachaInit(Stream *c, const uint8_t key[32], const uint8_t nonce[12], uint32_t counter) {
    *c = (Stream){0};
    c->s[0] = 0x61707865;
    c->s[1] = 0x3320646e;
    c->s[2] = 0x79622d32;
    c->s[3] = 0x6b206574;
    for (int i = 0; i < 8; i++) c->s[4 + i] = le32(key + 4 * i);
    c->s[12] = counter;
    for (int i = 0; i < 3; i++) c->s[13 + i] = le32(nonce + 4 * i);
    c->pos = 64;
}

void salsaInit(Stream *c, const uint8_t key[32], const uint8_t nonce[8]) {
    *c = (Stream){0};
    c->salsa = YES;
    c->s[0] = 0x61707865;
    c->s[5] = 0x3320646e;
    c->s[10] = 0x79622d32;
    c->s[15] = 0x6b206574;
    for (int i = 0; i < 4; i++) {
        c->s[1 + i] = le32(key + 4 * i);
        c->s[11 + i] = le32(key + 16 + 4 * i);
    }
    c->s[6] = le32(nonce);
    c->s[7] = le32(nonce + 4);
    c->pos = 64;
}

#define CHACHA_QR(a, b, c, d) \
    a += b; d ^= a; d = rotl32(d, 16); \
    c += d; b ^= c; b = rotl32(b, 12); \
    a += b; d ^= a; d = rotl32(d, 8);  \
    c += d; b ^= c; b = rotl32(b, 7)

#define SALSA_QR(a, b, c, d)      \
    b ^= rotl32(a + d, 7);  \
    c ^= rotl32(b + a, 9);  \
    d ^= rotl32(c + b, 13); \
    a ^= rotl32(d + c, 18)

static void streamBlock(Stream *c) {
    uint32_t x[16];
    memcpy(x, c->s, sizeof x);
    for (int i = 0; i < 10; i++) {
        if (c->salsa) {
            SALSA_QR(x[0], x[4], x[8], x[12]);
            SALSA_QR(x[5], x[9], x[13], x[1]);
            SALSA_QR(x[10], x[14], x[2], x[6]);
            SALSA_QR(x[15], x[3], x[7], x[11]);
            SALSA_QR(x[0], x[1], x[2], x[3]);
            SALSA_QR(x[5], x[6], x[7], x[4]);
            SALSA_QR(x[10], x[11], x[8], x[9]);
            SALSA_QR(x[15], x[12], x[13], x[14]);
        } else {
            CHACHA_QR(x[0], x[4], x[8], x[12]);
            CHACHA_QR(x[1], x[5], x[9], x[13]);
            CHACHA_QR(x[2], x[6], x[10], x[14]);
            CHACHA_QR(x[3], x[7], x[11], x[15]);
            CHACHA_QR(x[0], x[5], x[10], x[15]);
            CHACHA_QR(x[1], x[6], x[11], x[12]);
            CHACHA_QR(x[2], x[7], x[8], x[13]);
            CHACHA_QR(x[3], x[4], x[9], x[14]);
        }
    }
    for (int i = 0; i < 16; i++) put32(c->block + 4 * i, x[i] + c->s[i]);
    if (c->salsa) {
        if (++c->s[8] == 0) c->s[9]++;
    } else {
        c->s[12]++;
    }
    c->pos = 0;
    wipe(x, sizeof x);
}

void streamXor(Stream *c, uint8_t *p, size_t n) {
    for (size_t i = 0; i < n; i++) {
        if (c->pos == 64) streamBlock(c);
        p[i] ^= c->block[c->pos++];
    }
}

void streamSeek(Stream *s, uint64_t offset) {
    uint64_t block = offset / 64;
    if (s->salsa) {
        s->s[8] = (uint32_t)block;
        s->s[9] = (uint32_t)(block >> 32);
    } else {
        s->s[12] = (uint32_t)block;
    }
    s->pos = 64;
    if (offset % 64) {
        streamBlock(s);
        s->pos = offset % 64;
    }
}

BOOL aesKdf(const uint8_t seed[32], uint64_t rounds, uint8_t key[32]) {
    uint8_t buffer[32];
    BOOL results[2] = {NO, NO};
    uint8_t *halves = buffer;
    BOOL *ok = results;
    memcpy(halves, key, 32);
    dispatch_apply(2, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t half) {
        CCCryptorRef cryptor = NULL;
        if (CCCryptorCreateWithMode(kCCEncrypt, kCCModeECB, kCCAlgorithmAES, ccNoPadding, NULL, seed, 32, NULL, 0, 0, 0,
                                    &cryptor) != kCCSuccess)
            return;
        uint8_t a[16], b[16];
        memcpy(a, halves + 16 * half, 16);
        BOOL good = YES;
        size_t moved = 0;
        for (uint64_t i = 0; i < rounds && good; i++) {
            good = CCCryptorUpdate(cryptor, a, 16, b, 16, &moved) == kCCSuccess && moved == 16;
            memcpy(a, b, 16);
        }
        CCCryptorRelease(cryptor);
        memcpy(halves + 16 * half, a, 16);
        wipe(a, sizeof a);
        wipe(b, sizeof b);
        ok[half] = good;
        scrub();
    });
    if (ok[0] && ok[1]) sha256(halves, 32, key);
    wipe(buffer, sizeof buffer);
    scrub();
    return ok[0] && ok[1];
}
