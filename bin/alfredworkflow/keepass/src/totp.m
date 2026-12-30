@import CommonCrypto;
@import Foundation;

#include "totp.h"

typedef struct {
    NSMutableData *key;
    uint32_t digits, period;
    CCHmacAlgorithm algorithm;
    size_t macLength;
    BOOL steam;
} TotpSettings;

static NSDictionary<NSString *, NSString *> *queryItems(NSString *query) {
    NSMutableDictionary *items = keyedDictionary();
    NSArray *pairs = [query componentsSeparatedByString:@"&"];
    if (pairs.count > 64) return nil;
    for (NSString *pair in pairs) {
        NSRange eq = [pair rangeOfString:@"="];
        NSString *name = eq.location == NSNotFound ? pair : [pair substringToIndex:eq.location];
        NSString *value = eq.location == NSNotFound ? @"" : [pair substringFromIndex:eq.location + 1];
        name = [[name stringByReplacingOccurrencesOfString:@"+" withString:@" "] stringByRemovingPercentEncoding] ?: name;
        value = [[value stringByReplacingOccurrencesOfString:@"+" withString:@" "] stringByRemovingPercentEncoding] ?: value;
        if (name.length && !items[name]) items[name] = value;
    }
    return items;
}

static void setAlgorithm(TotpSettings *t, NSString *name) {
    name = name.uppercaseString;
    if ([name isEqualToString:@"SHA512"] || [name isEqualToString:@"HMAC-SHA-512"]) {
        t->algorithm = kCCHmacAlgSHA512;
        t->macLength = 64;
    } else if ([name isEqualToString:@"SHA256"] || [name isEqualToString:@"HMAC-SHA-256"]) {
        t->algorithm = kCCHmacAlgSHA256;
        t->macLength = 32;
    } else {
        t->algorithm = kCCHmacAlgSHA1;
        t->macLength = 20;
    }
}

static uint32_t parseUInt(NSString *s) {
    NSString *trimmed = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSScanner *scanner = [NSScanner scannerWithString:trimmed];
    unsigned long long value = 0;
    if (![scanner scanUnsignedLongLong:&value] || !scanner.atEnd || value > UINT32_MAX) return 0;
    return (uint32_t)value;
}

static NSMutableData *base32(NSString *text) {
    NSMutableData *out = [NSMutableData dataWithLength:text.length + 1];
    if (!out) return nil;
    uint8_t *bytes = out.mutableBytes;
    size_t used = 0;
    uint64_t acc = 0;
    int bits = 0;
    for (NSUInteger i = 0; i < text.length; i++) {
        uint32_t c = [text characterAtIndex:i];
        uint32_t v = (inRange(c, 'A', 'Z') & (c - 'A' + 1u)) | (inRange(c, 'a', 'z') & (c - 'a' + 1u)) |
                     (inRange(c, '2', '7') & (c - '2' + 27u)) | (inRange(c, '0', '0') & 15) | (inRange(c, '1', '1') & 12) |
                     (inRange(c, '8', '8') & 2);
        if (!v) continue;
        acc = (acc << 5 | (v - 1)) & 0xFFFF;
        bits += 5;
        if (bits >= 8) {
            bits -= 8;
            bytes[used++] = (uint8_t)(acc >> bits);
        }
    }
    out.length = used;
    return out;
}

static NSMutableData *utf8Bytes(NSString *text) {
    NSMutableData *out = [NSMutableData dataWithLength:[text lengthOfBytesUsingEncoding:NSUTF8StringEncoding]];
    [text getBytes:out.mutableBytes
             maxLength:out.length
            usedLength:NULL
              encoding:NSUTF8StringEncoding
               options:0
                 range:NSMakeRange(0, text.length)
        remainingRange:NULL];
    return out;
}

static NSArray<NSString *> *keePassSecretKeys(void) {
    return @[@"TimeOtp-Secret", @"TimeOtp-Secret-Hex", @"TimeOtp-Secret-Base32", @"TimeOtp-Secret-Base64"];
}

