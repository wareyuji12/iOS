// ============================================================================
// KovaESPView — port of kemhour's K_470d5a ESP overlay.
//
// Layout (matches his ivars):
//   _shapeLayer           — strokes (box outlines + skeleton lines)
//   _fovLayer             — FOV circle + head-hitbox circles
//   _espLayers            — 5 separate CAShapeLayers, one per ESP color tier
//   _espColors            — matching UIColors for each tier
//   _textPool             — pooled CATextLayers for names/distance
//   _healthPool           — pooled CAShapeLayers for health bars
//   _labelFont, _labelAttributes — cached typography
//
// Draw primitives (match his method signatures by shape):
//   box(center, size, cornerStyle, path)  → kemhour m_21bbca
//   line(from, to, path)                  → kemhour m_9b1bd9
//   circle(cx, cy, r, path)               → kemhour m_31e119
//   healthbar(anchor, size, hp, maxHp)    → kemhour m_4057cd
//   text(str, at, color, above)           → kemhour m_684006
//
// Driven by CADisplayLink. All CGPaths built fresh each frame, old ones released.
// ============================================================================
#import "KovaESPView.h"
#import <QuartzCore/QuartzCore.h>
#import <CoreText/CoreText.h>
#include <vector>
#include "../Game/ESP.h"
#include "../Game/Aimbot.h"
#include "../Game/Unity.h"
#include "../Hacks/Hacks.h"

// Vector2 shape matches kemhour's draw-method types
struct KovaVec2 { float x, y; };

@interface KovaESPView ()
@property (nonatomic, strong) CAShapeLayer *shapeLayer;
@property (nonatomic, strong) CAShapeLayer *fovLayer;
@property (nonatomic, strong) NSArray<CAShapeLayer*> *espLayers;    // 5 tiers
@property (nonatomic, strong) NSArray<UIColor*>      *espColors;    // matching
@property (nonatomic, strong) NSMutableArray<CATextLayer*>  *textPool;
@property (nonatomic, strong) NSMutableArray<CAShapeLayer*> *healthPool;
@property (nonatomic, assign) int textUsed;
@property (nonatomic, assign) int healthUsed;
@property (nonatomic, strong) UIFont *labelFont;
@property (nonatomic, strong) NSDictionary *labelAttributes;
@property (nonatomic, strong) CADisplayLink *displayLink;
@end

@implementation KovaESPView {
    std::vector<ESP::Prim> _prims;
}

+ (instancetype)shared {
    static KovaESPView *g = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ g = [[KovaESPView alloc] initWithFrame:CGRectZero]; });
    return g;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;

    self.backgroundColor = UIColor.clearColor;
    self.userInteractionEnabled = NO;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.layer.drawsAsynchronously = YES;

    // Main stroke layer — boxes + lines
    _shapeLayer = [CAShapeLayer layer];
    _shapeLayer.fillColor   = UIColor.clearColor.CGColor;
    _shapeLayer.strokeColor = [UIColor colorWithRed:0.9 green:0.12 blue:0.12 alpha:0.87].CGColor;
    _shapeLayer.lineJoin    = kCALineJoinRound;
    _shapeLayer.lineWidth   = 2.0;
    [self.layer addSublayer:_shapeLayer];

    // FOV + head circles
    _fovLayer = [CAShapeLayer layer];
    _fovLayer.fillColor   = UIColor.clearColor.CGColor;
    _fovLayer.strokeColor = [UIColor colorWithRed:0.9 green:0.12 blue:0.12 alpha:0.7].CGColor;
    _fovLayer.lineWidth   = 1.5;
    _fovLayer.hidden      = YES;
    [self.layer addSublayer:_fovLayer];

    // 5 color-tier layers (matches kemhour's espLayers NSArray)
    NSArray<UIColor*> *colors = @[
        [UIColor colorWithRed:0.9 green:0.12 blue:0.12 alpha:0.9],  // enemy red
        [UIColor colorWithRed:0.95 green:0.55 blue:0.05 alpha:0.9], // visible orange
        [UIColor colorWithRed:0.95 green:0.95 blue:0.0 alpha:0.9],  // alert yellow
        [UIColor colorWithRed:0.12 green:0.9 blue:0.4 alpha:0.9],   // friendly green
        [UIColor colorWithWhite:1.0 alpha:0.8]                       // neutral
    ];
    NSMutableArray *layers = [NSMutableArray array];
    for (UIColor *c in colors) {
        CAShapeLayer *l = [CAShapeLayer layer];
        l.fillColor   = UIColor.clearColor.CGColor;
        l.strokeColor = c.CGColor;
        l.lineWidth   = 2.0;
        [self.layer addSublayer:l];
        [layers addObject:l];
    }
    _espLayers = [layers copy];
    _espColors = colors;

    _textPool   = [NSMutableArray array];
    _healthPool = [NSMutableArray array];
    _textUsed = 0;
    _healthUsed = 0;

    _labelFont = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
    _labelAttributes = @{
        NSFontAttributeName: _labelFont,
        NSForegroundColorAttributeName: UIColor.whiteColor
    };
    return self;
}

