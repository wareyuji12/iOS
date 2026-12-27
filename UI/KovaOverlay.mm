// ============================================================================
// KovaHax Overlay — Phase 1
// Scene-aware UIWindow + Metal ImGui + UIKit diagnostic banner + floating
// toggle button. Log every critical step so the device console tells us
// which phase fails.
// ============================================================================
#import "KovaOverlay.h"
#import <MetalKit/MetalKit.h>
#import <QuartzCore/QuartzCore.h>
#import "../ImGui/imgui.h"
#import "../ImGui/imgui_impl_metal.h"
#import "../ImGui/imgui_impl_ios.h"
#import "SimpleMenu.h"
#import "KovaFonts.h"
#import "../Hacks/Hacks.h"
#import "../Game/Unity.h"
#import "../Game/ESP.h"
#import "../Game/Aimbot.h"

// ---------------------------------------------------------------------------
// KovaWindow: pass-through window. Touches outside menu bounds fall through
// to the game. When menu is closed, every touch passes through except on
// the floating toggle button (which is a UIKit UIButton on the VC view).
// ---------------------------------------------------------------------------
@interface KovaWindow : UIWindow
@property (nonatomic, assign) BOOL menuActive;
@property (nonatomic, weak)   UIButton *toggleButton;  // always-interactive
@end
@implementation KovaWindow
- (BOOL)canBecomeKeyWindow {
    return NO;
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    // Always let the toggle button receive touches
    if (self.toggleButton && !self.toggleButton.hidden && self.toggleButton.alpha > 0.01) {
        UIView *btnHit = [self.toggleButton hitTest:[self convertPoint:point toView:self.toggleButton] withEvent:event];
        if (btnHit) return btnHit;
    }
    if (!self.menuActive) return nil;  // menu closed -> passthrough
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self || hit == self.rootViewController.view) return nil;
    return hit;
}
@end

// ---------------------------------------------------------------------------
// KovaOverlayViewController: keeps overlay controls anchored after rotation
// and aligns status-bar / orientation behavior with the game window.
// ---------------------------------------------------------------------------
@interface KovaOverlayViewController : UIViewController
@property (nonatomic, weak) UIWindow *ownerWindow;
@property (nonatomic, weak) UIButton *toggleButton;
@property (nonatomic, weak) UILabel *cornerLabel;
@property (nonatomic, weak) UIView *bannerView;
@property (nonatomic, assign) BOOL toggleMovedByUser;
@end

@implementation KovaOverlayViewController

- (UIViewController *)gameRootViewController {
    UIWindow *owner = self.ownerWindow ? self.ownerWindow : self.viewIfLoaded.window;
    UIViewController *fallback = nil;
    if (@available(iOS 13.0, *)) {
        UIWindowScene *scene = owner.windowScene;
        if (scene) {
            for (UIWindow *w in scene.windows) {
                if (w != owner && !w.hidden && w.rootViewController && w.rootViewController != self) {
                    if (w.windowLevel == UIWindowLevelNormal) return w.rootViewController;
                    if (!fallback) fallback = w.rootViewController;
                }
            }
            if (fallback) return fallback;
        }
    }
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w != owner && !w.hidden && w.rootViewController && w.rootViewController != self) {
            if (w.windowLevel == UIWindowLevelNormal) return w.rootViewController;
            if (!fallback) fallback = w.rootViewController;
        }
    }
    return fallback;
}

- (BOOL)prefersStatusBarHidden {
    UIViewController *gameVC = [self gameRootViewController];
    return gameVC ? [gameVC prefersStatusBarHidden] : YES;
}

- (BOOL)prefersHomeIndicatorAutoHidden {
    UIViewController *gameVC = [self gameRootViewController];
    return gameVC ? [gameVC prefersHomeIndicatorAutoHidden] : YES;
}

- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures {
    UIViewController *gameVC = [self gameRootViewController];
    return gameVC ? [gameVC preferredScreenEdgesDeferringSystemGestures] : UIRectEdgeNone;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    UIViewController *gameVC = [self gameRootViewController];
    return gameVC ? [gameVC supportedInterfaceOrientations] : UIInterfaceOrientationMaskAll;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    if (b.size.width <= 0 || b.size.height <= 0) return;

    UIEdgeInsets safe = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) {
        safe = self.view.safeAreaInsets;
    }
    CGFloat leftPad   = fmax((CGFloat)20.0, safe.left + (CGFloat)8.0);
    CGFloat rightPad  = fmax((CGFloat)16.0, safe.right + (CGFloat)8.0);
    CGFloat topPad    = fmax((CGFloat)20.0, safe.top + (CGFloat)8.0);
    CGFloat bottomPad = fmax((CGFloat)20.0, safe.bottom + (CGFloat)8.0);

    if (self.bannerView) {
        CGFloat maxW = fmax((CGFloat)140.0, b.size.width - leftPad - rightPad);
        CGFloat w = fmin((CGFloat)290.0, maxW);
        self.bannerView.frame = CGRectMake(leftPad, topPad, w, 50.0);
    }

    if (self.cornerLabel) {
        CGFloat maxW = fmax((CGFloat)80.0, b.size.width - leftPad - rightPad);
        CGFloat w = fmin((CGFloat)190.0, maxW);
        CGFloat y = fmax(topPad, b.size.height - bottomPad - (CGFloat)28.0);
        self.cornerLabel.frame = CGRectMake(leftPad, y, w, 28.0);
    }

    if (self.toggleButton) {
        CGFloat btnSize = 62.0;
        if (!self.toggleMovedByUser) {
            CGFloat x = fmax(leftPad, b.size.width - rightPad - btnSize);
            CGFloat y = fmin(fmax(topPad, (CGFloat)90.0), fmax(topPad, b.size.height - bottomPad - btnSize));
            self.toggleButton.bounds = CGRectMake(0.0, 0.0, btnSize, btnSize);
            self.toggleButton.center = CGPointMake(x + btnSize * 0.5, y + btnSize * 0.5);
        } else {
            CGPoint c = self.toggleButton.center;
            CGFloat halfW = self.toggleButton.bounds.size.width * 0.5;
            CGFloat halfH = self.toggleButton.bounds.size.height * 0.5;
            CGFloat minX = halfW + safe.left;
            CGFloat maxX = fmax(minX, b.size.width - halfW - safe.right);
            CGFloat minY = halfH + safe.top;
            CGFloat maxY = fmax(minY, b.size.height - halfH - safe.bottom);
            c.x = fmin(fmax(c.x, minX), maxX);
            c.y = fmin(fmax(c.y, minY), maxY);
            self.toggleButton.center = c;
        }
    }
}

@end

// ---------------------------------------------------------------------------
// KovaMetalView: our ImGui renderer. Guards every draw against missing
// context / rpd / drawable. Draws a 120-frame "KovaHax LOADED" banner to
// verify the render pipeline worked at least once.
// ---------------------------------------------------------------------------
@interface KovaMetalView : MTKView <MTKViewDelegate>
@property (nonatomic, strong) id<MTLCommandQueue> queue;
@property (nonatomic, assign) BOOL ready;
@property (nonatomic, assign) int  frameCount;
@property (nonatomic, assign) CGFloat uiScale;
@end

// ---------------------------------------------------------------------------
// KovaOverlay: owns the window + VC + Metal view + UIKit banner.
// ---------------------------------------------------------------------------
@interface KovaOverlay () <UIGestureRecognizerDelegate>
@property (nonatomic, strong) KovaWindow *window;
@property (nonatomic, strong) KovaOverlayViewController *vc;
@property (nonatomic, strong) KovaMetalView *view;
@property (nonatomic, strong) UIButton *toggleBtn;
@property (nonatomic, weak) UIView *toggleInnerRing;
@property (nonatomic, assign) BOOL booted;
@property (nonatomic, assign) BOOL visible;
@property (nonatomic, assign) BOOL appSuspended;
@property (nonatomic, assign) BOOL lifecycleRegistered;
- (void)syncOverlayState;
- (void)updateToggleButtonAppearance;
@end

