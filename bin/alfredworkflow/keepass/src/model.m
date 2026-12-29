@import Foundation;

#include "model.h"

static BOOL isTrue(NSString *value) {
    return value && ([value caseInsensitiveCompare:@"true"] == NSOrderedSame || [value isEqualToString:@"1"]);
}

@implementation KPGroup
@end

@implementation KPEntry
@end

@interface KPParser : NSObject <NSXMLParserDelegate>
@property(strong) NSMutableArray<NSString *> *stack;
@property(strong) NSMutableArray<KPGroup *> *groupStack;
@property(strong) NSMutableArray<KPEntry *> *entries;
@property(strong) KPEntry *entry;
@property NSUInteger historyDepth;
@property(strong) NSMutableString *text;
@property BOOL protectedValue, binaryNode, capturing, decoding;
@property(strong) NSMutableData *decoded;
@property(copy) NSDictionary<NSString *, NSString *> *attributes;
@property(copy) NSString *stringKey, *stringValue, *binaryKey, *binaryRef;
@property BOOL stringProtected;
@property(strong) NSData *binaryData;
@property(copy) NSString *recycleBin;
@property BOOL recycleEnabled;
@property(strong) NSData *headerHash;
@property(strong) NSMutableDictionary<NSString *, NSData *> *pool;
@property size_t poolBytes;
@property NSUInteger retained, elements, groups, strings;
@property BOOL failed, overLimit;
@end

@implementation KPParser {
@public
    Stream *_stream;
    Base64 _base64;
}

- (instancetype)init {
    if ((self = [super init])) {
        _stack = [NSMutableArray array];
        _groupStack = [NSMutableArray array];
        _entries = [NSMutableArray array];
        _pool = keyedDictionary();
        _recycleEnabled = YES;
    }
    return self;
}

- (NSString *)ancestor:(NSUInteger)level {
    return self.stack.count > level ? self.stack[self.stack.count - 1 - level] : @"";
}

- (BOOL)inEntry {
    return self.entry && self.historyDepth == 0;
}

- (void)abort:(NSXMLParser *)parser {
    self.failed = YES;
    [parser abortParsing];
}

- (void)overflow:(NSXMLParser *)parser {
    self.overLimit = YES;
    [self abort:parser];
}

- (BOOL)keep:(NSUInteger)length parser:(NSXMLParser *)parser {
    if (length > maxRetainedText - self.retained) {
        [self overflow:parser];
        return NO;
    }
    self.retained += length;
    return YES;
}

