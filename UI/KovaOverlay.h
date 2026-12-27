#pragma once
// KovaHax floating menu overlay — UIWindow + Metal + ImGui.
// One shared instance. Lives above the game. Pass-through touches outside menu bounds.

#import <UIKit/UIKit.h>

@interface KovaOverlay : NSObject
+ (instancetype)shared;
- (void)boot;                                   // retries cleanly until UIWindowScene is available
- (void)bootAllowingNoScene:(BOOL)allowNoScene; // fallback boot when scene list stays empty
- (void)show;
- (void)hide;
- (void)toggle;
@property (nonatomic, readonly) BOOL visible;
@end