@implementation KovaOverlay

+ (instancetype)shared {
    static KovaOverlay *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [KovaOverlay new]; });
    return s;
}

- (UIWindowScene *)activeScene {
    if (@available(iOS 13.0, *)) {
        for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]] &&
                s.activationState == UISceneActivationStateForegroundActive) {
                return (UIWindowScene*)s;
            }
        }
        for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]]) return (UIWindowScene*)s;
        }
    }
    return nil;
}

- (void)attachSceneIfNeeded {
    if (@available(iOS 13.0, *)) {
        if (self.window && !self.window.windowScene) {
            UIWindowScene *scene = [self activeScene];
            if (scene) {
                self.window.windowScene = scene;
                CGRect bounds = scene.coordinateSpace.bounds;
                if (bounds.size.width > 0 && bounds.size.height > 0) {
                    self.window.frame = bounds;
                    if (self.vc) {
                        self.vc.view.frame = self.window.bounds;
                        [self.vc.view setNeedsLayout];
                    }
                }
                if (scene.screen.scale > 0.0 && self.view) {
                    self.view.contentScaleFactor = scene.screen.scale;
                    self.view.uiScale = scene.screen.scale;
                }
                NSLog(@"[KovaHax][UI] attached late UIWindowScene");
            }
        }
    }
}

- (void)registerLifecycleObservers {
    if (self.lifecycleRegistered) return;
    self.lifecycleRegistered = YES;

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    NSOperationQueue *mq = [NSOperationQueue mainQueue];
    __weak __typeof__(self) weakSelf = self;

    void (^onSuspend)(NSNotification *) = ^(NSNotification *n) {
        (void)n;
        __strong __typeof__(weakSelf) s = weakSelf;
        if (!s) return;
        s.appSuspended = YES;
        ImGui_ImplIOS_ResetTouches();
        [s syncOverlayState];
    };
    void (^onResume)(NSNotification *) = ^(NSNotification *n) {
        (void)n;
        __strong __typeof__(weakSelf) s = weakSelf;
        if (!s) return;
        s.appSuspended = NO;
        [s attachSceneIfNeeded];
        [s syncOverlayState];
    };

    [nc addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:mq usingBlock:onSuspend];
    [nc addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:mq usingBlock:onSuspend];
    [nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:mq usingBlock:onResume];
    [nc addObserverForName:UIApplicationWillEnterForegroundNotification object:nil queue:mq usingBlock:onResume];
    if (@available(iOS 13.0, *)) {
        [nc addObserverForName:UISceneWillDeactivateNotification object:nil queue:mq usingBlock:onSuspend];
        [nc addObserverForName:UISceneDidEnterBackgroundNotification object:nil queue:mq usingBlock:onSuspend];
        [nc addObserverForName:UISceneDidActivateNotification object:nil queue:mq usingBlock:onResume];
    }
}

- (void)boot {
    [self bootAllowingNoScene:NO];
}

