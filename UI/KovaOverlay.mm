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
#import "../Game/Unity.h"
#import "../Game/ESP.h"
#import "../Game/Aimbot.h"

#ifndef KOVA_USE_REFERENCE_UI
#define KOVA_USE_REFERENCE_UI 0
#endif

#if KOVA_USE_REFERENCE_UI
  #import "VideoReferenceUI.h"
  #import "NTIUiBridge_iOS.h"
#endif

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
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    // Always let the toggle button receive touches
    if (self.toggleButton) {
        UIView *btnHit = [self.toggleButton hitTest:[self convertPoint:point toView:self.toggleButton] withEvent:event];
        if (btnHit) return btnHit;
    }
    if (!self.menuActive) return nil;  // menu closed → passthrough
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self || hit == self.rootViewController.view) return nil;
    return hit;
}
@end

// ---------------------------------------------------------------------------
// KovaMetalView: our ImGui renderer. Guards every draw against missing
// context / rpd / drawable. Draws a 60-frame "KovaHax LOADED" banner to
// verify the render pipeline worked at least once.
// ---------------------------------------------------------------------------
@interface KovaMetalView : MTKView <MTKViewDelegate>
@property (nonatomic, strong) id<MTLCommandQueue> queue;
@property (nonatomic, assign) BOOL ready;
@property (nonatomic, assign) int  frameCount;
@end

// ---------------------------------------------------------------------------
// KovaOverlay: owns the window + VC + Metal view + UIKit banner.
// ---------------------------------------------------------------------------
@interface KovaOverlay () <UIGestureRecognizerDelegate>
@property (nonatomic, strong) KovaWindow *window;
@property (nonatomic, strong) UIViewController *vc;
@property (nonatomic, strong) KovaMetalView *view;
@property (nonatomic, strong) UIButton *toggle;
@property (nonatomic, assign) BOOL booted;
@property (nonatomic, assign) BOOL visible;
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

