#pragma once

#include "common.h"
#include "model.h"

BOOL databaseHeader(int fd, uint8_t digest[32]);
KPDatabase *openDatabase(int fd, const uint8_t keyFile[32], BOOL preferEmpty, NSString **error);