- (void)bootAllowingNoScene:(BOOL)allowNoScene {
    if (self.booted) {
        [self attachSceneIfNeeded];
        NSLog(@"[KovaHax][UI] already booted");
        return;
    }
    if (![NSThread isMainThread]) {
        NSLog(@"[KovaHax][UI] not main thread, redispatching");
        dispatch_async(dispatch_get_main_queue(), ^{ [self bootAllowingNoScene:allowNoScene]; });
        return;
    }
    if (![UIApplication sharedApplication]) {
        NSLog(@"[KovaHax][UI] boot: UIApplication unavailable");
        return;
    }

    UIWindowScene *scene = [self activeScene];
    if (@available(iOS 13.0, *)) {
        if (!scene && !allowNoScene) {
            NSLog(@"[KovaHax][UI] no UIWindowScene connected yet — waiting for scene activation");
            return;
        }
    }

    // Phase 1.3: Metal device
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (!device) {
        NSLog(@"[KovaHax][UI] FATAL: Metal unavailable — menu cannot render");
        return;
    }

    CGRect bounds = scene ? scene.coordinateSpace.bounds : [UIScreen mainScreen].bounds;
    CGFloat sscale = (scene ? scene.screen.scale : [UIScreen mainScreen].scale);
    if (sscale <= 0.0) sscale = 1.0;
    if (bounds.size.width <= 0.0 || bounds.size.height <= 0.0) {
        NSLog(@"[KovaHax][UI] screen bounds zero — retrying later");
        return;
    }
    NSLog(@"[KovaHax][UI] boot — screen %.0fx%.0f pt, scale %.1f", bounds.size.width, bounds.size.height, sscale);

    // ------------------- ImGui init (BEFORE Metal view starts drawing) -------------------
    IMGUI_CHECKVERSION();
    ImGui::CreateContext();
    ImGuiIO& io = ImGui::GetIO();
    io.IniFilename = NULL;
    io.LogFilename = NULL;
    io.ConfigFlags |= ImGuiConfigFlags_IsTouchScreen;

    // DisplaySize matches Metal drawable pixel dimensions; KovaTouchCatcher maps
    // UIKit points to DisplaySize dynamically.
    io.DisplaySize = ImVec2((float)(bounds.size.width * sscale), (float)(bounds.size.height * sscale));
    io.DisplayFramebufferScale = ImVec2(1.0f, 1.0f);

    // Rasterize bundled Manrope, Auto Techno, and FontAwesome glyphs at physical pixel scale.
    KovaFonts::BuildAtlas(io, (float)sscale);

    ImGuiStyle& style = ImGui::GetStyle();
    style.ScaleAllSizes((float)sscale);
    io.FontGlobalScale = 1.0f;

    if (!ImGui_ImplMetal_Init(device)) {
        NSLog(@"[KovaHax][UI] FATAL: ImGui_ImplMetal_Init failed");
        ImGui::DestroyContext();
        return;
    }

    NSLog(@"[KovaHax][UI] ImGui initialized (DisplaySize %.0fx%.0f px)",
          io.DisplaySize.x, io.DisplaySize.y);

    // ------------------- Window + scene -------------------
    KovaWindow *w = nil;
    if (scene) {
        if (@available(iOS 13.0, *)) {
            w = [[KovaWindow alloc] initWithWindowScene:scene];
            w.frame = bounds;
            NSLog(@"[KovaHax][UI] window attached to scene");
        }
    }
    if (!w) {
        w = [[KovaWindow alloc] initWithFrame:bounds];
        NSLog(@"[KovaHax][UI] window created frame-only (no scene fallback)");
    }
    w.windowLevel = UIWindowLevelStatusBar + 100;
    w.backgroundColor = [UIColor clearColor];
    w.opaque = NO;
    w.menuActive = NO;  // start closed; user opens via button
    w.userInteractionEnabled = YES;

    KovaOverlayViewController *vc = [KovaOverlayViewController new];
    vc.ownerWindow = w;
    vc.view.frame = bounds;
    vc.view.backgroundColor = [UIColor clearColor];
    vc.view.opaque = NO;
    w.rootViewController = vc;

    // ------------------- UIKit diagnostic banner (Phase 1.1) -------------------
    CGFloat bannerW = fmin((CGFloat)290.0, fmax((CGFloat)140.0, bounds.size.width - (CGFloat)40.0));
    UIView *bannerCard = [[UIView alloc] initWithFrame:CGRectMake(20, 28, bannerW, 50)];
    bannerCard.backgroundColor = [UIColor colorWithRed:0.078 green:0.082 blue:0.098 alpha:0.96];
    bannerCard.layer.cornerRadius = 16.0;
    bannerCard.layer.masksToBounds = YES;
    bannerCard.layer.borderWidth = 1.25;
    bannerCard.layer.borderColor = [UIColor colorWithRed:1.0 green:0.369 blue:0.384 alpha:0.55].CGColor;
    bannerCard.userInteractionEnabled = NO;
    bannerCard.autoresizingMask = UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleBottomMargin;

    UIView *bannerAccent = [[UIView alloc] initWithFrame:CGRectMake(10, 10, 4, 30)];
    bannerAccent.backgroundColor = [UIColor colorWithRed:1.0 green:0.369 blue:0.384 alpha:1.0];
    bannerAccent.layer.cornerRadius = 2.0;
    bannerAccent.layer.masksToBounds = YES;
    bannerAccent.autoresizingMask = UIViewAutoresizingFlexibleHeight | UIViewAutoresizingFlexibleRightMargin;
    [bannerCard addSubview:bannerAccent];

    UILabel *banner = [[UILabel alloc] initWithFrame:CGRectMake(18, 0, bannerW - 26.0, 50)];
    banner.text = @"KovaHax ACTIVE";
    banner.textColor = [UIColor colorWithRed:0.953 green:0.957 blue:0.965 alpha:1.0];
    banner.backgroundColor = [UIColor clearColor];
    banner.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    banner.textAlignment = NSTextAlignmentCenter;
    banner.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [bannerCard addSubview:banner];
    [vc.view addSubview:bannerCard];
    vc.bannerView = bannerCard;

    // ------------------- Corner status pill (Phase 1.2) -------------------
    UILabel *corner = [[UILabel alloc] initWithFrame:CGRectMake(20, fmax((CGFloat)20.0, bounds.size.height - (CGFloat)48.0), 190, 28)];
    corner.text = @"KovaHax v4 running";
    corner.textColor = [UIColor colorWithRed:0.953 green:0.957 blue:0.965 alpha:1.0];
    corner.backgroundColor = [UIColor colorWithRed:0.078 green:0.082 blue:0.098 alpha:0.90];
    corner.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    corner.textAlignment = NSTextAlignmentCenter;
    corner.layer.cornerRadius = 14.0;
    corner.layer.masksToBounds = YES;
    corner.layer.borderWidth = 1.0;
    corner.layer.borderColor = [UIColor colorWithRed:0.157 green:0.169 blue:0.212 alpha:0.92].CGColor;
    corner.userInteractionEnabled = NO;
    corner.autoresizingMask = UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin;

    UIView *cornerDot = [[UIView alloc] initWithFrame:CGRectMake(11, 11, 6, 6)];
    cornerDot.backgroundColor = [UIColor colorWithRed:1.0 green:0.369 blue:0.384 alpha:1.0];
    cornerDot.layer.cornerRadius = 3.0;
    cornerDot.layer.masksToBounds = YES;
    [corner addSubview:cornerDot];

    [vc.view addSubview:corner];
    vc.cornerLabel = corner;

    // ------------------- Floating toggle button (Phase 1.4) -------------------
    CGFloat btnSize = 62.0;
    UIButton *tb = [UIButton buttonWithType:UIButtonTypeCustom];
    tb.frame = CGRectMake(fmax((CGFloat)16.0, bounds.size.width - (CGFloat)(btnSize + 16.0)), 90, btnSize, btnSize);
    tb.layer.cornerRadius = btnSize * 0.5;
    tb.layer.masksToBounds = NO;
    tb.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightHeavy];
    tb.titleLabel.adjustsFontSizeToFitWidth = NO;
    [tb setTitleColor:[UIColor colorWithRed:0.953 green:0.957 blue:0.965 alpha:1.0] forState:UIControlStateNormal];
    [tb setTitle:@"KOVA" forState:UIControlStateNormal];
    [tb addTarget:self action:@selector(toggleMenu) forControlEvents:UIControlEventTouchUpInside];
    tb.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleBottomMargin;

    UIView *innerRing = [[UIView alloc] initWithFrame:CGRectInset(tb.bounds, 4.0, 4.0)];
    innerRing.backgroundColor = [UIColor clearColor];
    innerRing.userInteractionEnabled = NO;
    innerRing.layer.cornerRadius = (btnSize - 8.0) * 0.5;
    innerRing.layer.borderWidth = 1.0;
    innerRing.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [tb addSubview:innerRing];
    self.toggleInnerRing = innerRing;

    [vc.view addSubview:tb];
    // Make it draggable
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    [tb addGestureRecognizer:pan];
    self.toggleBtn = tb;
    vc.toggleButton = tb;
    w.toggleButton = tb;

    // ------------------- Metal view (PAUSED while context initializing) -------------------
    KovaMetalView *mv = [[KovaMetalView alloc] initWithFrame:vc.view.bounds device:device];
    mv.queue = [device newCommandQueue];
    if (!mv.queue) {
        NSLog(@"[KovaHax][UI] FATAL: Metal command queue unavailable");
        ImGui_ImplMetal_Shutdown();
        ImGui::DestroyContext();
        return;
    }
    mv.clearColor = MTLClearColorMake(0, 0, 0, 0);
    mv.colorPixelFormat = MTLPixelFormatBGRA8Unorm;
    mv.depthStencilPixelFormat = MTLPixelFormatInvalid;
    mv.framebufferOnly = YES;
    mv.opaque = NO;
    mv.backgroundColor = [UIColor clearColor];
    mv.layer.opaque = NO;
    mv.contentScaleFactor = sscale;
    mv.preferredFramesPerSecond = 60;
    mv.enableSetNeedsDisplay = NO;
    mv.paused = YES;
    mv.hidden = YES;
    mv.delegate = mv;
    mv.ready = NO;
    mv.uiScale = sscale;
    mv.userInteractionEnabled = NO;  // render only; touches go to KovaTouchCatcher on vc.view
    mv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [vc.view insertSubview:mv belowSubview:tb];

    // Attach touch catcher directly onto vc.view (not under disabled mv) below tb
    // so UIKit delivers touches inside ImGui windows while tb stays on top.
    ImGui_ImplIOS_Init(vc.view);
    [vc.view bringSubviewToFront:tb];

    self.window = w;
    self.vc = vc;
    self.view = mv;

    // Show without stealing keyWindow from the game
    w.hidden = NO;
    mv.ready = YES;
    mv.paused = YES;        // STAY PAUSED until user taps KOVA (avoid Metal conflict w/ Unity)
    mv.hidden = YES;
    self.visible = NO;      // menu closed; banner+button still visible
    [self updateToggleButtonAppearance];
    self.appSuspended = ([UIApplication sharedApplication].applicationState == UIApplicationStateBackground);
    self.booted = YES;
    [self registerLifecycleObservers];

    // Fade banner after 4s and clear strong VC reference on completion
    __weak UIView *weakBanner = bannerCard;
    __weak KovaOverlayViewController *weakVc = vc;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UIView *b = weakBanner;
        if (!b || !b.superview) return;
        [UIView animateWithDuration:0.8 animations:^{ b.alpha = 0.0; }
                         completion:^(BOOL d){
            (void)d;
            [b removeFromSuperview];
            KovaOverlayViewController *strongVc = weakVc;
            if (strongVc && strongVc.bannerView == b) {
                strongVc.bannerView = nil;
            }
        }];
    });

    NSLog(@"[KovaHax][UI] booted — window level %.1f, scene=%@",
          w.windowLevel, scene ? @"YES" : @"NO");
}

