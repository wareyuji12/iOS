// ============================================================================
// KovaMenu — port of kemhour's K_ca2863 main menu VC.
//
// Mirrors his ivar layout:
//   - menuView, displayLink, menuGesture (edge-swipe)
//   - activeTabIndex (0=ESP 1=Aim 2=Memory 3=Misc)
//   - sidebarButtons (NSArray<UIButton>) — one per tab
//   - 4 pages: espPage, aimPage, memoryPage, miscPage (UIView containers)
//   - searchResultsPage (UIScrollView)
//   - searchField, searchBox
//   - value labels pool: fovSizeValueLabel, aimStrengthValueLabel, etc.
//   - buttons (NSDict key → UIButton) for programmatic row lookup
//   - searchableItems (NSMutableArray for search index)
//
// Mirrors his builder methods (by shape, not name):
//   KovaBuildSwitch   → m_6ba058:toggleID:y:bW:x:parent:
//   KovaBuildSlider   → m_368139:...:min:max:value:...
//   KovaBuildButton   → m_210858:frame:action:
//   KovaBuildSection  → m_584e8e:y:x:parent:
// ============================================================================
#import "KovaMenu.h"
#import <QuartzCore/QuartzCore.h>
#include "../Hacks/Hacks.h"

typedef NS_ENUM(NSInteger, KovaTab) {
    KovaTabESP    = 0,
    KovaTabAim    = 1,
    KovaTabMemory = 2,
    KovaTabMisc   = 3,
};

// ---------------------------------------------------------------------------
// Row widgets (match kemhour's layout — label left, control right)
// ---------------------------------------------------------------------------
@interface KovaRowSwitch : UIView
@property (nonatomic, copy) void (^onChange)(BOOL);
- (instancetype)initWithTitle:(NSString*)title value:(BOOL)v;
@end
@implementation KovaRowSwitch {
    UISwitch *_sw; UILabel *_lbl;
}
- (instancetype)initWithTitle:(NSString*)title value:(BOOL)v {
    self = [super initWithFrame:CGRectMake(0, 0, 240, 34)];
    if (!self) return nil;
    _lbl = [[UILabel alloc] init];
    _lbl.text = title;
    _lbl.textColor = UIColor.whiteColor;
    _lbl.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    [self addSubview:_lbl];

    _sw = [[UISwitch alloc] init];
    _sw.on = v;
    _sw.onTintColor = [UIColor colorWithRed:0.9 green:0.12 blue:0.12 alpha:1.0];
    _sw.transform = CGAffineTransformMakeScale(0.72, 0.72);
    [_sw addTarget:self action:@selector(flipped:) forControlEvents:UIControlEventValueChanged];
    [self addSubview:_sw];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _lbl.frame = CGRectMake(12, 6, self.bounds.size.width - 70, 22);
    CGSize sz = CGSizeMake(_sw.intrinsicContentSize.width * 0.72, _sw.intrinsicContentSize.height * 0.72);
    _sw.frame = CGRectMake(self.bounds.size.width - sz.width - 10,
                            (self.bounds.size.height - sz.height) * 0.5,
                            sz.width, sz.height);
}
- (void)flipped:(UISwitch*)s { if (_onChange) _onChange(s.isOn); }
@end

