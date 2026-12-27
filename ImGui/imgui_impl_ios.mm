#import "imgui_impl_ios.h"
#import "imgui_internal.h"
#import <QuartzCore/QuartzCore.h>

static CFTimeInterval g_lastTime = 0;
static __weak UIView* g_view = nil;

@interface KovaTouchCatcher : UIView
@property (nonatomic, weak) UITouch* activeTouch;
@end

@implementation KovaTouchCatcher

- (ImVec2)imguiPointForPoint:(CGPoint)p {
    ImVec2 scale(1.0f, 1.0f);
    if (ImGui::GetCurrentContext() && self.bounds.size.width > 0.0 && self.bounds.size.height > 0.0) {
        ImGuiIO& io = ImGui::GetIO();
        if (io.DisplaySize.x > 0.0f && io.DisplaySize.y > 0.0f) {
            scale.x = io.DisplaySize.x / (float)self.bounds.size.width;
            scale.y = io.DisplaySize.y / (float)self.bounds.size.height;
            return ImVec2((float)p.x * scale.x, (float)p.y * scale.y);
        }
    }
    CGFloat s = self.window ? self.window.screen.scale : [UIScreen mainScreen].scale;
    if (s <= 0.0) s = 1.0;
    return ImVec2((float)(p.x * s), (float)(p.y * s));
}

- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)e {
    (void)e;
    // Only capture touches that start inside an active, visible ImGui window.
    ImGuiContext* ctx = ImGui::GetCurrentContext();
    if (!ctx) return NO;
    ImVec2 scaled = [self imguiPointForPoint:p];
    for (ImGuiWindow* w : ctx->Windows) {
        if (!w->WasActive || w->Hidden || w->IsFallbackWindow) continue;
        ImRect r(w->Pos, w->Pos + w->Size);
        if (r.Contains(scaled)) return YES;
    }
    return NO;
}

- (void)queueTouch:(UITouch*)touch down:(bool)down releasePos:(bool)releasePos {
    if (!ImGui::GetCurrentContext() || !touch) return;
    ImGuiIO& io = ImGui::GetIO();
    ImVec2 pos = [self imguiPointForPoint:[touch locationInView:self]];
    io.AddMouseSourceEvent(ImGuiMouseSource_TouchScreen);
    io.AddMousePosEvent(pos.x, pos.y);
    io.AddMouseButtonEvent(0, down);
    if (releasePos) {
        io.AddMousePosEvent(-FLT_MAX, -FLT_MAX);
    }
}

- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    (void)event;
    if (self.activeTouch) {
        if (self.activeTouch.phase == UITouchPhaseEnded || self.activeTouch.phase == UITouchPhaseCancelled) {
            self.activeTouch = nil;
        } else {
            return;
        }
    }
    UITouch* t = [touches anyObject];
    if (!t) return;
    self.activeTouch = t;
    [self queueTouch:t down:true releasePos:false];
}

- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    (void)event;
    UITouch* t = self.activeTouch;
    if (!t || ![touches containsObject:t]) return;
    if (!ImGui::GetCurrentContext()) return;
    ImGuiIO& io = ImGui::GetIO();
    ImVec2 pos = [self imguiPointForPoint:[t locationInView:self]];
    io.AddMouseSourceEvent(ImGuiMouseSource_TouchScreen);
    io.AddMousePosEvent(pos.x, pos.y);
}

- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    (void)event;
    UITouch* t = self.activeTouch;
    if (!t || ![touches containsObject:t]) return;
    [self queueTouch:t down:false releasePos:true];
    self.activeTouch = nil;
}

- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    (void)event;
    UITouch* t = self.activeTouch;
    if (!t || ![touches containsObject:t]) return;
    [self queueTouch:t down:false releasePos:true];
    self.activeTouch = nil;
}

@end

bool ImGui_ImplIOS_Init(UIView* view) {
    if (!view || !ImGui::GetCurrentContext()) return false;
    ImGui_ImplIOS_Shutdown();
    g_view = view;
    g_lastTime = CACurrentMediaTime();
    ImGuiIO& io = ImGui::GetIO();
    io.BackendPlatformName = "imgui_impl_ios";

    KovaTouchCatcher *c = [[KovaTouchCatcher alloc] initWithFrame:view.bounds];
    c.backgroundColor = [UIColor clearColor];
    c.userInteractionEnabled = YES;
    c.multipleTouchEnabled = YES;
    c.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [view addSubview:c];
    return true;
}

void ImGui_ImplIOS_ResetTouches() {
    if (g_view) {
        for (UIView* sub in g_view.subviews) {
            if ([sub isKindOfClass:[KovaTouchCatcher class]]) {
                ((KovaTouchCatcher*)sub).activeTouch = nil;
            }
        }
    }
    if (ImGui::GetCurrentContext()) {
        ImGuiIO& io = ImGui::GetIO();
        io.AddMouseSourceEvent(ImGuiMouseSource_TouchScreen);
        io.AddMouseButtonEvent(0, false);
        io.AddMousePosEvent(-FLT_MAX, -FLT_MAX);
    }
}

void ImGui_ImplIOS_Shutdown() {
    if (g_view) {
        for (UIView* sub in [g_view.subviews copy]) {
            if ([sub isKindOfClass:[KovaTouchCatcher class]]) {
                [sub removeFromSuperview];
            }
        }
    }
    g_view = nil;
}

void ImGui_ImplIOS_NewFrame() {
    if (!ImGui::GetCurrentContext()) return;
    ImGuiIO& io = ImGui::GetIO();
    CFTimeInterval now = CACurrentMediaTime();
    io.DeltaTime = (float)(now - g_lastTime);
    if (io.DeltaTime <= 0.0 || io.DeltaTime > 1.0) io.DeltaTime = 1.0f / 60.0f;
    g_lastTime = now;
}
