#import "KovaESPView.h"
#import <QuartzCore/QuartzCore.h>
#import <CoreText/CoreText.h>
#include <vector>
#include "../Game/ESP.h"
#include "../Game/Aimbot.h"
#include "../Game/Unity.h"
#include "../Hacks/Hacks.h"

struct KovaVec2 { float x, y; };

@interface KovaESPView ()
@property (nonatomic, strong) CAShapeLayer *shapeLayer;
@property (nonatomic, strong) CAShapeLayer *fovLayer;
@property (nonatomic, strong) NSArray<CAShapeLayer*> *espLayers;
@property (nonatomic, strong) NSArray<UIColor*>      *espColors;
@property (nonatomic, strong) NSMutableArray<CATextLayer*>  *textPool;
@property (nonatomic, strong) NSMutableArray<CAShapeLayer*> *healthPool;
@property (nonatomic, strong) NSMutableArray<CAShapeLayer*> *strokePool;
@property (nonatomic, assign) int textUsed;
@property (nonatomic, assign) int healthUsed;
@property (nonatomic, assign) int strokeUsed;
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

    _shapeLayer = [CAShapeLayer layer];
    _shapeLayer.fillColor   = UIColor.clearColor.CGColor;
    _shapeLayer.strokeColor = [UIColor colorWithRed:0.9 green:0.12 blue:0.12 alpha:0.87].CGColor;
    _shapeLayer.lineJoin    = kCALineJoinRound;
    _shapeLayer.lineWidth   = 2.0;
    [self.layer addSublayer:_shapeLayer];

    _fovLayer = [CAShapeLayer layer];
    _fovLayer.fillColor   = UIColor.clearColor.CGColor;
    _fovLayer.strokeColor = [UIColor colorWithRed:0.9 green:0.12 blue:0.12 alpha:0.7].CGColor;
    _fovLayer.lineWidth   = 1.5;
    _fovLayer.hidden      = YES;
    [self.layer addSublayer:_fovLayer];

    NSArray<UIColor*> *colors = @[
        [UIColor colorWithRed:0.9 green:0.12 blue:0.12 alpha:0.9],
        [UIColor colorWithRed:0.95 green:0.55 blue:0.05 alpha:0.9],
        [UIColor colorWithRed:0.95 green:0.95 blue:0.0 alpha:0.9],
        [UIColor colorWithRed:0.12 green:0.9 blue:0.4 alpha:0.9],
        [UIColor colorWithWhite:1.0 alpha:0.8]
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
    _strokePool = [NSMutableArray array];
    _textUsed = 0;
    _healthUsed = 0;
    _strokeUsed = 0;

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

- (CAShapeLayer*)grabStroke {
    CAShapeLayer *l = nil;
    if (_strokeUsed < (int)_strokePool.count) {
        l = _strokePool[_strokeUsed];
        l.hidden = NO;
    } else {
        l = [CAShapeLayer layer];
        l.fillColor = UIColor.clearColor.CGColor;
        l.lineJoin  = kCALineJoinRound;
        [self.layer addSublayer:l];
        [_strokePool addObject:l];
    }
    _strokeUsed++;
    return l;
}

- (void)parkRestOfPools {
    for (int i = _textUsed;   i < (int)_textPool.count;   i++) _textPool[i].hidden = YES;
    for (int i = _healthUsed; i < (int)_healthPool.count; i++) _healthPool[i].hidden = YES;
    for (int i = _strokeUsed; i < (int)_strokePool.count; i++) _strokePool[i].hidden = YES;
}

static inline UIColor* UnpackColor(uint32_t rgba) {
    CGFloat r = ((rgba >> 24) & 0xFF) / 255.0;
    CGFloat g = ((rgba >> 16) & 0xFF) / 255.0;
    CGFloat b = ((rgba >>  8) & 0xFF) / 255.0;
    CGFloat a = ( rgba        & 0xFF) / 255.0;
    return [UIColor colorWithRed:r green:g blue:b alpha:a];
}

struct StrokeBatch {
    uint32_t rgba;
    float thickness;
    CGMutablePathRef path;
};

static CGMutablePathRef GetStrokeBatchPath(std::vector<StrokeBatch>& batches,
                                           uint32_t rgba, float thickness) {
    for (auto& b : batches) {
        if (b.rgba == rgba && b.thickness == thickness) return b.path;
    }
    CGMutablePathRef p = CGPathCreateMutable();
    batches.push_back({rgba, thickness, p});
    return p;
}

- (void)tick {
    const CGSize sz = self.bounds.size;
    if (sz.width <= 0 || sz.height <= 0) return;

    const bool anyActive = Hacks::state.esp || Hacks::state.aimbot;
    if (!anyActive) {
        if (_shapeLayer.path) _shapeLayer.path = nil;
        if (!_fovLayer.hidden) _fovLayer.hidden = YES;
        _textUsed = 0; _healthUsed = 0; _strokeUsed = 0;
        [self parkRestOfPools];
        return;
    }

    static CFTimeInterval lastEnum = 0;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - lastEnum < 0.033) {
        if (Hacks::state.aimbot) Aimbot::Tick((float)sz.width, (float)sz.height);
        return;
    }
    lastEnum = now;

    Unity::ThreadAttach();

    Aimbot::Tick((float)sz.width, (float)sz.height);

    ESP::Collect(_prims, (float)sz.width, (float)sz.height);

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    std::vector<StrokeBatch> batches;
    CGMutablePathRef circlePath = CGPathCreateMutable();
    _textUsed   = 0;
    _healthUsed = 0;
    _strokeUsed = 0;

    for (auto const& p : _prims) {
        switch (p.kind) {
            case ESP::PRIM_BOX: {
                CGMutablePathRef sp = GetStrokeBatchPath(batches, p.rgba, p.thickness > 0 ? p.thickness : 2.0f);
                KovaVec2 center = { p.x + p.w * 0.5f, p.y };
                KovaVec2 size   = { p.w, p.h };
                KovaDraw_Box(sp, center, size, 1);
            } break;
            case ESP::PRIM_LINE: {
                CGMutablePathRef sp = GetStrokeBatchPath(batches, p.rgba, p.thickness > 0 ? p.thickness : 1.4f);
                KovaDraw_Line(sp, {p.x, p.y}, {p.w, p.h});
            } break;
            case ESP::PRIM_RECTFILL: {
                CAShapeLayer *l = [self grabHealth];
                l.fillColor = UnpackColor(p.rgba).CGColor;
                CGMutablePathRef hp = CGPathCreateMutable();
                CGPathAddRect(hp, NULL, CGRectMake(p.x, p.y, p.w, p.h));
                l.path = hp;
                CGPathRelease(hp);
            } break;
            case ESP::PRIM_TEXT: {
                CATextLayer *t = [self grabText];
                t.string = [NSString stringWithUTF8String:p.text] ?: @"";
                t.foregroundColor = UnpackColor(p.rgba).CGColor;
                CGFloat w = 110, h = 14;
                t.frame = CGRectMake(p.x - w * 0.5, p.y, w, h);
            } break;
        }
    }

    for (auto& b : batches) {
        CAShapeLayer *l = [self grabStroke];
        l.strokeColor = UnpackColor(b.rgba).CGColor;
        l.lineWidth   = b.thickness;
        l.path        = b.path;
        CGPathRelease(b.path);
    }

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
