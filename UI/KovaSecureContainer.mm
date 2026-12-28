// ============================================================================
// KovaSecureContainer — port of kemhour's K_566703.
//
// Trick: a UITextField with isSecureTextEntry=YES has one hidden descendant
// layer that iOS marks as "protected" — anything rendered INTO that layer
// is excluded from screen captures (recordings, mirroring, snapshots).
// We find that descendant and host our overlay inside it.
// ============================================================================
#import "KovaSecureContainer.h"

@interface KovaSecureContainer ()
@property (nonatomic, strong) UITextField *secureField;
@property (nonatomic, strong) UIView      *contentView;
@end

@implementation KovaSecureContainer

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;

    _secureField = [[UITextField alloc] initWithFrame:frame];
    _secureField.secureTextEntry = YES;
    _secureField.userInteractionEnabled = NO;
    _secureField.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_secureField];

    _contentView = [[UIView alloc] initWithFrame:self.bounds];
    _contentView.backgroundColor = UIColor.clearColor;
    _contentView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_contentView];

    // Default: NO (same as kemhour — toggled on only when user wants hiding)
    self.captureProtected = NO;
    return self;
}

- (void)setCaptureProtected:(BOOL)captureProtected {
    _captureProtected = captureProtected;
    if (!captureProtected) {
        // Move content back to self so it renders normally.
        if (_contentView.superview != self) {
            [_contentView removeFromSuperview];
            [self addSubview:_contentView];
        }
        return;
    }
    // Find the private "protected" descendant of the secure field. On iOS 13+
    // it's a _UITextLayoutCanvasView; on older it's _UITextFieldCanvasView.
    UIView *canvas = nil;
    for (UIView *sub in _secureField.subviews) {
        NSString *name = NSStringFromClass(sub.class);
        if ([name containsString:@"CanvasView"]) { canvas = sub; break; }
    }
    if (!canvas) canvas = _secureField;  // fallback
    // Reparent content into the protected layer.
    [_contentView removeFromSuperview];
    _contentView.frame = canvas.bounds;
    [canvas addSubview:_contentView];
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    // Route hits into contentView so child controls still work.
    CGPoint p = [self.contentView convertPoint:point fromView:self];
    UIView *v = [self.contentView hitTest:p withEvent:event];
    return v ?: self.contentView;
}

@end
