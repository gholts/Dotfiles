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

static NSURL *webURL(NSString *text) {
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length) return nil;
    NSURLComponents *components = [NSURLComponents componentsWithString:text];
    if (components && !components.scheme.length) components = [NSURLComponents componentsWithString:[@"https://" stringByAppendingString:text]];
    NSString *scheme = components.scheme.lowercaseString;
    if (!components.host.length || !([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"])) return nil;
    return components.URL;
}

NSString *hostOf(NSString *text) {
    if (!webURL(text)) return @"";
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSRange scheme = [text rangeOfString:@"://"];
    if (scheme.location != NSNotFound) text = [text substringFromIndex:NSMaxRange(scheme)];
    text = [text componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/?#"]].firstObject;
    NSRange at = [text rangeOfString:@"@" options:NSBackwardsSearch];
    if (at.location != NSNotFound) text = [text substringFromIndex:NSMaxRange(at)];
    if (![text hasPrefix:@"["]) text = [text componentsSeparatedByString:@":"].firstObject;
    return text.lowercaseString;
}

BOOL isHidden(NSDictionary *e, NSString *field) { return [e[@"hidden"] containsObject:field]; }

NSString *visible(NSDictionary *e, NSString *field) { return isHidden(e, field) ? @"" : e[field]; }

NSString *displayTitle(NSDictionary *e) {
    if (isHidden(e, @"title")) return mask;
    if ([e[@"title"] length]) return e[@"title"];
    if (isHidden(e, @"username")) return mask;
    if ([e[@"username"] length]) return e[@"username"];
    NSString *host = hostOf(visible(e, @"url"));
    return host.length ? host : @"Untitled";
}
