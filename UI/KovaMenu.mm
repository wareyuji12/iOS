#import "KovaMenu.h"
#import <QuartzCore/QuartzCore.h>
#include "../Hacks/Hacks.h"
#include "../Game/Offsets.h"
#include "../Game/KovaGameMemory.h"
#include "../Game/Unity.h"
#include "../Game/ESP.h"

typedef NS_ENUM(NSInteger, KovaTab) {
    KovaTabESP    = 0,
    KovaTabAim    = 1,
    KovaTabMisc   = 2,
};

typedef NS_ENUM(NSInteger, KovaSliderFmt) {
    KovaFmtInt       = 0,   // "%.0f"
    KovaFmtPercent   = 1,   // "%.0f%%"
    KovaFmtMultiX    = 2,   // "%.2fx"
    KovaFmtMeters    = 3,   // "%.0fm"
    KovaFmtPixelsPx  = 4,   // "%.0fpx"
    KovaFmtOneDec    = 5,   // "%.1f"
};

// ── Brand palette ────────────────────────────────────────────────────────

static UIColor* KovaBrandRed(CGFloat a)    { return [UIColor colorWithRed:0.96 green:0.22 blue:0.26 alpha:a]; }
static UIColor* KovaBgDeep()               { return [UIColor colorWithRed:0.04 green:0.04 blue:0.06 alpha:0.98]; }
static UIColor* KovaBgCard()               { return [UIColor colorWithRed:0.08 green:0.08 blue:0.11 alpha:1.0]; }
static UIColor* KovaBgCardHi()             { return [UIColor colorWithRed:0.11 green:0.11 blue:0.14 alpha:1.0]; }
static UIColor* KovaBorder()               { return [UIColor colorWithWhite:1 alpha:0.09]; }
static UIColor* KovaBorderSoft()           { return [UIColor colorWithWhite:1 alpha:0.05]; }
static UIColor* KovaTextPrimary()          { return [UIColor colorWithWhite:0.98 alpha:1]; }
static UIColor* KovaTextDim()              { return [UIColor colorWithWhite:1 alpha:0.55]; }
static UIColor* KovaTextMuted()            { return [UIColor colorWithWhite:1 alpha:0.35]; }

// ── Row: Switch ──────────────────────────────────────────────────────────

@interface KovaRowSwitch : UIView
@property (nonatomic, copy) void (^onChange)(BOOL);
- (instancetype)initWithTitle:(NSString*)title value:(BOOL)v;
- (void)setValue:(BOOL)v;
@end
@implementation KovaRowSwitch {
    UISwitch *_sw; UILabel *_lbl;
}
- (instancetype)initWithTitle:(NSString*)title value:(BOOL)v {
    self = [super initWithFrame:CGRectMake(0, 0, 240, 34)];
    if (!self) return nil;
    self.backgroundColor = UIColor.clearColor;

    _lbl = [[UILabel alloc] init];
    _lbl.text = title;
    _lbl.textColor = KovaTextPrimary();
    _lbl.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    [self addSubview:_lbl];

    _sw = [[UISwitch alloc] init];
    _sw.on = v;
    _sw.onTintColor = KovaBrandRed(1.0);
    _sw.transform = CGAffineTransformMakeScale(0.70, 0.70);
    [_sw addTarget:self action:@selector(flipped:) forControlEvents:UIControlEventValueChanged];
    [self addSubview:_sw];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    _lbl.frame = CGRectMake(10, 6, w - 58, 22);
    CGSize sz = CGSizeMake(_sw.intrinsicContentSize.width * 0.70, _sw.intrinsicContentSize.height * 0.70);
    _sw.frame = CGRectMake(w - sz.width - 6, (self.bounds.size.height - sz.height) * 0.5, sz.width, sz.height);
}
- (void)flipped:(UISwitch*)s { if (_onChange) _onChange(s.isOn); }
- (void)setValue:(BOOL)v { _sw.on = v; }
@end

