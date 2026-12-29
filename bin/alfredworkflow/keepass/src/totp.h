#pragma once

#include "model.h"

NSString *totpCode(KPStrings *strings, time_t now);
BOOL hasTotp(KPStrings *strings);
