@import Foundation;

#include "refs.h"

static NSDictionary *referenceFields(void) {
    return @{@"T": @"Title", @"U": @"UserName", @"P": @"Password", @"A": @"URL", @"N": @"Notes"};
}

BOOL hasReference(NSString *value) {
    return value && [value rangeOfString:@"{REF:" options:NSCaseInsensitiveSearch].location != NSNotFound;
}

static KPEntry *referenceTarget(KPDatabase *db, NSString *searchIn, NSString *text, NSMutableDictionary *maps) {
    if ([searchIn isEqualToString:@"I"]) {
        NSMutableString *digits = [NSMutableString string];
        for (NSUInteger i = 0; i < text.length && digits.length < 40; i++) {
            unichar ch = [text characterAtIndex:i];
            if (ch < 128 && hexDigit((uint8_t)ch) >= 0) [digits appendFormat:@"%C", ch];
        }
        if (digits.length == 31) [digits insertString:@"0" atIndex:0];
        return digits.length == 32 ? db.byUUID[digits.lowercaseString] : nil;
    }
    NSMutableDictionary *map = maps[searchIn];
    if (!map) {
        map = maps[searchIn] = keyedDictionary();
        NSString *key = referenceFields()[searchIn];
        for (KPEntry *e in db.searchOrder)
            for (NSString *value in key ? @[e.strings[key] ?: @""] : e.strings.allValues)
                if (!map[value]) map[value] = e;
    }
    return map[text];
}

static BOOL referenceParts(NSString *group, NSString **wanted, NSString **searchIn, NSString **search) {
    if (group.length < 10 || ![group hasPrefix:@"{REF:"] || [group characterAtIndex:6] != '@' || [group characterAtIndex:8] != ':')
        return NO;
    unichar letters[2] = {[group characterAtIndex:5], [group characterAtIndex:7]};
    for (int k = 0; k < 2; k++)
        if (letters[k] >= 'a' && letters[k] <= 'z') letters[k] -= 'a' - 'A';
    *wanted = [NSString stringWithCharacters:letters length:1];
    *searchIn = [NSString stringWithCharacters:letters + 1 length:1];
    *search = [group substringWithRange:NSMakeRange(9, group.length - 10)];
    return [@"TUPANI" rangeOfString:*wanted options:NSLiteralSearch].location != NSNotFound &&
           [@"TUPANIO" rangeOfString:*searchIn options:NSLiteralSearch].location != NSNotFound &&
           [*search rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"{}"]].location == NSNotFound &&
           (*search).length > 0;
}

NSString *resolve(KPDatabase *db, NSString *value) {
    if (!hasReference(value)) return value;
    NSMutableDictionary *maps = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    NSMutableArray<NSMutableString *> *outputs = [NSMutableArray array];
    NSUInteger positions[8] = {0}, replacements = 0;
    uint32_t *closes[8] = {NULL};
    BOOL failed = NO;
    NSString *pending = value;
    while (!failed) {
        if (pending) {
            if (pending.length > maxResolvedLength || texts.count >= 5 || ([pending hasPrefix:@"\\{"] && [pending hasSuffix:@"\\}"])) {
                failed = YES;
                break;
            }
            positions[texts.count] = 0;
            NSUInteger n = pending.length, top = 0;
            uint32_t *pairs = closes[texts.count] = calloc(n ? n : 1, sizeof(uint32_t));
            uint32_t *stack = calloc(n ? n : 1, sizeof(uint32_t));
            if (!pairs || !stack) {
                free(stack);
                failed = YES;
                break;
            }
            for (NSUInteger i = 0; i < n; i++) {
                unichar ch = [pending characterAtIndex:i];
                pairs[i] = UINT32_MAX;
                if (ch == '{') stack[top++] = (uint32_t)i;
                else if (ch == '}' && top) pairs[stack[--top]] = (uint32_t)i;
            }
            free(stack);
            [texts addObject:pending];
            [outputs addObject:[NSMutableString string]];
            pending = nil;
        }
        NSUInteger level = texts.count - 1;
        NSString *text = texts[level];
        NSMutableString *out = outputs[level];
        NSUInteger at = positions[level], length = text.length;
        NSRange open = [text rangeOfString:@"{" options:NSLiteralSearch range:NSMakeRange(at, length - at)];
        if (open.location == NSNotFound) {
            if (length - at > maxResolvedLength - out.length) {
                failed = YES;
                break;
            }
            [out appendString:[text substringFromIndex:at]];
            free(closes[level]);
            closes[level] = NULL;
            [texts removeLastObject];
            [outputs removeLastObject];
            if (!level) {
                value = out;
                break;
            }
            NSMutableString *parent = outputs[level - 1];
            if (out.length > maxResolvedLength - parent.length) failed = YES;
            else [parent appendString:out];
            continue;
        }
        NSUInteger close = closes[level][open.location];
        if (close == UINT32_MAX && hasReference([text substringWithRange:NSMakeRange(open.location, MIN((NSUInteger)5, length - open.location))])) {
            failed = YES;
            break;
        }
        NSUInteger end = close == UINT32_MAX ? open.location + 1 : open.location;
        if (end - at > maxResolvedLength - out.length) {
            failed = YES;
            break;
        }
        [out appendString:[text substringWithRange:NSMakeRange(at, end - at)]];
        positions[level] = close == UINT32_MAX ? end : close + 1;
        if (close == UINT32_MAX) continue;
        NSString *group = [text substringWithRange:NSMakeRange(open.location, close + 1 - open.location)];
        NSString *wanted, *searchIn, *search;
        if (!hasReference(group)) {
            if (group.length > maxResolvedLength - out.length) failed = YES;
            else [out appendString:group];
            continue;
        }
        if (!referenceParts(group, &wanted, &searchIn, &search) || ++replacements > maxReplacements) {
            failed = YES;
            break;
        }
        KPEntry *target = referenceTarget(db, searchIn, search, maps);
        NSString *key = referenceFields()[wanted];
        NSString *replacement = !target ? @"" : key ? target.strings[key] ?: @"" : target.uuid;
        if (hasReference(replacement)) {
            pending = replacement;
            continue;
        }
        if (replacement.length > maxResolvedLength - out.length) failed = YES;
        else [out appendString:replacement];
    }
    for (NSUInteger i = 0; i < 8; i++) free(closes[i]);
    return failed ? nil : value;
}
