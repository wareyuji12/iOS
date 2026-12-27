#pragma once
// KovaHax overlay — a UIWindow that floats above CODM, hosts the ESP view
// (always visible when ESP is on) and the menu (toggled by the FAB button).
// Pass-through: touches outside the menu/FAB fall through to the game.

#import <UIKit/UIKit.h>

@interface KovaOverlay : NSObject
+ (instancetype)shared;
- (void)boot;                                   // attach to any available scene
- (void)bootAllowingNoScene:(BOOL)allowNoScene; // legacy signature (ignored param)
- (void)show;
- (void)hide;
- (void)toggle;
@property (nonatomic, readonly) BOOL visible;
@end
