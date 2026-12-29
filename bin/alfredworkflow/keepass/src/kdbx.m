@import CommonCrypto;
@import Foundation;
#include <sys/stat.h>
#include <unistd.h>

#include "kdbx.h"
#include "keyfile.h"
#include "model.h"

typedef struct {
    const uint8_t *p;
    size_t n, at;
} Cursor;

static BOOL take(Cursor *c, size_t len, const uint8_t **out) {
    if (len > c->n - c->at) return NO;
    *out = c->p + c->at;
    c->at += len;
    return YES;
}

typedef struct {
    uint8_t cipher[16];
    BOOL hasCipher;
    uint32_t compression;
    BOOL hasCompression;
    NSData *masterSeed, *iv, *kdf, *transformSeed, *startBytes;
    Buffer streamKey;
    uint64_t transformRounds;
    BOOL hasRounds;
    uint32_t streamID;
    BOOL hasStreamID;
} Header;

static const uint8_t cipherAES[16] = {0x31, 0xc1, 0xf2, 0xe6, 0xbf, 0x71, 0x43, 0x50,
                                      0xbe, 0x58, 0x05, 0x21, 0x6a, 0xfc, 0x5a, 0xff};
static const uint8_t cipherChaCha[16] = {0xd6, 0x03, 0x8a, 0x2b, 0x8b, 0x6f, 0x4c, 0xb5,
                                         0xa5, 0x24, 0x33, 0x9a, 0x31, 0xdb, 0xb5, 0x9a};
static const uint8_t cipherTwofish[16] = {0xad, 0x68, 0xf2, 0x9f, 0x57, 0x6f, 0x4b, 0xb9,
                                          0xa3, 0x6a, 0xd4, 0x7a, 0xf9, 0x65, 0x34, 0x6c};
static const uint8_t kdfAES[16] = {0xc9, 0xd9, 0xf3, 0x9a, 0x62, 0x8a, 0x44, 0x60,
                                   0xbf, 0x74, 0x0d, 0x08, 0xc1, 0x8a, 0x4f, 0xea};
static const uint8_t kdfAES4[16] = {0x7c, 0x02, 0xbb, 0x82, 0x79, 0xa7, 0x4a, 0xc0,
                                    0x92, 0x7d, 0x11, 0x4a, 0x00, 0x64, 0x82, 0x38};
static const uint8_t kdfArgon2d[16] = {0xef, 0x63, 0x6d, 0xdf, 0x8c, 0x29, 0x44, 0x4b,
                                       0x91, 0xf7, 0xa9, 0xa4, 0x03, 0xe3, 0x0a, 0x0c};
static const uint8_t kdfArgon2id[16] = {0x9e, 0x29, 0x8b, 0x19, 0x56, 0xdb, 0x47, 0x73,
                                        0xb2, 0x3d, 0xfc, 0x3e, 0xc6, 0xf0, 0xa1, 0xe6};

static NSDictionary<NSString *, id> *variantDictionary(NSData *data) {
    Cursor c = {data.bytes, data.length, 0};
    const uint8_t *p;
    if (!take(&c, 2, &p) || p[1] != 0x01) return nil;
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (NSUInteger count = 0;; count++) {
        if (!take(&c, 1, &p) || count > 32) return nil;
        uint8_t type = p[0];
        if (type == 0) return result;
        if (!take(&c, 4, &p)) return nil;
        uint32_t keyLength = le32(p);
        if (keyLength == 0 || keyLength > 1024 || !take(&c, keyLength, &p)) return nil;
        NSString *key = [[NSString alloc] initWithBytes:p length:keyLength encoding:NSUTF8StringEncoding];
        if (!take(&c, 4, &p)) return nil;
        uint32_t valueLength = le32(p);
        if (!take(&c, valueLength, &p)) return nil;
        if (!key || result[key]) return nil;
        id value;
        switch (type) {
            case 0x04:
            case 0x0C:
                if (valueLength != 4) return nil;
                value = @(le32(p));
                break;
            case 0x05:
            case 0x0D:
                if (valueLength != 8) return nil;
                value = @(le64(p));
                break;
            case 0x08:
                if (valueLength != 1) return nil;
                value = @(p[0] != 0);
                break;
            case 0x18:
                value = [[NSString alloc] initWithBytes:p length:valueLength encoding:NSUTF8StringEncoding] ?: @"";
                break;
            case 0x42:
                value = [NSData dataWithBytes:p length:valueLength];
                break;
            default:
                continue;
        }
        result[key] = value;
    }
}

