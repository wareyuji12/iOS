#pragma once

#import <UIKit/UIKit.h>

@interface KovaOverlay : NSObject
+ (instancetype)shared;
- (void)boot;
- (void)bootAllowingNoScene:(BOOL)allowNoScene;
- (void)show;
- (void)hide;
- (void)toggle;
@property (nonatomic, readonly) BOOL visible;
@end
