@import AppKit;
@import UniformTypeIdentifiers;

static NSURL *Probe(void) { return [NSURL URLWithString:@"https://example.com"]; }

static NSString *env(NSString *name) {
    NSString *value = NSProcessInfo.processInfo.environment[name];
    return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
}

static void print(NSString *text) {
    printf("%s", text.UTF8String);
}

static NSString *json(id value) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:value options:NSJSONWritingWithoutEscapingSlashes error:nil];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static NSString *bundleID(NSURL *app) {
    return [NSBundle bundleWithURL:app].bundleIdentifier;
}

static NSString *name(NSURL *app) {
    NSString *value;
    [app getResourceValue:&value forKey:NSURLLocalizedNameKey error:nil];
    value = value ?: app.lastPathComponent;
    return [value.pathExtension isEqualToString:@"app"] ? value.stringByDeletingPathExtension : value;
}

static NSURL *currentDefault(void) {
    return [NSWorkspace.sharedWorkspace URLForApplicationToOpenURL:Probe()];
}

static NSArray<NSURL *> *browsers(void) {
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    NSMutableSet *html = [NSMutableSet set];
    for (NSURL *app in [workspace URLsForApplicationsToOpenContentType:UTTypeHTML]) {
        NSString *identifier = bundleID(app);
        if (identifier) [html addObject:identifier];
    }
    NSMutableDictionary<NSString *, NSURL *> *found = [NSMutableDictionary dictionary];
    for (NSURL *app in [workspace URLsForApplicationsToOpenURL:Probe()]) {
        NSString *identifier = bundleID(app);
        if (!identifier || found[identifier] || ![html containsObject:identifier]) continue;
        found[identifier] = [workspace URLForApplicationWithBundleIdentifier:identifier] ?: app;
    }
    return [found.allValues sortedArrayUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
        return [name(a) localizedStandardCompare:name(b)];
    }];
}

