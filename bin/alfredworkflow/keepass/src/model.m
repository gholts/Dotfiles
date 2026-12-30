@import Foundation;

#include "model.h"

static BOOL isTrue(NSString *value) {
    return value && ([value caseInsensitiveCompare:@"true"] == NSOrderedSame || [value isEqualToString:@"1"]);
}

static void clear(Buffer *b) {
    wipe(b->p, b->n);
    b->n = 0;
}

NSData *wipingData(const void *bytes, size_t length) {
    void *copy = malloc(MAX(length, (size_t)1));
    if (!copy) return nil;
    if (length) memcpy(copy, bytes, length);
    return [[NSData alloc] initWithBytesNoCopy:copy
                                        length:length
                                   deallocator:^(void *p, NSUInteger n) {
                                       wipe(p, n);
                                       free(p);
                                   }];
}

static BOOL utf16(const uint8_t *p, size_t n, unichar *out, NSUInteger *length) {
    size_t i = n >= 3 && !memcmp(p, "\xEF\xBB\xBF", 3) ? 3 : 0;
    NSUInteger units = 0;
    while (i < n) {
        uint8_t c = p[i];
        size_t more = c < 0x80 ? 0 : c < 0xE0 ? 1 : c < 0xF0 ? 2 : 3;
        if ((c >= 0x80 && c < 0xC2) || c > 0xF4 || n - i <= more) return NO;
        for (size_t k = 1; k <= more; k++)
            if ((p[i + k] & 0xC0) != 0x80) return NO;
        if ((c == 0xE0 && p[i + 1] < 0xA0) || (c == 0xED && p[i + 1] > 0x9F) || (c == 0xF0 && p[i + 1] < 0x90) ||
            (c == 0xF4 && p[i + 1] > 0x8F))
            return NO;
        if (out) {
            uint32_t point = more ? c & (0x3Fu >> more) : c;
            for (size_t k = 1; k <= more; k++) point = point << 6 | (p[i + k] & 0x3F);
            if (more == 3) {
                out[units] = (unichar)(0xD7C0 + (point >> 10));
                out[units + 1] = (unichar)(0xDC00 | (point & 0x3FF));
            } else {
                out[units] = (unichar)point;
            }
        }
        units += more == 3 ? 2 : 1;
        i += more + 1;
    }
    *length = units;
    return YES;
}

@interface KPInputStream : NSInputStream {
@public
    const uint8_t *_bytes;
    size_t _left;
    BOOL _opened;
}
@end

@implementation KPInputStream
- (void)open {
    _opened = YES;
}

- (void)close {
    _opened = NO;
}

- (NSStreamStatus)streamStatus {
    return !_opened ? NSStreamStatusNotOpen : _left ? NSStreamStatusOpen : NSStreamStatusAtEnd;
}

- (NSError *)streamError {
    return nil;
}

- (BOOL)hasBytesAvailable {
    return _left > 0;
}

- (BOOL)getBuffer:(uint8_t **)buffer length:(NSUInteger *)length {
    return NO;
}

- (NSInteger)read:(uint8_t *)buffer maxLength:(NSUInteger)length {
    size_t n = MIN(MIN(_left, (size_t)length), (size_t)512);
    if (!n) wipe(buffer, MIN((size_t)length, (size_t)512));
    memcpy(buffer, _bytes, n);
    _bytes += n;
    _left -= n;
    return (NSInteger)n;
}
@end

@interface KPShared : NSObject {
@public
    Stream _stream;
    BOOL _failed;
}
@end

@implementation KPShared
- (void)dealloc {
    wipe(&_stream, sizeof _stream);
}
@end

@interface KPField : NSObject {
@public
    uint8_t *_bytes;
    size_t _size;
    NSUInteger _length;
    uint64_t _offset;
    BOOL _encrypted;
}
@end

@implementation KPField
- (instancetype)initWithBytes:(const void *)bytes size:(size_t)size {
    if ((self = [super init])) {
        _bytes = malloc(MAX(size, (size_t)1));
        if (!_bytes) return nil;
        if (size) memcpy(_bytes, bytes, size);
        _size = size;
        _length = size / sizeof(unichar);
    }
    return self;
}

- (void)dealloc {
    wipe(_bytes, _size);
    free(_bytes);
}
@end

@interface KPStrings ()
@property(readonly) NSUInteger count;
- (BOOL)has:(NSString *)key;
- (void)setField:(KPField *)field forKey:(NSString *)key;
@end

