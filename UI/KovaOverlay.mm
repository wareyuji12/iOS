// ============================================================================
// KovaOverlay — UIWindow at UIWindowLevelAlert + 1, hosts:
//    - KovaESPView (always visible when ESP is on)
//    - KovaMenu    (toggleable panel)
//    - FAB         (floating toggle button, bottom-left)
// Touches pass through to the game except for the FAB and (when open) the
// menu panel bounds.
// ============================================================================
#import "KovaOverlay.h"
#import "KovaESPView.h"
#import "KovaMenu.h"
#import "KovaSecureContainer.h"
#import <QuartzCore/QuartzCore.h>

// K_547924 port — edge-swipe gesture that opens the menu by dragging
// in from the left or right screen edge.
@interface KovaEdgeSwipeGR : UIPanGestureRecognizer
@property (nonatomic, assign) BOOL fromLeftEdge;
@end
@implementation KovaEdgeSwipeGR
- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    UITouch *t = [touches anyObject];
    CGPoint p = [t locationInView:self.view];
    CGFloat w = self.view.bounds.size.width;
    _fromLeftEdge = (p.x < 24);
    BOOL fromRight = (p.x > w - 24);
    if (!_fromLeftEdge && !fromRight) { self.state = UIGestureRecognizerStateFailed; return; }
    [super touchesBegan:touches withEvent:event];
}
@end

@interface KovaWindow : UIWindow
@property (nonatomic, weak) UIView *menuRef;
@property (nonatomic, weak) UIView *fabRef;
@end

@implementation KovaWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (_fabRef && !_fabRef.hidden) {
        CGPoint fp = [_fabRef convertPoint:point fromView:self];
        if ([_fabRef pointInside:fp withEvent:event]) {
            return [_fabRef hitTest:fp withEvent:event];
        }
    }
    if (_menuRef && !_menuRef.hidden) {
        CGPoint mp = [_menuRef convertPoint:point fromView:self];
        if ([_menuRef pointInside:mp withEvent:event]) {
            UIView *v = [_menuRef hitTest:mp withEvent:event];
            if (v) return v;
        }
    }
    return nil;  // pass through to game
}
@end

@interface KovaOverlayVC : UIViewController
@end
@implementation KovaOverlayVC
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)shouldAutorotate { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskAll;
}
@end

@interface KovaOverlay ()
@property (nonatomic, strong) KovaWindow *window;
@property (nonatomic, strong) UIView *fab;
@property (nonatomic, assign, readwrite) BOOL visible;
@end

@implementation KovaOverlay

+ (instancetype)shared {
    static KovaOverlay *g = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ g = [[KovaOverlay alloc] init]; });
    return g;
}

- (void)bootAllowingNoScene:(BOOL)allowNoScene { (void)allowNoScene; [self boot]; }

- (void)boot {
    if (_window) return;
    dispatch_async(dispatch_get_main_queue(), ^{ [self attachWindow]; });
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
        // On iOS 13+ a UIWindow without a scene is invisible — don't attach yet.
        // Retry later; our Tweak.xm wires up SceneDidActivate + ticks that keep
        // calling boot until a scene is foreground-active.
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

    // IMPORTANT: rootViewController MUST be set BEFORE hidden=NO on iOS 13+,
    // otherwise the window doesn't commit to the display tree.
    KovaOverlayVC *vc = [KovaOverlayVC new];
    vc.view.backgroundColor = UIColor.clearColor;
    _window.rootViewController = vc;
    _window.hidden = NO;

    // Secure container (K_566703 port) wraps our overlay so iOS screen
    // recording doesn't capture it — captureProtected=NO by default; user
    // can flip via menu later.
    KovaSecureContainer *secure = [[KovaSecureContainer alloc] initWithFrame:vc.view.bounds];
    secure.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [vc.view addSubview:secure];

    KovaESPView *esp = [KovaESPView shared];
    esp.frame = secure.contentView.bounds;
    esp.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [secure.contentView addSubview:esp];
    [esp start];

    KovaMenu *menu = [KovaMenu shared];
    [secure.contentView addSubview:menu];
    _window.menuRef = menu;

    // K_547924 port — edge-swipe opens the menu.
    KovaEdgeSwipeGR *swipe = [[KovaEdgeSwipeGR alloc]
        initWithTarget:self action:@selector(onEdgeSwipe:)];
    swipe.maximumNumberOfTouches = 1;
    [vc.view addGestureRecognizer:swipe];

    _fab = [[UIView alloc] initWithFrame:CGRectMake(24, frame.size.height - 80, 56, 56)];
    _fab.backgroundColor = [UIColor colorWithRed:0.9 green:0.12 blue:0.12 alpha:0.9];
    _fab.layer.cornerRadius = 28;
    _fab.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.6].CGColor;
    _fab.layer.borderWidth = 2;
    _fab.layer.shadowColor = UIColor.blackColor.CGColor;
    _fab.layer.shadowOpacity = 0.4;
    _fab.layer.shadowRadius = 6;
    _fab.layer.shadowOffset = CGSizeMake(0, 2);
    _fab.userInteractionEnabled = YES;
    _fab.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleRightMargin;

    UILabel *tag = [[UILabel alloc] initWithFrame:_fab.bounds];
    tag.text = @"K";
    tag.textColor = UIColor.whiteColor;
    tag.textAlignment = NSTextAlignmentCenter;
    tag.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold];
    tag.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_fab addSubview:tag];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc]
        initWithTarget:self action:@selector(fabTapped)];
    [_fab addGestureRecognizer:tap];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc]
        initWithTarget:self action:@selector(fabDragged:)];
    [_fab addGestureRecognizer:pan];

    [secure.contentView addSubview:_fab];
    _window.fabRef = _fab;

    _visible = YES;
    NSLog(@"[sys][UI] overlay attached scene=%@ size=%@",
          scene, NSStringFromCGRect(frame));
}

- (void)fabTapped { [[KovaMenu shared] toggle]; }

- (void)onEdgeSwipe:(KovaEdgeSwipeGR*)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    [[KovaMenu shared] toggle];
}

- (void)fabDragged:(UIPanGestureRecognizer*)g {
    CGPoint tr = [g translationInView:_fab.superview];
    [g setTranslation:CGPointMake(0, 0) inView:_fab.superview];
    CGRect f = _fab.frame;
    f.origin.x += tr.x;
    f.origin.y += tr.y;
    _fab.frame = f;
}

- (void)show   { _visible = YES; _window.hidden = NO; }
- (void)hide   { _visible = NO; _window.hidden = YES; }
- (void)toggle { if (_visible) [self hide]; else [self show]; }

@end