static NSString *hiddenPath(void) {
    NSString *directory = env(@"alfred_workflow_data");
    if (!directory.length) {
        directory = [@"~/Library/Application Support/Alfred/Workflow Data/com.gholts.default-browser" stringByExpandingTildeInPath];
    }
    [NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
    return [directory stringByAppendingPathComponent:@"hidden"];
}

static NSMutableOrderedSet<NSString *> *hidden(void) {
    NSString *text = [NSString stringWithContentsOfFile:hiddenPath() encoding:NSUTF8StringEncoding error:nil] ?: @"";
    NSMutableOrderedSet *set = [NSMutableOrderedSet orderedSet];
    for (NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        if (line.length) [set addObject:line];
    }
    return set;
}

static void saveHidden(NSOrderedSet<NSString *> *set) {
    NSString *text = set.count ? [[set.array componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"] : @"";
    [text writeToFile:hiddenPath() atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

static BOOL matches(NSString *title, NSString *query) {
    if (!query.length) return YES;
    for (NSString *word in [query componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet]) {
        if (word.length && ![title localizedStandardContainsString:word]) return NO;
    }
    return YES;
}

static NSDictionary *item(NSURL *app, NSString *subtitle, NSString *action, NSDictionary *mods) {
    NSMutableDictionary *result = [@{
        @"uid": bundleID(app),
        @"title": name(app),
        @"subtitle": subtitle,
        @"arg": app.path,
        @"autocomplete": name(app),
        @"icon": @{@"type": @"fileicon", @"path": app.path},
        @"variables": @{@"action": action},
    } mutableCopy];
    if (mods) result[@"mods"] = mods;
    return result;
}

static void list(NSString *query) {
    NSString *trimmed = [query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSOrderedSet *hiddenIDs = hidden();
    NSArray<NSURL *> *apps = browsers();
    NSString *current = bundleID(currentDefault());
    NSMutableArray *items = [NSMutableArray array];

    NSRange marker = [trimmed rangeOfString:@"hidden" options:NSCaseInsensitiveSearch | NSAnchoredSearch];
    if (marker.location != NSNotFound && hiddenIDs.count) {
        NSString *filter = [trimmed substringFromIndex:NSMaxRange(marker)];
        for (NSURL *app in apps) {
            if (![hiddenIDs containsObject:bundleID(app)] || !matches(name(app), filter)) continue;
            [items addObject:item(app, @"Add back to switcher", @"show", nil)];
        }
        if (!items.count) [items addObject:@{@"title": @"No hidden browsers match", @"valid": @NO}];
        print(json(@{@"items": items}));
        return;
    }

    NSUInteger hiddenCount = 0;
    for (NSURL *app in apps) {
        NSString *identifier = bundleID(app);
        if ([hiddenIDs containsObject:identifier]) {
            hiddenCount++;
            continue;
        }
        if (!matches(name(app), trimmed)) continue;
        BOOL isCurrent = [identifier isEqualToString:current];
        NSDictionary *mods = @{@"cmd": @{
            @"subtitle": @"Remove from switcher",
            @"arg": app.path,
            @"variables": @{@"action": @"hide"},
        }};
        NSDictionary *entry = item(app, isCurrent ? @"Current default browser" : @"Set as default browser", @"set", mods);
        if (isCurrent) [items insertObject:entry atIndex:0];
        else [items addObject:entry];
    }
    if (hiddenCount && !trimmed.length) {
        [items addObject:@{
            @"title": [NSString stringWithFormat:@"Hidden Browsers (%lu)", (unsigned long)hiddenCount],
            @"subtitle": @"Add removed browsers back to the switcher",
            @"autocomplete": @"hidden ",
            @"valid": @NO,
            @"icon": @{@"path": @"icon.png"},
        }];
    }
    if (!items.count) [items addObject:@{@"title": @"No browsers match", @"valid": @NO}];
    print(json(@{@"items": items}));
}

static NSURL *resolve(NSString *value) {
    if (!value.length) return nil;
    NSString *path = value.stringByExpandingTildeInPath;
    if ([path hasPrefix:@"/"] && [NSFileManager.defaultManager fileExistsAtPath:path]) return [NSURL fileURLWithPath:path];
    NSURL *byID = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:value];
    if (byID) return byID;
    NSArray<NSURL *> *apps = browsers();
    for (NSURL *app in apps) {
        if ([name(app) caseInsensitiveCompare:value] == NSOrderedSame) return app;
    }
    for (NSURL *app in apps) {
        if ([name(app) localizedStandardContainsString:value]) return app;
    }
    return nil;
}

static NSError *apply(void (^change)(void (^)(NSError *))) {
    __block NSError *result;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    change(^(NSError *error) {
        result = error;
        dispatch_semaphore_signal(done);
    });
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    return result;
}

static int setDefault(NSString *value, NSString *slot) {
    if (!value.length) {
        if (slot) print([NSString stringWithFormat:@"Choose a browser for Shortcut %@ in Workflow Configuration", slot]);
        return 0;
    }
    NSURL *app = resolve(value);
    if (!app) {
        print([NSString stringWithFormat:@"No browser found for %@", value]);
        return 0;
    }
    NSString *identifier = bundleID(app);
    if ([bundleID(currentDefault()) isEqualToString:identifier]) {
        print([NSString stringWithFormat:@"%@ is already the default browser", name(app)]);
        return 0;
    }
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    NSError *error = apply(^(void (^completion)(NSError *)) {
        [workspace setDefaultApplicationAtURL:app toOpenURLsWithScheme:@"http" completionHandler:completion];
    });
    if (!error && ![bundleID([workspace URLForApplicationToOpenURL:Probe()]) isEqualToString:identifier]) {
        error = apply(^(void (^completion)(NSError *)) {
            [workspace setDefaultApplicationAtURL:app toOpenURLsWithScheme:@"https" completionHandler:completion];
        });
    }
    NSURL *htmlApp = [workspace URLForApplicationToOpenContentType:UTTypeHTML];
    if (!error && ![bundleID(htmlApp) isEqualToString:identifier]) {
        apply(^(void (^completion)(NSError *)) {
            [workspace setDefaultApplicationAtURL:app toOpenContentType:UTTypeHTML completionHandler:completion];
        });
    }
    if ([bundleID(currentDefault()) isEqualToString:identifier]) {
        print([NSString stringWithFormat:@"Default browser: %@", name(app)]);
    } else {
        print([NSString stringWithFormat:@"Kept %@ as default browser", name(currentDefault())]);
    }
    return 0;
}

static int toggle(NSString *value, BOOL hide) {
    NSURL *app = resolve(value);
    NSString *identifier = bundleID(app);
    if (!identifier) return 1;
    NSMutableOrderedSet *set = hidden();
    if (hide) [set addObject:identifier];
    else [set removeObject:identifier];
    saveHidden(set);
    print([NSString stringWithFormat:hide ? @"Removed %@ from switcher" : @"Added %@ back to switcher", name(app)]);
    return 0;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSString *command = argc > 1 ? @(argv[1]) : @"list";
        NSString *value = argc > 2 ? [@(argv[2]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
        if ([command isEqualToString:@"list"]) {
            list(value);
            return 0;
        }
        if ([command isEqualToString:@"set"]) return setDefault(value, nil);
        if ([command isEqualToString:@"shortcut"]) return setDefault(env([@"browser_" stringByAppendingString:value]), value);
        if ([command isEqualToString:@"hide"]) return toggle(value, YES);
        if ([command isEqualToString:@"show"]) return toggle(value, NO);
        return 1;
    }
}