- (void)updateToggleButtonAppearance {
    UIButton *tb = self.toggleBtn;
    if (!tb) return;

    BOOL open = self.visible;
    UIColor *bg = open
        ? [UIColor colorWithRed:0.949 green:0.322 blue:0.353 alpha:0.96]
        : [UIColor colorWithRed:0.078 green:0.082 blue:0.098 alpha:0.95];
    UIColor *borderCol = open
        ? [UIColor colorWithRed:1.0 green:0.478 blue:0.494 alpha:0.95]
        : [UIColor colorWithRed:1.0 green:0.369 blue:0.384 alpha:0.55];
    UIColor *ringCol = open
        ? [UIColor colorWithWhite:1.0 alpha:0.32]
        : [UIColor colorWithRed:0.953 green:0.957 blue:0.965 alpha:0.14];
    UIColor *shadowCol = open
        ? [UIColor colorWithRed:1.0 green:0.369 blue:0.384 alpha:1.0]
        : [UIColor blackColor];

    tb.layer.borderWidth = open ? 2.0 : 1.75;
    tb.layer.borderColor = borderCol.CGColor;
    tb.layer.shadowColor = shadowCol.CGColor;
    tb.layer.shadowOpacity = open ? 0.65f : 0.55f;
    tb.layer.shadowRadius = open ? 11.0 : 8.0;
    tb.layer.shadowOffset = open ? CGSizeMake(0, 2) : CGSizeMake(0, 3);
    if (self.toggleInnerRing) {
        self.toggleInnerRing.layer.borderColor = ringCol.CGColor;
    }

    [UIView animateWithDuration:0.18 animations:^{
        tb.backgroundColor = bg;
        tb.transform = open ? CGAffineTransformMakeScale(1.05, 1.05) : CGAffineTransformIdentity;
    }];
}

