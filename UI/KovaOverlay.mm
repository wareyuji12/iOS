#import "KovaOverlay.h"
#import "KovaESPView.h"
#import "KovaMenu.h"
#import "KovaSecureContainer.h"
#import <QuartzCore/QuartzCore.h>
#include <algorithm>

@interface KovaWindow : UIWindow
@property (nonatomic, weak) UIView *menuRef;
@end

@implementation KovaWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (_menuRef && !_menuRef.hidden) {
        CGPoint mp = [_menuRef convertPoint:point fromView:self];
        if ([_menuRef pointInside:mp withEvent:event]) {
            UIView *v = [_menuRef hitTest:mp withEvent:event];
            if (v) return v;
        }
    }
    return nil;
}
@end

@interface KovaOverlayVC : UIViewController
@end
@implementation KovaOverlayVC
- (BOOL)prefersStatusBarHidden { return YES; }
// shouldAutorotate was deprecated in iOS 16 (the system now follows
// supportedInterfaceOrientations alone).
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-implementations"
- (BOOL)shouldAutorotate { return YES; }
#pragma clang diagnostic pop
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskAll;
}
@end

@interface KovaOverlay () <UIGestureRecognizerDelegate>
@property (nonatomic, strong) KovaWindow *window;
@property (nonatomic, strong) NSHashTable<UIView *> *attachedViews;
@property (nonatomic, assign) CFTimeInterval lastToggleTime;
@property (nonatomic, assign, readwrite) BOOL visible;
@end

@implementation KovaOverlay

+ (instancetype)shared {
    static KovaOverlay *g = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ g = [[KovaOverlay alloc] init]; });
    return g;
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _attachedViews = [NSHashTable weakObjectsHashTable];
    _lastToggleTime = 0;
    return self;
}

- (void)bootAllowingNoScene:(BOOL)allowNoScene { (void)allowNoScene; [self boot]; }

- (void)boot {
    if (_window) return;
    dispatch_async(dispatch_get_main_queue(), ^{ [self attachWindow]; });
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g
shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    (void)g; (void)other;
    return YES;
}

- (void)attachThreeFingerTapToView:(UIView *)view {
    if (!view || [_attachedViews containsObject:view]) return;
    [_attachedViews addObject:view];

    UITapGestureRecognizer *tap3 = [[UITapGestureRecognizer alloc]
        initWithTarget:self action:@selector(onThreeFingerTap:)];
    tap3.numberOfTouchesRequired = 3;
    tap3.numberOfTapsRequired    = 1;
    tap3.cancelsTouchesInView    = NO;
    tap3.delaysTouchesBegan      = NO;
    tap3.delaysTouchesEnded      = NO;
    tap3.delegate                = self;
    [view addGestureRecognizer:tap3];

    // Two-finger swipe right → show menu, swipe left → hide menu
    UISwipeGestureRecognizer *swipeR = [[UISwipeGestureRecognizer alloc]
        initWithTarget:self action:@selector(onTwoFingerSwipeShow:)];
    swipeR.direction              = UISwipeGestureRecognizerDirectionRight;
    swipeR.numberOfTouchesRequired = 2;
    swipeR.cancelsTouchesInView    = NO;
    swipeR.delegate                = self;
    [view addGestureRecognizer:swipeR];

    UISwipeGestureRecognizer *swipeL = [[UISwipeGestureRecognizer alloc]
        initWithTarget:self action:@selector(onTwoFingerSwipeHide:)];
    swipeL.direction              = UISwipeGestureRecognizerDirectionLeft;
    swipeL.numberOfTouchesRequired = 2;
    swipeL.cancelsTouchesInView    = NO;
    swipeL.delegate                = self;
    [view addGestureRecognizer:swipeL];
}

- (void)attachTapToGameWindows {
    if (@available(iOS 13.0, *)) {
        for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
            if (![s isKindOfClass:[UIWindowScene class]]) continue;
            UIWindowScene *ws = (UIWindowScene *)s;
            for (UIWindow *w in ws.windows) {
                if (w != _window) [self attachThreeFingerTapToView:w];
            }
        }
    } else {
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            if (w != _window) [self attachThreeFingerTapToView:w];
        }
    }
}