- (void)boot {
    if (self.booted) { NSLog(@"[KovaHax][UI] already booted"); return; }
    if (![NSThread isMainThread]) {
        NSLog(@"[KovaHax][UI] not main thread, redispatching");
        dispatch_async(dispatch_get_main_queue(), ^{ [self boot]; });
        return;
    }
    if (![UIApplication sharedApplication]) {
        NSLog(@"[KovaHax][UI] boot: UIApplication unavailable");
        return;
    }

    // Phase 1.3: Metal device
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (!device) {
        NSLog(@"[KovaHax][UI] FATAL: Metal unavailable — menu cannot render");
        return;
    }

    CGRect bounds = [UIScreen mainScreen].bounds;
    CGFloat sscale = [UIScreen mainScreen].scale;
    NSLog(@"[KovaHax][UI] boot — screen %.0fx%.0f pt, scale %.1f", bounds.size.width, bounds.size.height, sscale);

    // ------------------- ImGui init (BEFORE Metal view starts drawing) -------------------
    IMGUI_CHECKVERSION();
    ImGui::CreateContext();
    ImGuiIO& io = ImGui::GetIO();
    io.IniFilename = NULL;
    io.LogFilename = NULL;
    io.ConfigFlags |= ImGuiConfigFlags_IsTouchScreen;

    // DisplaySize MUST match touch coordinate space. Metal drawable is in pixels;
    // iOS touches are in points. We render in pixels and scale touches up in
    // imgui_impl_ios.mm.
    io.DisplaySize = ImVec2(bounds.size.width * sscale, bounds.size.height * sscale);
    io.DisplayFramebufferScale = ImVec2(1.f, 1.f);

    // Default font is fine for Phase 1
    io.Fonts->AddFontDefault();
    io.Fonts->Build();

    // Set reasonable style scale for Retina
    ImGuiStyle& style = ImGui::GetStyle();
    style.ScaleAllSizes(sscale);
    io.FontGlobalScale = sscale;

    ImGui_ImplMetal_Init(device);

#if KOVA_USE_REFERENCE_UI
    NTIUiBridge::InitFonts(io);
#endif

    NSLog(@"[KovaHax][UI] ImGui initialized (DisplaySize %.0fx%.0f px)",
          io.DisplaySize.x, io.DisplaySize.y);

    // ------------------- Window + scene -------------------
    UIWindowScene *scene = [self activeScene];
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
        NSLog(@"[KovaHax][UI] window created frame-only (no scene)");
    }
    w.windowLevel = UIWindowLevelStatusBar + 100;
    w.backgroundColor = [UIColor clearColor];
    w.opaque = NO;
    w.menuActive = NO;  // start closed; user opens via button
    w.userInteractionEnabled = YES;

    UIViewController *vc = [UIViewController new];
    vc.view.backgroundColor = [UIColor clearColor];
    vc.view.opaque = NO;
    w.rootViewController = vc;

    // ------------------- UIKit diagnostic banner (Phase 1.1) -------------------
    UILabel *banner = [[UILabel alloc] initWithFrame:CGRectMake(20, 80, 420, 60)];
    banner.text = @"KovaHax ACTIVE";
    banner.textColor = [UIColor whiteColor];
    banner.backgroundColor = [UIColor colorWithRed:0.71 green:0.07 blue:0.15 alpha:0.95];
    banner.font = [UIFont boldSystemFontOfSize:26];
    banner.textAlignment = NSTextAlignmentCenter;
    banner.layer.cornerRadius = 10;
    banner.layer.masksToBounds = YES;
    [vc.view addSubview:banner];

    UILabel *corner = [[UILabel alloc] initWithFrame:CGRectMake(20, bounds.size.height - 60, 300, 36)];
    corner.text = @"KovaHax v4 running";
    corner.textColor = [UIColor whiteColor];
    corner.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.6];
    corner.font = [UIFont systemFontOfSize:13];
    corner.textAlignment = NSTextAlignmentCenter;
    corner.layer.cornerRadius = 6;
    corner.layer.masksToBounds = YES;
    [vc.view addSubview:corner];

    // ------------------- Floating toggle button (Phase 1.4) -------------------
    UIButton *tb = [UIButton buttonWithType:UIButtonTypeCustom];
    tb.frame = CGRectMake(bounds.size.width - 86, 90, 70, 70);
    tb.backgroundColor = [UIColor colorWithRed:0.71 green:0.07 blue:0.15 alpha:0.9];
    tb.layer.cornerRadius = 35;
    tb.layer.borderColor = [UIColor whiteColor].CGColor;
    tb.layer.borderWidth = 2.0;
    tb.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [tb setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [tb setTitle:@"KOVA" forState:UIControlStateNormal];
    [tb addTarget:self action:@selector(toggleMenu) forControlEvents:UIControlEventTouchUpInside];
    [vc.view addSubview:tb];
    // Make it draggable
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    [tb addGestureRecognizer:pan];
    self.toggle = tb;
    w.toggleButton = tb;

    // ------------------- Metal view (PAUSED while context initializing) -------------------
    KovaMetalView *mv = [[KovaMetalView alloc] initWithFrame:bounds device:device];
    mv.queue = [device newCommandQueue];
    mv.clearColor = MTLClearColorMake(0, 0, 0, 0);
    mv.colorPixelFormat = MTLPixelFormatBGRA8Unorm;
    mv.framebufferOnly = NO;
    mv.opaque = NO;
    mv.backgroundColor = [UIColor clearColor];
    mv.layer.opaque = NO;
    mv.preferredFramesPerSecond = 60;
    mv.enableSetNeedsDisplay = NO;
    mv.paused = YES;
    mv.delegate = mv;
    mv.ready = NO;
    mv.userInteractionEnabled = NO;  // don't intercept touches; toggle button is on VC view
    [vc.view insertSubview:mv belowSubview:tb];

    ImGui_ImplIOS_Init(mv);

    self.window = w;
    self.vc = vc;
    self.view = mv;

    // Show
    [w makeKeyAndVisible];
    mv.ready = YES;
    mv.paused = NO;
    self.visible = NO;      // menu closed; banner+button still visible
    self.booted = YES;

    // Fade banner after 4s
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.8 animations:^{ banner.alpha = 0.0; }
                         completion:^(BOOL d){ [banner removeFromSuperview]; }];
    });

    NSLog(@"[KovaHax][UI] booted — window level %.1f, scene=%@",
          w.windowLevel, scene ? @"YES" : @"NO");
}