- (void)syncOverlayState {
    self.window.menuActive = self.visible;
    if (!self.visible) {
        ImGui_ImplIOS_ResetTouches();
    }
    [self updateToggleButtonAppearance];
    // Pause Metal rendering when backgrounded or when menu, ESP, and aimbot are all inactive.
    // Prevents our ImGui Metal encoder fighting CODM's Unity Metal encoder at boot or GPU kills in background.
    BOOL inBg = ([UIApplication sharedApplication].applicationState == UIApplicationStateBackground);
    BOOL needMetal = !self.appSuspended && !inBg && (self.visible || Hacks::state.esp || Hacks::state.aimbot);
    if (self.view) {
        self.view.paused = !needMetal;
        self.view.hidden = !needMetal;
    }
}

- (void)toggleMenu {
    self.visible = !self.visible;
    [self syncOverlayState];
    NSLog(@"[KovaHax][UI] menu %s (metal %s)",
          self.visible ? "OPEN" : "CLOSED",
          (self.view && !self.view.paused) ? "RUN" : "PAUSED");
}

- (void)onPan:(UIPanGestureRecognizer *)g {
    UIView *v = g.view;
    if (!v || !v.superview) return;
    if (g.state == UIGestureRecognizerStateBegan || g.state == UIGestureRecognizerStateChanged) {
        self.vc.toggleMovedByUser = YES;
    }
    CGPoint t = [g translationInView:v.superview];
    CGPoint c = CGPointMake(v.center.x + t.x, v.center.y + t.y);
    CGRect b = v.superview.bounds;
    CGFloat halfW = v.bounds.size.width * 0.5;
    CGFloat halfH = v.bounds.size.height * 0.5;
    UIEdgeInsets safe = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) {
        safe = v.superview.safeAreaInsets;
    }
    CGFloat minX = halfW + safe.left;
    CGFloat maxX = fmax(minX, b.size.width - halfW - safe.right);
    CGFloat minY = halfH + safe.top;
    CGFloat maxY = fmax(minY, b.size.height - halfH - safe.bottom);
    c.x = fmin(fmax(c.x, minX), maxX);
    c.y = fmin(fmax(c.y, minY), maxY);
    v.center = c;
    [g setTranslation:CGPointMake(0, 0) inView:v.superview];
}

