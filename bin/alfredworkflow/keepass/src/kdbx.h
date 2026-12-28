#pragma once

#include "common.h"
#include "model.h"

KPDatabase *openDatabase(NSString *path, NSString *password, NSString *keyFilePath, BOOL preferEmpty, NSString **error);