@interface KovaRowSlider : UIView
@property (nonatomic, copy) void (^onChange)(float);
@property (nonatomic, strong) UILabel *valLabel;
- (instancetype)initWithTitle:(NSString*)title min:(float)mn max:(float)mx value:(float)v;
@end
@implementation KovaRowSlider {
    UILabel *_lbl; UISlider *_sl;
}
- (instancetype)initWithTitle:(NSString*)title min:(float)mn max:(float)mx value:(float)v {
    self = [super initWithFrame:CGRectMake(0, 0, 240, 52)];
    if (!self) return nil;
    _lbl = [[UILabel alloc] init];
    _lbl.text = title;
    _lbl.textColor = UIColor.whiteColor;
    _lbl.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    [self addSubview:_lbl];

    _valLabel = [[UILabel alloc] init];
    _valLabel.textColor = [UIColor colorWithWhite:1 alpha:0.75];
    _valLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightRegular];
    _valLabel.textAlignment = NSTextAlignmentRight;
    _valLabel.text = [NSString stringWithFormat:@"%.0f", v];
    [self addSubview:_valLabel];

    _sl = [[UISlider alloc] init];
    _sl.minimumValue = mn; _sl.maximumValue = mx; _sl.value = v;
    _sl.minimumTrackTintColor = [UIColor colorWithRed:0.9 green:0.12 blue:0.12 alpha:1.0];
    _sl.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.18];
    [_sl addTarget:self action:@selector(dragged:) forControlEvents:UIControlEventValueChanged];
    [self addSubview:_sl];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    _lbl.frame     = CGRectMake(12, 2, w - 70, 16);
    _valLabel.frame = CGRectMake(w - 58, 2, 46, 16);
    _sl.frame       = CGRectMake(12, 22, w - 24, 22);
}
- (void)dragged:(UISlider*)s {
    _valLabel.text = [NSString stringWithFormat:@"%.0f", s.value];
    if (_onChange) _onChange(s.value);
}
@end

// ---------------------------------------------------------------------------
// KovaEdgeSwipe — port of K_547924: pan recognizer that only fires when the
// touch starts near the left or right screen edge, with a travel threshold.
// ---------------------------------------------------------------------------
@interface KovaEdgeSwipe : UIPanGestureRecognizer
@property (nonatomic, assign) BOOL fromLeftEdge;
@property (nonatomic, assign) CGFloat edgeWidth;
@end
@implementation KovaEdgeSwipe
- (instancetype)initWithTarget:(id)t action:(SEL)a {
    self = [super initWithTarget:t action:a];
    if (!self) return nil;
    _edgeWidth = 24;
    self.maximumNumberOfTouches = 1;
    self.minimumNumberOfTouches = 1;
    return self;
}
- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
    UITouch *t = [touches anyObject];
    CGPoint p = [t locationInView:self.view];
    CGFloat w = self.view.bounds.size.width;
    _fromLeftEdge = (p.x < _edgeWidth);
    BOOL fromRightEdge = (p.x > w - _edgeWidth);
    if (!_fromLeftEdge && !fromRightEdge) {
        self.state = UIGestureRecognizerStateFailed;
        return;
    }
    [super touchesBegan:touches withEvent:event];
}
@end

// ---------------------------------------------------------------------------
// KovaMenu — the main VC view
// ---------------------------------------------------------------------------
@interface KovaMenu () <UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIView *menuView;
@property (nonatomic, strong) UIView *sidebar;
@property (nonatomic, strong) UIScrollView *content;
@property (nonatomic, strong) UILabel  *sectionTitleLabel;
@property (nonatomic, strong) UIView   *searchBox;
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) NSMutableArray<UIButton*> *sidebarButtons;
@property (nonatomic, strong) NSMutableDictionary *buttons;        // key → UIView (row)
@property (nonatomic, strong) NSMutableArray *searchableItems;     // feature index
@property (nonatomic, assign) NSInteger activeTabIndex;
@property (nonatomic, assign) BOOL isOpen;
@property (nonatomic, assign) CGPoint dragStart;
@property (nonatomic, assign) CGPoint dragOrigin;
@property (nonatomic, strong) KovaEdgeSwipe *menuGesture;
@end

@implementation KovaMenu

+ (instancetype)shared {
    static KovaMenu *g = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ g = [[KovaMenu alloc] init]; });
    return g;
}