@implementation KPStrings {
    KPShared *_shared;
    NSMutableDictionary<NSString *, KPField *> *_fields;
}

- (instancetype)initWithShared:(KPShared *)shared {
    if ((self = [super init])) {
        _shared = shared;
        _fields = keyedDictionary();
    }
    return self;
}

- (BOOL)failed {
    return _shared->_failed;
}

- (void)setFailed:(BOOL)failed {
    _shared->_failed = failed;
}

- (NSUInteger)count {
    return _fields.count;
}

- (BOOL)has:(NSString *)key {
    return _fields[key] != nil;
}

- (void)setField:(KPField *)field forKey:(NSString *)key {
    _fields[key] = field;
}

- (NSUInteger)lengthOf:(NSString *)key {
    KPField *field = _fields[key];
    return field ? field->_length : 0;
}

- (unichar *)decrypt:(KPField *)field {
    size_t size = field->_size;
    uint8_t *copy = malloc(MAX(size, (size_t)1));
    unichar *units = malloc(MAX(size, (size_t)1) * sizeof(unichar));
    NSUInteger length = 0;
    BOOL ok = copy && units;
    if (ok) {
        memcpy(copy, field->_bytes, size);
        Stream stream = _shared->_stream;
        streamSeek(&stream, field->_offset);
        streamXor(&stream, copy, size);
        wipe(&stream, sizeof stream);
        ok = utf16(copy, size, units, &length) && length == field->_length;
        wipe(copy, size);
    }
    free(copy);
    if (ok) return units;
    if (units) wipe(units, size * sizeof(unichar));
    free(units);
    _shared->_failed = YES;
    return NULL;
}

- (BOOL)read:(NSString *)key with:(void (^)(const unichar *units, NSUInteger length))use {
    KPField *field = _fields[key];
    if (!field) return NO;
    if (!field->_encrypted) {
        use((const unichar *)(const void *)field->_bytes, field->_length);
        return YES;
    }
    unichar *units = [self decrypt:field];
    if (units) {
        use(units, field->_length);
        wipe(units, field->_size * sizeof(unichar));
        free(units);
    }
    scrub();
    return units != NULL;
}

- (NSString *)objectForKeyedSubscript:(NSString *)key {
    KPField *field = _fields[key];
    if (!field) return nil;
    NSString *value = nil;
    if (field->_encrypted) {
        unichar *units = [self decrypt:field];
        if (units)
            value = [[NSString alloc] initWithCharactersNoCopy:units
                                                        length:field->_length
                                                   deallocator:^(unichar *p, NSUInteger n) {
                                                       wipe(p, n * sizeof(unichar));
                                                       free(p);
                                                   }];
        scrub();
        if (!units) return nil;
    } else {
        value = [[NSString alloc] initWithCharacters:(const unichar *)(const void *)field->_bytes length:field->_length];
    }
    if (!value) _shared->_failed = YES;
    return value;
}

- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state
                                  objects:(id __unsafe_unretained[])buffer
                                    count:(NSUInteger)length {
    return [_fields countByEnumeratingWithState:state objects:buffer count:length];
}
@end

@implementation KPGroup
@end

@implementation KPEntry
@end

@interface KPParser : KPStrictDelegate
@property(strong) NSMutableArray<NSString *> *stack;
@property(strong) NSMutableArray<KPGroup *> *groupStack;
@property(strong) NSMutableArray<KPEntry *> *entries;
@property(strong) KPEntry *entry;
@property NSUInteger historyDepth;
@property(strong) NSMutableString *text;
@property BOOL protectedValue, binaryNode, capturing, decoding, staging;
@property(strong) NSMutableData *chunk;
@property(copy) NSDictionary<NSString *, NSString *> *attributes;
@property(copy) NSString *stringKey, *binaryKey, *binaryRef;
@property(strong) KPField *stringField;
@property BOOL stringProtected;
@property(strong) NSData *binaryData;
@property(copy) NSString *recycleBin;
@property BOOL recycleEnabled;
@property(strong) NSData *headerHash;
@property(strong) NSMutableDictionary<NSString *, NSData *> *pool;
@property size_t poolBytes;
@property NSUInteger retained, elements, groups, strings;
@property BOOL overLimit;
@end

@implementation KPParser {
@public
    Stream *_stream;
    KPShared *_shared;
    uint64_t _offset;
    Base64 _base64;
    Buffer _decoded, _units;
}

