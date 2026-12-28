#pragma once

#include "model.h"

BOOL hasReference(NSString *value);
NSString *resolve(KPDatabase *db, NSString *value);