static BOOL number(id value, uint64_t *out) {
    if (![value isKindOfClass:NSNumber.class] || !strcmp([value objCType], @encode(BOOL))) return NO;
    *out = [value unsignedLongLongValue];
    return YES;
}

static BOOL deriveKey(Header *h, BOOL kdbx4, uint8_t key[32], NSString **error) {
    if (!kdbx4) {
        if (h->transformSeed.length != 32 || !h->hasRounds) return fail(error, msgCorrupt);
        if (h->transformRounds > maxAesRounds) return fail(error, @"The database's AES-KDF rounds exceed this workflow's limit.");
        return aesKdf(h->transformSeed.bytes, h->transformRounds, key) ?: fail(error, msgCorrupt);
    }
    NSDictionary *params = variantDictionary(h->kdf);
    NSData *uuid = params[@"$UUID"];
    if (![uuid isKindOfClass:NSData.class] || uuid.length != 16) return fail(error, msgCorrupt);
    if (!memcmp(uuid.bytes, kdfAES, 16) || !memcmp(uuid.bytes, kdfAES4, 16)) {
        NSData *seed = params[@"S"];
        uint64_t rounds;
        if (![seed isKindOfClass:NSData.class] || seed.length != 32 || !number(params[@"R"], &rounds))
            return fail(error, msgCorrupt);
        if (rounds > maxAesRounds) return fail(error, @"The database's AES-KDF rounds exceed this workflow's limit.");
        return aesKdf(seed.bytes, rounds, key) ?: fail(error, msgCorrupt);
    }
    uint32_t type;
    if (!memcmp(uuid.bytes, kdfArgon2d, 16)) type = 0;
    else if (!memcmp(uuid.bytes, kdfArgon2id, 16)) type = 2;
    else return fail(error, @"The database uses an unsupported key derivation function.");
    NSData *salt = params[@"S"], *secret = params[@"K"], *associated = params[@"A"];
    uint64_t lanes, memory, passes, version;
    if (![salt isKindOfClass:NSData.class] || !number(params[@"P"], &lanes) || !number(params[@"M"], &memory) ||
        !number(params[@"I"], &passes) || !number(params[@"V"], &version))
        return fail(error, msgCorrupt);
    if ((secret && ![secret isKindOfClass:NSData.class]) || (associated && ![associated isKindOfClass:NSData.class]))
        return fail(error, msgCorrupt);
    if (version != 0x10 && version != 0x13) return fail(error, @"The database uses an unsupported Argon2 version.");
    if (salt.length < 8 || lanes < 1 || passes < 1 || memory / 1024 < 8 * lanes)
        return fail(error, msgCorrupt);
    uint64_t memoryKiB = memory / 1024;
    if (lanes > maxArgon2Lanes || memory > maxArgon2Memory || passes > maxArgon2Passes ||
        (memoryKiB + 64) * passes > maxArgon2Work)
        return fail(error, @"The database's Argon2 parameters exceed this workflow's limits.");
    uint8_t composite[32];
    memcpy(composite, key, 32);
    BOOL ok = argon2(type, (uint32_t)version, composite, 32, salt, secret, associated, (uint32_t)lanes,
                     (uint32_t)memoryKiB, (uint32_t)passes, key);
    wipe(composite, sizeof composite);
    return ok ?: fail(error, @"Not enough memory to unlock the database.");
}

