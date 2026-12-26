#pragma once
// KovaHax iOS overlay — floating UIWindow with Metal-backed ImGui renderer.
// Lives above the game at UIWindowLevelAlert + 10. Toggled by 3-finger tap.

#import <UIKit/UIKit.h>
#import <MetalKit/MetalKit.h>

@interface KovaOverlay : NSObject

+ (instancetype)shared;

- (void)show;
- (void)hide;
- (void)toggle;

// Called once on tweak load — spins up the window and renderer.
- (void)attachToKeyWindow;

@property (nonatomic, assign) BOOL visible;

@end
