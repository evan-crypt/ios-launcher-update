#import "LogsView.h"
#import "Theming.h"
#import "Utils.h"
#import "components/LogUtils.h"
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@interface LogsViewController () <UISearchResultsUpdating>
@property(nonatomic, strong) NSURL* fileURL;
@property(nonatomic, strong) UITextView* textView;
@property(nonatomic, strong) UISearchController* search;
@property(nonatomic, copy) NSString* header;
@property(nonatomic, copy) NSString* body;
@end

@implementation LogsViewController

- (instancetype)initWithFile:(NSURL*)fileURL {
	self = [super initWithNibName:nil bundle:nil];
	if (self) {
		_fileURL = fileURL;
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor systemBackgroundColor];
	self.title = self.fileURL.lastPathComponent;

	UIBarButtonItem* shareButton = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"square.and.arrow.up"] style:UIBarButtonItemStylePlain target:self
																   action:@selector(shareLogs)];
	UIBarButtonItem* copyButton = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"doc.on.doc"] style:UIBarButtonItemStylePlain target:self
																  action:@selector(copyLogs)];
	copyButton.accessibilityLabel = @"logs.copy".loc;
	NSMutableArray* items = [NSMutableArray arrayWithObjects:shareButton, copyButton, nil];
	if (self.navigationItem.rightBarButtonItem) {
		[items insertObject:self.navigationItem.rightBarButtonItem atIndex:0];
	}
	self.navigationItem.rightBarButtonItems = items;

	self.search = [[UISearchController alloc] initWithSearchResultsController:nil];
	self.search.searchResultsUpdater = self;
	self.search.obscuresBackgroundDuringPresentation = NO;
	self.search.searchBar.placeholder = @"logs.search".loc;
	self.navigationItem.searchController = self.search;
	self.navigationItem.hidesSearchBarWhenScrolling = NO;

	self.textView = [[UITextView alloc] initWithFrame:self.view.bounds];
	self.textView.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
	self.textView.alwaysBounceVertical = YES;
	self.textView.editable = NO;
	self.textView.selectable = YES;
	self.textView.tintColor = [Theming getAccentColor];
	self.textView.textContainerInset = UIEdgeInsetsMake(12, 10, 24, 10);
	self.textView.autoresizingMask = UIViewAutoresizingFlexibleHeight | UIViewAutoresizingFlexibleWidth;
	UIRefreshControl* rc = [[UIRefreshControl alloc] init];
	[rc addTarget:self action:@selector(pulled:) forControlEvents:UIControlEventValueChanged];
	self.textView.refreshControl = rc;
	[self.view addSubview:self.textView];
	[self load];
}

- (void)pulled:(UIRefreshControl*)rc {
	[self load];
	[rc endRefreshing];
}

- (void)load {
	NSError* error = nil;
	NSString* contents = nil;
	if (self.fileURL && [self.fileURL checkResourceIsReachableAndReturnError:&error]) {
		contents = [NSString stringWithContentsOfURL:self.fileURL encoding:NSUTF8StringEncoding error:&error];
		if (!contents) {
			contents = [NSString stringWithContentsOfURL:self.fileURL encoding:NSISOLatin1StringEncoding error:nil];
		}
	}
	if (!contents) {
		AppLog(@"Error reading log file: %@", error);
		self.header = nil;
		self.body = [@"logs.error" localizeWithFormat:self.fileURL.lastPathComponent ?: @"log"];
	} else {
		NSString* fileName = self.fileURL.lastPathComponent;
		if ([fileName isEqualToString:@"app.log"]) {
			fileName = [NSString stringWithFormat:@"app.log (Clearing in %ld launches)", (long)(5 - [[Utils getPrefs] integerForKey:@"LAUNCH_COUNT"] % 5)];
		}
		self.header = fileName;
		self.body = contents;
	}
	[self render];
}

- (void)render {
	NSString* q = self.search.searchBar.text;
	NSString* body = self.body ?: @"";
	if (q.length > 0) {
		NSMutableArray* hits = [NSMutableArray array];
		[body enumerateLinesUsingBlock:^(NSString* line, BOOL* stop) {
			if ([line rangeOfString:q options:NSCaseInsensitiveSearch].location != NSNotFound) {
				[hits addObject:line];
			}
		}];
		body = hits.count ? [hits componentsJoinedByString:@"\n"] : @"logs.no-match".loc;
		self.search.searchBar.prompt = [NSString stringWithFormat:@"logs.matches".loc, (unsigned long)hits.count];
	} else {
		self.search.searchBar.prompt = nil;
	}
	NSString* text = self.header ? [NSString stringWithFormat:@"%@\n============================\n%@", self.header, body] : body;
	NSMutableAttributedString* attr = [[NSMutableAttributedString alloc] initWithString:text attributes:@{
		NSFontAttributeName : [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular],
		NSForegroundColorAttributeName : [UIColor labelColor],
	}];
	if (q.length > 0) {
		UIColor* hl = [[Theming getAccentColor] colorWithAlphaComponent:0.35];
		NSRange r = NSMakeRange(0, text.length);
		while (r.location < text.length) {
			NSRange f = [text rangeOfString:q options:NSCaseInsensitiveSearch range:r];
			if (f.location == NSNotFound)
				break;
			[attr addAttribute:NSBackgroundColorAttributeName value:hl range:f];
			r = NSMakeRange(NSMaxRange(f), text.length - NSMaxRange(f));
		}
	}
	self.textView.attributedText = attr;
}

- (void)updateSearchResultsForSearchController:(UISearchController*)searchController {
	[self render];
}

- (void)copyLogs {
	[UIPasteboard generalPasteboard].string = self.textView.text ?: @"";
	[[[UINotificationFeedbackGenerator alloc] init] notificationOccurred:UINotificationFeedbackTypeSuccess];
}

- (void)shareLogs {
	if (self.body.length == 0 || !self.fileURL) {
		[Utils showError:self title:@"logs.share-error".loc error:nil];
		return;
	}
	UIActivityViewController* activityViewController = [[UIActivityViewController alloc] initWithActivityItems:@[ self.fileURL ] applicationActivities:nil];
	activityViewController.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItems.lastObject;
	activityViewController.popoverPresentationController.sourceView = self.view;
	[self presentViewController:activityViewController animated:YES completion:nil];
}

@end