static NSMutableData *keePassSecret(KPStrings *strings) {
    for (NSString *name in keePassSecretKeys()) {
        if (![strings lengthOf:name]) continue;
        NSString *text = strings[name];
        if ([name isEqualToString:@"TimeOtp-Secret"]) return utf8Bytes(text);
        if ([name isEqualToString:@"TimeOtp-Secret-Base32"]) return base32(text);
        NSMutableData *bytes = utf8Bytes([[text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
            componentsJoinedByString:@""]);
        NSMutableData *out = bytes ? [NSMutableData dataWithLength:bytes.length + 1] : nil;
        if (!out) {
            wipe(bytes.mutableBytes, bytes.length);
            return nil;
        }
        size_t used = 0;
        BOOL ok = [name isEqualToString:@"TimeOtp-Secret-Hex"] ? decodeHexBytes(bytes.bytes, bytes.length, out.mutableBytes, &used)
                                                                : decodeBase64Bytes(bytes.bytes, bytes.length, out.mutableBytes, &used);
        wipe(bytes.mutableBytes, bytes.length);
        if (!ok) {
            wipe(out.mutableBytes, out.length);
            return [NSMutableData data];
        }
        out.length = used;
        return out;
    }
    return nil;
}

static BOOL keePassTotp(KPStrings *strings, TotpSettings *t) {
    NSString *length = strings[@"TimeOtp-Length"], *period = strings[@"TimeOtp-Period"], *algorithm = strings[@"TimeOtp-Algorithm"];
    if (length.length && ((t->digits = parseUInt(length)) < 1 || t->digits > 8)) return NO;
    if (period.length && ((t->period = parseUInt(period)) < 1 || t->period > 86400)) return NO;
    if (algorithm.length) {
        NSString *name = [algorithm stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].uppercaseString;
        if (![@[@"HMAC-SHA-1", @"HMAC-SHA-256", @"HMAC-SHA-512"] containsObject:name]) return NO;
        setAlgorithm(t, name);
    }
    t->key = keePassSecret(strings);
    if (!t->key) strings.failed = YES;
    return !strings.failed && t->key.length > 0;
}

static BOOL totpSettings(KPStrings *strings, TotpSettings *t) {
    NSString *raw = strings[@"TOTP Settings"], *key = raw ? strings[@"TOTP Seed"] : nil;
    NSString *otp = raw ? nil : strings[@"otp"];
    *t = (TotpSettings){.digits = 6, .period = 30};
    setAlgorithm(t, @"SHA1");
    if (strings.failed) return NO;
    BOOL keePass = NO;
    for (NSString *name in keePassSecretKeys()) keePass = keePass || [strings lengthOf:name];
    if (!raw && !otp && keePass) return keePassTotp(strings, t);
    NSString *secret = key ?: @"";
    NSDictionary *items = nil;
    if (!raw) {
        raw = otp;
        if (!raw) return NO;
    }
    if (!raw.length && !key.length) return NO;
    if ([raw rangeOfString:@"otpauth://" options:NSCaseInsensitiveSearch | NSAnchoredSearch].location != NSNotFound) {
        NSRange q = [raw rangeOfString:@"?"];
        items = queryItems(q.location == NSNotFound ? @"" : [raw substringFromIndex:q.location + 1]);
        secret = items[@"secret"] ?: @"";
        t->steam = [items[@"encoder"] isEqualToString:@"steam"];
        if (t->steam) t->digits = 5;
        if (items[@"digits"]) t->digits = parseUInt(items[@"digits"]);
        if (items[@"period"]) t->period = parseUInt(items[@"period"]);
        if (items[@"algorithm"]) setAlgorithm(t, items[@"algorithm"]);
    } else if ((items = queryItems(raw))[@"key"]) {
        secret = items[@"key"];
        if (items[@"size"]) t->digits = parseUInt(items[@"size"]);
        if (items[@"step"]) t->period = parseUInt(items[@"step"]);
        if (items[@"otpHashMode"]) setAlgorithm(t, items[@"otpHashMode"]);
    } else {
        if (!key.length) return NO;
        NSArray *parts = [raw componentsSeparatedByString:@";"];
        if (parts.count >= 2) {
            if ([parts[1] isEqualToString:@"S"]) {
                t->steam = YES;
                t->digits = 5;
            } else {
                t->period = parseUInt(parts[0]);
                t->digits = parseUInt(parts[1]);
            }
        }
    }
    t->digits = MAX(1u, MIN(t->digits, 10u));
    t->period = MAX(1u, MIN(t->period, 86400u));
    t->key = base32(secret);
    if (!t->key) strings.failed = YES;
    return t->key.length > 0;
}

NSString *totpCode(KPStrings *strings, time_t now) {
    TotpSettings t;
    BOOL ok = totpSettings(strings, &t);
    if (!ok) {
        wipe(t.key.mutableBytes, t.key.length);
        return nil;
    }
    uint8_t counter[8];
    uint64_t step = (uint64_t)now / t.period;
    for (int i = 0; i < 8; i++) counter[i] = (uint8_t)(step >> (56 - 8 * i));
    uint8_t mac[64];
    CCHmac(t.algorithm, t.key.bytes, t.key.length, counter, 8, mac);
    wipe(t.key.mutableBytes, t.key.length);
    unsigned offset = mac[t.macLength - 1] & 0x0F;
    uint64_t binary = ((uint64_t)(mac[offset] & 0x7F) << 24) | ((uint64_t)mac[offset + 1] << 16) |
                      ((uint64_t)mac[offset + 2] << 8) | mac[offset + 3];
    wipe(mac, sizeof mac);
    NSString *alphabet = t.steam ? @"23456789BCDFGHJKMNPQRTVWXY" : @"0123456789";
    uint64_t base = alphabet.length, power = 1;
    for (uint32_t i = 0; i < t.digits; i++) power *= base;
    uint64_t value = binary % power;
    unichar chars[10];
    for (uint32_t i = 0; i < t.digits; i++) {
        uint32_t position = t.steam ? i : t.digits - 1 - i;
        chars[position] = [alphabet characterAtIndex:(NSUInteger)(value % base)];
        value /= base;
    }
    NSString *code = [NSString stringWithCharacters:chars length:t.digits];
    wipe(chars, sizeof chars);
    scrub();
    return code;
}

static BOOL present(KPStrings *strings, NSString *name) { return [strings lengthOf:name] || strings[name]; }

BOOL hasTotp(KPEntry *e) {
    KPStrings *strings = e.strings;
    NSArray *names = @[@"TimeOtp-Length", @"TimeOtp-Period", @"TimeOtp-Algorithm"];
    if (present(strings, @"TOTP Settings")) {
        names = @[@"TOTP Settings", @"TOTP Seed"];
    } else if (present(strings, @"otp")) {
        names = @[@"otp"];
    } else {
        BOOL found = NO;
        for (NSString *name in keePassSecretKeys()) found = found || [strings lengthOf:name];
        if (!found) return NO;
        names = [names arrayByAddingObjectsFromArray:keePassSecretKeys()];
    }
    for (NSString *name in names)
        if ([strings lengthOf:name] && [e.protectedKeys containsObject:name]) return YES;
    TotpSettings t;
    BOOL ok = totpSettings(strings, &t);
    wipe(t.key.mutableBytes, t.key.length);
    return ok;
}
