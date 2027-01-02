#import "KovaESPView.h"
#import <QuartzCore/QuartzCore.h>
#import <CoreText/CoreText.h>
#include <vector>
#include "../Game/ESP.h"
#include "../Game/Aimbot.h"
#include "../Game/Unity.h"
#include "../Hacks/Hacks.h"
#include <atomic>
#include <os/lock.h>
#include <unordered_map>

struct KovaVec2 { float x, y; };

struct StrokeBatch {
    uint32_t rgba;
    float thickness;
    CGMutablePathRef path;
};

struct FillBatch {
    uint32_t rgba;
    CGMutablePathRef path;
};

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
    std::vector<ESP::Prim> _pendingPrims;
    std::vector<ESP::Prim> _collectBuffer;  // reused by background thread
    bool _hasNewPrims;                       // guarded by _primLock
    os_unfair_lock _primLock;
    dispatch_queue_t _collectQueue;
    std::atomic<bool> _collectBusy;
    std::atomic<float> _screenW;
    std::atomic<float> _screenH;
    std::vector<StrokeBatch> _strokeBatches;
    std::vector<FillBatch> _fillBatches;
    std::unordered_map<uint32_t, CGColorRef> _colorCache;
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

    _primLock = OS_UNFAIR_LOCK_INIT;
    _hasNewPrims = false;
    _collectQueue = dispatch_queue_create("com.kova.esp.collect", DISPATCH_QUEUE_SERIAL);
    _collectBusy = false;
    _screenW = 0.f;
    _screenH = 0.f;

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
    // Static shadow only — a pulsing shadowRadius animation forces the GPU to
    // recompute the shadow bitmap every frame, which costs 2–5ms per frame on
    // older devices. Keep the glow look without the per-frame recomputation.
    _watermarkView.layer.shadowColor = glowRed.CGColor;
    _watermarkView.layer.shadowOpacity = 0.9;
    _watermarkView.layer.shadowRadius = 11.0;
    _watermarkView.layer.shadowOffset = CGSizeZero;
    _watermarkView.layer.masksToBounds = NO;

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
    // Dropped the label's second shadow — the view's shadow already draws the
    // red glow, and stacking two offscreen shadow passes was doubling the
    // per-frame compositing cost for no visible benefit.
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
    for (auto& b : _strokeBatches) if (b.path) CGPathRelease(b.path);
    for (auto& b : _fillBatches) if (b.path) CGPathRelease(b.path);
    _strokeBatches.clear();
    _fillBatches.clear();
    for (auto& kv : _colorCache) if (kv.second) CGColorRelease(kv.second);
    _colorCache.clear();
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

