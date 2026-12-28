#pragma once

#include "model.h"

NSDictionary *indexEntry(KPEntry *e);
NSArray<NSDictionary *> *loadIndex(NSString **error);
NSDictionary *findIndexed(NSString *uuid, NSString **error);
KPEntry *findEntry(KPDatabase **dbOut, NSString *uuid, NSString **error);
