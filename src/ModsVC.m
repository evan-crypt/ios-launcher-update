#import "LCUtils/Shared.h"
#import "ModsVC.h"
#import "Theming.h"
#import "Utils.h"
#import "components/LogUtils.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString* const kOff = @".disabled";

@interface ModsVC ()
@property(nonatomic, strong) NSArray<NSString*>* files;
@property(nonatomic, strong) NSArray<NSString*>* shown;
@property(nonatomic, strong) UISearchController* search;
@end

@implementation ModsVC

+ (NSString*)modsDir {
	if ([Utils isContainerized]) {
		return [[LCPath docPath].path stringByAppendingPathComponent:@"game/geode/mods"];
	}
	return [[Utils docPath] stringByAppendingString:@"game/geode/mods"];
}

- (instancetype)init {
	return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"mods.title".loc;
	self.tableView.backgroundColor = [Theming getBackgroundColor];
	self.view.tintColor = [Theming getAccentColor];
	self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(importMod)];
	self.search = [[UISearchController alloc] initWithSearchResultsController:nil];
	self.search.searchResultsUpdater = self;
	self.search.obscuresBackgroundDuringPresentation = NO;
	self.navigationItem.searchController = self.search;
	self.navigationItem.hidesSearchBarWhenScrolling = NO;
	UIRefreshControl* rc = [[UIRefreshControl alloc] init];
	[rc addTarget:self action:@selector(pulled:) forControlEvents:UIControlEventValueChanged];
	self.refreshControl = rc;
	[self reload];
}

- (void)pulled:(UIRefreshControl*)rc {
	[self reload];
	[rc endRefreshing];
}

- (void)reload {
	NSArray* all = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:[ModsVC modsDir] error:nil] ?: @[];
	NSMutableArray* mods = [NSMutableArray array];
	for (NSString* f in all) {
		if ([f hasSuffix:@".geode"] || [f hasSuffix:[@".geode" stringByAppendingString:kOff]]) {
			[mods addObject:f];
		}
	}
	self.files = [mods sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
	[self filter];
}

- (void)filter {
	NSString* q = self.search.searchBar.text;
	if (q.length == 0) {
		self.shown = self.files;
	} else {
		self.shown = [self.files filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF CONTAINS[cd] %@", q]];
	}
	[self.tableView reloadData];
}

- (void)updateSearchResultsForSearchController:(UISearchController*)searchController {
	[self filter];
}

- (BOOL)isOn:(NSString*)file {
	return ![file hasSuffix:kOff];
}

- (NSString*)modID:(NSString*)file {
	NSString* name = [self isOn:file] ? file : [file substringToIndex:file.length - kOff.length];
	return [name stringByDeletingPathExtension];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView*)tableView numberOfRowsInSection:(NSInteger)section {
	return self.shown.count;
}

- (NSString*)tableView:(UITableView*)tableView titleForFooterInSection:(NSInteger)section {
	if (self.files.count == 0)
		return @"mods.empty".loc;
	NSUInteger on = 0;
	for (NSString* f in self.files)
		if ([self isOn:f])
			on++;
	return [NSString stringWithFormat:@"mods.footer".loc, (unsigned long)on, (unsigned long)self.files.count];
}

- (UITableViewCell*)tableView:(UITableView*)tableView cellForRowAtIndexPath:(NSIndexPath*)indexPath {
	UITableViewCell* cell = [tableView dequeueReusableCellWithIdentifier:@"mod"];
	if (!cell) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"mod"];
	}
	NSString* file = self.shown[indexPath.row];
	BOOL on = [self isOn:file];
	cell.textLabel.text = [self modID:file];
	cell.textLabel.textColor = on ? [UIColor labelColor] : [UIColor secondaryLabelColor];
	NSDictionary* attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:[[ModsVC modsDir] stringByAppendingPathComponent:file] error:nil];
	cell.detailTextLabel.text = [NSByteCountFormatter stringFromByteCount:[attrs fileSize] countStyle:NSByteCountFormatterCountStyleFile];
	cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
	cell.imageView.image = [UIImage systemImageNamed:on ? @"puzzlepiece.extension.fill" : @"puzzlepiece.extension"];
	cell.imageView.tintColor = on ? [Theming getAccentColor] : [UIColor tertiaryLabelColor];
	cell.selectionStyle = UITableViewCellSelectionStyleNone;
	UISwitch* sw = [[UISwitch alloc] init];
	sw.on = on;
	sw.onTintColor = [Theming getAccentColor];
	sw.accessibilityLabel = cell.textLabel.text;
	[sw addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
	cell.accessoryView = sw;
	return cell;
}

