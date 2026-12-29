#pragma once

@import Foundation;

extern NSString *const mask;

void print(id object);
void say(NSString *message);
NSString *displayed(NSString *text);
NSString *displayedLine(NSString *text);
NSString *hostOf(NSString *text);
NSString *safeFilename(NSString *name);
BOOL isHidden(NSDictionary *e, NSString *field);
NSString *visible(NSDictionary *e, NSString *field);
NSString *displayTitle(NSDictionary *e);
