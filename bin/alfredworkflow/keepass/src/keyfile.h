#pragma once

#include "common.h"

BOOL keyFileKey(int fd, const struct stat *st, uint8_t key[32], NSString **error);
