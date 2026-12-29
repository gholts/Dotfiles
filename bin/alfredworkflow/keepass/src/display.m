@import Foundation;
#include <arpa/inet.h>

#include "display.h"

void print(id object) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
    if (data) fwrite(data.bytes, 1, data.length, stdout);
}

void say(NSString *message) { printf("%s", message.UTF8String); }

NSString *const mask = @"••••••••";

NSString *displayed(NSString *text) {
    static NSCharacterSet *format;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSCharacterSet.controlCharacterSet mutableCopy];
        [set removeCharactersInRange:NSMakeRange(0x0000, 0x20)];
        [set removeCharactersInRange:NSMakeRange(0x007F, 0x21)];
        [set removeCharactersInString:@"\u200C\u200D"];
        format = set;
    });
    if ([text rangeOfCharacterFromSet:format].location != NSNotFound)
        text = [[text componentsSeparatedByCharactersInSet:format] componentsJoinedByString:@""];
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

static BOOL isValidIPv6(NSString *host) {
    static NSCharacterSet *nonAddr, *nonZone;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        nonAddr = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef:."].invertedSet;
        nonZone = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789.-"].invertedSet;
    });
    if (host.length < 4 || ![host hasPrefix:@"["] || ![host hasSuffix:@"]"]) return NO;
    NSString *inner = [host substringWithRange:NSMakeRange(1, host.length - 2)];
    NSRange zone = [inner rangeOfString:@"%25"];
    NSString *addr = zone.location == NSNotFound ? inner : [inner substringToIndex:zone.location];
    if (zone.location != NSNotFound) {
        NSString *idText = [inner substringFromIndex:NSMaxRange(zone)];
        if (!idText.length || [idText rangeOfCharacterFromSet:nonZone].location != NSNotFound) return NO;
    }
    if (!addr.length || [addr rangeOfCharacterFromSet:nonAddr].location != NSNotFound) return NO;
    struct in6_addr parsed;
    return inet_pton(AF_INET6, addr.UTF8String, &parsed) == 1;
}

NSString *hostOf(NSString *text) {
    static NSCharacterSet *nonHost;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        nonHost = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789.-"].invertedSet;
    });
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length) return @"";
    NSURLComponents *components = [NSURLComponents componentsWithString:text];
    if (components && !components.scheme.length)
        components = [NSURLComponents componentsWithString:[@"https://" stringByAppendingString:text]];
    NSString *scheme = components.scheme.lowercaseString;
    if (!components.URL || !([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"])) return @"";
    NSRange hostRange = components.rangeOfHost;
    NSString *string = components.string;
    if (hostRange.location == NSNotFound || !string) return @"";
    NSString *host = [string substringWithRange:hostRange].lowercaseString;
    if (!host.length) return @"";
    if ([host hasPrefix:@"["]) return isValidIPv6(host) ? host : @"";
    return [host rangeOfCharacterFromSet:nonHost].location == NSNotFound ? host : @"";
}

static NSUInteger nfdLength(NSString *text) {
    return [text.decomposedStringWithCanonicalMapping lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
}

static NSCharacterSet *blankSet(void) {
    static NSCharacterSet *blanks;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSCharacterSet.whitespaceCharacterSet mutableCopy];
        [set removeCharactersInString:@"\t\u200B"];
        [set addCharactersInString:@"\u2800\u3164\u115F\u1160\uFFA0"];
        blanks = set;
    });
    return blanks;
}

static NSString *sanitizeSlice(NSString *text, NSUInteger limit) {
    static NSCharacterSet *bad, *blanks;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSCharacterSet.controlCharacterSet mutableCopy];
        [set addCharactersInString:@"\u2028\u2029/:\\"];
        bad = set;
        blanks = blankSet();
    });
    NSMutableString *clean = [NSMutableString string];
    NSUInteger bytes = 0, at = 0, length = text.length;
    BOOL lastSpace = NO;
    while (at < length) {
        NSRange r = [text rangeOfComposedCharacterSequenceAtIndex:at];
        at = NSMaxRange(r);
        NSString *ch;
        NSUInteger size;
        if ([text rangeOfCharacterFromSet:bad options:0 range:r].location != NSNotFound) {
            ch = @"_";
            size = 1;
            lastSpace = NO;
        } else if ([text rangeOfCharacterFromSet:blanks options:0 range:r].location != NSNotFound) {
            if (lastSpace) continue;
            ch = @" ";
            size = 1;
            lastSpace = YES;
        } else {
            ch = r.length > 32 ? @"_" : [text substringWithRange:r];
            size = nfdLength(ch);
            if (!size) {
                ch = @"_";
                size = 1;
            }
            lastSpace = NO;
        }
        if (bytes + size > limit) break;
        bytes += size;
        [clean appendString:ch];
    }
    return clean;
}

NSString *safeFilename(NSString *name) {
    static NSCharacterSet *edges, *trimEdges;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        edges = [NSCharacterSet characterSetWithCharactersInString:@". \t"];
        NSMutableCharacterSet *set = [blankSet() mutableCopy];
        [set addCharactersInString:@"."];
        trimEdges = set;
    });
    NSUInteger start = 0, end = name.length;
    while (start < end && [trimEdges characterIsMember:[name characterAtIndex:start]]) start++;
    while (end > start && [trimEdges characterIsMember:[name characterAtIndex:end - 1]]) end--;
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