- (instancetype)init {
    if ((self = [super init])) {
        _stack = [NSMutableArray array];
        _groupStack = [NSMutableArray array];
        _entries = [NSMutableArray array];
        _pool = keyedDictionary();
        _chunk = [NSMutableData dataWithCapacity:1024];
        _recycleEnabled = YES;
    }
    return self;
}

- (void)dealloc {
    bufferFree(&_decoded);
    bufferFree(&_units);
    wipe(&_base64, sizeof _base64);
}

- (NSString *)ancestor:(NSUInteger)level {
    return self.stack.count > level ? self.stack[self.stack.count - 1 - level] : @"";
}

- (BOOL)inEntry {
    return self.entry && self.historyDepth == 0;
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
    self.staging = capture && [name isEqualToString:@"Value"];
    self.text = capture && !self.staging ? [NSMutableString string] : nil;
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
        entry.strings = [[KPStrings alloc] initWithShared:_shared];
        entry.protectedKeys = keyedSet();
        entry.binaryRefs = [NSMutableArray array];
        entry.attachmentNames = [NSMutableArray array];
        entry.attachments = keyedDictionary();
        self.entry = entry;
    } else if ([name isEqualToString:@"History"] && inRoot) {
        self.historyDepth = self.stack.count;
    } else if ([name isEqualToString:@"String"] && [self inEntry] && [parent isEqualToString:@"Entry"]) {
        self.stringKey = nil;
        self.stringField = nil;
        self.stringProtected = NO;
    } else if ([name isEqualToString:@"Binary"] && [self inEntry] && [parent isEqualToString:@"Entry"]) {
        self.binaryKey = nil;
        self.binaryRef = nil;
        self.binaryData = nil;
    }
}