- (void)start {
    if (_displayLink) return;
    _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick)];
    [_displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)stop {
    [_displayLink invalidate];
    _displayLink = nil;
}

// ---- draw primitives (match kemhour's semantics) ----
static inline void KovaDraw_Box(CGMutablePathRef path, KovaVec2 center, KovaVec2 size, int cornerStyle) {
    CGRect r = CGRectMake(center.x - size.x * 0.5f, center.y, size.x, size.y);
    if (cornerStyle > 0) {
        CGFloat radius = 3.0;
        CGPathRef sub = CGPathCreateWithRoundedRect(r, radius, radius, NULL);
        CGPathAddPath(path, NULL, sub);
        CGPathRelease(sub);
    } else {
        CGPathAddRect(path, NULL, r);
    }
}
static inline void KovaDraw_Line(CGMutablePathRef path, KovaVec2 from, KovaVec2 to) {
    CGPathMoveToPoint(path, NULL, from.x, from.y);
    CGPathAddLineToPoint(path, NULL, to.x, to.y);
}
static inline void KovaDraw_Circle(CGMutablePathRef path, float cx, float cy, float radius) {
    CGRect rect = CGRectMake(cx - radius, cy - radius, radius * 2, radius * 2);
    CGPathRef sub = CGPathCreateWithEllipseInRect(rect, NULL);
    CGPathAddPath(path, NULL, sub);
    CGPathRelease(sub);
}

- (CATextLayer*)grabText {
    CATextLayer *t = nil;
    if (_textUsed < (int)_textPool.count) {
        t = _textPool[_textUsed];
        t.hidden = NO;
    } else {
        t = [CATextLayer layer];
        t.contentsScale = UIScreen.mainScreen.scale;
        t.font = (__bridge CFTypeRef)_labelFont;
        t.fontSize = 11;
        t.alignmentMode = kCAAlignmentCenter;
        t.truncationMode = kCATruncationNone;
        [self.layer addSublayer:t];
        [_textPool addObject:t];
    }
    _textUsed++;
    return t;
}

- (CAShapeLayer*)grabHealth {
    CAShapeLayer *l = nil;
    if (_healthUsed < (int)_healthPool.count) {
        l = _healthPool[_healthUsed];
        l.hidden = NO;
    } else {
        l = [CAShapeLayer layer];
        l.strokeColor = UIColor.clearColor.CGColor;
        [self.layer addSublayer:l];
        [_healthPool addObject:l];
    }
    _healthUsed++;
    return l;
}

- (void)parkRestOfPools {
    for (int i = _textUsed;   i < (int)_textPool.count;   i++) _textPool[i].hidden = YES;
    for (int i = _healthUsed; i < (int)_healthPool.count; i++) _healthPool[i].hidden = YES;
}

static inline UIColor* UnpackColor(uint32_t rgba) {
    CGFloat r = ((rgba >> 24) & 0xFF) / 255.0;
    CGFloat g = ((rgba >> 16) & 0xFF) / 255.0;
    CGFloat b = ((rgba >>  8) & 0xFF) / 255.0;
    CGFloat a = ( rgba        & 0xFF) / 255.0;
    return [UIColor colorWithRed:r green:g blue:b alpha:a];
}