// ── Row: Slider ──────────────────────────────────────────────────────────

@interface KovaRowSlider : UIView
@property (nonatomic, copy) void (^onChange)(float);
- (instancetype)initWithTitle:(NSString*)title min:(float)mn max:(float)mx
                        value:(float)v format:(KovaSliderFmt)fmt;
@end
@implementation KovaRowSlider {
    UILabel *_lbl; UILabel *_valLbl; UISlider *_sl;
    KovaSliderFmt _fmt;
}
- (instancetype)initWithTitle:(NSString*)title min:(float)mn max:(float)mx
                        value:(float)v format:(KovaSliderFmt)fmt {
    self = [super initWithFrame:CGRectMake(0, 0, 240, 54)];
    if (!self) return nil;
    self.backgroundColor = UIColor.clearColor;
    _fmt = fmt;

    _lbl = [[UILabel alloc] init];
    _lbl.text = title;
    _lbl.textColor = KovaTextPrimary();
    _lbl.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    [self addSubview:_lbl];

    _valLbl = [[UILabel alloc] init];
    _valLbl.textColor = KovaBrandRed(1.0);
    _valLbl.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightBold];
    _valLbl.textAlignment = NSTextAlignmentRight;
    [self addSubview:_valLbl];

    _sl = [[UISlider alloc] init];
    _sl.minimumValue = mn;
    _sl.maximumValue = mx;
    _sl.value = v;
    _sl.minimumTrackTintColor = KovaBrandRed(1.0);
    _sl.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.14];
    _sl.continuous = YES;
    [_sl addTarget:self action:@selector(dragged:) forControlEvents:UIControlEventValueChanged];
    [self addSubview:_sl];

    [self applyValue:v];
    return self;
}
- (void)applyValue:(float)v {
    switch (_fmt) {
        case KovaFmtPercent:  _valLbl.text = [NSString stringWithFormat:@"%.0f%%", v]; break;
        case KovaFmtMultiX:   _valLbl.text = [NSString stringWithFormat:@"%.2fx", v]; break;
        case KovaFmtMeters:   _valLbl.text = [NSString stringWithFormat:@"%.0fm", v]; break;
        case KovaFmtPixelsPx: _valLbl.text = [NSString stringWithFormat:@"%.0fpx", v]; break;
        case KovaFmtOneDec:   _valLbl.text = [NSString stringWithFormat:@"%.1f", v]; break;
        case KovaFmtInt:
        default:              _valLbl.text = [NSString stringWithFormat:@"%.0f", v]; break;
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    _lbl.frame    = CGRectMake(10, 4, w - 70, 16);
    _valLbl.frame = CGRectMake(w - 68, 4, 58, 16);
    _sl.frame     = CGRectMake(10, 24, w - 20, 24);
}
- (void)dragged:(UISlider*)s {
    [self applyValue:s.value];
    if (_onChange) _onChange(s.value);
}
@end

// ── Row: Segmented Picker ────────────────────────────────────────────────

@interface KovaRowSegmented : UIView
@property (nonatomic, copy) void (^onChange)(NSInteger);
- (instancetype)initWithTitle:(NSString*)title segments:(NSArray<NSString*>*)segs selected:(NSInteger)sel;
@end
@implementation KovaRowSegmented {
    UILabel *_lbl; UISegmentedControl *_seg;
}
- (instancetype)initWithTitle:(NSString*)title segments:(NSArray<NSString*>*)segs selected:(NSInteger)sel {
    self = [super initWithFrame:CGRectMake(0, 0, 240, 56)];
    if (!self) return nil;
    self.backgroundColor = UIColor.clearColor;

    _lbl = [[UILabel alloc] init];
    _lbl.text = title;
    _lbl.textColor = KovaTextPrimary();
    _lbl.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    [self addSubview:_lbl];

    _seg = [[UISegmentedControl alloc] initWithItems:segs];
    _seg.selectedSegmentIndex = sel;
    _seg.selectedSegmentTintColor = KovaBrandRed(1.0);
    _seg.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    [_seg setTitleTextAttributes:@{NSForegroundColorAttributeName: KovaTextDim(),
                                    NSFontAttributeName: [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold]}
                        forState:UIControlStateNormal];
    [_seg setTitleTextAttributes:@{NSForegroundColorAttributeName: UIColor.whiteColor,
                                    NSFontAttributeName: [UIFont systemFontOfSize:11 weight:UIFontWeightHeavy]}
                        forState:UIControlStateSelected];
    [_seg addTarget:self action:@selector(picked:) forControlEvents:UIControlEventValueChanged];
    [self addSubview:_seg];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    _lbl.frame = CGRectMake(10, 4, w - 20, 16);
    _seg.frame = CGRectMake(10, 22, w - 20, 30);
}
- (void)picked:(UISegmentedControl*)s { if (_onChange) _onChange(s.selectedSegmentIndex); }
@end

// ── Card container ───────────────────────────────────────────────────────

@interface KovaCard : UIView
- (instancetype)initWithTitle:(NSString*)title frame:(CGRect)f;
- (CGFloat)addRow:(UIView*)row height:(CGFloat)h;  // returns new Y inside card
@property (nonatomic, readonly) CGFloat nextY;
@end
@implementation KovaCard {
    UILabel *_titleLabel; UIView *_accent;
    CGFloat _y;
}
- (instancetype)initWithTitle:(NSString*)title frame:(CGRect)f {
    self = [super initWithFrame:f];
    if (!self) return nil;
    self.backgroundColor = KovaBgCard();
    self.layer.cornerRadius = 12;
    self.layer.borderColor = KovaBorder().CGColor;
    self.layer.borderWidth = 1;

    _accent = [[UIView alloc] initWithFrame:CGRectMake(12, 14, 3, 12)];
    _accent.backgroundColor = KovaBrandRed(1.0);
    _accent.layer.cornerRadius = 1.5;
    [self addSubview:_accent];

    _titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(22, 10, f.size.width - 30, 20)];
    _titleLabel.text = [title uppercaseString];
    _titleLabel.textColor = KovaTextPrimary();
    _titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightHeavy];
    _titleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self addSubview:_titleLabel];

    _y = 34;  // header height
    return self;
}
- (CGFloat)addRow:(UIView*)row height:(CGFloat)h {
    row.frame = CGRectMake(4, _y, self.bounds.size.width - 8, h);
    row.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self addSubview:row];
    _y += h + 2;
    return _y;
}
- (CGFloat)nextY { return _y; }
@end

