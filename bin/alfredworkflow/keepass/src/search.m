@import Foundation;

#include "cache.h"
#include "display.h"
#include "search.h"

static NSDictionary *errorItem(NSString *message) {
    return @{@"items": @[@{@"title": message, @"valid": @NO, @"icon": @{@"path": @"icon.png"}}]};
}

static NSArray<NSString *> *wordsOf(NSString *text) {
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *word in [text componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet])
        if (word.length) [words addObject:word];
    return words;
}

static BOOL matches(NSArray<NSString *> *query, NSArray<NSString *> *words) {
    for (NSString *q in query) {
        BOOL found = NO;
        for (NSString *w in words)
            if ([w rangeOfString:q options:NSAnchoredSearch | NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch |
                                           NSWidthInsensitiveSearch].location != NSNotFound) {
                found = YES;
                break;
            }
        if (!found) return NO;
    }
    return YES;
}

int list(NSString *queryText) {
    NSArray<NSString *> *query = wordsOf(queryText);
    NSString *error = nil;
    NSArray *entries = loadIndex(&error);
    if (!entries) {
        print(errorItem(error));
        return 0;
    }
    if (!entries.count) {
        print(errorItem(@"The database has no entries."));
        return 0;
    }
    NSMutableArray *items = [NSMutableArray arrayWithCapacity:entries.count];
    for (NSDictionary *e in entries) {
        NSString *group = [e[@"group"] componentsJoinedByString:@"/"];
        NSString *username = visible(e, @"username");
        NSMutableArray *subtitle = [NSMutableArray array];
        if (isHidden(e, @"username")) [subtitle addObject:mask];
        else if (username.length) [subtitle addObject:username];
        if (group.length) [subtitle addObject:group];
        NSString *tags = [[e[@"tags"] componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@";,"]]
            componentsJoinedByString:@" "];
        NSString *text = [@[visible(e, @"title"), username, [e[@"group"] componentsJoinedByString:@" "], e[@"host"], tags]
            componentsJoinedByString:@" "];
        if ([e[@"title"] length] == 0 && !isHidden(e, @"title") && !username.length && !isHidden(e, @"username"))
            text = [text stringByAppendingString:@" Untitled"];
        if (query.count && !matches(query, wordsOf(text))) continue;
        NSDictionary *(^mod)(NSString *, NSString *, NSString *, BOOL) =
            ^NSDictionary *(NSString *label, NSString *action, NSString *field, BOOL valid) {
                return @{@"subtitle": label, @"valid": @(valid), @"variables": @{@"action": action, @"field": field}};
            };
        [items addObject:@{
            @"title": displayedLine(displayTitle(e)),
            @"subtitle": displayedLine([subtitle componentsJoinedByString:@"/"]),
            @"arg": e[@"uuid"],
            @"icon": @{@"path": @"icon.png"},
            @"valid": @([e[@"password"] boolValue]),
            @"variables": @{@"action": @"copy", @"field": @"password"},
            @"mods": @{
                @"cmd": mod(@"Copy Username", @"copy", @"username", username.length || isHidden(e, @"username")),
                @"alt": mod(@"Copy URL", @"copy", @"url", [e[@"hasUrl"] boolValue]),
                @"cmd+alt": mod(@"Copy Notes", @"copy", @"notes", [e[@"notes"] boolValue]),
                @"ctrl": mod(@"Copy TOTP", @"copy", @"totp", [e[@"totp"] boolValue]),
                @"shift": mod(@"Show Details", @"none", @"", YES),
            },
        }];
    }
    print(@{@"items": items, @"strictmods": @YES});
    return 0;
}