- (void)attachWindow {
    if (_window) return;

    UIWindowScene *scene = nil;
    if (@available(iOS 13.0, *)) {
        for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]] &&
                s.activationState == UISceneActivationStateForegroundActive) {
                scene = (UIWindowScene*)s;
                break;
            }
        }
        if (!scene) {
            NSLog(@"[sys][UI] no foreground-active scene yet — defer");
            return;
        }
    }

    CGRect frame = [UIScreen mainScreen].bounds;
    if (scene) {
        _window = [[KovaWindow alloc] initWithWindowScene:scene];
    } else {
        _window = [[KovaWindow alloc] initWithFrame:frame];
    }
    _window.frame = frame;
    _window.windowLevel = UIWindowLevelAlert + 1;
    _window.backgroundColor = UIColor.clearColor;
    _window.userInteractionEnabled = YES;

    KovaOverlayVC *vc = [KovaOverlayVC new];
    vc.view.backgroundColor = UIColor.clearColor;
    _window.rootViewController = vc;
    _window.hidden = NO;

    KovaSecureContainer *secure = [[KovaSecureContainer alloc] initWithFrame:vc.view.bounds];
    secure.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [vc.view addSubview:secure];

    KovaESPView *esp = [KovaESPView shared];
    esp.frame = secure.contentView.bounds;
    esp.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [secure.contentView addSubview:esp];
    [esp start];

    KovaMenu *menu = [KovaMenu shared];
    CGSize bsz = secure.contentView.bounds.size;
    CGFloat mw = std::min((CGFloat)560.0, bsz.width - 24.0);
    CGFloat mh = std::min((CGFloat)340.0, bsz.height - 24.0);
    menu.frame = CGRectMake((bsz.width - mw) * 0.5, (bsz.height - mh) * 0.5, mw, mh);
    menu.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin |
                            UIViewAutoresizingFlexibleRightMargin |
                            UIViewAutoresizingFlexibleTopMargin |
                            UIViewAutoresizingFlexibleBottomMargin;
    [secure.contentView addSubview:menu];
    _window.menuRef = menu;
    [menu show];

    [self attachThreeFingerTapToView:menu];
    [self attachTapToGameWindows];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(onWindowChanged:) name:UIWindowDidBecomeVisibleNotification object:nil];
    [nc addObserver:self selector:@selector(onWindowChanged:) name:UIWindowDidBecomeKeyNotification object:nil];

    _visible = YES;
    NSLog(@"[sys][UI] overlay attached (3-finger tap toggle, menu open) scene=%@ size=%@",
          scene, NSStringFromCGRect(frame));
}

- (void)onWindowChanged:(NSNotification *)n {
    UIWindow *w = [n.object isKindOfClass:[UIWindow class]] ? (UIWindow *)n.object : nil;
    if (w && w != _window) {
        [self attachThreeFingerTapToView:w];
    } else {
        [self attachTapToGameWindows];
    }
}

- (void)onThreeFingerTap:(UITapGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateEnded) return;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - _lastToggleTime < 0.25) return;
    _lastToggleTime = now;
    [[KovaMenu shared] toggle];
}

- (void)onTwoFingerSwipeShow:(UISwipeGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateEnded) return;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - _lastToggleTime < 0.25) return;
    _lastToggleTime = now;
    [[KovaMenu shared] show];
}

- (void)onTwoFingerSwipeHide:(UISwipeGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateEnded) return;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - _lastToggleTime < 0.25) return;
    _lastToggleTime = now;
    [[KovaMenu shared] hide];
}

- (void)show   { _visible = YES; _window.hidden = NO; }
- (void)hide   { _visible = NO; _window.hidden = YES; }
- (void)toggle { if (_visible) [self hide]; else [self show]; }

@end