- (void)parser:(NSXMLParser *)parser
    didStartElement:(NSString *)name
       namespaceURI:(NSString *)namespaceURI
      qualifiedName:(NSString *)qName
         attributes:(NSDictionary<NSString *, NSString *> *)attributes {
    if (self.failed) return;
    if (self.capturing || attributes.count > maxXMLAttributes) {
        [self abort:parser];
        return;
    }
    if (++self.elements > maxElements) {
        [self overflow:parser];
        return;
    }
    [self.stack addObject:name];
    if (self.stack.count > maxXMLDepth) {
        [self abort:parser];
        return;
    }
    NSString *parent = [self ancestor:1];
    BOOL inRoot = self.stack.count > 2 && [self.stack[1] isEqualToString:@"Root"];
    if (inRoot) {
        BOOL valid = YES;
        if ([name isEqualToString:@"Group"])
            valid = !self.entry && ([parent isEqualToString:@"Root"] || [parent isEqualToString:@"Group"]);
        else if ([name isEqualToString:@"Entry"])
            valid = (!self.entry && [parent isEqualToString:@"Group"]) ||
                    (self.entry && self.historyDepth == self.stack.count - 1 && [parent isEqualToString:@"History"]);
        else if ([name isEqualToString:@"History"])
            valid = [self inEntry] && [parent isEqualToString:@"Entry"];
        if (!valid) {
            [self abort:parser];
            return;
        }
    }
    self.protectedValue = isTrue(attributes[@"Protected"]);
    self.attributes = attributes;
    static NSSet *captured;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        captured = [NSSet setWithArray:@[@"UUID", @"Name", @"Key", @"Value", @"Tags", @"RecycleBinUUID",
                                         @"RecycleBinEnabled", @"HeaderHash"]];
    });
    BOOL metaBinary = [name isEqualToString:@"Binary"] && [parent isEqualToString:@"Binaries"];
    self.binaryNode = metaBinary || ([name isEqualToString:@"Value"] && [parent isEqualToString:@"Binary"]);
    self.decoding = self.protectedValue || (self.binaryNode && self.historyDepth == 0);
    BOOL capture = !self.decoding && [captured containsObject:name] && self.historyDepth == 0;
    self.capturing = self.decoding || capture;
    self.text = capture ? [NSMutableString string] : nil;
    self.decoded = self.decoding ? [NSMutableData data] : nil;
    _base64 = (Base64){0};

    if ([name isEqualToString:@"Group"] && inRoot) {
        if (self.groups >= maxGroups) {
            [self overflow:parser];
            return;
        }
        KPGroup *group = [KPGroup new];
        group.parent = self.groupStack.lastObject;
        group.order = self.groups++;
        [self.groupStack addObject:group];
    } else if ([name isEqualToString:@"Entry"] && inRoot && !self.entry) {
        if (self.entries.count >= maxEntries) {
            [self overflow:parser];
            return;
        }
        KPEntry *entry = [KPEntry new];
        entry.group = self.groupStack.lastObject;
        entry.strings = keyedDictionary();
        entry.protectedKeys = keyedSet();
        entry.binaryRefs = [NSMutableArray array];
        entry.attachmentNames = [NSMutableArray array];
        entry.attachments = keyedDictionary();
        self.entry = entry;
    } else if ([name isEqualToString:@"History"] && inRoot) {
        self.historyDepth = self.stack.count;
    } else if ([name isEqualToString:@"String"] && [self inEntry] && [parent isEqualToString:@"Entry"]) {
        self.stringKey = nil;
        self.stringValue = nil;
        self.stringProtected = NO;
    } else if ([name isEqualToString:@"Binary"] && [self inEntry] && [parent isEqualToString:@"Entry"]) {
        self.binaryKey = nil;
        self.binaryRef = nil;
        self.binaryData = nil;
    }
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string {
    if (self.failed) return;
    if (self.decoding) {
        NSUInteger limit = self.binaryNode ? maxPayloadSize - self.poolBytes : maxRetainedText;
        if (!base64Feed(&_base64, string, self.decoded, limit)) {
            if (_base64.over) [self overflow:parser];
            else [self abort:parser];
        }
        return;
    }
    if (!self.text) return;
    if (string.length > maxRetainedText - self.text.length) {
        [self overflow:parser];
        return;
    }
    [self.text appendString:string];
}

