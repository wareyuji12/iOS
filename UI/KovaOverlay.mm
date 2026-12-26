#import "KovaOverlay.h"
#import <MetalKit/MetalKit.h>
#import <QuartzCore/QuartzCore.h>
#import "../ImGui/imgui.h"
#import "../ImGui/imgui_impl_metal.h"
#import "../ImGui/imgui_impl_ios.h"
#import "VideoReferenceUI.h"
#import "NTIUiBridge_iOS.h"

// Pass-through window: touches outside menu bounds fall through to the game.
@interface KovaWindow : UIWindow
@property (nonatomic, assign) BOOL menuActive;
@end
@implementation KovaWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.menuActive) return nil;
    // Let ImGui decide — if the touch catcher hitTest says YES, take it; else passthrough
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self || hit == self.rootViewController.view) return nil;
    return hit;
}
@end

@interface KovaMetalView : MTKView <MTKViewDelegate>
@property (nonatomic, strong) id<MTLCommandQueue> queue;
@property (nonatomic, assign) BOOL ready;
@property (nonatomic, assign) int frameCount;
@end

@interface KovaOverlay () <UIGestureRecognizerDelegate>
@property (nonatomic, strong) KovaWindow *window;
@property (nonatomic, strong) UIViewController *vc;
@property (nonatomic, strong) KovaMetalView *view;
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

// Find a foreground-active UIWindowScene (iOS 13+ scene apps like CODM)
- (UIWindowScene *)activeScene {
    if (@available(iOS 13.0, *)) {
        for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]] &&
                s.activationState == UISceneActivationStateForegroundActive) {
                return (UIWindowScene*)s;
            }
        }
        // fallback: any foreground scene
        for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]]) return (UIWindowScene*)s;
        }
    }
    return nil;
}

- (void)boot {
    if (self.booted) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self boot]; });
        return;
    }
    if (![UIApplication sharedApplication]) {
        NSLog(@"[KovaHax] UIApplication not ready, retry later");
        return;
    }

    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (!device) {
        NSLog(@"[KovaHax] Metal unavailable");
        return;
    }

    CGRect bounds = [UIScreen mainScreen].bounds;
    NSLog(@"[KovaHax] boot start — screen %gx%g scale %g",
          bounds.size.width, bounds.size.height, [UIScreen mainScreen].scale);

    // 1. ImGui FIRST
    IMGUI_CHECKVERSION();
    ImGui::CreateContext();
    ImGuiIO& io = ImGui::GetIO();
    io.IniFilename = NULL;
    io.LogFilename = NULL;
    io.ConfigFlags |= ImGuiConfigFlags_IsTouchScreen;
    const float scale = [UIScreen mainScreen].scale;
    io.DisplayFramebufferScale = ImVec2(scale, scale);
    io.DisplaySize = ImVec2(bounds.size.width * scale, bounds.size.height * scale);

    NTIUiBridge::InitFonts(io);
    ImGui_ImplMetal_Init(device);

    // 2. Window — attach to UIWindowScene when available
    UIWindowScene *scene = [self activeScene];
    KovaWindow *w;
    if (scene) {
        if (@available(iOS 13.0, *)) {
            w = [[KovaWindow alloc] initWithWindowScene:scene];
            w.frame = bounds;
            NSLog(@"[KovaHax] Window attached to scene %@", scene);
        }
    }
    if (!w) {
        w = [[KovaWindow alloc] initWithFrame:bounds];
        NSLog(@"[KovaHax] Window created frame-only (no scene)");
    }
    w.windowLevel = UIWindowLevelStatusBar + 100;
    w.backgroundColor = [UIColor clearColor];
    w.opaque = NO;
    w.menuActive = YES;
    w.userInteractionEnabled = YES;

    UIViewController *vc = [UIViewController new];
    vc.view.backgroundColor = [UIColor clearColor];
    vc.view.opaque = NO;
    w.rootViewController = vc;

    // 3. Metal view — paused initially, resume after setup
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
    [vc.view addSubview:mv];

    ImGui_ImplIOS_Init(mv);

    self.window = w;
    self.vc = vc;
    self.view = mv;

    // FAILPROOF: Add a pure UIKit UILabel. If it shows, window works.
    // Doesn't depend on Metal/ImGui at all.
    UILabel *tag = [[UILabel alloc] initWithFrame:CGRectMake(20, 60, 400, 80)];
    tag.text = @"KovaHax ACTIVE";
    tag.textColor = [UIColor whiteColor];
    tag.backgroundColor = [UIColor colorWithRed:0.71 green:0.07 blue:0.15 alpha:0.95];
    tag.font = [UIFont boldSystemFontOfSize:28];
    tag.textAlignment = NSTextAlignmentCenter;
    tag.layer.cornerRadius = 12;
    tag.layer.masksToBounds = YES;
    tag.tag = 7777;
    [vc.view addSubview:tag];

    // Second corner tag that stays always visible
    UILabel *corner = [[UILabel alloc] initWithFrame:CGRectMake(20, bounds.size.height - 60, 300, 40)];
    corner.text = @"KovaHax v3 running";
    corner.textColor = [UIColor whiteColor];
    corner.backgroundColor = [UIColor colorWithRed:0.0 green:0.0 blue:0.0 alpha:0.6];
    corner.font = [UIFont systemFontOfSize:14];
    corner.textAlignment = NSTextAlignmentCenter;
    corner.layer.cornerRadius = 6;
    corner.layer.masksToBounds = YES;
    [vc.view addSubview:corner];

    [w makeKeyAndVisible];
    mv.ready = YES;
    mv.paused = NO;
    self.visible = YES;
    self.booted = YES;

    // Fade big tag after 3 seconds, keep corner
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.8 animations:^{ tag.alpha = 0.0; }
                         completion:^(BOOL done){ [tag removeFromSuperview]; }];
    });

    // 3-finger tap toggles
    UITapGestureRecognizer *tg = [[UITapGestureRecognizer alloc]
        initWithTarget:self action:@selector(toggle)];
    tg.numberOfTouchesRequired = 3;
    tg.delegate = self;
    tg.cancelsTouchesInView = NO;
    [mv addGestureRecognizer:tg];

    NSLog(@"[KovaHax] Booted. Window level %f. 3-finger tap toggles.", w.windowLevel);
}