- (void)tick {
    const CGSize sz = self.bounds.size;
    if (sz.width <= 0 || sz.height <= 0) return;

    // Hang-proofing: if BOTH esp.master AND aimbot.master are off, skip every
    // IL2CPP call this frame. CADisplayLink keeps firing (cheap no-op).
    const bool anyActive = Hacks::state.esp || Hacks::state.aimbot;
    if (!anyActive) {
        if (_shapeLayer.path) _shapeLayer.path = nil;
        if (!_fovLayer.hidden) _fovLayer.hidden = YES;
        [self parkRestOfPools];
        _textUsed = 0; _healthUsed = 0;
        return;
    }

    // Rate-limit IL2CPP enumeration to 10 Hz — kemhour pattern. Game runs
    // at 60/120 Hz but enemy positions don't move faster than our eye can
    // follow at 10 Hz, and this cuts IL2CPP call rate by 6-12x. Big safety
    // win against hangs if any single call is slow.
    static CFTimeInterval lastEnum = 0;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - lastEnum < 0.1) {
        // Between enumerations we just redraw the CACHED prims — no new game
        // reads, so game loop stays unblocked. But we must re-run Aimbot each
        // frame so the FOV circle is smooth.
        if (Hacks::state.aimbot) Aimbot::Tick((float)sz.width, (float)sz.height);
        return;
    }
    lastEnum = now;

    // Attach this thread to IL2CPP before ANY game call (kemhour: required).
    // Idempotent per-thread so it's a no-op after the first call.
    Unity::ThreadAttach();

    // Pick aim target (same tick)
    Aimbot::Tick((float)sz.width, (float)sz.height);

    ESP::Collect(_prims, (float)sz.width, (float)sz.height);

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    CGMutablePathRef strokePath = CGPathCreateMutable();
    CGMutablePathRef circlePath = CGPathCreateMutable();
    _textUsed   = 0;
    _healthUsed = 0;

    for (auto const& p : _prims) {
        switch (p.kind) {
            case ESP::PRIM_BOX: {
                // kemhour m_21bbca: center/size/cornerStyle/path
                KovaVec2 center = { p.x + p.w * 0.5f, p.y };
                KovaVec2 size   = { p.w, p.h };
                KovaDraw_Box(strokePath, center, size, 1 /*rounded*/);
            } break;
            case ESP::PRIM_LINE: {
                // kemhour m_9b1bd9: from/to/path
                KovaDraw_Line(strokePath, {p.x, p.y}, {p.w, p.h});
            } break;
            case ESP::PRIM_RECTFILL: {
                // Health bar fills — use pooled CAShapeLayer so we can color each.
                CAShapeLayer *l = [self grabHealth];
                l.fillColor = UnpackColor(p.rgba).CGColor;
                CGMutablePathRef hp = CGPathCreateMutable();
                CGPathAddRect(hp, NULL, CGRectMake(p.x, p.y, p.w, p.h));
                l.path = hp;
                CGPathRelease(hp);
            } break;
            case ESP::PRIM_TEXT: {
                // kemhour m_684006: text/pos/color/above
                CATextLayer *t = [self grabText];
                t.string = [NSString stringWithUTF8String:p.text];
                t.foregroundColor = UnpackColor(p.rgba).CGColor;
                CGFloat w = 70, h = 14;
                t.frame = CGRectMake(p.x - w * 0.5, p.y, w, h);
            } break;
        }
    }

    _shapeLayer.path = strokePath;
    CGPathRelease(strokePath);

    // FOV circle (kemhour m_31e119 semantics — cx, cy, r)
    if (Aimbot::FovVisible()) {
        float r = Aimbot::FovRadius();
        KovaDraw_Circle(circlePath, sz.width * 0.5f, sz.height * 0.5f, r);
        _fovLayer.path = circlePath;
        _fovLayer.hidden = NO;
    } else {
        _fovLayer.hidden = YES;
    }
    CGPathRelease(circlePath);

    [self parkRestOfPools];
    [CATransaction commit];
}

@end
