#import "KovaOverlay.h"
#import "../ImGui/imgui.h"
#import "../ImGui/imgui_impl_metal.h"
#import "../ImGui/imgui_impl_ios.h"
#import "VideoReferenceUI.h"
#import "NTIUiBridge_iOS.h"

@interface KovaOverlayViewController : UIViewController
@property (nonatomic, strong) MTKView *metalView;
@property (nonatomic, strong) id<MTLDevice> device;
@property (nonatomic, strong) id<MTLCommandQueue> queue;
@end

@interface KovaOverlay () <MTKViewDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) KovaOverlayViewController *vc;
@end

@implementation KovaOverlay

+ (instancetype)shared {
    static KovaOverlay *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [KovaOverlay new]; });
    return s;
}

- (void)attachToKeyWindow {
    if (self.window) return;
    UIScreen *screen = [UIScreen mainScreen];

    self.window = [[UIWindow alloc] initWithFrame:screen.bounds];
    self.window.windowLevel = UIWindowLevelAlert + 10;
    self.window.backgroundColor = [UIColor clearColor];
    self.window.hidden = NO;
    self.window.userInteractionEnabled = YES;

    self.vc = [KovaOverlayViewController new];
    self.window.rootViewController = self.vc;

    // ImGui setup
    IMGUI_CHECKVERSION();
    ImGui::CreateContext();
    ImGuiIO& io = ImGui::GetIO();
    io.IniFilename = NULL;
    io.LogFilename = NULL;
    io.DisplaySize = ImVec2(screen.bounds.size.width * screen.scale,
                            screen.bounds.size.height * screen.scale);
    io.DisplayFramebufferScale = ImVec2(screen.scale, screen.scale);

    NTIUiBridge::InitFonts(io);
    ImGui_ImplMetal_Init(self.vc.device);
    ImGui_ImplIOS_Init(self.vc.view);

    [self.window makeKeyAndVisible];
    self.visible = YES;

    // 3-finger tap toggles overlay
    UITapGestureRecognizer *tg = [[UITapGestureRecognizer alloc]
        initWithTarget:self action:@selector(toggle)];
    tg.numberOfTouchesRequired = 3;
    tg.delegate = self;
    [self.vc.view addGestureRecognizer:tg];
}

- (void)show { self.visible = YES; self.window.hidden = NO; }
- (void)hide { self.visible = NO;  self.window.hidden = YES; }
- (void)toggle { if (self.visible) [self hide]; else [self show]; }

// Allow the game to still receive touches when the menu is hidden
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return YES; }

@end

#pragma mark - KovaOverlayViewController

@implementation KovaOverlayViewController

- (void)loadView {
    self.device = MTLCreateSystemDefaultDevice();
    self.queue = [self.device newCommandQueue];
    self.metalView = [[MTKView alloc] initWithFrame:CGRectZero device:self.device];
    self.metalView.delegate = (id<MTKViewDelegate>)self;
    self.metalView.clearColor = MTLClearColorMake(0, 0, 0, 0);  // transparent
    self.metalView.colorPixelFormat = MTLPixelFormatBGRA8Unorm;
    self.metalView.framebufferOnly = NO;
    self.metalView.opaque = NO;
    self.metalView.layer.opaque = NO;
    self.metalView.backgroundColor = [UIColor clearColor];
    self.metalView.preferredFramesPerSecond = 120;
    self.view = self.metalView;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
}

// MTKViewDelegate — drawn every frame
- (void)drawInMTKView:(MTKView *)view {
    if (![KovaOverlay shared].visible) return;

    id<MTLRenderPassDescriptor> rpd = (id<MTLRenderPassDescriptor>)view.currentRenderPassDescriptor;
    if (!rpd) return;

    id<MTLCommandBuffer> cb = [self.queue commandBuffer];
    id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:(MTLRenderPassDescriptor*)rpd];

    ImGui_ImplMetal_NewFrame((MTLRenderPassDescriptor*)rpd);
    ImGui_ImplIOS_NewFrame();
    ImGui::NewFrame();

    NTIUiBridge::Render();

    ImGui::Render();
    ImGui_ImplMetal_RenderDrawData(ImGui::GetDrawData(), cb, enc);

    [enc endEncoding];
    [cb presentDrawable:view.currentDrawable];
    [cb commit];
}

- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {
    ImGuiIO& io = ImGui::GetIO();
    io.DisplaySize = ImVec2(size.width, size.height);
}

@end