- (void)toggleMenu {
    self.visible = !self.visible;
    self.window.menuActive = self.visible;
    NSLog(@"[KovaHax][UI] menu %s", self.visible ? "OPEN" : "CLOSED");
}

- (void)onPan:(UIPanGestureRecognizer *)g {
    UIView *v = g.view;
    CGPoint t = [g translationInView:v.superview];
    v.center = CGPointMake(v.center.x + t.x, v.center.y + t.y);
    [g setTranslation:CGPointZero inView:v.superview];
}

- (void)show { self.visible = YES; self.window.menuActive = YES; }
- (void)hide { self.visible = NO;  self.window.menuActive = NO; }
- (void)toggle { if (self.visible) [self hide]; else [self show]; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return YES; }

@end

#pragma mark - KovaMetalView

@implementation KovaMetalView

- (void)drawInMTKView:(MTKView *)view {
    if (!self.ready) return;
    if (!ImGui::GetCurrentContext()) return;

    MTLRenderPassDescriptor *rpd = view.currentRenderPassDescriptor;
    if (!rpd) return;
    id<CAMetalDrawable> drawable = view.currentDrawable;
    if (!drawable) return;

    id<MTLCommandBuffer> cb = [self.queue commandBuffer];
    id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rpd];

    ImGui_ImplMetal_NewFrame(rpd);
    ImGui_ImplIOS_NewFrame();
    ImGui::NewFrame();

    // 60-frame "KovaHax LOADED" banner (drawn into the foreground draw list so
    // it shows over everything). Independent proof that Metal + ImGui works.
    self.frameCount++;
    if (self.frameCount < 60) {
        ImDrawList *dl = ImGui::GetForegroundDrawList();
        ImGuiIO &io = ImGui::GetIO();
        float cx = io.DisplaySize.x * 0.5f;
        float cy = io.DisplaySize.y * 0.5f;
        dl->AddRectFilled(ImVec2(cx - 240, cy - 60), ImVec2(cx + 240, cy + 60),
                          IM_COL32(181, 18, 39, 230), 12.0f);
        dl->AddText(ImVec2(cx - 110, cy - 10), IM_COL32(255, 255, 255, 255),
                    "KovaHax LOADED");
    }

    // Phase 2 + 3: ESP + aimbot FOV draw into background draw list, EVERY frame
    // (regardless of menu visibility — game features run while menu is closed).
    Unity::Init();  // idempotent; retries until codm image maps
    ImDrawList *bg = ImGui::GetBackgroundDrawList();
    ImGuiIO &io2 = ImGui::GetIO();
    ESP::Draw(bg, io2.DisplaySize.x, io2.DisplaySize.y);
    Aimbot::Tick(bg, io2.DisplaySize.x, io2.DisplaySize.y);

    if ([KovaOverlay shared].visible) {
#if KOVA_USE_REFERENCE_UI
        NTIUiBridge::Render();
#else
        SimpleMenu::Draw();
#endif
    }

    ImGui::Render();
    ImGui_ImplMetal_RenderDrawData(ImGui::GetDrawData(), cb, enc);

    [enc endEncoding];
    [cb presentDrawable:drawable];
    [cb commit];
}

- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {
    if (!ImGui::GetCurrentContext()) return;
    ImGuiIO& io = ImGui::GetIO();
    io.DisplaySize = ImVec2(size.width, size.height);
}

@end