- (instancetype)init {
    self = [super initWithFrame:CGRectMake(40, 40, 560, 340)];
    if (!self) return nil;
    _activeTabIndex = KovaTabESP;
    _isOpen = NO;
    _sidebarButtons = [NSMutableArray array];
    _buttons = [NSMutableDictionary dictionary];
    _searchableItems = [NSMutableArray array];
    self.hidden = YES;
    self.backgroundColor = UIColor.clearColor;
    [self buildMenu];
    [self rebuildActivePage];
    return self;
}

// ---- builder helpers (match kemhour's naming by shape) ----
- (UIView*)buildSection:(NSString*)title inParent:(UIView*)parent atY:(CGFloat)y {
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(12, y, parent.bounds.size.width - 24, 16)];
    lbl.text = [title uppercaseString];
    lbl.textColor = [UIColor colorWithWhite:1 alpha:0.5];
    lbl.font = [UIFont systemFontOfSize:10 weight:UIFontWeightBold];
    lbl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [parent addSubview:lbl];
    return lbl;
}

- (KovaRowSwitch*)buildSwitch:(NSString*)title bind:(BOOL*)bind key:(NSString*)key
                         into:(UIView*)parent atY:(CGFloat)y {
    KovaRowSwitch *row = [[KovaRowSwitch alloc] initWithTitle:title value:*bind];
    row.frame = CGRectMake(6, y, parent.bounds.size.width - 12, 34);
    row.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    row.onChange = ^(BOOL v){ *bind = v; };
    [parent addSubview:row];
    if (key) {
        _buttons[key] = row;
        [_searchableItems addObject:@{@"title":title, @"key":key, @"tab":@(_activeTabIndex)}];
    }
    return row;
}

- (KovaRowSlider*)buildSlider:(NSString*)title min:(float)mn max:(float)mx bind:(float*)bind
                          key:(NSString*)key into:(UIView*)parent atY:(CGFloat)y {
    KovaRowSlider *row = [[KovaRowSlider alloc] initWithTitle:title min:mn max:mx value:*bind];
    row.frame = CGRectMake(6, y, parent.bounds.size.width - 12, 52);
    row.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    row.onChange = ^(float v){ *bind = v; };
    [parent addSubview:row];
    if (key) {
        _buttons[key] = row;
        [_searchableItems addObject:@{@"title":title, @"key":key, @"tab":@(_activeTabIndex)}];
    }
    return row;
}

