#pragma once

#include "model.h"

NSMutableDictionary *indexEntry(KPEntry *e);
NSArray<NSDictionary *> *loadIndex(NSString **error);
NSDictionary *findIndexed(NSString *uuid, NSString **error);
KPEntry *findEntry(KPDatabase **dbOut, NSString *uuid, NSString **error);