static inline CGColorRef GetCachedCGColor(std::unordered_map<uint32_t, CGColorRef>& cache, uint32_t rgba) {
    auto it = cache.find(rgba);
    if (it != cache.end()) return it->second;
    CGFloat r = ((rgba >> 24) & 0xFF) / 255.0;
    CGFloat g = ((rgba >> 16) & 0xFF) / 255.0;
    CGFloat b = ((rgba >>  8) & 0xFF) / 255.0;
    CGFloat a = ( rgba        & 0xFF) / 255.0;
    UIColor *uc = [UIColor colorWithRed:r green:g blue:b alpha:a];
    CGColorRef cg = CGColorRetain(uc.CGColor);
    cache[rgba] = cg;
    return cg;
}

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

    _screenW.store((float)sz.width, std::memory_order_relaxed);
    _screenH.store((float)sz.height, std::memory_order_relaxed);

    Hacks::Tick();

    const bool showWm = Hacks::state.watermark;
    if (_watermarkView && _watermarkView.hidden == showWm) {
        _watermarkView.hidden = !showWm;
    }

    const bool espOn = Hacks::state.esp;
    const bool aimOn = Hacks::state.aimbot;
    if (!espOn && !aimOn) {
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

    // Pull in any freshly-collected prims (the lock is held for only the swap).
    // If background hasn't finished a new collection since last tick, keep
    // rendering what we have — swapping an empty pending vector would cause
    // the ESP to flicker off every tick while a slow collection is in flight.
    if (espOn) {
        os_unfair_lock_lock(&_primLock);
        if (_hasNewPrims) {
            _prims.swap(_pendingPrims);
            _hasNewPrims = false;
        }
        os_unfair_lock_unlock(&_primLock);
    } else {
        _prims.clear();
    }

    // Kick off the next background collect (ESP + Aimbot run together off the
    // main thread). Everything that touches IL2CPP or mach_vm_read lives here.
    if (!_collectBusy.exchange(true)) {
        dispatch_async(_collectQueue, ^{
            float w = self->_screenW.load(std::memory_order_relaxed);
            float h = self->_screenH.load(std::memory_order_relaxed);
            bool bgEsp = Hacks::state.esp;
            bool bgAim = Hacks::state.aimbot;
            if (w > 0.f && h > 0.f && (bgEsp || bgAim)) {
                Unity::ThreadAttach();
                if (bgEsp) {
                    self->_collectBuffer.clear();
                    ESP::Collect(self->_collectBuffer, w, h);
                    os_unfair_lock_lock(&self->_primLock);
                    self->_pendingPrims.swap(self->_collectBuffer);
                    self->_hasNewPrims = true;
                    os_unfair_lock_unlock(&self->_primLock);
                }
                if (bgAim) {
                    Aimbot::Tick(w, h);
                }
            }
            self->_collectBusy.store(false);
        });
    }

    // Everything below is pure CoreAnimation work on the main thread.
    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    for (auto& b : _strokeBatches) if (b.path) CGPathRelease(b.path);
    for (auto& b : _fillBatches) if (b.path) CGPathRelease(b.path);
    _strokeBatches.clear();
    _fillBatches.clear();
    _textUsed   = 0;
    _fillUsed   = 0;
    _strokeUsed = 0;

    for (auto const& p : _prims) {
        switch (p.kind) {
            case ESP::PRIM_BOX: {
                CGMutablePathRef sp = GetStrokeBatchPath(_strokeBatches, p.rgba, p.thickness > 0 ? p.thickness : 2.0f);
                CGRect r = CGRectMake(p.x, p.y, p.w, p.h);
                if (r.size.width >= 6.0 && r.size.height >= 6.0)
                    CGPathAddRoundedRect(sp, NULL, r, 3.0, 3.0);
                else
                    CGPathAddRect(sp, NULL, r);
            } break;
            case ESP::PRIM_LINE: {
                CGMutablePathRef sp = GetStrokeBatchPath(_strokeBatches, p.rgba, p.thickness > 0 ? p.thickness : 1.4f);
                CGPathMoveToPoint(sp, NULL, p.x, p.y);
                CGPathAddLineToPoint(sp, NULL, p.w, p.h);
            } break;
            case ESP::PRIM_RECTFILL: {
                CGMutablePathRef fp = GetFillBatchPath(_fillBatches, p.rgba);
                CGPathAddRect(fp, NULL, CGRectMake(p.x, p.y, p.w, p.h));
            } break;
            case ESP::PRIM_TEXT: {
                CATextLayer *t = [self grabText];
                NSString *newStr = [NSString stringWithUTF8String:p.text] ?: @"";
                if (![t.string isEqual:newStr]) t.string = newStr;
                t.foregroundColor = GetCachedCGColor(_colorCache, p.rgba);
                CGFloat w = 130, h = 14;
                t.frame = CGRectMake(p.x - w * 0.5, p.y, w, h);
            } break;
        }
    }

    for (auto& b : _strokeBatches) {
        CAShapeLayer *l = [self grabStroke];
        l.strokeColor = GetCachedCGColor(_colorCache, b.rgba);
        l.lineWidth   = b.thickness;
        l.path        = b.path;
        CGPathRelease(b.path);
        b.path = nullptr;
    }

    for (auto& b : _fillBatches) {
        CAShapeLayer *l = [self grabFill];
        l.fillColor = GetCachedCGColor(_colorCache, b.rgba);
        l.path      = b.path;
        CGPathRelease(b.path);
        b.path = nullptr;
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
