#import "../Theming.h"
#import "../Utils.h"
#import "Glass.h"
#import "ProgressBar.h"

@interface ProgressBar ()

@property(nonatomic, strong) UIVisualEffectView* card;
@property(nonatomic, strong) UIView* track;
@property(nonatomic, strong) UIView* progressView;
@property(nonatomic, strong) UILabel* progressLabel;
@property(nonatomic, strong) UIButton* cancelButton;

@end

@implementation ProgressBar

- (instancetype)initWithFrame:(CGRect)frame progressText:(NSString*)progressText showCancelButton:(BOOL)showCancelButton root:(RootViewController*)root {
	self = [super initWithFrame:frame];
	if (self) {
		_progressText = [progressText copy];
		_showCancelButton = showCancelButton;
		self.backgroundColor = [UIColor clearColor];
		self.root = root;
		[self setupViews];
	}
	return self;
}

- (void)setupViews {
	self.card = [Glass card:22];
	[self addSubview:self.card];

	self.progressLabel = [[UILabel alloc] init];
	self.progressLabel.textAlignment = NSTextAlignmentCenter;
	self.progressLabel.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightSemibold];
	self.progressLabel.adjustsFontSizeToFitWidth = YES;
	self.progressLabel.minimumScaleFactor = 0.7;
	self.progressLabel.hidden = (self.progressText == nil);
	[self.card.contentView addSubview:self.progressLabel];

	self.track = [[UIView alloc] init];
	self.track.clipsToBounds = YES;
	[self.card.contentView addSubview:self.track];

	self.progressView = [[UIView alloc] init];
	[self.track addSubview:self.progressView];

	if (self.showCancelButton) {
		self.cancelButton = [UIButton buttonWithType:UIButtonTypeSystem];
		[self.cancelButton setTitle:@"common.cancel".loc forState:UIControlStateNormal];
		self.cancelButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
		[self.cancelButton addTarget:self action:@selector(cancelButtonTapped) forControlEvents:UIControlEventTouchUpInside];
		[self.card.contentView addSubview:self.cancelButton];
	}
	[self refreshTheme];
	[self updateLabel];
}

- (void)refreshTheme {
	self.progressLabel.textColor = [Theming getWhiteColor];
	self.track.backgroundColor = [[Theming getWhiteColor] colorWithAlphaComponent:0.12];
	self.progressView.backgroundColor = [Theming getAccentColor];
	[self.cancelButton setTitleColor:[Theming getAccentColor] forState:UIControlStateNormal];
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGSize s = self.bounds.size;
	self.card.frame = self.bounds;
	CGFloat pad = 18;
	BOOL cancel = self.cancelButton && !self.cancelButton.hidden;
	CGFloat barH = 8;
	CGFloat contentH = 20 + 10 + barH + (cancel ? 6 + 28 : 0);
	CGFloat y = MAX(8, (s.height - contentH) / 2);
	self.progressLabel.frame = CGRectMake(pad, y, s.width - pad * 2, 20);
	y += 30;
	self.track.frame = CGRectMake(pad, y, s.width - pad * 2, barH);
	self.track.layer.cornerRadius = barH / 2;
	[self layoutBar];
	y += barH + 6;
	self.cancelButton.frame = CGRectMake(pad, y, s.width - pad * 2, 28);
}

- (void)layoutBar {
	CGFloat w = self.track.bounds.size.width * (self.progress / 100.0);
	self.progressView.frame = CGRectMake(0, 0, w, self.track.bounds.size.height);
	self.progressView.layer.cornerRadius = self.track.bounds.size.height / 2;
}

- (void)updateLabel {
	if (!self.progressText)
		return;
	NSString* pct = [NSString stringWithFormat:@"%.0f", self.progress];
	self.progressLabel.text = [self.progressText stringByReplacingOccurrencesOfString:@"{percent}" withString:pct];
}

- (void)setProgressText:(NSString*)progressText {
	_progressText = [progressText copy];
	self.progressLabel.hidden = (progressText == nil);
	[self updateLabel];
}

- (void)setProgress:(CGFloat)progress {
	if (isnan(progress) || progress < 0)
		progress = 0;
	if (progress > 100)
		progress = 100;
	_progress = progress;
	[UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseOut animations:^{ [self layoutBar]; }
					 completion:nil];
	[self updateLabel];
}

- (void)setHidden:(BOOL)hidden {
	BOOL changed = (self.hidden != hidden);
	[super setHidden:hidden];
	if (changed) {
		[self.root.view setNeedsLayout];
	}
}

- (void)cancelButtonTapped {
	[self.root cancelDownload];
}

- (void)setCancelHidden:(BOOL)hidden {
	if (self.cancelButton != nil) {
		[self.cancelButton setHidden:hidden];
		[self setNeedsLayout];
	}
}

@end
