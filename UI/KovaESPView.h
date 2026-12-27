#pragma once
#import <UIKit/UIKit.h>

// A full-screen transparent UIView that renders ESP primitives via
// CAShapeLayer + CGPath (zero-crash, GPU-native, no Metal pipeline).
// Driven by CADisplayLink at screen refresh rate.
@interface KovaESPView : UIView
+ (instancetype)shared;
- (void)start;  // attach display link
- (void)stop;   // detach display link
@end