// ── Main menu ────────────────────────────────────────────────────────────

@interface KovaMenu ()
@property (nonatomic, strong) UIView *menuView;
@property (nonatomic, strong) UIView *sidebar;
@property (nonatomic, strong) UIView *contentArea;
@property (nonatomic, strong) UILabel *sectionTitleLabel;
@property (nonatomic, strong) NSMutableArray<UIButton*> *sidebarButtons;
@property (nonatomic, assign) NSInteger activeTabIndex;
@property (nonatomic, assign) BOOL isOpen;
@property (nonatomic, assign) BOOL animating;
@end

@implementation KovaMenu

+ (instancetype)shared {
    static KovaMenu *g = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ g = [[KovaMenu alloc] init]; });
    return g;
}

- (instancetype)init {
    self = [super initWithFrame:CGRectMake(0, 0, 720, 460)];
    if (!self) return nil;
    _activeTabIndex = KovaTabESP;
    _isOpen = NO;
    _animating = NO;
    _sidebarButtons = [NSMutableArray array];
    self.hidden = YES;
    self.alpha = 0;
    self.backgroundColor = UIColor.clearColor;
    [self buildMenu];
    [self rebuildActivePage];
    return self;
}

// Always recenter when the superview/frame changes
- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    [self centerInSuperview];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    // Menu itself doesn't recenter its own subviews here; we only ensure
    // the menu view center stays on the parent.
}
- (void)centerInSuperview {
    if (!self.superview) return;
    CGSize ssz = self.superview.bounds.size;
    CGSize msz = self.bounds.size;
    CGRect f = self.frame;
    f.origin.x = (ssz.width  - msz.width)  * 0.5;
    f.origin.y = (ssz.height - msz.height) * 0.5;
    self.frame = f;
}

