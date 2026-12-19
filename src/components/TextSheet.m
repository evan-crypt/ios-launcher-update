#import "../Theming.h"
#import "../Utils.h"
#import "TextSheet.h"

@interface TextSheet ()
@property(nonatomic, copy) NSString* text;
@end

@implementation TextSheet

+ (UIViewController*)sheet:(NSString*)title text:(NSString*)text {
	TextSheet* vc = [[TextSheet alloc] init];
	vc.title = title;
	vc.text = text;
	UINavigationController* nav = [[UINavigationController alloc] initWithRootViewController:vc];
	if (@available(iOS 15.0, *)) {
		UISheetPresentationController* sheet = nav.sheetPresentationController;
		sheet.detents = @[ [UISheetPresentationControllerDetent mediumDetent], [UISheetPresentationControllerDetent largeDetent] ];
		sheet.prefersGrabberVisible = YES;
	}
	return nav;
}

- (NSAttributedString*)render {
	UIFont* font = [UIFont systemFontOfSize:15];
	NSDictionary* attrs = @{ NSFontAttributeName : font, NSForegroundColorAttributeName : [UIColor labelColor] };
	if (@available(iOS 15.0, *)) {
		NSAttributedStringMarkdownParsingOptions* opts = [[NSAttributedStringMarkdownParsingOptions alloc] init];
		opts.interpretedSyntax = NSAttributedStringMarkdownInterpretedSyntaxInlineOnlyPreservingWhitespace;
		NSAttributedString* md = [[NSAttributedString alloc] initWithMarkdownString:self.text options:opts baseURL:nil error:nil];
		if (md) {
			NSMutableAttributedString* m = [md mutableCopy];
			[m addAttributes:attrs range:NSMakeRange(0, m.length)];
			return m;
		}
	}
	return [[NSAttributedString alloc] initWithString:self.text attributes:attrs];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor systemBackgroundColor];
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(close)];
	UITextView* tv = [[UITextView alloc] initWithFrame:self.view.bounds];
	tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	tv.editable = NO;
	tv.textContainerInset = UIEdgeInsetsMake(16, 16, 32, 16);
	tv.attributedText = [self render];
	tv.backgroundColor = [UIColor clearColor];
	tv.tintColor = [Theming getAccentColor];
	[self.view addSubview:tv];
}

- (void)close {
	[self dismissViewControllerAnimated:YES completion:nil];
}

@end