static BOOL readHeader(Cursor *c, BOOL kdbx4, Header *h, NSString **error) {
    const uint8_t *p;
    uint32_t seen = 0;
    for (;;) {
        if (!take(c, 1, &p)) return fail(error, msgCorrupt);
        uint8_t field = p[0];
        size_t size;
        if (kdbx4) {
            if (!take(c, 4, &p)) return fail(error, msgCorrupt);
            size = le32(p);
        } else {
            if (!take(c, 2, &p)) return fail(error, msgCorrupt);
            size = le16(p);
        }
        if (!take(c, size, &p)) return fail(error, msgCorrupt);
        if (field <= 11) {
            if (seen & (1u << field)) return fail(error, msgCorrupt);
            seen |= 1u << field;
        }
        NSData *data = field == 4 || field == 5 || field == 7 || field == 9 || field == 11 ? [NSData dataWithBytes:p length:size] : nil;
        switch (field) {
            case 0:
                return YES;
            case 2:
                if (size != 16) return fail(error, msgCorrupt);
                memcpy(h->cipher, p, 16);
                h->hasCipher = YES;
                break;
            case 3:
                if (size != 4) return fail(error, msgCorrupt);
                h->compression = le32(p);
                h->hasCompression = YES;
                break;
            case 4:
                h->masterSeed = data;
                break;
            case 5:
                h->transformSeed = data;
                break;
            case 6:
                if (size != 8) return fail(error, msgCorrupt);
                h->transformRounds = le64(p);
                h->hasRounds = YES;
                break;
            case 7:
                h->iv = data;
                break;
            case 8:
                if (!bufferAppend(&h->streamKey, p, size, 1u << 16)) return fail(error, msgCorrupt);
                break;
            case 9:
                h->startBytes = data;
                break;
            case 10:
                if (size != 4) return fail(error, msgCorrupt);
                h->streamID = le32(p);
                h->hasStreamID = YES;
                break;
            case 11:
                h->kdf = data;
                break;
            default:
                break;
        }
    }
}


static BOOL knownCipher(const uint8_t cipher[16], NSString **error) {
    if (!memcmp(cipher, cipherAES, 16) || !memcmp(cipher, cipherChaCha, 16)) return YES;
    if (!memcmp(cipher, cipherTwofish, 16)) return fail(error, @"Twofish-encrypted databases are not supported.");
    return fail(error, @"The database uses an unsupported cipher.");
}

static BOOL decrypt(const uint8_t cipher[16], const uint8_t key[32], NSData *iv, const uint8_t *in, size_t n,
                    Buffer *out, NSString **error) {
    if (!knownCipher(cipher, error)) return NO;
    if (!in || !n) return fail(error, msgCorrupt);
    if (!memcmp(cipher, cipherAES, 16)) {
        if (iv.length != 16 || n % 16) return fail(error, msgCorrupt);
        if (!bufferReserve(out, n, maxPayloadSize)) return fail(error, msgCorrupt);
        size_t moved = 0;
        CCCryptorStatus status = CCCrypt(kCCDecrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding, key, 32, iv.bytes, in, n,
                                         out->p, out->cap, &moved);
        if (status != kCCSuccess) {
            wipe(out->p, out->cap);
            return fail(error, msgCorrupt);
        }
        out->n = moved;
        return YES;
    }
    if (iv.length != 12) return fail(error, msgCorrupt);
    if (!bufferAppend(out, in, n, maxPayloadSize)) return fail(error, msgCorrupt);
    Stream s;
    chachaInit(&s, key, iv.bytes, 0);
    streamXor(&s, out->p, out->n);
    wipe(&s, sizeof s);
    return YES;
}

