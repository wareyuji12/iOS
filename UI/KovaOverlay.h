#pragma once
// KovaHax floating menu overlay — UIWindow + Metal + ImGui.
// One shared instance. Lives above the game. Pass-through touches outside menu bounds.

#import <UIKit/UIKit.h>

@interface KovaOverlay : NSObject
+ (instancetype)shared;
- (void)boot;         // one-shot: create window, renderer, menu
- (void)show;
- (void)hide;
- (void)toggle;
@property (nonatomic, readonly) BOOL visible;
@end
