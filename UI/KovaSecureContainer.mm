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

    self.captureProtected = NO;
    return self;
}

- (void)setCaptureProtected:(BOOL)captureProtected {
    _captureProtected = captureProtected;
    if (!captureProtected) {
        if (_contentView.superview != self) {
            [_contentView removeFromSuperview];
            [self addSubview:_contentView];
        }
        return;
    }
    UIView *canvas = nil;
    for (UIView *sub in _secureField.subviews) {
        NSString *name = NSStringFromClass(sub.class);
        if ([name containsString:@"CanvasView"]) { canvas = sub; break; }
    }
    if (!canvas) canvas = _secureField;
    [_contentView removeFromSuperview];
    _contentView.frame = canvas.bounds;
    [canvas addSubview:_contentView];
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    CGPoint p = [self.contentView convertPoint:point fromView:self];
    UIView *v = [self.contentView hitTest:p withEvent:event];
    return v ?: self.contentView;
}

@end