// ---- menu construction ----
- (void)buildMenu {
    _menuView = [[UIView alloc] initWithFrame:self.bounds];
    _menuView.backgroundColor = [UIColor colorWithWhite:0.07 alpha:0.96];
    _menuView.layer.cornerRadius = 14;
    _menuView.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.1].CGColor;
    _menuView.layer.borderWidth = 1;
    _menuView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_menuView];

    // Title bar (drag handle)
    UIView *titleBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, _menuView.bounds.size.width, 34)];
    titleBar.backgroundColor = [UIColor colorWithWhite:0.04 alpha:1];
    titleBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    titleBar.layer.cornerRadius = 14;
    titleBar.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    [_menuView addSubview:titleBar];

    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(14, 6, 200, 22)];
    t.text = @"KovaHax";
    t.textColor = UIColor.whiteColor;
    t.font = [UIFont systemFontOfSize:14 weight:UIFontWeightBold];
    [titleBar addSubview:t];

    // Status dot (session alive indicator)
    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(90, 13, 8, 8)];
    dot.backgroundColor = [UIColor colorWithRed:0.12 green:0.9 blue:0.4 alpha:1.0];
    dot.layer.cornerRadius = 4;
    [titleBar addSubview:dot];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(_menuView.bounds.size.width - 38, 4, 32, 26);
    closeBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    [closeBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    [closeBtn addTarget:self action:@selector(hide) forControlEvents:UIControlEventTouchUpInside];
    [titleBar addSubview:closeBtn];

    UIPanGestureRecognizer *drag = [[UIPanGestureRecognizer alloc]
        initWithTarget:self action:@selector(dragTitle:)];
    [titleBar addGestureRecognizer:drag];

    // Sidebar (ESP / Aim / Memory / Misc)
    const CGFloat sideW = 108;
    _sidebar = [[UIView alloc] initWithFrame:CGRectMake(0, 34, sideW, _menuView.bounds.size.height - 34)];
    _sidebar.backgroundColor = [UIColor colorWithWhite:0.05 alpha:1];
    _sidebar.autoresizingMask = UIViewAutoresizingFlexibleHeight;
    [_menuView addSubview:_sidebar];

    NSArray<NSString*> *tabs = @[@"ESP", @"Aimbot", @"Memory", @"Misc"];
    CGFloat ty = 10;
    for (NSInteger i = 0; i < (NSInteger)tabs.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(6, ty, sideW - 12, 34);
        [b setTitle:tabs[i] forState:UIControlStateNormal];
        [b setTitleColor:[UIColor colorWithWhite:0.7 alpha:1] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.contentEdgeInsets = UIEdgeInsetsMake(0, 10, 0, 0);
        b.layer.cornerRadius = 7;
        b.tag = i;
        [b addTarget:self action:@selector(tappedTab:) forControlEvents:UIControlEventTouchUpInside];
        [_sidebar addSubview:b];
        [_sidebarButtons addObject:b];
        ty += 38;
    }

    // Section title bar across the top of the content pane
    _sectionTitleLabel = [[UILabel alloc] initWithFrame:
        CGRectMake(sideW + 12, 38, _menuView.bounds.size.width - sideW - 24, 24)];
    _sectionTitleLabel.textColor = UIColor.whiteColor;
    _sectionTitleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightBold];
    _sectionTitleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_menuView addSubview:_sectionTitleLabel];

    // Content scroll view
    _content = [[UIScrollView alloc] initWithFrame:
        CGRectMake(sideW, 64, _menuView.bounds.size.width - sideW,
                   _menuView.bounds.size.height - 64)];
    _content.backgroundColor = UIColor.clearColor;
    _content.showsVerticalScrollIndicator = YES;
    _content.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_menuView addSubview:_content];

    [self highlightActiveTab];
}

- (void)highlightActiveTab {
    for (NSInteger i = 0; i < (NSInteger)_sidebarButtons.count; i++) {
        UIButton *b = _sidebarButtons[i];
        BOOL on = (i == _activeTabIndex);
        b.backgroundColor = on ? [UIColor colorWithRed:0.9 green:0.12 blue:0.12 alpha:0.5]
                                : UIColor.clearColor;
        [b setTitleColor:on ? UIColor.whiteColor : [UIColor colorWithWhite:0.7 alpha:1]
                 forState:UIControlStateNormal];
    }
    NSArray<NSString*> *titles = @[@"ESP", @"Aimbot", @"Memory", @"Misc"];
    _sectionTitleLabel.text = titles[_activeTabIndex];
}

- (void)tappedTab:(UIButton*)b {
    _activeTabIndex = b.tag;
    [self highlightActiveTab];
    [self rebuildActivePage];
}