- (void)parser:(NSXMLParser *)parser
    didEndElement:(NSString *)name
     namespaceURI:(NSString *)namespaceURI
    qualifiedName:(NSString *)qName {
    if (self.failed) return;
    NSString *parent = [self ancestor:1];
    NSString *text = self.text ?: @"";
    NSMutableData *plain = nil;
    if (self.decoding) {
        plain = self.decoded;
        self.decoded = nil;
        if (!base64Done(&_base64)) {
            wipe(plain.mutableBytes, plain.length);
            [self abort:parser];
            return;
        }
        if (self.protectedValue) streamXor(_stream, plain.mutableBytes, plain.length);
    }

    if ([parent isEqualToString:@"Meta"] && [[self ancestor:2] isEqualToString:@"KeePassFile"]) {
        if ([name isEqualToString:@"RecycleBinUUID"]) {
            NSData *raw = fromBase64(text);
            self.recycleBin = raw.length == 16 ? hex(raw.bytes, 16) : nil;
        } else if ([name isEqualToString:@"RecycleBinEnabled"]) {
            self.recycleEnabled = isTrue([text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
        } else if ([name isEqualToString:@"HeaderHash"]) {
            self.headerHash = fromBase64(text) ?: [NSData data];
        }
    } else if ([name isEqualToString:@"Binary"] && [parent isEqualToString:@"Binaries"] &&
               [[self ancestor:2] isEqualToString:@"Meta"]) {
        NSData *data = plain;
        NSString *identifier = self.attributes[@"ID"];
        BOOL ok = data != nil, tooLarge = NO;
        if (ok && identifier && !self.pool[identifier] && self.pool.count >= maxBinaries) {
            wipe(plain.mutableBytes, plain.length);
            [self overflow:parser];
            return;
        }
        if (ok && identifier) {
            if (data.length && isTrue(self.attributes[@"Compressed"])) {
                Buffer out = {0};
                ok = gunzip(data.bytes, data.length, &out, &tooLarge);
                if (ok && out.n > maxPayloadSize - self.poolBytes) {
                    tooLarge = YES;
                    ok = NO;
                }
                if (ok) {
                    self.poolBytes += out.n;
                    self.pool[identifier] = [NSData dataWithBytes:out.p length:out.n];
                }
                bufferFree(&out);
            } else {
                ok = data.length <= maxPayloadSize - self.poolBytes;
                tooLarge = !ok;
                if (ok) {
                    self.poolBytes += data.length;
                    self.pool[identifier] = data;
                    plain = nil;
                }
            }
        }
        if (!ok) {
            if (plain) wipe(plain.mutableBytes, plain.length);
            if (tooLarge) self.overLimit = YES;
            [self abort:parser];
            return;
        }
    } else if ([name isEqualToString:@"UUID"] || [name isEqualToString:@"Name"]) {
        BOOL isUUID = [name isEqualToString:@"UUID"];
        NSData *raw = isUUID ? fromBase64(text) : nil;
        NSString *uuid = raw.length == 16 ? hex(raw.bytes, 16) : nil;
        if ([parent isEqualToString:@"Group"] && !self.entry && self.groupStack.count) {
            if (isUUID) self.groupStack.lastObject.uuid = uuid;
            else if ([self keep:text.length parser:parser]) self.groupStack.lastObject.name = text;
        } else if (isUUID && [parent isEqualToString:@"Entry"] && [self inEntry]) {
            self.entry.uuid = uuid;
        }
    } else if ([name isEqualToString:@"Tags"] && [parent isEqualToString:@"Entry"] && [self inEntry]) {
        if ([self keep:text.length parser:parser]) self.entry.tags = text;
    } else if ([self inEntry] && [parent isEqualToString:@"String"] && [[self ancestor:2] isEqualToString:@"Entry"]) {
        if ([name isEqualToString:@"Key"]) self.stringKey = text;
        else if ([name isEqualToString:@"Value"]) {
            self.stringValue = plain ? [[NSString alloc] initWithData:plain encoding:NSUTF8StringEncoding] : text;
            self.stringProtected = self.protectedValue;
            if (!self.stringValue) [self abort:parser];
        }
    } else if ([self inEntry] && [parent isEqualToString:@"Binary"] && [[self ancestor:2] isEqualToString:@"Entry"]) {
        if ([name isEqualToString:@"Key"]) self.binaryKey = text;
        else if ([name isEqualToString:@"Value"]) {
            if (self.attributes[@"Ref"]) self.binaryRef = self.attributes[@"Ref"];
            else if (!(self.binaryData = plain)) [self abort:parser];
            else if (self.binaryData.length > maxPayloadSize - self.poolBytes) [self overflow:parser];
            else {
                self.poolBytes += self.binaryData.length;
                plain = nil;
            }
        }
    } else if ([name isEqualToString:@"String"] && [parent isEqualToString:@"Entry"] && [self inEntry]) {
        if (self.stringKey) {
            BOOL added = !self.entry.strings[self.stringKey];
            if (added && (self.entry.strings.count >= maxStringsPerEntry || self.strings >= maxStrings)) [self overflow:parser];
            else if ([self keep:self.stringKey.length + self.stringValue.length parser:parser]) {
                if (added) self.strings++;
                self.entry.strings[self.stringKey] = self.stringValue ?: @"";
                if (self.stringProtected) [self.entry.protectedKeys addObject:self.stringKey];
                else [self.entry.protectedKeys removeObject:self.stringKey];
            }
        }
    } else if ([name isEqualToString:@"Binary"] && [parent isEqualToString:@"Entry"] && [self inEntry]) {
        if (self.binaryKey && (self.binaryRef || self.binaryData)) {
            if (self.entry.binaryRefs.count >= maxStringsPerEntry || self.strings >= maxStrings) [self overflow:parser];
            else if ([self keep:self.binaryKey.length parser:parser]) {
                self.strings++;
                [self.entry.binaryRefs addObject:@[self.binaryKey, self.binaryRef ?: self.binaryData]];
            }
        }
    } else if ([name isEqualToString:@"History"] && self.historyDepth == self.stack.count) {
        self.historyDepth = 0;
    } else if ([name isEqualToString:@"Entry"] && [parent isEqualToString:@"Group"] && [self inEntry]) {
        if (self.entry.uuid) [self.entries addObject:self.entry];
        self.entry = nil;
    } else if ([name isEqualToString:@"Group"] && self.stack.count > 2 && [self.stack[1] isEqualToString:@"Root"]) {
        [self.groupStack removeLastObject];
    }

    if (plain) wipe(plain.mutableBytes, plain.length);
    self.text = nil;
    self.decoded = nil;
    self.binaryNode = self.capturing = self.decoding = self.protectedValue = NO;
    [self.stack removeLastObject];
}

- (void)parser:(NSXMLParser *)parser foundCDATA:(NSData *)block {
    NSString *string = [[NSString alloc] initWithData:block encoding:NSUTF8StringEncoding];
    if (!string) [self abort:parser];
    else [self parser:parser foundCharacters:string];
}

- (void)parser:(NSXMLParser *)parser
    foundInternalEntityDeclarationWithName:(NSString *)name
                                     value:(NSString *)value {
    [self abort:parser];
}

- (void)parser:(NSXMLParser *)parser
    foundExternalEntityDeclarationWithName:(NSString *)name
                                  publicID:(NSString *)publicID
                                  systemID:(NSString *)systemID {
    [self abort:parser];
}

- (NSData *)parser:(NSXMLParser *)parser resolveExternalEntityName:(NSString *)name systemID:(NSString *)systemID {
    [self abort:parser];
    return nil;
}

@end

@implementation KPDatabase
@end

KPDatabase *parseDatabase(const uint8_t *content, size_t length, Stream *stream, NSArray<NSData *> *binaries,
                          size_t binaryBytes, BOOL kdbx4, const uint8_t headerDigest[32], NSString **error) {
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:[NSData dataWithBytesNoCopy:(void *)content
                                                                                 length:length
                                                                           freeWhenDone:NO]];
    parser.shouldResolveExternalEntities = NO;
    parser.shouldProcessNamespaces = NO;
    parser.shouldReportNamespacePrefixes = NO;
    KPParser *delegate = [KPParser new];
    delegate->_stream = stream;
    delegate.poolBytes = binaryBytes;
    parser.delegate = delegate;
    BOOL parsed = [parser parse];
    parser.delegate = nil;
    parser = nil;
    if (!parsed || delegate.failed) {
        fail(error, delegate.overLimit ? msgTooLarge : msgCorrupt);
        return nil;
    }
    if (!kdbx4 && delegate.headerHash &&
        (delegate.headerHash.length != 32 || !macEqual(headerDigest, delegate.headerHash.bytes, 32))) {
        fail(error, msgCorrupt);
        return nil;
    }

    NSString *bin = delegate.recycleEnabled ? delegate.recycleBin : nil;
    for (KPEntry *entry in delegate.entries) {
        NSMutableArray<KPGroup *> *chain = [NSMutableArray array];
        KPGroup *group = entry.group;
        while (group && !group.recycled && chain.count <= maxXMLDepth) {
            [chain addObject:group];
            group = group.parent;
        }
        BOOL inBin = group.recycled == 2;
        for (KPGroup *g in chain.reverseObjectEnumerator) {
            inBin = inBin || (bin && [g.uuid isEqualToString:bin]);
            g.recycled = inBin ? 2 : 1;
        }
        entry.recycled = entry.group.recycled == 2;
    }
    NSMutableDictionary *byUUID = keyedDictionary();
    NSMutableArray *entries = [NSMutableArray array];
    for (int pass = 0; pass < 2; pass++)
        for (KPEntry *entry in delegate.entries) {
            if (entry.recycled != (pass == 1) || byUUID[entry.uuid]) continue;
            byUUID[entry.uuid] = entry;
            [entries addObject:entry];
        }
    for (KPEntry *entry in entries) {
        for (NSArray *ref in entry.binaryRefs) {
            NSString *name = ref[0];
            NSData *data = nil;
            if ([ref[1] isKindOfClass:NSData.class]) {
                data = ref[1];
            } else if (kdbx4) {
                NSString *text = ref[1];
                NSScanner *scanner = [NSScanner scannerWithString:text];
                unsigned long long value;
                if ([scanner scanUnsignedLongLong:&value] && scanner.atEnd && value < binaries.count)
                    data = binaries[(NSUInteger)value];
            } else {
                data = delegate.pool[ref[1]];
            }
            if (!data) continue;
            if (!entry.attachments[name]) [entry.attachmentNames addObject:name];
            entry.attachments[name] = data;
        }
        entry.binaryRefs = [NSMutableArray array];
    }
    NSMutableArray *order = [NSMutableArray arrayWithCapacity:entries.count];
    for (KPEntry *entry in delegate.entries)
        if (byUUID[entry.uuid] == entry) [order addObject:entry];
    [order sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(KPEntry *a, KPEntry *b) {
        NSUInteger x = a.group.order, y = b.group.order;
        return x < y ? NSOrderedAscending : x > y ? NSOrderedDescending : NSOrderedSame;
    }];
    KPDatabase *db = [KPDatabase new];
    db.entries = entries;
    db.searchOrder = order;
    db.byUUID = byUUID;
    return db;
}
