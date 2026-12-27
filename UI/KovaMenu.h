#pragma once
#import <UIKit/UIKit.h>

// UIKit menu panel (kemhour-style). Floats over the game. Draggable by its
// title bar, with tab sidebar + scrollable content area.
@interface KovaMenu : UIView
+ (instancetype)shared;
- (void)toggle;
- (void)show;
- (void)hide;
@property (nonatomic, readonly) BOOL isOpen;
@end