- (void)rebuildActivePage {
    for (UIView *v in [_content.subviews copy]) [v removeFromSuperview];
    CGFloat y = 4;

    switch (_activeTabIndex) {
        case KovaTabESP: {
            [self buildSection:@"General" inParent:_content atY:y]; y += 20;
            [self buildSwitch:@"ESP Master"  bind:&Hacks::state.esp         key:@"esp.master" into:_content atY:y]; y += 36;
            [self buildSwitch:@"Box"         bind:&Hacks::state.espBox      key:@"esp.box"    into:_content atY:y]; y += 36;
            [self buildSwitch:@"Health Bar"  bind:&Hacks::state.espHealth   key:@"esp.health" into:_content atY:y]; y += 36;
            [self buildSwitch:@"Skeleton"    bind:&Hacks::state.espSkeleton key:@"esp.skel"   into:_content atY:y]; y += 36;
            [self buildSwitch:@"Name"        bind:&Hacks::state.espName     key:@"esp.name"   into:_content atY:y]; y += 36;
            [self buildSwitch:@"Distance"    bind:&Hacks::state.espDistance key:@"esp.dist"   into:_content atY:y]; y += 36;
            [self buildSwitch:@"Tracer Line" bind:&Hacks::state.espLine     key:@"esp.line"   into:_content atY:y]; y += 36;
            [self buildSwitch:@"Enemy Count" bind:&Hacks::state.espCount    key:@"esp.count"  into:_content atY:y]; y += 36;
            [self buildSwitch:@"Debug: Draw ALL" bind:&Hacks::state.espDebugAll key:@"esp.debugall" into:_content atY:y]; y += 44;
        } break;

        case KovaTabAim: {
            [self buildSection:@"Aim Assist" inParent:_content atY:y]; y += 20;
            [self buildSwitch:@"Aim Assist" bind:&Hacks::state.aimbot      key:@"aim.master" into:_content atY:y]; y += 36;
            [self buildSwitch:@"Hide FOV"   bind:&Hacks::state.hideFov     key:@"aim.hidefov" into:_content atY:y]; y += 36;
            [self buildSwitch:@"Bullet Trk" bind:&Hacks::state.bulletTrack key:@"aim.btrack" into:_content atY:y]; y += 40;
            [self buildSlider:@"FOV Radius"  min:20.f max:400.f bind:&Hacks::state.aimFov key:@"aim.fov"    into:_content atY:y]; y += 56;
            [self buildSlider:@"Smoothing %" min:0.f  max:100.f bind:&Hacks::state.aim    key:@"aim.smooth" into:_content atY:y]; y += 60;
        } break;

        case KovaTabMemory: {
            [self buildSection:@"Memory diagnostics" inParent:_content atY:y]; y += 20;
            UILabel *note = [[UILabel alloc] initWithFrame:CGRectMake(12, y, _content.bounds.size.width - 24, 100)];
            note.numberOfLines = 0;
            note.textColor = [UIColor colorWithWhite:1 alpha:0.6];
            note.font = [UIFont systemFontOfSize:12];
            note.text = @"Offsets: unresolved\nAnogs mapped: see console\nvm_read: ready\nvm_write: ready";
            [_content addSubview:note];
            y += 108;
        } break;

        case KovaTabMisc: {
            [self buildSection:@"Overlay" inParent:_content atY:y]; y += 20;
            UILabel *note = [[UILabel alloc] initWithFrame:CGRectMake(12, y, _content.bounds.size.width - 24, 20)];
            note.text = @"nothing yet";
            note.textColor = [UIColor colorWithWhite:1 alpha:0.5];
            note.font = [UIFont systemFontOfSize:12];
            [_content addSubview:note];
            y += 26;
        } break;
    }
    _content.contentSize = CGSizeMake(_content.bounds.size.width, y + 12);
}

- (void)dragTitle:(UIPanGestureRecognizer*)g {
    UIView *v = self;
    if (g.state == UIGestureRecognizerStateBegan) {
        _dragStart  = [g locationInView:v.superview];
        _dragOrigin = v.frame.origin;
    } else if (g.state == UIGestureRecognizerStateChanged) {
        CGPoint p = [g locationInView:v.superview];
        CGRect f = v.frame;
        f.origin.x = _dragOrigin.x + (p.x - _dragStart.x);
        f.origin.y = _dragOrigin.y + (p.y - _dragStart.y);
        v.frame = f;
    }
}

- (void)toggle { if (_isOpen) [self hide]; else [self show]; }
- (void)show   { _isOpen = YES; self.hidden = NO; [_menuView.superview bringSubviewToFront:_menuView]; }
- (void)hide   { _isOpen = NO; self.hidden = YES; }

@end
