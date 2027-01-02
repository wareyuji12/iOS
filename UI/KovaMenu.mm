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
    KovaTabMemory = 2,
    KovaTabMisc   = 3,
};

// Brand palette — modernized
static UIColor* KovaBrandRed(CGFloat a)    { return [UIColor colorWithRed:0.95 green:0.20 blue:0.25 alpha:a]; }
static UIColor* KovaBgDeep()               { return [UIColor colorWithRed:0.05 green:0.05 blue:0.07 alpha:0.97]; }
static UIColor* KovaBgCard()               { return [UIColor colorWithRed:0.09 green:0.09 blue:0.12 alpha:1.0]; }
static UIColor* KovaBorder()               { return [UIColor colorWithWhite:1 alpha:0.10]; }
static UIColor* KovaTextDim()              { return [UIColor colorWithWhite:1 alpha:0.60]; }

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
    _lbl = [[UILabel alloc] init];
    _lbl.text = title;
    _lbl.textColor = UIColor.whiteColor;
    _lbl.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    [self addSubview:_lbl];

    _seg = [[UISegmentedControl alloc] initWithItems:segs];
    _seg.selectedSegmentIndex = sel;
    if (@available(iOS 13.0, *)) {
        _seg.selectedSegmentTintColor = KovaBrandRed(1.0);
        _seg.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
        [_seg setTitleTextAttributes:@{NSForegroundColorAttributeName: UIColor.whiteColor} forState:UIControlStateNormal];
        [_seg setTitleTextAttributes:@{NSForegroundColorAttributeName: UIColor.whiteColor} forState:UIControlStateSelected];
    }
    [_seg addTarget:self action:@selector(picked:) forControlEvents:UIControlEventValueChanged];
    [self addSubview:_seg];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    _lbl.frame = CGRectMake(12, 4, w - 24, 16);
    _seg.frame = CGRectMake(12, 24, w - 24, 28);
}
- (void)picked:(UISegmentedControl*)s { if (_onChange) _onChange(s.selectedSegmentIndex); }
@end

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
    self.backgroundColor = [UIColor colorWithWhite:1 alpha:0.03];
    self.layer.cornerRadius = 8;
    _lbl = [[UILabel alloc] init];
    _lbl.text = title;
    _lbl.textColor = UIColor.whiteColor;
    _lbl.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    [self addSubview:_lbl];

    _sw = [[UISwitch alloc] init];
    _sw.on = v;
    _sw.onTintColor = KovaBrandRed(1.0);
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

    self.backgroundColor = [UIColor colorWithWhite:1 alpha:0.03];
    self.layer.cornerRadius = 8;
    _sl = [[UISlider alloc] init];
    _sl.minimumValue = mn; _sl.maximumValue = mx; _sl.value = v;
    _sl.minimumTrackTintColor = KovaBrandRed(1.0);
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

@interface KovaMenu () <UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIView *menuView;
@property (nonatomic, strong) UIView *sidebar;
@property (nonatomic, strong) UIScrollView *content;
@property (nonatomic, strong) UILabel  *sectionTitleLabel;
@property (nonatomic, strong) UIView   *searchBox;
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) NSMutableArray<UIButton*> *sidebarButtons;
@property (nonatomic, strong) NSMutableDictionary *buttons;
@property (nonatomic, strong) NSMutableArray *searchableItems;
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

- (UIView*)buildSection:(NSString*)title inParent:(UIView*)parent atY:(CGFloat)y {
    // Accent bar + uppercase label (Figma-style section header)
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(12, y + 3, 3, 12)];
    bar.backgroundColor = KovaBrandRed(1.0);
    bar.layer.cornerRadius = 1.5;
    [parent addSubview:bar];

    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(22, y, parent.bounds.size.width - 34, 18)];
    lbl.text = [title uppercaseString];
    lbl.textColor = UIColor.whiteColor;
    lbl.font = [UIFont systemFontOfSize:11 weight:UIFontWeightHeavy];
    lbl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [parent addSubview:lbl];
    return lbl;
}

