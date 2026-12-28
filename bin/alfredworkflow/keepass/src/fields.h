#pragma once

#include "model.h"

BOOL isSecretKey(KPEntry *e, NSString *key);
NSString *fieldID(NSString *name);
NSString *clip(NSString *text, NSUInteger length);
NSArray<NSString *> *customKeys(KPEntry *e);
NSString *customKey(KPEntry *e, NSString *identifier);
NSString *attachmentNamed(KPEntry *e, NSString *identifier);
NSString *secretValue(KPDatabase *db, KPEntry *e, NSString *field, BOOL *secret, NSString **error);
