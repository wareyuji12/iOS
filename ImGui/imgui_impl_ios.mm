#define IMGUI_DEFINE_MATH_OPERATORS
#import "imgui_impl_ios.h"
#import "imgui_internal.h"
#import <QuartzCore/QuartzCore.h>

static CFTimeInterval g_lastTime = 0;
static __weak UIView* g_view = nil;
static ImVec2 g_touchPos = ImVec2(-FLT_MAX, -FLT_MAX);
static bool g_touchDown = false;
static bool g_wasDown = false;

@interface KovaTouchCatcher : UIView
@property (nonatomic, assign) CGFloat screenScale;
@end

@implementation KovaTouchCatcher

- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)e {
    // Only grab touches ImGui wants: the menu rect reported by ImGui this frame.
    ImGuiIO& io = ImGui::GetIO();
    ImGuiContext* ctx = ImGui::GetCurrentContext();
    if (!ctx) return NO;
    ImVec2 scaled = ImVec2(p.x * self.screenScale, p.y * self.screenScale);
    for (ImGuiWindow* w : ctx->Windows) {
        if (!w->WasActive || w->Hidden) continue;
        ImRect r(w->Pos, w->Pos + w->Size);
        if (r.Contains(scaled)) return YES;
    }
    (void)io;
    return NO;
}

- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    UITouch* t = [touches anyObject];
    CGPoint p = [t locationInView:self];
    g_touchPos = ImVec2(p.x * self.screenScale, p.y * self.screenScale);
    g_touchDown = true;
}
- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    UITouch* t = [touches anyObject];
    CGPoint p = [t locationInView:self];
    g_touchPos = ImVec2(p.x * self.screenScale, p.y * self.screenScale);
}
- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event { g_touchDown = false; }
- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event { g_touchDown = false; }
@end

bool ImGui_ImplIOS_Init(UIView* view) {
    g_view = view;
    g_lastTime = CACurrentMediaTime();
    ImGuiIO& io = ImGui::GetIO();
    io.BackendPlatformName = "imgui_impl_ios";

    KovaTouchCatcher *c = [[KovaTouchCatcher alloc] initWithFrame:view.bounds];
    c.backgroundColor = [UIColor clearColor];
    c.userInteractionEnabled = YES;
    c.multipleTouchEnabled = YES;
    c.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    c.screenScale = [UIScreen mainScreen].scale;
    [view addSubview:c];
    return true;
}

void ImGui_ImplIOS_Shutdown() { g_view = nil; }

void ImGui_ImplIOS_NewFrame() {
    ImGuiIO& io = ImGui::GetIO();
    CFTimeInterval now = CACurrentMediaTime();
    io.DeltaTime = (float)(now - g_lastTime);
    if (io.DeltaTime <= 0 || io.DeltaTime > 1.f) io.DeltaTime = 1.f / 60.f;
    g_lastTime = now;
    io.MousePos = g_touchPos;
    io.MouseDown[0] = g_touchDown;
}