// ── Build chrome ────────────────────────────────────────────────────────

- (void)buildMenu {
    _menuView = [[UIView alloc] initWithFrame:self.bounds];
    _menuView.backgroundColor = KovaBgDeep();
    _menuView.layer.cornerRadius = 18;
    _menuView.layer.borderColor = KovaBorder().CGColor;
    _menuView.layer.borderWidth = 1;
    _menuView.layer.shadowColor = UIColor.blackColor.CGColor;
    _menuView.layer.shadowOpacity = 0.55;
    _menuView.layer.shadowOffset = CGSizeMake(0, 14);
    _menuView.layer.shadowRadius = 36;
    _menuView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_menuView];

    // Title bar
    const CGFloat titleH = 42;
    UIView *titleBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, _menuView.bounds.size.width, titleH)];
    titleBar.backgroundColor = KovaBgCard();
    titleBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    titleBar.layer.cornerRadius = 18;
    titleBar.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    [_menuView addSubview:titleBar];

    UIView *accent = [[UIView alloc] initWithFrame:CGRectMake(0, titleH - 1, _menuView.bounds.size.width, 1)];
    accent.backgroundColor = KovaBrandRed(0.55);
    accent.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_menuView addSubview:accent];

    UILabel *brand = [[UILabel alloc] initWithFrame:CGRectMake(20, 10, 180, 22)];
    NSMutableAttributedString *brandAttr = [[NSMutableAttributedString alloc] initWithString:@"KOVAHAX"
                                                                                   attributes:@{
        NSKernAttributeName: @2.0,
        NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightHeavy],
        NSForegroundColorAttributeName: KovaTextPrimary()
    }];
    brand.attributedText = brandAttr;
    [titleBar addSubview:brand];

    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(110, 19, 6, 6)];
    dot.backgroundColor = [UIColor colorWithRed:0.20 green:0.90 blue:0.45 alpha:1.0];
    dot.layer.cornerRadius = 3;
    dot.layer.shadowColor = dot.backgroundColor.CGColor;
    dot.layer.shadowOpacity = 0.9;
    dot.layer.shadowRadius = 4;
    dot.layer.shadowOffset = CGSizeZero;
    [titleBar addSubview:dot];

    UILabel *tag = [[UILabel alloc] initWithFrame:CGRectMake(125, 14, 120, 16)];
    tag.text = @"iOS / 1.6.59";
    tag.textColor = KovaTextMuted();
    tag.font = [UIFont systemFontOfSize:10 weight:UIFontWeightSemibold];
    [titleBar addSubview:tag];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(_menuView.bounds.size.width - 42, 8, 32, 26);
    closeBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    [closeBtn setTitleColor:KovaTextDim() forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    [closeBtn addTarget:self action:@selector(hide) forControlEvents:UIControlEventTouchUpInside];
    [titleBar addSubview:closeBtn];

    // Sidebar
    const CGFloat sideW = 140;
    _sidebar = [[UIView alloc] initWithFrame:CGRectMake(0, titleH, sideW, _menuView.bounds.size.height - titleH)];
    _sidebar.backgroundColor = KovaBgCard();
    _sidebar.autoresizingMask = UIViewAutoresizingFlexibleHeight;
    [_menuView addSubview:_sidebar];

    UIView *sideDiv = [[UIView alloc] initWithFrame:CGRectMake(sideW, titleH, 1, _menuView.bounds.size.height - titleH)];
    sideDiv.backgroundColor = KovaBorder();
    sideDiv.autoresizingMask = UIViewAutoresizingFlexibleHeight;
    [_menuView addSubview:sideDiv];

    NSArray<NSString*> *tabs = @[@"ESP", @"Aimbot", @"Misc"];
    CGFloat ty = 16;
    for (NSInteger i = 0; i < (NSInteger)tabs.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(10, ty, sideW - 20, 42);
        [b setTitle:tabs[i] forState:UIControlStateNormal];
        [b setTitleColor:KovaTextDim() forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightBold];
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.contentEdgeInsets = UIEdgeInsetsMake(0, 16, 0, 0);
        b.layer.cornerRadius = 10;
        b.tag = i;
        [b addTarget:self action:@selector(tappedTab:) forControlEvents:UIControlEventTouchUpInside];
        [_sidebar addSubview:b];
        [_sidebarButtons addObject:b];
        ty += 48;
    }

    // Footer hint
    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(12, _sidebar.bounds.size.height - 42,
                                                                sideW - 24, 32)];
    hint.text = @"2-finger swipe\nto open / close";
    hint.numberOfLines = 2;
    hint.textColor = KovaTextMuted();
    hint.font = [UIFont systemFontOfSize:9 weight:UIFontWeightSemibold];
    hint.autoresizingMask = UIViewAutoresizingFlexibleTopMargin;
    [_sidebar addSubview:hint];

    // Content area (where cards live)
    _sectionTitleLabel = [[UILabel alloc] initWithFrame:
        CGRectMake(sideW + 20, titleH + 10, _menuView.bounds.size.width - sideW - 32, 26)];
    _sectionTitleLabel.textColor = KovaTextPrimary();
    _sectionTitleLabel.font = [UIFont systemFontOfSize:19 weight:UIFontWeightHeavy];
    _sectionTitleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_menuView addSubview:_sectionTitleLabel];

    _contentArea = [[UIView alloc] initWithFrame:
        CGRectMake(sideW + 1, titleH + 42, _menuView.bounds.size.width - sideW - 1,
                   _menuView.bounds.size.height - titleH - 42)];
    _contentArea.backgroundColor = UIColor.clearColor;
    _contentArea.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _contentArea.clipsToBounds = YES;
    [_menuView addSubview:_contentArea];

    [self highlightActiveTab];
}