- (void)toggled:(UISwitch*)sw {
	CGPoint p = [sw convertPoint:CGPointZero toView:self.tableView];
	NSIndexPath* ip = [self.tableView indexPathForRowAtPoint:p];
	if (!ip || ip.row >= (NSInteger)self.shown.count)
		return;
	NSString* file = self.shown[ip.row];
	NSString* dir = [ModsVC modsDir];
	NSString* target = [self isOn:file] ? [file stringByAppendingString:kOff] : [file substringToIndex:file.length - kOff.length];
	NSError* err;
	if (![[NSFileManager defaultManager] moveItemAtPath:[dir stringByAppendingPathComponent:file] toPath:[dir stringByAppendingPathComponent:target] error:&err]) {
		[Utils showError:self title:@"mods.toggle-fail".loc error:err];
		sw.on = !sw.on;
		return;
	}
	AppLog(@"Mod %@ is now %@", [self modID:file], [self isOn:target] ? @"on" : @"off");
	[[[UISelectionFeedbackGenerator alloc] init] selectionChanged];
	[self reload];
}

- (UISwipeActionsConfiguration*)tableView:(UITableView*)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath*)indexPath {
	NSString* file = self.shown[indexPath.row];
	UIContextualAction* del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"mods.delete".loc
																	handler:^(UIContextualAction* action, UIView* sourceView, void (^completion)(BOOL)) {
																		[self confirmDelete:file done:completion];
																	}];
	del.image = [UIImage systemImageNamed:@"trash"];
	return [UISwipeActionsConfiguration configurationWithActions:@[ del ]];
}

- (void)confirmDelete:(NSString*)file done:(void (^)(BOOL))done {
	UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"mods.delete".loc message:[@"mods.delete.msg" localizeWithFormat:[self modID:file]]
															preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"common.cancel".loc style:UIAlertActionStyleCancel handler:^(UIAlertAction* a) { done(NO); }]];
	[alert addAction:[UIAlertAction actionWithTitle:@"mods.delete".loc style:UIAlertActionStyleDestructive handler:^(UIAlertAction* a) {
			   NSError* err;
			   BOOL ok = [[NSFileManager defaultManager] removeItemAtPath:[[ModsVC modsDir] stringByAppendingPathComponent:file] error:&err];
			   if (!ok) {
				   [Utils showError:self title:@"mods.delete-fail".loc error:err];
			   }
			   done(ok);
			   [self reload];
		   }]];
	[self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Import

- (void)importMod {
	UTType* geode = [UTType typeWithFilenameExtension:@"geode"] ?: UTTypeData;
	UIDocumentPickerViewController* picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[ geode, UTTypeZIP ] asCopy:YES];
	picker.allowsMultipleSelection = YES;
	picker.delegate = self;
	[self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController*)controller didPickDocumentsAtURLs:(NSArray<NSURL*>*)urls {
	id<UIApplicationDelegate> delegate = UIApplication.sharedApplication.delegate;
	for (NSURL* url in urls) {
		if (![url.pathExtension isEqualToString:@"geode"]) {
			[Utils showError:self title:@"mods.import-bad".loc error:nil];
			continue;
		}
		if ([delegate respondsToSelector:@selector(application:openURL:options:)]) {
			[delegate application:UIApplication.sharedApplication openURL:url options:@{}];
		}
	}
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self reload]; });
}

@end