- (KovaRowSegmented*)buildPicker:(NSString*)title segments:(NSArray<NSString*>*)segs
                            bind:(int*)bind key:(NSString*)key into:(UIView*)parent atY:(CGFloat)y {
    KovaRowSegmented *row = [[KovaRowSegmented alloc] initWithTitle:title segments:segs selected:*bind];
    row.frame = CGRectMake(6, y, parent.bounds.size.width - 12, 56);
    row.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    row.onChange = ^(NSInteger v){ *bind = (int)v; };
    [parent addSubview:row];
    if (key) {
        _buttons[key] = row;
        [_searchableItems addObject:@{@"title":title, @"key":key, @"tab":@(_activeTabIndex)}];
    }
    return row;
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

- (void)buildMenu {
    _menuView = [[UIView alloc] initWithFrame:self.bounds];
    _menuView.backgroundColor = KovaBgDeep();
    _menuView.layer.cornerRadius = 16;
    _menuView.layer.borderColor = KovaBorder().CGColor;
    _menuView.layer.borderWidth = 1;
    _menuView.layer.shadowColor = UIColor.blackColor.CGColor;
    _menuView.layer.shadowOpacity = 0.5;
    _menuView.layer.shadowOffset = CGSizeMake(0, 10);
    _menuView.layer.shadowRadius = 30;
    _menuView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_menuView];

    UIView *titleBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, _menuView.bounds.size.width, 38)];
    titleBar.backgroundColor = KovaBgCard();
    titleBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    titleBar.layer.cornerRadius = 16;
    titleBar.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    [_menuView addSubview:titleBar];

    // Red accent strip under the title bar (signature Figma-feel)
    UIView *accent = [[UIView alloc] initWithFrame:CGRectMake(0, 37, _menuView.bounds.size.width, 1)];
    accent.backgroundColor = KovaBrandRed(0.6);
    accent.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_menuView addSubview:accent];

    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(16, 8, 200, 22)];
    t.text = @"KovaHax";
    t.textColor = UIColor.whiteColor;
    t.font = [UIFont systemFontOfSize:15 weight:UIFontWeightHeavy];
    [titleBar addSubview:t];

    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(100, 16, 7, 7)];
    dot.backgroundColor = [UIColor colorWithRed:0.20 green:0.90 blue:0.45 alpha:1.0];
    dot.layer.cornerRadius = 3.5;
    dot.layer.shadowColor = dot.backgroundColor.CGColor;
    dot.layer.shadowOpacity = 0.9;
    dot.layer.shadowRadius = 4;
    dot.layer.shadowOffset = CGSizeZero;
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

    const CGFloat sideW = 112;
    _sidebar = [[UIView alloc] initWithFrame:CGRectMake(0, 38, sideW, _menuView.bounds.size.height - 38)];
    _sidebar.backgroundColor = KovaBgCard();
    _sidebar.autoresizingMask = UIViewAutoresizingFlexibleHeight;
    [_menuView addSubview:_sidebar];

    UIView *sidebarDivider = [[UIView alloc] initWithFrame:CGRectMake(sideW, 38, 1, _menuView.bounds.size.height - 38)];
    sidebarDivider.backgroundColor = KovaBorder();
    sidebarDivider.autoresizingMask = UIViewAutoresizingFlexibleHeight;
    [_menuView addSubview:sidebarDivider];

    NSArray<NSString*> *tabs = @[@"ESP", @"Aimbot", @"Memory", @"Misc"];
    CGFloat ty = 12;
    for (NSInteger i = 0; i < (NSInteger)tabs.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(8, ty, sideW - 16, 38);
        [b setTitle:tabs[i] forState:UIControlStateNormal];
        [b setTitleColor:KovaTextDim() forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 0);
        b.layer.cornerRadius = 9;
        b.tag = i;
        [b addTarget:self action:@selector(tappedTab:) forControlEvents:UIControlEventTouchUpInside];
        [_sidebar addSubview:b];
        [_sidebarButtons addObject:b];
        ty += 44;
    }

    _sectionTitleLabel = [[UILabel alloc] initWithFrame:
        CGRectMake(sideW + 16, 46, _menuView.bounds.size.width - sideW - 28, 26)];
    _sectionTitleLabel.textColor = UIColor.whiteColor;
    _sectionTitleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightHeavy];
    _sectionTitleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_menuView addSubview:_sectionTitleLabel];

    _content = [[UIScrollView alloc] initWithFrame:
        CGRectMake(sideW + 1, 78, _menuView.bounds.size.width - sideW - 1,
                   _menuView.bounds.size.height - 78)];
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
        b.backgroundColor = on ? KovaBrandRed(0.92) : UIColor.clearColor;
        [b setTitleColor:on ? UIColor.whiteColor : KovaTextDim()
                 forState:UIControlStateNormal];
        if (on) {
            b.layer.shadowColor = KovaBrandRed(1.0).CGColor;
            b.layer.shadowOpacity = 0.4;
            b.layer.shadowRadius = 8;
            b.layer.shadowOffset = CGSizeMake(0, 2);
        } else {
            b.layer.shadowOpacity = 0;
        }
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
            [self buildSection:@"Aim Assist" inParent:_content atY:y]; y += 24;
            [self buildSwitch:@"Aim Assist"   bind:&Hacks::state.aimbot         key:@"aim.master"  into:_content atY:y]; y += 38;
            [self buildSwitch:@"Visible Only" bind:&Hacks::state.aimVisibleOnly key:@"aim.visible" into:_content atY:y]; y += 38;
            [self buildSwitch:@"Hide FOV"     bind:&Hacks::state.hideFov        key:@"aim.hidefov" into:_content atY:y]; y += 38;
            [self buildSwitch:@"Bullet Trk"   bind:&Hacks::state.bulletTrack    key:@"aim.btrack"  into:_content atY:y]; y += 44;

            [self buildSection:@"Target" inParent:_content atY:y]; y += 24;
            [self buildPicker:@"Target Body" segments:@[@"Head",@"Chest",@"Legs",@"Random"]
                         bind:&Hacks::state.aimTarget key:@"aim.target" into:_content atY:y]; y += 62;

            [self buildSection:@"Tuning" inParent:_content atY:y]; y += 24;
            [self buildSlider:@"FOV Radius"  min:20.f max:400.f bind:&Hacks::state.aimFov key:@"aim.fov"    into:_content atY:y]; y += 58;
            [self buildSlider:@"Smoothing %" min:0.f  max:100.f bind:&Hacks::state.aim    key:@"aim.smooth" into:_content atY:y]; y += 62;
        } break;

        case KovaTabMemory: {
            [self buildSection:@"Memory diagnostics" inParent:_content atY:y]; y += 20;
            UILabel *note = [[UILabel alloc] initWithFrame:CGRectMake(12, y, _content.bounds.size.width - 24, 120)];
            note.numberOfLines = 0;
            note.textColor = [UIColor colorWithWhite:1 alpha:0.75];
            note.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
            note.text = [NSString stringWithFormat:
                @"codm base: 0x%lx\n"
                @"Offsets (ESP): %@\n"
                @"Unity ready: %@\n"
                @"In match: %@\n"
                @"ESP status: %s",
                (unsigned long)KovaGM::CodmBase(),
                Offsets::EspReady() ? @"resolved" : @"unresolved",
                Unity::Ready() ? @"yes" : @"no",
                Unity::InMatch() ? @"yes" : @"no",
                ESP::LastSkipReason()];
            [_content addSubview:note];
            y += 128;
        } break;

        case KovaTabMisc: {
            [self buildSection:@"Overlay" inParent:_content atY:y]; y += 20;
            [self buildSwitch:@"Watermark" bind:&Hacks::state.watermark key:@"misc.watermark" into:_content atY:y]; y += 40;

            [self buildSection:@"Gameplay" inParent:_content atY:y]; y += 20;
            [self buildSwitch:@"Hitbox Expand" bind:&Hacks::state.hitboxEnabled    key:@"misc.hitbox"     into:_content atY:y]; y += 36;
            [self buildSlider:@"Hitbox Scale"  min:1.0f max:3.0f bind:&Hacks::state.hitboxScale key:@"misc.hitboxscale" into:_content atY:y]; y += 60;
            [self buildSwitch:@"Time Speed"    bind:&Hacks::state.timeSpeedEnabled key:@"misc.timespeed"  into:_content atY:y]; y += 36;
            [self buildSlider:@"Time Mult"     min:0.5f max:1.5f bind:&Hacks::state.timeSpeed  key:@"misc.timemult"    into:_content atY:y]; y += 60;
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
- (void)show   { _isOpen = YES; if (_activeTabIndex == KovaTabMemory) [self rebuildActivePage]; self.hidden = NO; [self.superview bringSubviewToFront:self]; }
- (void)hide   { _isOpen = NO; self.hidden = YES; }

@end