- (void)highlightActiveTab {
    for (NSInteger i = 0; i < (NSInteger)_sidebarButtons.count; i++) {
        UIButton *b = _sidebarButtons[i];
        BOOL on = (i == _activeTabIndex);
        b.backgroundColor = on ? KovaBrandRed(0.95) : UIColor.clearColor;
        [b setTitleColor:on ? UIColor.whiteColor : KovaTextDim() forState:UIControlStateNormal];
        if (on) {
            b.layer.shadowColor = KovaBrandRed(1.0).CGColor;
            b.layer.shadowOpacity = 0.45;
            b.layer.shadowRadius = 10;
            b.layer.shadowOffset = CGSizeMake(0, 3);
        } else {
            b.layer.shadowOpacity = 0;
        }
    }
    NSArray<NSString*> *titles = @[@"ESP", @"Aimbot", @"Miscellaneous"];
    _sectionTitleLabel.text = titles[_activeTabIndex];
}

- (void)tappedTab:(UIButton*)b {
    _activeTabIndex = b.tag;
    [self highlightActiveTab];
    [self rebuildActivePage];
}

// ── Row factories (bound to Hacks::state by pointer) ────────────────────

- (KovaRowSwitch*)switchTitle:(NSString*)title bind:(BOOL*)bind {
    KovaRowSwitch *r = [[KovaRowSwitch alloc] initWithTitle:title value:*bind];
    r.onChange = ^(BOOL v){ *bind = v; };
    return r;
}
- (KovaRowSlider*)sliderTitle:(NSString*)title min:(float)mn max:(float)mx
                         bind:(float*)bind format:(KovaSliderFmt)fmt {
    KovaRowSlider *r = [[KovaRowSlider alloc] initWithTitle:title min:mn max:mx value:*bind format:fmt];
    r.onChange = ^(float v){ *bind = v; };
    return r;
}
- (KovaRowSegmented*)pickerTitle:(NSString*)title segments:(NSArray<NSString*>*)segs bind:(int*)bind {
    int cur = *bind;
    if (cur < 0 || cur >= (int)segs.count) cur = 0;
    KovaRowSegmented *r = [[KovaRowSegmented alloc] initWithTitle:title segments:segs selected:cur];
    r.onChange = ^(NSInteger v){ *bind = (int)v; };
    return r;
}