- (BOOL)decode:(NSString *)string limit:(NSUInteger)limit {
    for (NSUInteger at = 0; at < string.length; at += 1024) {
        NSString *part = string.length <= 1024 ? string : [string substringWithRange:NSMakeRange(at, MIN((NSUInteger)1024, string.length - at))];
        BOOL ok = self.chunk && base64Feed(&_base64, part, self.chunk, limit - MIN(limit, _decoded.n)) &&
                  bufferAppend(&_decoded, self.chunk.bytes, self.chunk.length, maxPayloadSize);
        wipe(self.chunk.mutableBytes, self.chunk.length);
        self.chunk.length = 0;
        if (!ok) return NO;
    }
    return YES;
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string {
    if (self.failed) return;
    if (self.decoding) {
        NSUInteger limit = self.binaryNode ? maxPayloadSize - self.poolBytes : maxRetainedText;
        if (![self decode:string limit:limit]) {
            if (_base64.over) [self overflow:parser];
            else [self abort:parser];
        }
        return;
    }
    if (self.staging) {
        NSUInteger length = string.length;
        if (length > maxRetainedText - _units.n / sizeof(unichar)) {
            [self overflow:parser];
        } else if (!bufferReserve(&_units, length * sizeof(unichar), maxRetainedText * sizeof(unichar))) {
            [self abort:parser];
        } else if (length) {
            [string getCharacters:(unichar *)(void *)(_units.p + _units.n) range:NSMakeRange(0, length)];
            _units.n += length * sizeof(unichar);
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
    BOOL isValue = [name isEqualToString:@"Value"] && [parent isEqualToString:@"String"] && [self inEntry] &&
                   [[self ancestor:2] isEqualToString:@"Entry"];
    KPField *field = nil;
    if (self.decoding) {
        if (!base64Done(&_base64)) {
            [self abort:parser];
            return;
        }
        if (isValue && (field = [[KPField alloc] initWithBytes:_decoded.p size:_decoded.n])) {
            field->_encrypted = YES;
            field->_offset = _offset;
        }
        if (self.protectedValue) {
            streamXor(_stream, _decoded.p, _decoded.n);
            _offset += _decoded.n;
        }
        if (field && !utf16(_decoded.p, _decoded.n, NULL, &field->_length)) field = nil;
    } else if (isValue) {
        field = [[KPField alloc] initWithBytes:_units.p size:_units.n];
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
        NSString *identifier = self.attributes[@"ID"];
        if (identifier && !self.pool[identifier] && self.pool.count >= maxBinaries) {
            [self overflow:parser];
            return;
        }
        if (identifier) {
            Buffer out = {0};
            BOOL tooLarge = NO, inflated = _decoded.n && isTrue(self.attributes[@"Compressed"]);
            BOOL ok = !inflated || gunzip(_decoded.p, _decoded.n, &out, &tooLarge);
            const Buffer *plain = inflated ? &out : &_decoded;
            if (ok && plain->n > maxPayloadSize - self.poolBytes) tooLarge = YES;
            NSData *data = ok && !tooLarge ? wipingData(plain->p, plain->n) : nil;
            bufferFree(&out);
            if (!data) {
                if (tooLarge) [self overflow:parser];
                else [self abort:parser];
                return;
            }
            self.poolBytes += data.length;
            self.pool[identifier] = data;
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
    } else if (isValue) {
        self.stringField = field;
        self.stringProtected = self.protectedValue;
        if (!field) [self abort:parser];
    } else if ([self inEntry] && [parent isEqualToString:@"String"] && [[self ancestor:2] isEqualToString:@"Entry"]) {
        if ([name isEqualToString:@"Key"]) self.stringKey = text;
    } else if ([self inEntry] && [parent isEqualToString:@"Binary"] && [[self ancestor:2] isEqualToString:@"Entry"]) {
        if ([name isEqualToString:@"Key"]) self.binaryKey = text;
        else if ([name isEqualToString:@"Value"]) {
            if (self.attributes[@"Ref"]) self.binaryRef = self.attributes[@"Ref"];
            else if (!(self.binaryData = self.decoding ? wipingData(_decoded.p, _decoded.n) : nil)) [self abort:parser];
            else if (self.binaryData.length > maxPayloadSize - self.poolBytes) [self overflow:parser];
            else self.poolBytes += self.binaryData.length;
        }
    } else if ([name isEqualToString:@"String"] && [parent isEqualToString:@"Entry"] && [self inEntry]) {
        KPField *value = self.stringField ?: [[KPField alloc] initWithBytes:NULL size:0];
        if (!value) [self abort:parser];
        else if (self.stringKey) {
            BOOL added = ![self.entry.strings has:self.stringKey];
            if (added && (self.entry.strings.count >= maxStringsPerEntry || self.strings >= maxStrings)) [self overflow:parser];
            else if ([self keep:self.stringKey.length + value->_length parser:parser]) {
                if (added) self.strings++;
                [self.entry.strings setField:value forKey:self.stringKey];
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

    clear(&_decoded);
    clear(&_units);
    self.text = nil;
    self.binaryNode = self.capturing = self.decoding = self.staging = self.protectedValue = NO;
    [self.stack removeLastObject];
}

- (void)parser:(NSXMLParser *)parser foundCDATA:(NSData *)block {
    NSString *string = [[NSString alloc] initWithData:block encoding:NSUTF8StringEncoding];
    if (!string) [self abort:parser];
    else [self parser:parser foundCharacters:string];
}

@end

@interface KPDatabase ()
@property(strong) KPShared *shared;
@end

@implementation KPDatabase
- (BOOL)failed {
    return self.shared->_failed;
}
@end

KPDatabase *parseDatabase(const uint8_t *content, size_t length, Stream *stream, NSArray<NSData *> *binaries,
                          size_t binaryBytes, BOOL kdbx4, const uint8_t headerDigest[32], NSString **error) {
    KPShared *shared = [KPShared new];
    shared->_stream = *stream;
    KPInputStream *input = [KPInputStream new];
    input->_bytes = content;
    input->_left = length;
    NSXMLParser *parser = [[NSXMLParser alloc] initWithStream:input];
    parser.shouldResolveExternalEntities = NO;
    parser.shouldProcessNamespaces = NO;
    parser.shouldReportNamespacePrefixes = NO;
    KPParser *delegate = [KPParser new];
    delegate->_stream = stream;
    delegate->_shared = shared;
    delegate.poolBytes = binaryBytes;
    parser.delegate = delegate;
    BOOL parsed = [parser parse] && !input->_left;
    parser.delegate = nil;
    parser = nil;
    scrub();
    if (!parsed || delegate.failed) {
        fail(error, delegate.overLimit ? msgTooLarge : msgCorrupt);
        return nil;
    }
    if (!kdbx4 && (delegate.headerHash.length != 32 || !macEqual(headerDigest, delegate.headerHash.bytes, 32))) {
        fail(error, delegate.headerHash ? msgCorrupt : @"KDBX 3 databases without a header hash are not supported.");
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
    db.shared = shared;
    db.entries = entries;
    db.searchOrder = order;
    db.byUUID = byUUID;
    return db;
}
