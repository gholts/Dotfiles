@import Foundation;

#include "display.h"

void print(id object) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
    if (data) fwrite(data.bytes, 1, data.length, stdout);
}

void say(NSString *message) { printf("%s", message.UTF8String); }

NSString *const mask = @"••••••••";

NSString *displayed(NSString *text) {
    static NSCharacterSet *bidi;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSMutableCharacterSet characterSetWithRange:NSMakeRange(0x202A, 5)];
        [set addCharactersInRange:NSMakeRange(0x2066, 4)];
        [set addCharactersInString:@"\u200E\u200F\u061C"];
        bidi = set;
    });
    if ([text rangeOfCharacterFromSet:bidi].location != NSNotFound)
        text = [[text componentsSeparatedByCharactersInSet:bidi] componentsJoinedByString:@""];
    return [text stringByReplacingOccurrencesOfString:@"{" withString:@"{\u2060"];
}

NSString *displayedLine(NSString *text) {
    static NSCharacterSet *controls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSMutableCharacterSet characterSetWithRange:NSMakeRange(0x0000, 0x20)];
        [set addCharactersInRange:NSMakeRange(0x007F, 0x21)];
        [set addCharactersInString:@"\u2028\u2029"];
        controls = set;
    });
    if ([text rangeOfCharacterFromSet:controls].location != NSNotFound)
        text = [[text componentsSeparatedByCharactersInSet:controls] componentsJoinedByString:@" "];
    return displayed(text);
}

NSString *hostOf(NSString *text) {
    static NSCharacterSet *forbidden;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSCharacterSet.controlCharacterSet mutableCopy];
        [set addCharactersInString:@"/?#@\\"];
        forbidden = set;
    });
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length) return @"";
    NSURLComponents *components = [NSURLComponents componentsWithString:text];
    if (components && !components.scheme.length)
        components = [NSURLComponents componentsWithString:[@"https://" stringByAppendingString:text]];
    NSString *scheme = components.scheme.lowercaseString;
    NSString *host = components.host;
    if (!components.URL || !host.length || !([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"]) ||
        [host rangeOfCharacterFromSet:forbidden].location != NSNotFound)
        return @"";
    return host.lowercaseString;
}

static NSUInteger nfdLength(NSString *text) {
    return [text.decomposedStringWithCanonicalMapping lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
}

static NSString *sanitizeSlice(NSString *text, NSUInteger limit) {
    static NSCharacterSet *bad;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSCharacterSet.controlCharacterSet mutableCopy];
        [set addCharactersInString:@"\u2028\u2029/:\\"];
        bad = set;
    });
    NSMutableString *clean = [NSMutableString string];
    NSUInteger bytes = 0, at = 0, length = text.length;
    while (at < length) {
        NSRange r = [text rangeOfComposedCharacterSequenceAtIndex:at];
        at = NSMaxRange(r);
        NSString *ch = r.length > 32 ? @"_" : [text substringWithRange:r];
        NSUInteger size = nfdLength(ch);
        if (!size || [ch rangeOfCharacterFromSet:bad].location != NSNotFound) {
            ch = @"_";
            size = 1;
        }
        if (bytes + size > limit) break;
        bytes += size;
        [clean appendString:ch];
    }
    return clean;
}

NSString *safeFilename(NSString *name) {
    static NSCharacterSet *edges;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        edges = [NSCharacterSet characterSetWithCharactersInString:@". \t"];
    });
    NSUInteger start = 0, end = name.length;
    while (start < end) {
        unichar c = [name characterAtIndex:start];
        if (c == '.' || c == ' ') start++;
        else break;
    }
    while (end > start) {
        unichar c = [name characterAtIndex:end - 1];
        if (c == '.' || c == ' ') end--;
        else break;
    }
    if (start >= end) return @"Attachment";
    if (end - start <= 4096) {
        NSString *clean = [sanitizeSlice([name substringWithRange:NSMakeRange(start, end - start)], NSUIntegerMax)
            stringByTrimmingCharactersInSet:edges];
        if (!clean.length) return @"Attachment";
        if (nfdLength(clean) <= 200) return clean;
        NSRange dot = [clean rangeOfString:@"." options:NSBackwardsSearch];
        if (dot.location == NSNotFound) {
            NSString *cut = [sanitizeSlice(clean, 200) stringByTrimmingCharactersInSet:edges];
            return cut.length ? cut : @"Attachment";
        }
        NSString *ext = [[clean substringFromIndex:dot.location + 1] stringByTrimmingCharactersInSet:edges];
        NSUInteger extBytes = nfdLength(ext);
        if (!ext.length || extBytes + 1 >= 200) return @"Attachment";
        NSString *rawStem = [[clean substringToIndex:dot.location] stringByTrimmingCharactersInSet:edges];
        NSString *stem = [sanitizeSlice(rawStem, 200 - 1 - extBytes) stringByTrimmingCharactersInSet:edges];
        return stem.length ? [NSString stringWithFormat:@"%@.%@", stem, ext] : @"Attachment";
    }
    NSRange range = NSMakeRange(start, end - start);
    NSRange dot = [name rangeOfString:@"." options:NSBackwardsSearch range:range];
    if (dot.location == NSNotFound) {
        NSString *cut = [sanitizeSlice([name substringWithRange:NSMakeRange(start, 2048)], 200)
            stringByTrimmingCharactersInSet:edges];
        return cut.length ? cut : @"Attachment";
    }
    NSUInteger extStart = dot.location + 1;
    if (end - extStart > 512) return @"Attachment";
    NSString *ext = [sanitizeSlice([name substringWithRange:NSMakeRange(extStart, end - extStart)], NSUIntegerMax)
        stringByTrimmingCharactersInSet:edges];
    NSUInteger extBytes = nfdLength(ext);
    if (!ext.length || extBytes + 1 >= 200) return @"Attachment";
    NSString *stemSrc = [name substringWithRange:NSMakeRange(start, MIN(dot.location - start, (NSUInteger)2048))];
    NSString *stem = [sanitizeSlice(stemSrc, 200 - 1 - extBytes) stringByTrimmingCharactersInSet:edges];
    return stem.length ? [NSString stringWithFormat:@"%@.%@", stem, ext] : @"Attachment";
}

BOOL isHidden(NSDictionary *e, NSString *field) { return [e[@"hidden"] containsObject:field]; }

NSString *visible(NSDictionary *e, NSString *field) { return isHidden(e, field) ? @"" : e[field]; }

NSString *displayTitle(NSDictionary *e) {
    if (isHidden(e, @"title")) return mask;
    if ([e[@"title"] length]) return e[@"title"];
    if (isHidden(e, @"username")) return mask;
    if ([e[@"username"] length]) return e[@"username"];
    NSString *host = e[@"host"];
    return host.length ? host : @"Untitled";
}