// ── Page rebuilds ───────────────────────────────────────────────────────

- (void)rebuildActivePage {
    for (UIView *v in [_contentArea.subviews copy]) [v removeFromSuperview];

    switch (_activeTabIndex) {
        case KovaTabESP:    [self buildESPPage];  break;
        case KovaTabAim:    [self buildAimPage];  break;
        case KovaTabMisc:   [self buildMiscPage]; break;
    }
}

// Card grid geometry: two columns of 270 wide with 14px padding.
// Card heights vary; we lay out cards in a 2-column flow.
- (CGRect)cardFrameAtCol:(int)col row:(int)row height:(CGFloat)h {
    const CGFloat pad = 12;
    const CGFloat colW = (_contentArea.bounds.size.width - pad * 3) * 0.5;
    CGFloat x = pad + col * (colW + pad);
    // rows are tracked by caller — we just compute y from running offsets
    (void)row;
    return CGRectMake(x, 0, colW, h);
}

static void LayoutCardInColumn(KovaCard *card, UIView *content, int col, CGFloat *colY, CGFloat colW) {
    const CGFloat pad = 12;
    CGFloat x = pad + col * (colW + pad);
    card.frame = CGRectMake(x, colY[col], colW, card.frame.size.height);
    [content addSubview:card];
    colY[col] += card.frame.size.height + pad;
}

- (void)buildESPPage {
    const CGFloat pad = 12;
    const CGFloat colW = (_contentArea.bounds.size.width - pad * 3) * 0.5;
    CGFloat colY[2] = { pad, pad };

    // Card: Core Visuals
    {
        KovaCard *c = [[KovaCard alloc] initWithTitle:@"Visuals" frame:CGRectMake(0, 0, colW, 214)];
        [c addRow:[self switchTitle:@"ESP Master"   bind:&Hacks::state.esp]         height:32];
        [c addRow:[self switchTitle:@"Boxes"        bind:&Hacks::state.espBox]      height:32];
        [c addRow:[self switchTitle:@"Health Bar"   bind:&Hacks::state.espHealth]   height:32];
        [c addRow:[self switchTitle:@"Skeleton"     bind:&Hacks::state.espSkeleton] height:32];
        [c addRow:[self switchTitle:@"Head Dot"     bind:&Hacks::state.espHeadDot]  height:32];
        LayoutCardInColumn(c, _contentArea, 0, colY, colW);
    }

    // Card: Info
    {
        KovaCard *c = [[KovaCard alloc] initWithTitle:@"Info" frame:CGRectMake(0, 0, colW, 178)];
        [c addRow:[self switchTitle:@"Name"          bind:&Hacks::state.espName]       height:32];
        [c addRow:[self switchTitle:@"Distance"      bind:&Hacks::state.espDistance]   height:32];
        [c addRow:[self switchTitle:@"Enemy Count"   bind:&Hacks::state.espCount]      height:32];
        [c addRow:[self switchTitle:@"Snap Tracer"   bind:&Hacks::state.espLine]       height:32];
        LayoutCardInColumn(c, _contentArea, 1, colY, colW);
    }

    // Card: Range & Thickness
    {
        KovaCard *c = [[KovaCard alloc] initWithTitle:@"Range" frame:CGRectMake(0, 0, colW, 150)];
        [c addRow:[self sliderTitle:@"Max Distance" min:30 max:800 bind:&Hacks::state.espMaxDistance format:KovaFmtMeters] height:52];
        [c addRow:[self sliderTitle:@"Line Thickness" min:1.0 max:5.0 bind:&Hacks::state.espThickness format:KovaFmtOneDec] height:52];
        LayoutCardInColumn(c, _contentArea, 0, colY, colW);
    }

    // Card: Colors & Visibility
    {
        KovaCard *c = [[KovaCard alloc] initWithTitle:@"Color & Visibility" frame:CGRectMake(0, 0, colW, 238)];
        [c addRow:[self switchTitle:@"Visibility Color" bind:&Hacks::state.espVisibility] height:32];
        [c addRow:[self sliderTitle:@"Red"   min:0 max:1.0 bind:&Hacks::state.espColorR format:KovaFmtOneDec] height:52];
        [c addRow:[self sliderTitle:@"Green" min:0 max:1.0 bind:&Hacks::state.espColorG format:KovaFmtOneDec] height:52];
        [c addRow:[self sliderTitle:@"Blue"  min:0 max:1.0 bind:&Hacks::state.espColorB format:KovaFmtOneDec] height:52];
        LayoutCardInColumn(c, _contentArea, 1, colY, colW);
    }
}