static BOOL startBytesMatch(const uint8_t cipher[16], const uint8_t key[32], NSData *iv, const uint8_t *in, size_t n,
                            NSData *expected, NSString **error) {
    if (!knownCipher(cipher, error)) return NO;
    if (!in || n < 32 || expected.length != 32) return fail(error, msgCorrupt);
    uint8_t head[32];
    BOOL ok = NO;
    if (!memcmp(cipher, cipherAES, 16)) {
        size_t moved = 0;
        ok = iv.length == 16 && CCCrypt(kCCDecrypt, kCCAlgorithmAES, 0, key, 32, iv.bytes, in, 32, head, 32, &moved) ==
                                    kCCSuccess && moved == 32;
    } else if (iv.length == 12) {
        Stream s;
        memcpy(head, in, 32);
        chachaInit(&s, key, iv.bytes, 0);
        streamXor(&s, head, 32);
        wipe(&s, sizeof s);
        ok = YES;
    }
    BOOL match = ok && macEqual(head, expected.bytes, 32);
    wipe(head, sizeof head);
    if (!ok) return fail(error, msgCorrupt);
    return match ?: fail(error, msgWrongKey);
}

static BOOL innerStream(uint32_t streamID, const uint8_t *streamKey, size_t streamKeyLength, Stream *stream,
                        NSString **error) {
    if (!streamKey || !streamKeyLength) return fail(error, msgCorrupt);
    if (streamID == 3) {
        uint8_t digest[64];
        CC_SHA512(streamKey, (CC_LONG)streamKeyLength, digest);
        chachaInit(stream, digest, digest + 32, 0);
        wipe(digest, sizeof digest);
        return YES;
    }
    if (streamID == 2) {
        static const uint8_t nonce[8] = {0xE8, 0x30, 0x09, 0x4B, 0x97, 0x20, 0x5D, 0x2A};
        uint8_t digest[32];
        sha256(streamKey, streamKeyLength, digest);
        salsaInit(stream, digest, nonce);
        wipe(digest, sizeof digest);
        return YES;
    }
    return fail(error, @"The database uses an unsupported protected-value stream.");
}

