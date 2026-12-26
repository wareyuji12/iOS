// Minimal ImGui iOS input backend — touch -> mouse mapping.
#import "imgui_impl_ios.h"

static CFTimeInterval g_lastTime = 0;
static __weak UIView* g_view = nil;
static ImVec2 g_touchPos = ImVec2(-FLT_MAX, -FLT_MAX);
static bool g_touchDown = false;

@interface KovaTouchCatcher : UIView @end
@implementation KovaTouchCatcher
- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    UITouch* t = [touches anyObject];
    CGPoint p = [t locationInView:self];
    g_touchPos = ImVec2(p.x * self.contentScaleFactor, p.y * self.contentScaleFactor);
    g_touchDown = true;
}
- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    UITouch* t = [touches anyObject];
    CGPoint p = [t locationInView:self];
    g_touchPos = ImVec2(p.x * self.contentScaleFactor, p.y * self.contentScaleFactor);
}
- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    g_touchDown = false;
}
- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    g_touchDown = false;
}
@end

bool ImGui_ImplIOS_Init(UIView* view) {
    g_view = view;
    g_lastTime = CACurrentMediaTime();
    ImGuiIO& io = ImGui::GetIO();
    io.BackendPlatformName = "imgui_impl_ios";
    io.BackendFlags |= ImGuiBackendFlags_HasMouseCursors;

    // Add an invisible overlay for touch capture
    KovaTouchCatcher* catcher = [[KovaTouchCatcher alloc] initWithFrame:view.bounds];
    catcher.backgroundColor = [UIColor clearColor];
    catcher.userInteractionEnabled = YES;
    catcher.multipleTouchEnabled = YES;
    catcher.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [view addSubview:catcher];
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