- (void)show { self.visible = YES; [self syncOverlayState]; }
- (void)hide { self.visible = NO;  [self syncOverlayState]; }
- (void)toggle { if (self.visible) [self hide]; else [self show]; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { (void)g; (void)other; return YES; }

@end

#pragma mark - KovaMetalView

@implementation KovaMetalView

- (void)drawInMTKView:(MTKView *)view {
    @autoreleasepool {
        if (!self.ready || !self.queue || view.paused) return;
        if ([UIApplication sharedApplication].applicationState == UIApplicationStateBackground) return;
        if (!ImGui::GetCurrentContext()) return;
        if (view.bounds.size.width <= 0.0 || view.bounds.size.height <= 0.0 ||
            view.drawableSize.width <= 0.0 || view.drawableSize.height <= 0.0) return;

        MTLRenderPassDescriptor *rpd = view.currentRenderPassDescriptor;
        if (!rpd || !rpd.colorAttachments[0]) return;
        id<MTLTexture> colorTex = rpd.colorAttachments[0].texture;
        if (!colorTex || colorTex.width == 0 || colorTex.height == 0 ||
            colorTex.pixelFormat == MTLPixelFormatInvalid) return;

        // Keep ImGui DisplaySize synced to the exact Metal attachment dimensions so
        // MTLViewport and MTLScissorRect never exceed the render target on rotation/launch.
        ImGuiIO &io = ImGui::GetIO();
        io.DisplaySize = ImVec2((float)colorTex.width, (float)colorTex.height);
        io.DisplayFramebufferScale = ImVec2(1.0f, 1.0f);

        ImGui_ImplMetal_NewFrame(rpd);
        ImGui_ImplIOS_NewFrame();
        ImGui::NewFrame();

        // 120-frame (~2s) "KovaHax LOADED" banner (drawn into the foreground draw list so
        // it shows over everything). Independent proof that Metal + ImGui works.
        if (self.frameCount < 120) {
            self.frameCount++;
            ImDrawList *dl = ImGui::GetForegroundDrawList();
            float s = (float)(self.uiScale > 0.0 ? self.uiScale : 1.0);
            const char *msg = "KovaHax LOADED";
            ImFont *hudFont = KovaFonts::SafeSemiBold();
            ImVec2 ts = KovaFonts::MeasureText(hudFont, msg);
            float padX = 24.0f * s;
            float padY = 14.0f * s;
            float dotGap = 12.0f * s;
            float cx = io.DisplaySize.x * 0.5f;
            float cy = io.DisplaySize.y * 0.5f;
            float boxW = ts.x + padX * 2.0f + dotGap;
            float boxH = ts.y + padY * 2.0f;
            ImVec2 pMin(cx - boxW * 0.5f, cy - boxH * 0.5f);
            ImVec2 pMax(cx + boxW * 0.5f, cy + boxH * 0.5f);

            dl->AddRectFilled(pMin, pMax, IM_COL32(20, 21, 25, 246), 14.0f * s, ImDrawFlags_RoundCornersAll);
            dl->AddRect(pMin, pMax, IM_COL32(255, 87, 90, 166), 14.0f * s, ImDrawFlags_RoundCornersAll, 1.5f * s);
            dl->AddCircleFilled(ImVec2(pMin.x + padX * 0.75f, cy), 6.0f * s, IM_COL32(255, 87, 90, 56), 16);
            dl->AddCircleFilled(ImVec2(pMin.x + padX * 0.75f, cy), 4.0f * s, IM_COL32(255, 118, 121, 255), 16);
            KovaFonts::DrawText(dl, hudFont, ImVec2(pMin.x + padX * 0.75f + dotGap, cy - ts.y * 0.5f),
                                IM_COL32(243, 244, 246, 255), msg);
        }

        // Phase 2 + 3: ESP + aimbot FOV draw into background draw list, EVERY frame
        // (regardless of menu visibility — game features run while menu is closed).
        Unity::Init();  // idempotent; retries until codm image maps
        ImDrawList *bg = ImGui::GetBackgroundDrawList();
        ESP::Draw(bg, io.DisplaySize.x, io.DisplaySize.y);
        Aimbot::Tick(bg, io.DisplaySize.x, io.DisplaySize.y);

        if ([KovaOverlay shared].visible) {
            SimpleMenu::Draw();
        }

        ImGui::Render();

        id<CAMetalDrawable> drawable = view.currentDrawable;
        if (!drawable) return;
        id<MTLCommandBuffer> cb = [self.queue commandBuffer];
        if (!cb) return;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rpd];
        if (!enc) return;

        ImDrawData *drawData = ImGui::GetDrawData();
        if (drawData && drawData->Valid && drawData->CmdListsCount > 0) {
            ImGui_ImplMetal_RenderDrawData(drawData, cb, enc);
        }

        [enc endEncoding];
        [cb presentDrawable:drawable];
        [cb commit];
    }
}

- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {
    (void)view;
    if (!ImGui::GetCurrentContext()) return;
    if (size.width <= 0 || size.height <= 0) return;
    ImGuiIO& io = ImGui::GetIO();
    io.DisplaySize = ImVec2((float)size.width, (float)size.height);
}

@end
