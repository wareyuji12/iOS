#pragma once
#import <UIKit/UIKit.h>

@interface KovaSecureContainer : UIView
@property (nonatomic, strong, readonly) UIView *contentView;
@property (nonatomic, assign) BOOL captureProtected;
@end
