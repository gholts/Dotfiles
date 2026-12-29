@import Foundation;

#include "cache.h"
#include "detail.h"
#include "display.h"
#include "fields.h"
#include "refs.h"
#include "totp.h"

static NSDictionary *row(NSString *field, NSString *label, NSString *value, NSString *action, BOOL secret, BOOL shown) {
    return @{
        @"uid": field,
        @"field": field,
        @"action": action,
        @"secret": secret ? @"1" : @"0",
        @"shown": shown ? @"1" : @"0",
        @"label.text": displayedLine(label),
        @"value.text": displayedLine(value),
        @"value.font": shown && secret ? @{@"monospaced": @YES, @"size": @15} : @{@"size": @15},
    };
}

static NSDictionary *fieldsConstraints(NSUInteger count) {
    NSUInteger shown = MIN(count, (NSUInteger)9);
    return @{@"region": @"centre", @"size": @{@"height": @(MAX(shown, (NSUInteger)1) * 40 + 8)}};
}

static NSString *oneLine(NSString *text) {
    NSArray *lines = [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
    NSMutableArray *kept = [NSMutableArray array];
    for (NSString *line in lines) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (trimmed.length) [kept addObject:trimmed];
    }
    return [kept componentsJoinedByString:@"  "];
}

static NSMutableArray *rows(NSDictionary *e, NSDictionary<NSString *, NSString *> *values) {
    NSMutableArray *rows = [NSMutableArray array];
    for (NSArray *f in @[@[@"username", @"Username"], @[@"password", @"Password"]]) {
        BOOL secret = [f[0] isEqualToString:@"password"] ? [e[@"password"] boolValue] : isHidden(e, f[0]);
        NSString *value = [f[0] isEqualToString:@"password"] ? @"" : e[f[0]];
        if (secret) [rows addObject:row(f[0], f[1], mask, @"copy", YES, NO)];
        else if (value.length) [rows addObject:row(f[0], f[1], value, @"copy", NO, NO)];
    }
    if ([e[@"hasUrl"] boolValue]) {
        BOOL secret = values ? !values[@"url"] : isHidden(e, @"url");
        NSString *value = secret ? mask : values ? values[@"url"] : [e[@"host"] length] ? e[@"host"] : mask;
        [rows addObject:row(@"url", @"URL", value, @"copy", secret, NO)];
    }
    if ([e[@"notes"] boolValue]) [rows addObject:row(@"notes", @"Notes", mask, @"copy", YES, NO)];
    for (NSDictionary *a in e[@"attributes"]) {
        NSString *field = [@"attribute:" stringByAppendingString:a[@"id"]];
        [rows addObject:row(field, a[@"name"], values[field] ?: mask, @"copy", !values[field], NO)];
    }
    for (NSDictionary *a in e[@"attachments"])
        [rows addObject:row([@"attachment:" stringByAppendingString:a[@"id"]], @"Attachment", a[@"name"], @"save", NO, NO)];
    return rows;
}

static NSDictionary *uiError(NSString *message) {
    return @{@"update": @{@"ids": @{@"group": @{@"text": message, @"colour": @"systemRedColor"}}}};
}

int view(NSString *uuid) {
    NSString *error = nil;
    NSDictionary *e = findIndexed(uuid, &error);
    if (!e) {
        print(@{@"update": @{@"ids": @{@"title": @{@"text": @"KeePass"}, @"group": @{@"text": error, @"colour": @"systemRedColor"}}}});
        return 0;
    }
    NSArray *data = rows(e, nil);
    print(@{
        @"update": @{
            @"relayout": @YES,
            @"ids": @{
                @"title": @{@"text": displayedLine(displayTitle(e))},
                @"group": @{@"text": displayedLine([e[@"group"] componentsJoinedByString:@" / "])},
                @"fields": @{@"data": @{@"src": data}, @"constraints": fieldsConstraints(data.count)},
            },
        },
    });
    return 0;
}

int load(NSString *uuid) {
    NSString *error = nil;
    KPDatabase *db = nil;
    KPEntry *e = findEntry(&db, uuid, &error);
    if (!e) {
        print(uiError(error));
        return 0;
    }
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    NSMutableDictionary *keys = [NSMutableDictionary dictionaryWithObject:@"URL" forKey:@"url"];
    for (NSString *name in customKeys(e)) keys[[@"attribute:" stringByAppendingString:fieldID(name)]] = name;
    for (NSString *field in keys) {
        NSString *key = keys[field];
        if ([e.protectedKeys containsObject:key] || [key hasPrefix:@"HmacOtp-"] || [key hasPrefix:@"TimeOtp-Secret"]) continue;
        NSString *value = e.strings[key] ?: @"";
        if (!hasReference(value)) values[field] = oneLine(clip(value, 16384));
    }
    NSMutableArray *data = rows(indexEntry(e), values);
    if (hasTotp(e.strings)) {
        [data addObject:row(@"totp", @"TOTP", mask, @"copy", YES, NO)];
        if ([e.strings lengthOf:@"Password"]) [data addObject:row(@"totp-password", @"TOTP + Password", mask, @"copy", YES, NO)];
    }
    if (db.failed) {
        print(uiError(msgCorrupt));
        return 0;
    }
    print(@{
        @"update": @{
            @"relayout": @YES,
            @"ids": @{@"fields": @{@"data": @{@"src": data}, @"constraints": fieldsConstraints(data.count)}},
        },
    });
    return 0;
}

static NSString *labelFor(KPEntry *e, NSString *field) {
    if ([field hasPrefix:@"attribute:"]) return clip(customKey(e, [field substringFromIndex:10]) ?: @"", 256);
    return @{@"password": @"Password", @"username": @"Username", @"url": @"URL", @"notes": @"Notes", @"totp": @"TOTP",
             @"totp-password": @"TOTP + Password"}[field] ?: @"";
}

int reveal(NSString *uuid, NSString *field, NSString *shown) {
    NSString *error = nil;
    KPDatabase *db = nil;
    KPEntry *e = findEntry(&db, uuid, &error);
    BOOL secret = NO;
    NSString *value = e ? secretValue(db, e, field, &secret, &error) : nil;
    if (!value) {
        print(uiError(error));
        return 0;
    }
    if ([field isEqualToString:@"notes"] && ![shown isEqualToString:@"1"]) {
        print(@{@"sheet": @{@"root": @{
            @"type": @"view",
            @"layout": @"stack",
            @"padding": @16,
            @"components": @[@{
                @"type": @"label",
                @"text": displayed(clip(value, 65536)),
                @"linebreak": @"wordwrap",
                @"font": @{@"size": @14},
                @"constraints": @{@"size": @{@"width": @520}},
            }],
        }}});
        return 0;
    }
    if (!secret) {
        print(@{});
        return 0;
    }
    BOOL show = ![shown isEqualToString:@"1"];
    print(@{@"update": @{@"ids": @{@"fields": @{@"data": @{@"modify": @{@"replace": @{@"srcmap": @{
        field: row(field, labelFor(e, field), show ? oneLine(clip(value, 16384)) : mask, @"copy", YES, show)}}}}}}}});
    return 0;
}
