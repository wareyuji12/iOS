#pragma once
#import <UIKit/UIKit.h>

@interface KovaMenu : UIView
+ (instancetype)shared;
- (void)toggle;
- (void)show;
- (void)hide;
@property (nonatomic, readonly) BOOL isOpen;
@end
