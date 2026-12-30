#pragma once

#include "common.h"
#include "crypto.h"

@interface KPGroup : NSObject
@property(copy) NSString *uuid, *name;
@property(strong) KPGroup *parent;
@property NSUInteger order;
@property(strong) NSArray<NSString *> *path;
@property int recycled;
@end

@interface KPStrings : NSObject <NSFastEnumeration>
@property BOOL failed;
- (BOOL)read:(NSString *)key with:(void (^)(const unichar *units, NSUInteger length))use;
- (NSString *)objectForKeyedSubscript:(NSString *)key;
- (NSUInteger)lengthOf:(NSString *)key;
- (BOOL)has:(NSString *)key;
@end

@interface KPEntry : NSObject
@property(copy) NSString *uuid;
@property(copy) NSString *tags;
@property(strong) KPGroup *group;
@property(strong) KPStrings *strings;
@property(strong) NSMutableSet<NSString *> *protectedKeys;
@property(strong) NSMutableArray<NSArray *> *binaryRefs;
@property(strong) NSMutableArray<NSString *> *attachmentNames;
@property(strong) NSMutableDictionary<NSString *, NSData *> *attachments;
@property BOOL recycled;
@end

@interface KPDatabase : NSObject
@property(strong) NSArray<KPEntry *> *entries, *searchOrder;
@property(strong) NSDictionary<NSString *, KPEntry *> *byUUID;
@property BOOL emptyPassword;
@property(readonly) BOOL failed;
@end

NSData *wipingData(const void *bytes, size_t length);
KPDatabase *parseDatabase(const uint8_t *content, size_t length, Stream *stream, NSArray<NSData *> *binaries,
                          size_t binaryBytes, BOOL kdbx4, const uint8_t headerDigest[32], NSString **error);