- (void)buildAimPage {
    const CGFloat pad = 12;
    const CGFloat colW = (_contentArea.bounds.size.width - pad * 3) * 0.5;
    CGFloat colY[2] = { pad, pad };

    // Card: Core
    {
        KovaCard *c = [[KovaCard alloc] initWithTitle:@"Core" frame:CGRectMake(0, 0, colW, 214)];
        [c addRow:[self switchTitle:@"Aimbot"        bind:&Hacks::state.aimbot]         height:32];
        [c addRow:[self switchTitle:@"Visible Only"  bind:&Hacks::state.aimVisibleOnly] height:32];
        [c addRow:[self switchTitle:@"No Recoil"     bind:&Hacks::state.aimNoRecoil]    height:32];
        [c addRow:[self switchTitle:@"Hide FOV Ring" bind:&Hacks::state.hideFov]        height:32];
        [c addRow:[self switchTitle:@"Bullet Tracer" bind:&Hacks::state.bulletTrack]    height:32];
        LayoutCardInColumn(c, _contentArea, 0, colY, colW);
    }

    // Card: Target
    {
        KovaCard *c = [[KovaCard alloc] initWithTitle:@"Target" frame:CGRectMake(0, 0, colW, 102)];
        [c addRow:[self pickerTitle:@"Body Zone" segments:@[@"Head",@"Chest",@"Legs",@"Random"]
                              bind:&Hacks::state.aimTarget] height:58];
        LayoutCardInColumn(c, _contentArea, 1, colY, colW);
    }

    // Card: Tuning
    {
        KovaCard *c = [[KovaCard alloc] initWithTitle:@"Tuning" frame:CGRectMake(0, 0, colW, 150)];
        [c addRow:[self sliderTitle:@"FOV Radius"  min:20  max:400 bind:&Hacks::state.aimFov format:KovaFmtPixelsPx] height:52];
        [c addRow:[self sliderTitle:@"Smoothing"   min:0   max:100 bind:&Hacks::state.aim    format:KovaFmtPercent] height:52];
        LayoutCardInColumn(c, _contentArea, 0, colY, colW);
    }

    // Card: Hit Assist (hitbox)
    {
        KovaCard *c = [[KovaCard alloc] initWithTitle:@"Hit Assist" frame:CGRectMake(0, 0, colW, 126)];
        [c addRow:[self switchTitle:@"Expand Hitbox" bind:&Hacks::state.hitboxEnabled] height:32];
        [c addRow:[self sliderTitle:@"Hit Scale" min:1.0 max:3.0 bind:&Hacks::state.hitboxScale format:KovaFmtMultiX] height:52];
        LayoutCardInColumn(c, _contentArea, 1, colY, colW);
    }
}