static BOOL compositeKey(NSString *password, BOOL emptyPassword, NSData *keyFile, uint8_t out[32]) {
    uint8_t joined[64];
    size_t n = 0;
    if (password.length || emptyPassword) {
        NSUInteger length = [password lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        uint8_t *bytes = malloc(length + 1);
        if (!bytes) return NO;
        NSUInteger used = 0;
        BOOL ok = !length || ([password getBytes:bytes maxLength:length usedLength:&used encoding:NSUTF8StringEncoding
                                         options:0 range:NSMakeRange(0, password.length) remainingRange:NULL] &&
                              used == length);
        if (ok) sha256(bytes, used, joined);
        wipe(bytes, length + 1);
        free(bytes);
        if (!ok) return NO;
        n = 32;
    }
    if (keyFile.length == 32) {
        memcpy(joined + n, keyFile.bytes, 32);
        n += 32;
    }
    sha256(joined, n, out);
    wipe(joined, sizeof joined);
    return YES;
}

static BOOL readFile(NSString *path, Buffer *out, NSString **error) {
    struct stat st;
    int fd = openRegular(path, &st);
    if (fd < 0)
        return fail(error, errno == ENOENT    ? @"The database file doesn't exist."
                           : errno == EFTYPE ? @"The database path isn't a file."
                                             : @"The database file can't be read.");
    if ((uint64_t)st.st_size > maxFileSize) {
        close(fd);
        return fail(error, @"The database file is too large.");
    }
    BOOL ok = bufferReserve(out, (size_t)st.st_size + 1, maxFileSize + 1) && readAll(fd, out, maxFileSize + 1);
    close(fd);
    if (!ok) return fail(error, out->n > maxFileSize ? @"The database file is too large." : @"The database file can't be read.");
    return YES;
}

static KPDatabase *openWithKey(NSString *path, const uint8_t composite[32], NSString **error) {
    Buffer file = {0}, payload = {0}, plain = {0}, xml = {0};
    Header h = {0};
    uint8_t key[32] = {0}, encKey[32] = {0}, hmacBase[64] = {0}, blockKey[64] = {0}, headerDigest[32] = {0};
    Stream stream = {0};
    CC_SHA256_CTX sha;
    CC_SHA512_CTX sha512;
    memset(&sha, 0, sizeof sha);
    memset(&sha512, 0, sizeof sha512);
    KPDatabase *db = nil;
    NSString *failure = nil;
    @autoreleasepool {
        do {
            if (!readFile(path, &file, &failure)) break;
            Cursor c = {file.p, file.n, 0};
            const uint8_t *p;
            if (!take(&c, 12, &p)) {
                failure = msgCorrupt;
                break;
            }
            uint32_t sig1 = le32(p), sig2 = le32(p + 4), version = le32(p + 8);
            if (sig1 != 0x9AA2D903) {
                failure = @"This file isn't a KeePass database.";
                break;
            }
            if (sig2 == 0xB54BFB65) {
                failure = @"KeePass 1 databases (.kdb) are not supported.";
                break;
            }
            if (sig2 != 0xB54BFB67) {
                failure = @"This file isn't a KeePass database.";
                break;
            }
            uint32_t major = version >> 16;
            if (major != 3 && major != 4) {
                failure = [NSString stringWithFormat:@"KDBX %u.%u databases are not supported.", major, version & 0xFFFF];
                break;
            }
            BOOL kdbx4 = major == 4;
            if (!readHeader(&c, kdbx4, &h, &failure)) break;
            size_t headerLength = c.at;
            if (!h.hasCipher || h.masterSeed.length != 32 || !h.iv.length || (kdbx4 && !h.kdf) ||
                (h.hasCompression && h.compression > 1)) {
                failure = h.hasCompression && h.compression > 1 ? @"The database uses an unsupported compression." : msgCorrupt;
                break;
            }
            if (!knownCipher(h.cipher, &failure)) break;
            sha256(file.p, headerLength, headerDigest);
            const uint8_t *headerHash = NULL, *headerMac = NULL;
            if (kdbx4) {
                if (!take(&c, 32, &headerHash) || !take(&c, 32, &headerMac) || !macEqual(headerDigest, headerHash, 32)) {
                    failure = msgCorrupt;
                    break;
                }
            }
            memcpy(key, composite, 32);
            if (!deriveKey(&h, kdbx4, key, &failure)) break;
            CC_SHA256_Init(&sha);
            CC_SHA256_Update(&sha, h.masterSeed.bytes, 32);
            CC_SHA256_Update(&sha, key, 32);
            CC_SHA256_Final(encKey, &sha);
            wipe(&sha, sizeof sha);

            if (kdbx4) {
                CC_SHA512_Init(&sha512);
                CC_SHA512_Update(&sha512, h.masterSeed.bytes, 32);
                CC_SHA512_Update(&sha512, key, 32);
                CC_SHA512_Update(&sha512, "\x01", 1);
                CC_SHA512_Final(hmacBase, &sha512);
                uint8_t index[8], mac[32];
                put64(index, UINT64_MAX);
                CC_SHA512_Init(&sha512);
                CC_SHA512_Update(&sha512, index, 8);
                CC_SHA512_Update(&sha512, hmacBase, 64);
                CC_SHA512_Final(blockKey, &sha512);
                CCHmac(kCCHmacAlgSHA256, blockKey, 64, file.p, headerLength, mac);
                if (!macEqual(mac, headerMac, 32)) {
                    failure = msgWrongKey;
                    break;
                }
                BOOL ok = bufferReserve(&payload, MIN(c.n - c.at, maxPayloadSize), maxPayloadSize);
                for (uint64_t block = 0; ok; block++) {
                    const uint8_t *blockMac, *sizeBytes, *data;
                    if (!take(&c, 32, &blockMac) || !take(&c, 4, &sizeBytes)) {
                        ok = NO;
                        break;
                    }
                    uint32_t size = le32(sizeBytes);
                    if (!take(&c, size, &data)) {
                        ok = NO;
                        break;
                    }
                    put64(index, block);
                    CC_SHA512_Init(&sha512);
                    CC_SHA512_Update(&sha512, index, 8);
                    CC_SHA512_Update(&sha512, hmacBase, 64);
                    CC_SHA512_Final(blockKey, &sha512);
                    CCHmacContext hmac;
                    CCHmacInit(&hmac, kCCHmacAlgSHA256, blockKey, 64);
                    CCHmacUpdate(&hmac, index, 8);
                    CCHmacUpdate(&hmac, sizeBytes, 4);
                    CCHmacUpdate(&hmac, data, size);
                    CCHmacFinal(&hmac, mac);
                    wipe(&hmac, sizeof hmac);
                    if (!macEqual(mac, blockMac, 32)) {
                        ok = NO;
                        break;
                    }
                    if (size == 0) break;
                    if (!bufferAppend(&payload, data, size, maxPayloadSize)) {
                        ok = NO;
                        failure = msgTooLarge;
                        break;
                    }
                }
                wipe(&sha512, sizeof sha512);
                if (!ok) {
                    failure = failure ?: msgCorrupt;
                    break;
                }
                bufferFree(&file);
                if (!decrypt(h.cipher, encKey, h.iv, payload.p, payload.n, &plain, &failure)) break;
                bufferFree(&payload);
            } else {
                if (h.startBytes.length != 32 || !h.hasStreamID) {
                    failure = msgCorrupt;
                    break;
                }
                if (!startBytesMatch(h.cipher, encKey, h.iv, c.p + c.at, c.n - c.at, h.startBytes, &failure)) break;
                if (!decrypt(h.cipher, encKey, h.iv, c.p + c.at, c.n - c.at, &plain, &failure)) break;
                bufferFree(&file);
                if (plain.n < 32 || !macEqual(plain.p, h.startBytes.bytes, 32)) {
                    failure = msgCorrupt;
                    break;
                }
                Cursor b = {plain.p, plain.n, 32};
                BOOL ok = bufferReserve(&payload, plain.n, maxPayloadSize);
                for (uint32_t expected = 0;; expected++) {
                    const uint8_t *q, *hash, *data;
                    if (!take(&b, 4, &q) || le32(q) != expected || !take(&b, 32, &hash) || !take(&b, 4, &q)) {
                        ok = NO;
                        break;
                    }
                    uint32_t size = le32(q);
                    if (size > INT32_MAX || !take(&b, size, &data)) {
                        ok = NO;
                        break;
                    }
                    if (size == 0) {
                        static const uint8_t zeros[32] = {0};
                        ok = macEqual(hash, zeros, 32);
                        break;
                    }
                    uint8_t digest[32];
                    sha256(data, size, digest);
                    if (!macEqual(digest, hash, 32) || !bufferAppend(&payload, data, size, maxPayloadSize)) {
                        ok = NO;
                        break;
                    }
                }
                if (!ok) {
                    failure = msgCorrupt;
                    break;
                }
                bufferFree(&plain);
                plain = payload;
                payload = (Buffer){0};
            }

            if (!plain.n) {
                failure = msgCorrupt;
                break;
            }
            if (h.compression == 1) {
                BOOL tooLarge = NO;
                bufferReserve(&xml, MIN(plain.n + (plain.n >> 2), maxPayloadSize), maxPayloadSize);
                if (!gunzip(plain.p, plain.n, &xml, &tooLarge)) {
                    failure = tooLarge ? msgTooLarge : msgCorrupt;
                    break;
                }
                bufferFree(&plain);
            } else {
                xml = plain;
                plain = (Buffer){0};
            }
            const uint8_t *content = xml.p;
            size_t contentLength = xml.n;
            if (!content || !contentLength) {
                failure = msgCorrupt;
                break;
            }

            NSMutableArray<NSData *> *binaries = [NSMutableArray array];
            size_t binaryBytes = 0;
            uint32_t streamID = h.streamID;
            const uint8_t *streamKey = h.streamKey.p;
            size_t streamKeyLength = h.streamKey.n;
            Cursor x = {content, contentLength, 0};
            if (kdbx4) {
                BOOL ok = YES, haveID = NO;
                streamKey = NULL;
                streamKeyLength = 0;
                streamID = 0;
                for (;;) {
                    const uint8_t *q, *data;
                    if (!take(&x, 1, &q)) {
                        ok = NO;
                        break;
                    }
                    uint8_t field = q[0];
                    if (!take(&x, 4, &q)) {
                        ok = NO;
                        break;
                    }
                    uint32_t size = le32(q);
                    if (!take(&x, size, &data)) {
                        ok = NO;
                        break;
                    }
                    if (field == 0) break;
                    if (field == 1) {
                        if (size != 4 || haveID) {
                            ok = NO;
                            break;
                        }
                        haveID = YES;
                        streamID = le32(data);
                    } else if (field == 2) {
                        if (streamKey) {
                            ok = NO;
                            break;
                        }
                        streamKey = data;
                        streamKeyLength = size;
                    } else if (field == 3) {
                        if (size < 1 || binaries.count >= maxBinaries) {
                            ok = NO;
                            break;
                        }
                        binaryBytes += size;
                        [binaries addObject:[NSData dataWithBytes:data + 1 length:size - 1]];
                    }
                }
                if (!ok) {
                    failure = msgCorrupt;
                    break;
                }
            }
            if (!innerStream(streamID, streamKey, streamKeyLength, &stream, &failure)) break;
            bufferFree(&h.streamKey);

            if (x.at >= contentLength || !plainXML(content + x.at, contentLength - x.at)) {
                failure = msgCorrupt;
                break;
            }
            db = parseDatabase(content + x.at, contentLength - x.at, &stream, binaries, binaryBytes, kdbx4, headerDigest,
                               &failure);
        } while (0);
    }
    wipe(key, sizeof key);
    wipe(encKey, sizeof encKey);
    wipe(hmacBase, sizeof hmacBase);
    wipe(blockKey, sizeof blockKey);
    wipe(&stream, sizeof stream);
    wipe(&sha, sizeof sha);
    wipe(&sha512, sizeof sha512);
    bufferFree(&h.streamKey);
    bufferFree(&file);
    bufferFree(&payload);
    bufferFree(&plain);
    bufferFree(&xml);
    if (!db) fail(error, failure ?: msgCorrupt);
    return db;
}

KPDatabase *openDatabase(NSString *path, NSString *password, NSString *keyFilePath, BOOL preferEmpty, NSString **error) {
    NSData *keyFile = nil;
    if (keyFilePath.length) {
        keyFile = keyFileKey(keyFilePath, error);
        if (!keyFile) return nil;
    }
    if (!password.length && !keyFile) {
        fail(error, @"Choose a key file in Workflow Configuration.");
        return nil;
    }
    uint8_t composite[32];
    KPDatabase *db = nil;
    NSString *failure = nil;
    BOOL retry = keyFile && !password.length, empty = retry && preferEmpty;
    if (compositeKey(password, empty, keyFile, composite)) {
        db = openWithKey(path, composite, &failure);
        if (!db && retry && [failure isEqualToString:msgWrongKey] && compositeKey(@"", !empty, keyFile, composite)) {
            empty = !empty;
            db = openWithKey(path, composite, &failure);
        }
    }
    wipe(composite, sizeof composite);
    db.emptyPassword = empty;
    if (keyFile) wipe((void *)keyFile.bytes, keyFile.length);
    if (!db) fail(error, failure ?: msgCorrupt);
    return db;
}
