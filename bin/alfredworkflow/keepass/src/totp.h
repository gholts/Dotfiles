#pragma once

#include "common.h"

NSString *totpCode(NSDictionary<NSString *, NSString *> *strings, time_t now);
BOOL hasTotp(NSDictionary<NSString *, NSString *> *strings);
