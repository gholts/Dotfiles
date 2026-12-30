@import CommonCrypto;
@import Foundation;
#include <time.h>

#include "fields.h"
#include "refs.h"
#include "totp.h"

static NSSet<NSString *> *standardKeys(void) {
    static NSSet *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = [NSSet setWithArray:@[@"Title", @"UserName", @"Password", @"URL", @"Notes", @"otp", @"TOTP Seed",
                                     @"TOTP Settings", @"TimeOtp-Secret", @"TimeOtp-Secret-Hex", @"TimeOtp-Secret-Base32",
                                     @"TimeOtp-Secret-Base64", @"TimeOtp-Algorithm", @"TimeOtp-Length", @"TimeOtp-Period"]];
    });
    return keys;
}

BOOL isSecretKey(KPEntry *e, NSString *key) {
    return [e.protectedKeys containsObject:key] || [key hasPrefix:@"HmacOtp-"] || [key hasPrefix:@"TimeOtp-Secret"] ||
           hasReference(e.strings[key]) || e.strings.failed;
}

NSString *fieldID(NSString *name) {
    uint8_t bytes[1024], digest[32];
    NSRange left = NSMakeRange(0, name.length);
    NSUInteger used = 0;
    CC_SHA256_CTX sha;
    CC_SHA256_Init(&sha);
    while (left.length && [name getBytes:bytes
                               maxLength:sizeof bytes
                              usedLength:&used
                                encoding:NSUTF8StringEncoding
                                 options:0
                                   range:left
                          remainingRange:&left] && used)
        CC_SHA256_Update(&sha, bytes, (CC_LONG)used);
    CC_SHA256_Final(digest, &sha);
    return hex(digest, 32);
}

NSString *clip(NSString *text, NSUInteger length) {
    if (text.length <= length) return text;
    return [text substringToIndex:[text rangeOfComposedCharacterSequenceAtIndex:length].location];
}

NSArray<NSString *> *customKeys(KPEntry *e) {
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *name in e.strings)
        if (![standardKeys() containsObject:name]) [names addObject:name];
    [names sortUsingSelector:@selector(localizedStandardCompare:)];
    return names.count > 256 ? [names subarrayWithRange:NSMakeRange(0, 256)] : names;
}

NSString *customKey(KPEntry *e, NSString *identifier) {
    for (NSString *name in e.strings)
        if (![standardKeys() containsObject:name] && [fieldID(name) isEqualToString:identifier]) return name;
    return nil;
}

NSString *attachmentNamed(KPEntry *e, NSString *identifier) {
    for (NSString *name in e.attachmentNames)
        if ([fieldID(name) isEqualToString:identifier]) return name;
    return nil;
}

BOOL findField(KPEntry *e, NSString *field, NSString **key, BOOL *secret, NSString **error) {
    if ([field isEqualToString:@"totp"] || [field isEqualToString:@"totp-password"]) {
        *secret = YES;
        return hasTotp(e) ?: fail(error, @"This entry has no valid TOTP.");
    }
    *key = @{@"password": @"Password", @"username": @"UserName", @"url": @"URL", @"notes": @"Notes"}[field];
    if ([field hasPrefix:@"attribute:"]) *key = customKey(e, [field substringFromIndex:10]);
    if (!*key) return fail(error, @"This field no longer exists.");
    *secret = [field isEqualToString:@"password"] || isSecretKey(e, *key);
    return YES;
}

NSString *secretValue(KPDatabase *db, KPEntry *e, NSString *field, BOOL *secret, NSString **error) {
    KPStrings *s = e.strings;
    NSString *key = nil;
    if (!findField(e, field, &key, secret, error)) return nil;
    if (key) {
        NSString *value = resolve(db, s[key] ?: @"");
        if (value && !db.failed) return value;
        fail(error, db.failed ? msgCorrupt : @"This field's references can't be resolved.");
        return nil;
    }
    NSString *code = totpCode(s, time(NULL));
    if (!code || db.failed) {
        fail(error, db.failed ? msgCorrupt : @"This entry has no valid TOTP.");
        return nil;
    }
    if ([field isEqualToString:@"totp"]) return code;
    NSString *password = resolve(db, s[@"Password"] ?: @"");
    if (password && !db.failed) return [code stringByAppendingString:password];
    fail(error, db.failed ? msgCorrupt : @"This field's references can't be resolved.");
    return nil;
}
