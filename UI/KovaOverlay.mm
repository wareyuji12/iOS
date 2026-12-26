#import "KovaOverlay.h"
#import <MetalKit/MetalKit.h>
#import <QuartzCore/QuartzCore.h>
#import "../ImGui/imgui.h"
#import "../ImGui/imgui_impl_metal.h"
#import "../ImGui/imgui_impl_ios.h"
#import "VideoReferenceUI.h"
#import "NTIUiBridge_iOS.h"

// Pass-through window: touches outside the menu bounds fall through to the game.
@interface KovaWindow : UIWindow
@property (nonatomic, assign) CGRect menuBounds;
@property (nonatomic, assign) BOOL menuActive;
@end

@implementation KovaWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.menuActive) return nil;
    if (CGRectContainsPoint(self.menuBounds, point)) {
        return [super hitTest:point withEvent:event];
    }
    return nil;
}
@end

@interface KovaMetalView : MTKView <MTKViewDelegate>
@property (nonatomic, strong) id<MTLCommandQueue> queue;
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

- (void)boot {
    if (self.booted) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self boot]; });
        return;
    }

    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (!device) {
        NSLog(@"[KovaHax] Metal unavailable, cannot render menu");
        return;
    }

    CGRect bounds = [UIScreen mainScreen].bounds;

    // 1. ImGui FIRST — context must exist before any renderer touches it.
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

    // 2. Window + VC
    KovaWindow *w = [[KovaWindow alloc] initWithFrame:bounds];
    w.windowLevel = UIWindowLevelAlert + 10;
    w.backgroundColor = [UIColor clearColor];
    w.opaque = NO;
    w.menuActive = YES;
    w.menuBounds = bounds;

    UIViewController *vc = [UIViewController new];
    vc.view.backgroundColor = [UIColor clearColor];
    w.rootViewController = vc;

    // 3. Metal view — create PAUSED to avoid any pre-init draw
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
    mv.paused = YES;  // hold draws
    mv.delegate = mv;
    [vc.view addSubview:mv];

    // 4. iOS touch backend needs the view
    ImGui_ImplIOS_Init(mv);

    self.window = w;
    self.vc = vc;
    self.view = mv;

    // 5. Now show window and start drawing
    [w makeKeyAndVisible];
    mv.paused = NO;
    self.visible = YES;
    self.booted = YES;

    // Toggle: 3-finger tap anywhere on window
    UITapGestureRecognizer *tg = [[UITapGestureRecognizer alloc]
        initWithTarget:self action:@selector(toggle)];
    tg.numberOfTouchesRequired = 3;
    tg.delegate = self;
    tg.cancelsTouchesInView = NO;
    [mv addGestureRecognizer:tg];

    NSLog(@"[KovaHax] Overlay booted. 3-finger tap toggles menu.");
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
    // Keep window alive (hidden logic driven by passthrough + draw skip)
}

- (void)toggle {
    if (self.visible) [self hide]; else [self show];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return YES; }

@end

#pragma mark - KovaMetalView

@implementation KovaMetalView

- (void)drawInMTKView:(MTKView *)view {
    KovaOverlay *o = [KovaOverlay shared];
    if (!o.visible) return;

    MTLRenderPassDescriptor *rpd = view.currentRenderPassDescriptor;
    if (!rpd) return;
    id<CAMetalDrawable> drawable = view.currentDrawable;
    if (!drawable) return;

    id<MTLCommandBuffer> cb = [self.queue commandBuffer];
    id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rpd];

    ImGui_ImplMetal_NewFrame(rpd);
    ImGui_ImplIOS_NewFrame();
    ImGui::NewFrame();
    NTIUiBridge::Render();
    ImGui::Render();
    ImGui_ImplMetal_RenderDrawData(ImGui::GetDrawData(), cb, enc);

    [enc endEncoding];
    [cb presentDrawable:drawable];
    [cb commit];
}

- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {
    ImGuiIO& io = ImGui::GetIO();
    io.DisplaySize = ImVec2(size.width, size.height);
}

@end
