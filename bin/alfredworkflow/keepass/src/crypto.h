#pragma once

#include "common.h"

typedef struct {
    uint32_t s[16];
    uint8_t block[64];
    size_t pos;
    BOOL salsa;
} Stream;

BOOL argon2(uint32_t type, uint32_t version, const uint8_t *password, size_t passwordLength, NSData *salt,
            NSData *secret, NSData *associated, uint32_t lanes, uint32_t memoryKiB, uint32_t passes, uint8_t out[32]);
BOOL aesKdf(const uint8_t seed[32], uint64_t rounds, uint8_t key[32]);
void chachaInit(Stream *c, const uint8_t key[32], const uint8_t nonce[12], uint32_t counter);
void salsaInit(Stream *c, const uint8_t key[32], const uint8_t nonce[8]);
void streamXor(Stream *c, uint8_t *p, size_t n);
void streamSeek(Stream *s, uint64_t offset);
