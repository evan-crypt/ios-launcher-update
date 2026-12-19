#import "../Theming.h"
#import "Glass.h"

#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
#define HAS_GLASS 1
#else
#define HAS_GLASS 0
#endif

@implementation Glass

+ (BOOL)available {
#if HAS_GLASS
	if (@available(iOS 26.0, *)) {
		return YES;
	}
#endif
	return NO;
}

+ (UIButton*)button:(BOOL)prominent {
	UIButton* btn = [UIButton buttonWithType:UIButtonTypeSystem];
	[self style:btn prominent:prominent];
	[self addPress:btn];
	return btn;
}

+ (void)style:(UIButton*)btn prominent:(BOOL)prominent {
	[self style:btn prominent:prominent tint:nil];
}

+ (void)style:(UIButton*)btn prominent:(BOOL)prominent tint:(UIColor*)tint {
	UIColor* accent = tint ?: [Theming getAccentColor];
	UIColor* fg = prominent ? [Theming getTextColor:accent] : [Theming getWhiteColor];
	if (@available(iOS 15.0, *)) {
		NSString* title = btn.configuration ? btn.configuration.title : [btn titleForState:UIControlStateNormal];
		UIImage* image = btn.configuration ? btn.configuration.image : [btn imageForState:UIControlStateNormal];
		UIButtonConfiguration* cfg = nil;
#if HAS_GLASS
		if (@available(iOS 26.0, *)) {
			cfg = prominent ? [UIButtonConfiguration prominentGlassButtonConfiguration] : [UIButtonConfiguration glassButtonConfiguration];
		}
#endif
		if (!cfg) {
			cfg = prominent ? [UIButtonConfiguration filledButtonConfiguration] : [UIButtonConfiguration grayButtonConfiguration];
			cfg.background.backgroundColor = prominent ? accent : [[Theming getDarkColor] colorWithAlphaComponent:0.85];
		}
		cfg.baseBackgroundColor = prominent ? accent : nil;
		cfg.baseForegroundColor = fg;
		cfg.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
		cfg.imagePadding = 8;
		cfg.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
		cfg.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id>*(NSDictionary<NSAttributedStringKey, id>* attrs) {
			NSMutableDictionary* m = [attrs mutableCopy];
			m[NSFontAttributeName] = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
			return m;
		};
		cfg.title = title;
		cfg.image = image;
		btn.configuration = cfg;
		btn.backgroundColor = nil;
		btn.layer.cornerRadius = 0;
	} else {
		btn.backgroundColor = prominent ? accent : [Theming getDarkColor];
		btn.clipsToBounds = YES;
		btn.layer.cornerRadius = 22.5;
		btn.tintColor = fg;
		[btn setTitleColor:fg forState:UIControlStateNormal];
		btn.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
	}
}

+ (void)setTitle:(NSString*)title icon:(NSString*)icon on:(UIButton*)btn {
	UIImage* img = icon ? [[UIImage systemImageNamed:icon] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] : nil;
	if (@available(iOS 15.0, *)) {
		if (btn.configuration) {
			UIButtonConfiguration* cfg = btn.configuration;
			cfg.title = title;
			cfg.image = img;
			btn.configuration = cfg;
			return;
		}
	}
	[btn setTitle:title forState:UIControlStateNormal];
	[btn setImage:img forState:UIControlStateNormal];
	btn.titleEdgeInsets = title.length ? UIEdgeInsetsMake(0, 8, 0, 0) : UIEdgeInsetsZero;
	btn.imageEdgeInsets = title.length ? UIEdgeInsetsMake(0, 0, 0, 8) : UIEdgeInsetsZero;
}

+ (UIVisualEffectView*)card:(CGFloat)radius {
	return [self tintedCard:radius tint:nil];
}

+ (UIVisualEffectView*)tintedCard:(CGFloat)radius tint:(UIColor*)tint {
	UIVisualEffect* effect = nil;
#if HAS_GLASS
	if (@available(iOS 26.0, *)) {
		UIGlassEffect* glass = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
		glass.tintColor = tint;
		glass.interactive = YES;
		effect = glass;
	}
#endif
	if (!effect) {
		effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial];
	}
	UIVisualEffectView* view = [[UIVisualEffectView alloc] initWithEffect:effect];
	view.layer.cornerRadius = radius;
	view.layer.cornerCurve = kCACornerCurveContinuous;
	view.clipsToBounds = YES;
	if (![self available]) {
		view.layer.borderWidth = 0.5;
		view.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.15].CGColor;
		if (tint) {
			view.contentView.backgroundColor = [tint colorWithAlphaComponent:0.25];
		}
	}
	return view;
}

+ (void)addPress:(UIButton*)btn {
	[btn addTarget:self action:@selector(down:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
	[btn addTarget:self action:@selector(up:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
}

+ (void)down:(UIButton*)btn {
	if ([self available])
		return; // glass handles it
	[[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
	[UIView animateWithDuration:0.12 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
		btn.transform = CGAffineTransformMakeScale(0.94, 0.94);
	} completion:nil];
}

+ (void)up:(UIButton*)btn {
	if ([self available]) {
		[[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
		return;
	}
	[UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.5 initialSpringVelocity:0.8
						options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
		btn.transform = CGAffineTransformIdentity;
	} completion:nil];
}

@end
