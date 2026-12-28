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
@property (nonatomic, strong) CAShapeLayer *fovLayer;
@property (nonatomic, strong) UIView       *watermarkView;
@property (nonatomic, strong) UILabel      *watermarkLabel;
@property (nonatomic, strong) NSMutableArray<CATextLayer*>  *textPool;
@property (nonatomic, strong) NSMutableArray<CAShapeLayer*> *fillPool;
@property (nonatomic, strong) NSMutableArray<CAShapeLayer*> *strokePool;
@property (nonatomic, assign) int textUsed;
@property (nonatomic, assign) int fillUsed;
@property (nonatomic, assign) int strokeUsed;
@property (nonatomic, strong) UIFont *labelFont;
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

    _fovLayer = [CAShapeLayer layer];
    _fovLayer.fillColor   = UIColor.clearColor.CGColor;
    _fovLayer.strokeColor = [UIColor colorWithRed:0.9 green:0.12 blue:0.12 alpha:0.7].CGColor;
    _fovLayer.lineWidth   = 1.5;
    _fovLayer.hidden      = YES;
    [self.layer addSublayer:_fovLayer];

    _textPool   = [NSMutableArray array];
    _fillPool   = [NSMutableArray array];
    _strokePool = [NSMutableArray array];
    _textUsed   = 0;
    _fillUsed   = 0;
    _strokeUsed = 0;

    _labelFont = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];

    [self setupWatermark];
    return self;
}

- (void)setupWatermark {
    UIColor *glowRed = [UIColor colorWithRed:0.95 green:0.16 blue:0.24 alpha:1.0];

    _watermarkView = [[UIView alloc] initWithFrame:CGRectMake(0, 10, 152, 30)];
    _watermarkView.userInteractionEnabled = NO;
    _watermarkView.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.82];
    _watermarkView.layer.cornerRadius = 15.0;
    _watermarkView.layer.borderWidth = 1.2;
    _watermarkView.layer.borderColor = [glowRed colorWithAlphaComponent:0.85].CGColor;
    _watermarkView.layer.shadowColor = glowRed.CGColor;
    _watermarkView.layer.shadowOpacity = 0.9;
    _watermarkView.layer.shadowRadius = 11.0;
    _watermarkView.layer.shadowOffset = CGSizeZero;
    _watermarkView.layer.masksToBounds = NO;

    CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"shadowRadius"];
    pulse.fromValue = @(8.0);
    pulse.toValue   = @(15.0);
    pulse.duration  = 1.6;
    pulse.autoreverses = YES;
    pulse.repeatCount  = HUGE_VALF;
    pulse.removedOnCompletion = NO;
    [_watermarkView.layer addAnimation:pulse forKey:@"kovaGlow"];

    _watermarkLabel = [[UILabel alloc] initWithFrame:_watermarkView.bounds];
    _watermarkLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _watermarkLabel.textAlignment = NSTextAlignmentCenter;
    _watermarkLabel.attributedText = [[NSAttributedString alloc]
        initWithString:@" KOVA iOS "
            attributes:@{
                NSFontAttributeName: [UIFont systemFontOfSize:14.0 weight:UIFontWeightHeavy],
                NSForegroundColorAttributeName: UIColor.whiteColor,
                NSKernAttributeName: @(1.6)
            }];
    _watermarkLabel.layer.shadowColor = glowRed.CGColor;
    _watermarkLabel.layer.shadowOpacity = 0.95;
    _watermarkLabel.layer.shadowRadius = 6.0;
    _watermarkLabel.layer.shadowOffset = CGSizeZero;
    [_watermarkView addSubview:_watermarkLabel];

    _watermarkView.hidden = !Hacks::state.watermark;
    [self addSubview:_watermarkView];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (_watermarkView) {
        CGSize sz = self.bounds.size;
        CGFloat topY = 10.0;
        CGFloat safeTop = self.safeAreaInsets.top;
        if (safeTop > 20.0 && sz.height > sz.width) topY = safeTop + 4.0;
        _watermarkView.frame = CGRectMake((sz.width - 152.0) * 0.5, topY, 152.0, 30.0);
    }
}

- (void)start {
    if (_displayLink) return;
    _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick)];
    _displayLink.preferredFramesPerSecond = 30;
    [_displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];

    ESP::StartSnapshot();

    NSOperationQueue *mq = NSOperationQueue.mainQueue;
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserverForName:UIApplicationDidEnterBackgroundNotification
                    object:nil queue:mq usingBlock:^(NSNotification *n){
        (void)n;
        self->_displayLink.paused = YES;
        ESP::StopSnapshot();
    }];
    [nc addObserverForName:UIApplicationWillEnterForegroundNotification
                    object:nil queue:mq usingBlock:^(NSNotification *n){
        (void)n;
        self->_displayLink.paused = NO;
        ESP::StartSnapshot();
    }];
    [nc addObserverForName:UIApplicationDidBecomeActiveNotification
                    object:nil queue:mq usingBlock:^(NSNotification *n){
        (void)n;
        self->_displayLink.paused = NO;
        ESP::StartSnapshot();
    }];
}

- (void)stop {
    [_displayLink invalidate];
    _displayLink = nil;
    ESP::StopSnapshot();
}