- (void)buildMiscPage {
    const CGFloat pad = 12;
    const CGFloat colW = (_contentArea.bounds.size.width - pad * 3) * 0.5;
    CGFloat colY[2] = { pad, pad };

    {
        KovaCard *c = [[KovaCard alloc] initWithTitle:@"Time" frame:CGRectMake(0, 0, colW, 126)];
        [c addRow:[self switchTitle:@"Time Speed"   bind:&Hacks::state.timeSpeedEnabled] height:32];
        [c addRow:[self sliderTitle:@"Speed"        min:1.0 max:5.0 bind:&Hacks::state.timeSpeed format:KovaFmtMultiX] height:52];
        LayoutCardInColumn(c, _contentArea, 0, colY, colW);
    }

    {
        KovaCard *c = [[KovaCard alloc] initWithTitle:@"Overlay" frame:CGRectMake(0, 0, colW, 74)];
        [c addRow:[self switchTitle:@"Watermark" bind:&Hacks::state.watermark] height:32];
        LayoutCardInColumn(c, _contentArea, 1, colY, colW);
    }

    {
        KovaCard *c = [[KovaCard alloc] initWithTitle:@"Diagnostics" frame:CGRectMake(0, 0, colW, 148)];
        UILabel *note = [[UILabel alloc] initWithFrame:CGRectMake(14, 40, c.bounds.size.width - 28, 96)];
        note.numberOfLines = 0;
        note.textColor = KovaTextDim();
        note.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightRegular];
        note.text = [NSString stringWithFormat:
            @"base  0x%lx\n"
            @"offsets  %@\n"
            @"unity  %@\n"
            @"match  %@\n"
            @"esp    %s",
            (unsigned long)KovaGM::CodmBase(),
            Offsets::EspReady() ? @"ok" : @"—",
            Unity::Ready() ? @"ok" : @"—",
            Unity::InMatch() ? @"ok" : @"—",
            ESP::LastSkipReason()];
        [c addSubview:note];
        LayoutCardInColumn(c, _contentArea, 0, colY, colW);
    }
}

// ── Show / hide / toggle with smooth animation ──────────────────────────

- (void)toggle { if (_isOpen) [self hide]; else [self show]; }

- (void)show {
    if (_animating || _isOpen) return;
    _animating = YES;
    _isOpen = YES;

    if (_activeTabIndex == KovaTabMisc) [self rebuildActivePage];
    [self centerInSuperview];

    self.hidden = NO;
    self.alpha = 0;
    _menuView.transform = CGAffineTransformMakeScale(0.94, 0.94);
    [self.superview bringSubviewToFront:self];

    [UIView animateWithDuration:0.22
                          delay:0
         usingSpringWithDamping:0.92
          initialSpringVelocity:0.7
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{
        self.alpha = 1;
        self->_menuView.transform = CGAffineTransformIdentity;
    } completion:^(BOOL finished){
        (void)finished;
        self->_animating = NO;
    }];
}

- (void)hide {
    if (_animating || !_isOpen) return;
    _animating = YES;
    _isOpen = NO;

    [UIView animateWithDuration:0.18
                          delay:0
                        options:UIViewAnimationOptionCurveEaseIn
                     animations:^{
        self.alpha = 0;
        self->_menuView.transform = CGAffineTransformMakeScale(0.94, 0.94);
    } completion:^(BOOL finished){
        (void)finished;
        self.hidden = YES;
        self->_menuView.transform = CGAffineTransformIdentity;
        self->_animating = NO;
    }];
}

@end
