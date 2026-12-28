#pragma once
#import <UIKit/UIKit.h>

// Port of kemhour's K_566703. A view that wraps a UITextField with
// isSecureTextEntry=YES, which makes iOS's screen-recording pipeline
// skip the subviews — ESP and menu stay invisible to screen grabs,
// AirPlay mirroring, and app-switcher snapshots when captureProtected
// is YES.
@interface KovaSecureContainer : UIView
@property (nonatomic, strong, readonly) UIView *contentView; // put overlay here
@property (nonatomic, assign) BOOL captureProtected;
@end