static inline void KovaDraw_Box(CGMutablePathRef path, KovaVec2 center, KovaVec2 size, int cornerStyle) {
    CGRect r = CGRectMake(center.x - size.x * 0.5f, center.y, size.x, size.y);
    if (cornerStyle > 0 && r.size.width >= 6.0 && r.size.height >= 6.0) {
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
        if (t.hidden) t.hidden = NO;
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

- (CAShapeLayer*)grabFill {
    CAShapeLayer *l = nil;
    if (_fillUsed < (int)_fillPool.count) {
        l = _fillPool[_fillUsed];
        if (l.hidden) l.hidden = NO;
    } else {
        l = [CAShapeLayer layer];
        l.strokeColor = UIColor.clearColor.CGColor;
        [self.layer addSublayer:l];
        [_fillPool addObject:l];
    }
    _fillUsed++;
    return l;
}

- (CAShapeLayer*)grabStroke {
    CAShapeLayer *l = nil;
    if (_strokeUsed < (int)_strokePool.count) {
        l = _strokePool[_strokeUsed];
        if (l.hidden) l.hidden = NO;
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
    for (int i = _fillUsed;   i < (int)_fillPool.count;   i++) _fillPool[i].hidden = YES;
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

struct FillBatch {
    uint32_t rgba;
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

static CGMutablePathRef GetFillBatchPath(std::vector<FillBatch>& batches, uint32_t rgba) {
    for (auto& b : batches) {
        if (b.rgba == rgba) return b.path;
    }
    CGMutablePathRef p = CGPathCreateMutable();
    batches.push_back({rgba, p});
    return p;
}

- (void)tick {
    const CGSize sz = self.bounds.size;
    if (sz.width <= 0 || sz.height <= 0) return;

    const bool showWm = Hacks::state.watermark;
    if (_watermarkView && _watermarkView.hidden == showWm) {
        _watermarkView.hidden = !showWm;
    }

    const bool anyActive = Hacks::state.esp || Hacks::state.aimbot;
    if (!anyActive) {
        if (!_fovLayer.hidden) _fovLayer.hidden = YES;
        if (_textUsed || _fillUsed || _strokeUsed) {
            _textUsed = 0; _fillUsed = 0; _strokeUsed = 0;
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            [self parkRestOfPools];
            [CATransaction commit];
        }
        return;
    }

    Unity::ThreadAttach();

    if (Hacks::state.esp) {
        ESP::Collect(_prims, (float)sz.width, (float)sz.height);
    } else {
        _prims.clear();
    }

    if (Hacks::state.aimbot) {
        Aimbot::Tick((float)sz.width, (float)sz.height);
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    std::vector<StrokeBatch> strokeBatches;
    std::vector<FillBatch>   fillBatches;
    _textUsed   = 0;
    _fillUsed   = 0;
    _strokeUsed = 0;

    for (auto const& p : _prims) {
        switch (p.kind) {
            case ESP::PRIM_BOX: {
                CGMutablePathRef sp = GetStrokeBatchPath(strokeBatches, p.rgba, p.thickness > 0 ? p.thickness : 2.0f);
                KovaVec2 center = { p.x + p.w * 0.5f, p.y };
                KovaVec2 size   = { p.w, p.h };
                KovaDraw_Box(sp, center, size, 1);
            } break;
            case ESP::PRIM_LINE: {
                CGMutablePathRef sp = GetStrokeBatchPath(strokeBatches, p.rgba, p.thickness > 0 ? p.thickness : 1.4f);
                KovaDraw_Line(sp, {p.x, p.y}, {p.w, p.h});
            } break;
            case ESP::PRIM_RECTFILL: {
                CGMutablePathRef fp = GetFillBatchPath(fillBatches, p.rgba);
                CGPathAddRect(fp, NULL, CGRectMake(p.x, p.y, p.w, p.h));
            } break;
            case ESP::PRIM_TEXT: {
                CATextLayer *t = [self grabText];
                NSString *newStr = [NSString stringWithUTF8String:p.text] ?: @"";
                if (![t.string isEqual:newStr]) t.string = newStr;
                t.foregroundColor = UnpackColor(p.rgba).CGColor;
                CGFloat w = 130, h = 14;
                t.frame = CGRectMake(p.x - w * 0.5, p.y, w, h);
            } break;
        }
    }

    for (auto& b : strokeBatches) {
        CAShapeLayer *l = [self grabStroke];
        l.strokeColor = UnpackColor(b.rgba).CGColor;
        l.lineWidth   = b.thickness;
        l.path        = b.path;
        CGPathRelease(b.path);
    }

    for (auto& b : fillBatches) {
        CAShapeLayer *l = [self grabFill];
        l.fillColor = UnpackColor(b.rgba).CGColor;
        l.path      = b.path;
        CGPathRelease(b.path);
    }

    if (Aimbot::FovVisible()) {
        CGMutablePathRef circlePath = CGPathCreateMutable();
        float r = Aimbot::FovRadius();
        KovaDraw_Circle(circlePath, sz.width * 0.5f, sz.height * 0.5f, r);
        _fovLayer.path = circlePath;
        CGPathRelease(circlePath);
        _fovLayer.hidden = NO;
    } else if (!_fovLayer.hidden) {
        _fovLayer.hidden = YES;
    }

    [self parkRestOfPools];
    [CATransaction commit];
}

@end