- (void)show {
    self.visible = YES;
    if (self.window) {
        self.window.menuActive = YES;
        self.window.hidden = NO;
    }
}
- (void)hide {
    self.visible = NO;
    if (self.window) self.window.menuActive = NO;
}
- (void)toggle { if (self.visible) [self hide]; else [self show]; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return YES; }

@end

#pragma mark - KovaMetalView

@implementation KovaMetalView

- (void)drawInMTKView:(MTKView *)view {
    if (!self.ready) return;
    KovaOverlay *o = [KovaOverlay shared];
    if (!o.visible) return;
    if (!ImGui::GetCurrentContext()) return;  // safety

    MTLRenderPassDescriptor *rpd = view.currentRenderPassDescriptor;
    if (!rpd) return;
    id<CAMetalDrawable> drawable = view.currentDrawable;
    if (!drawable) return;

    id<MTLCommandBuffer> cb = [self.queue commandBuffer];
    id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rpd];

    ImGui_ImplMetal_NewFrame(rpd);
    ImGui_ImplIOS_NewFrame();
    ImGui::NewFrame();

    // DEBUG: first few frames, draw a visible marker so we see something even if the main
    // UI has a problem. Removes itself after first second.
    self.frameCount++;
    if (self.frameCount < 60) {
        ImDrawList *dl = ImGui::GetForegroundDrawList();
        ImGuiIO &io = ImGui::GetIO();
        float cx = io.DisplaySize.x * 0.5f;
        float cy = io.DisplaySize.y * 0.5f;
        dl->AddRectFilled(ImVec2(cx - 200, cy - 60), ImVec2(cx + 200, cy + 60),
                          IM_COL32(181, 18, 39, 220), 8.0f);
        dl->AddText(ImVec2(cx - 90, cy - 10), IM_COL32(255, 255, 255, 255),
                    "KovaHax LOADED");
    }

    NTIUiBridge::Render();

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
