#import "EnterpriseCompare.h"
#import "GeodeInstaller.h"
#import "LCUtils/GCSharedUtils.h"
#import "LCUtils/LCUtils.h"
#import "LCUtils/Shared.h"
#include "LCUtils/unarchive.h"
#import "LCUtils/utils.h"
#import "LogsView.h"
#import "ModsVC.h"
#import "Patcher.h"
#import "RootViewController.h"
#import "SettingsVC.h"
#import "Theming.h"
#import "Utils.h"
#import "VerifyInstall.h"
#import "components/Glass.h"
#import "components/LogUtils.h"
#import "components/ProgressBar.h"
#import "components/TextSheet.h"
#import "src/LCUtils/LCAppInfo.h"
#import <CommonCrypto/CommonCrypto.h>
#import <Foundation/Foundation.h>
#import <MobileCoreServices/MobileCoreServices.h>
#import <Security/SecKey.h>
#include <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <objc/runtime.h>

extern NSString* g_commitHash;

#define LOCAL_BUILD 0
#define LOCAL_URL "http://192.168.1.22:3000/Geometry-2.209.ipa"

typedef void (^SignDone)(BOOL success, NSString* error);

@interface RootViewController ()

@property(nonatomic, strong) ProgressBar* progressBar;
@property(nonatomic, strong) NSTimer* launchTimer;
@property(nonatomic, assign) NSInteger countdown;
@property(nonatomic, strong) NSArray* icons;

@property(nonatomic, strong) UIScrollView* scrollView;
@property(nonatomic, strong) CAGradientLayer* gradient;
@property(nonatomic, strong) UIVisualEffectView* statusCard;
@property(nonatomic, strong) NSArray<UIImageView*>* statusIcons;
@property(nonatomic, strong) NSArray<UILabel*>* statusNames;
@property(nonatomic, strong) NSArray<UILabel*>* statusValues;
@property(nonatomic, strong) NSMutableArray<NSTimer*>* fishTimers;
@property(nonatomic, strong) NSTimer* compressTimer;
@property(nonatomic, copy) NSString* certWarning;
@property(nonatomic, copy) NSString* pendingShortcut;
@property(nonatomic, assign) BOOL didAppear;
@property(nonatomic, assign) BOOL autoLaunchDone;
@property(nonatomic, assign) BOOL updateChecked;
@property(nonatomic, assign) BOOL forceCheck;
@property(nonatomic, assign) BOOL changelogShown;

@end

@implementation RootViewController {
	NSURLSessionDownloadTask* downloadTask;
}

+ (BOOL)isLCTweakLoaded {
	NSString* name = @"TweakLoader.dylib";
	int dyld_count = _dyld_image_count();
	for (int i = 0; i < dyld_count; i++) {
		const char* imageName = _dyld_get_image_name(i);
		if (!imageName)
			continue;
		NSString* res = [NSString stringWithUTF8String:imageName];
		if ([res hasSuffix:name]) {
			return YES;
		}
	}
	return NO;
}

#pragma mark - Theme

- (void)refreshTheme {
	self.view.backgroundColor = [Theming getBackgroundColor];
	UIColor* accent = [Theming getAccentColor];
	self.gradient.colors = @[
		(id)[accent colorWithAlphaComponent:[Theming darkModeEnabled] ? 0.38 : 0.30].CGColor,
		(id)[accent colorWithAlphaComponent:0.08].CGColor,
		(id)[Theming getBackgroundColor].CGColor,
	];
	self.titleLabel.textColor = [Theming getWhiteColor];
	self.optionalTextLabel.textColor = [Theming getFooterColor];
	[Glass style:self.launchButton prominent:YES];
	[Glass style:self.settingsButton prominent:NO];
	for (UILabel* l in self.statusNames)
		l.textColor = [Theming getFooterColor];
	for (UIImageView* i in self.statusIcons)
		i.tintColor = accent;
	[self.progressBar refreshTheme];
	[self refreshStatus];
	[self.view setNeedsLayout];
}

- (void)traitCollectionDidChange:(UITraitCollection*)previousTraitCollection {
	[super traitCollectionDidChange:previousTraitCollection];
	if (previousTraitCollection.userInterfaceStyle != self.traitCollection.userInterfaceStyle) {
		[self refreshTheme];
	}
}

#pragma mark - Progress

- (BOOL)progressVisible {
	return ![self.progressBar isHidden];
}

- (void)progressVisibility:(BOOL)hidden {
	if (self.progressBar != nil) {
		[self.progressBar setHidden:hidden];
		[self.progressBar setCancelHidden:NO];
	}
}

- (void)progressText:(NSString*)text {
	if (self.progressBar != nil) {
		[self.progressBar setProgressText:text];
	}
}

- (void)progressCancelVisibility:(BOOL)hidden {
	if (self.progressBar != nil) {
		[self.progressBar setHidden:hidden];
		[self.progressBar setCancelHidden:YES];
	}
}

- (void)barProgress:(CGFloat)value {
	if (self.progressBar != nil) {
		[self.progressBar setProgress:value];
	}
}

- (void)setStatusText:(NSString*)text {
	self.optionalTextLabel.text = text;
	if (self.optionalTextLabel.hidden == (text == nil))
		return;
	self.optionalTextLabel.hidden = (text == nil);
	[self.view setNeedsLayout];
}

#pragma mark - State

- (void)stopCountdown {
	if (self.launchTimer != nil) {
		[self.launchTimer invalidate];
		self.launchTimer = nil;
		self.optionalTextLabel.hidden = YES;
		[self.view setNeedsLayout];
	}
}

- (void)countdownUpdate {
	self.countdown--;
	if (self.countdown < 0) {
		[self stopCountdown];
		return;
	}
	if (self.countdown == 0) {
		[self.launchTimer invalidate];
		self.launchTimer = nil;
		self.optionalTextLabel.text = @"launcher.status.automatic-launch.end".loc;
		[self launchGame];
	} else {
		self.optionalTextLabel.text = [@"launcher.status.automatic-launch" localizeWithFormat:[NSString stringWithFormat:@"%ld", (long)self.countdown]];
	}
}

- (void)updateState {
	if (!self.isViewLoaded)
		return;
	[self updatePatchStatus];

	NSString* errStr = [[Utils getPrefs] stringForKey:@"error"];
	if (errStr != nil) {
		AppLog(@"Found error: %@", errStr);
		[Utils showError:self title:[@"launcher.error.gd" localizeWithFormat:errStr] error:nil];
		[[Utils getPrefs] setObject:nil forKey:@"error"];
	}

	[Glass style:self.launchButton prominent:YES];
	if (![self progressVisible]) {
		[self.progressBar setProgressText:@"launcher.progress.download.text".loc];
	}

	self.optionalTextLabel.hidden = YES;
	[self.launchButton setEnabled:YES];
	[self.launchButton removeTarget:self action:NULL forControlEvents:UIControlEventTouchUpInside];
	self.launchButton.menu = nil;

	BOOL installed = [VerifyInstall verifyAll];
	BOOL needsCheck = !self.updateChecked && ([[Utils getPrefs] boolForKey:@"UPDATE_AUTOMATICALLY"] || self.forceCheck);
	if (installed && !needsCheck) {
		[UIApplication sharedApplication].idleTimerDisabled = NO;
		[Glass setTitle:@"launcher.launch".loc icon:@"play.fill" on:self.launchButton];
		[self.launchButton addTarget:self action:@selector(launchGame) forControlEvents:UIControlEventTouchUpInside];
		self.launchButton.menu = [self launchMenu];
		BOOL autoLaunch = [[Utils getPrefs] boolForKey:@"LOAD_AUTOMATICALLY"] && ![[Utils getPrefs] boolForKey:@"ENTERPRISE_MODE"];
		if (autoLaunch && !self.autoLaunchDone && self.pendingShortcut == nil && self.launchTimer == nil) {
			self.autoLaunchDone = YES;
			self.optionalTextLabel.hidden = NO;
			self.countdown = 4;
			[self countdownUpdate];
			self.launchTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(countdownUpdate) userInfo:nil repeats:YES];
		} else if (self.launchTimer != nil) {
			self.optionalTextLabel.hidden = NO;
		} else {
			self.autoLaunchDone = YES;
			[self maybeChangelog];
		}
	} else {
		self.optionalTextLabel.hidden = NO;
		if (![VerifyInstall verifyGDAuthenticity] && ![VerifyInstall verifyGDInstalled]) {
			self.optionalTextLabel.text = @"launcher.status.not-verified".loc;
			[Glass setTitle:@"launcher.verify-gd".loc icon:@"checkmark.circle" on:self.launchButton];
			[self.launchButton addTarget:self action:@selector(verifyGame) forControlEvents:UIControlEventTouchUpInside];
		} else if (!installed) {
			self.optionalTextLabel.text = @"launcher.status.not-installed".loc;
			[Glass setTitle:@"launcher.download".loc icon:@"arrow.down.circle.fill" on:self.launchButton];
			[self.launchButton addTarget:self action:@selector(downloadGame) forControlEvents:UIControlEventTouchUpInside];
		} else {
			self.updateChecked = YES;
			self.forceCheck = NO;
			[self.launchButton setEnabled:NO];
			self.optionalTextLabel.text = @"launcher.status.check-updates".loc;
			[Glass setTitle:@"launcher.update".loc icon:@"arrow.triangle.2.circlepath" on:self.launchButton];
			[self.launchButton addTarget:self action:@selector(updateGeode) forControlEvents:UIControlEventTouchUpInside];
			[[[GeodeInstaller alloc] init] checkUpdates:self download:YES];
		}
	}
	[self refreshStatus];
	[self.view setNeedsLayout];
}

// TODO: Add another "patching" function which will patch but not write, that way it knows ahead of time whether it will need patching
- (void)updatePatchStatus {
	self.patchStatus.backgroundColor = [UIColor systemGreenColor];
	[self.patchStatus setHidden:![[Utils getPrefs] boolForKey:@"ENTERPRISE_MODE"]];
	if (self.patchStatus.hidden)
		return;
	NSString* patchChecksum = [[Utils getPrefs] stringForKey:@"PATCH_CHECKSUM"];

	NSURL* bundlePath = [[LCPath bundlePath] URLByAppendingPathComponent:[Utils gdBundleName]];
	NSString* checksum = [Patcher getPatchChecksum:[bundlePath URLByAppendingPathComponent:@"GeometryOriginal"] withSafeMode:NO];
	if ((checksum != nil && ![checksum isEqualToString:patchChecksum])) {
		AppLog(@"Patch diff: %@ vs %@", checksum, patchChecksum);
		self.patchStatus.backgroundColor = [UIColor systemYellowColor];
	}
	if ([patchChecksum isEqualToString:@"NO"]) {
		self.patchStatus.backgroundColor = [UIColor systemRedColor];
	}
	if ([[Utils getPrefs] boolForKey:@"IS_COMPRESSING_IPA"]) {
		self.patchStatus.backgroundColor = [UIColor systemOrangeColor];
	}
}
- (void)showPatchStatusMsg:(UITapGestureRecognizer*)gestureRecognizer {
	if (gestureRecognizer.state == UIGestureRecognizerStateEnded) {
		[self updatePatchStatus];
		[Utils showNotice:self title:@"launcher.notice.enterprise.status".loc];
	}
}

- (void)updateLogoImage:(NSInteger)index {
	if (index < 0 || index >= (NSInteger)self.icons.count)
		return;
	UIImageView* view = [Utils imageViewFromPDF:self.icons[index][@"Logo"]];
	if (view.image) {
		[self.logoImageView setImage:view.image];
	}
}

#pragma mark - Status card

- (UILabel*)cardLabel:(BOOL)value {
	UILabel* l = [[UILabel alloc] init];
	l.font = value ? [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightSemibold] : [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
	l.textColor = value ? [Theming getWhiteColor] : [Theming getFooterColor];
	l.textAlignment = value ? NSTextAlignmentRight : NSTextAlignmentLeft;
	l.adjustsFontSizeToFitWidth = YES;
	l.minimumScaleFactor = 0.7;
	return l;
}

- (void)buildCard {
	self.statusCard = [Glass card:24];
	NSArray* icons = @[ @"puzzlepiece.extension.fill", @"gamecontroller.fill", @"app.badge.checkmark.fill" ];
	NSArray* names = @[ @"Geode", @"Geometry Dash", @"home.launcher".loc ];
	NSMutableArray* iv = [NSMutableArray array];
	NSMutableArray* nv = [NSMutableArray array];
	NSMutableArray* vv = [NSMutableArray array];
	for (NSUInteger i = 0; i < icons.count; i++) {
		UIImageView* img = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:icons[i]]];
		img.contentMode = UIViewContentModeScaleAspectFit;
		img.tintColor = [Theming getAccentColor];
		UILabel* name = [self cardLabel:NO];
		name.text = names[i];
		UILabel* val = [self cardLabel:YES];
		val.text = @"…";
		[self.statusCard.contentView addSubview:img];
		[self.statusCard.contentView addSubview:name];
		[self.statusCard.contentView addSubview:val];
		[iv addObject:img];
		[nv addObject:name];
		[vv addObject:val];
	}
	self.statusIcons = iv;
	self.statusNames = nv;
	self.statusValues = vv;
	UITapGestureRecognizer* tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(cardTapped)];
	[self.statusCard addGestureRecognizer:tap];
	self.statusCard.accessibilityHint = @"home.card.hint".loc;
	[self.scrollView addSubview:self.statusCard];
}

- (void)layoutCard {
	CGSize s = self.statusCard.bounds.size;
	CGFloat pad = 18;
	CGFloat rowH = (s.height - 16) / self.statusValues.count;
	for (NSUInteger i = 0; i < self.statusValues.count; i++) {
		CGFloat y = 8 + rowH * i;
		self.statusIcons[i].frame = CGRectMake(pad, y + (rowH - 20) / 2, 22, 20);
		CGFloat nameW = (s.width - pad * 2 - 32) * 0.5;
		self.statusNames[i].frame = CGRectMake(pad + 32, y, nameW, rowH);
		self.statusValues[i].frame = CGRectMake(pad + 32 + nameW, y, s.width - pad * 2 - 32 - nameW, rowH);
	}
}

- (NSString*)gdVersion {
	NSDictionary* plist;
	if (![Utils isSandboxed]) {
		NSString* bundle = [Utils getGDBundlePath];
		if (!bundle)
			return nil;
		plist = [NSDictionary dictionaryWithContentsOfFile:[bundle stringByAppendingPathComponent:@"GeometryJump.app/Info.plist"]];
	} else {
		plist = [NSDictionary dictionaryWithContentsOfURL:[[LCPath bundlePath] URLByAppendingPathComponent:@"com.robtop.geometryjump.app/Info.plist"]];
	}
	return plist[@"CFBundleShortVersionString"];
}

- (void)refreshStatus {
	if (!self.statusCard)
		return;
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		BOOL hasGeode = [VerifyInstall verifyGeodeInstalled];
		NSString* geode = hasGeode ? [Utils getGeodeVersion] : @"home.not-installed".loc;
		NSString* gd = [self gdVersion] ?: @"home.not-installed".loc;
		dispatch_async(dispatch_get_main_queue(), ^{
			UIColor* ok = [Theming getWhiteColor];
			self.statusValues[0].text = geode;
			self.statusValues[0].textColor = hasGeode ? ok : [UIColor systemOrangeColor];
			self.statusValues[1].text = gd;
			self.statusValues[1].textColor = [gd isEqualToString:@"home.not-installed".loc] ? [UIColor systemOrangeColor] : ok;
			NSString* hash = [g_commitHash isEqualToString:@"__COMMIT_HASH__"] ? @"dev" : g_commitHash;
			if (self.certWarning) {
				self.statusNames[2].text = @"home.cert".loc;
				self.statusIcons[2].image = [UIImage systemImageNamed:@"exclamationmark.shield.fill"];
				self.statusIcons[2].tintColor = [UIColor systemOrangeColor];
				self.statusValues[2].text = self.certWarning;
				self.statusValues[2].textColor = [UIColor systemOrangeColor];
			} else {
				self.statusNames[2].text = @"home.launcher".loc;
				self.statusIcons[2].image = [UIImage systemImageNamed:@"app.badge.checkmark.fill"];
				self.statusIcons[2].tintColor = [Theming getAccentColor];
				self.statusValues[2].text = [NSString stringWithFormat:@"v%@ (%@)", [[NSBundle mainBundle] infoDictionary][@"CFBundleShortVersionString"] ?: @"?", hash];
				self.statusValues[2].textColor = ok;
			}
		});
	});
}

- (void)cardTapped {
	[[[UISelectionFeedbackGenerator alloc] init] selectionChanged];
	[self refreshAll];
}

- (void)checkCert {
	if (![Utils isSandboxed] || ![LCUtils certificateData])
		return;
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
		[LCUtils validateCertificate:^(int status, NSDate* expirationDate, NSString* error) {
			NSString* warning = nil;
			if (error || status != 0) {
				warning = @"home.cert.invalid".loc;
			} else if (expirationDate) {
				NSInteger days = (NSInteger)floor([expirationDate timeIntervalSinceNow] / 86400.0);
				if (days < 0) {
					warning = @"home.cert.expired".loc;
				} else if (days <= 7) {
					warning = [NSString stringWithFormat:@"home.cert.expires".loc, (long)days];
				}
			}
			dispatch_async(dispatch_get_main_queue(), ^{
				self.certWarning = warning;
				[self refreshStatus];
			});
		}];
	});
}

#pragma mark - Menu & actions

- (UIMenu*)launchMenu {
	__weak RootViewController* ws = self;
	UIAction* safe = [UIAction actionWithTitle:@"gameplay.safe-mode".loc image:[UIImage systemImageNamed:@"shield.lefthalf.filled"] identifier:nil
									   handler:^(__kindof UIAction* a) { [ws launchSafe]; }];
	UIAction* mods = [UIAction actionWithTitle:@"mods.title".loc image:[UIImage systemImageNamed:@"puzzlepiece.extension"] identifier:nil
									   handler:^(__kindof UIAction* a) { [ws showMods]; }];
	UIAction* appLog = [UIAction actionWithTitle:@"advanced.view-app-logs".loc image:[UIImage systemImageNamed:@"doc.text"] identifier:nil
										 handler:^(__kindof UIAction* a) { [ws showLogs]; }];
	UIAction* geodeLog = [UIAction actionWithTitle:@"advanced.view-recent-logs".loc image:[UIImage systemImageNamed:@"doc.text.magnifyingglass"] identifier:nil
										   handler:^(__kindof UIAction* a) {
											   [ws openLog:[Utils pathToMostRecentLogInDirectory:[[Utils docPath] stringByAppendingString:@"game/geode/logs/"]]];
										   }];
	UIMenu* logs = [UIMenu menuWithTitle:@"home.menu.logs".loc image:[UIImage systemImageNamed:@"text.alignleft"] identifier:nil options:0 children:@[ appLog, geodeLog ]];
	UIAction* update = [UIAction actionWithTitle:@"general.check-updates".loc image:[UIImage systemImageNamed:@"arrow.clockwise"] identifier:nil
										 handler:^(__kindof UIAction* a) { [ws refreshAll]; }];
	return [UIMenu menuWithTitle:@"" children:@[ safe, mods, logs, update ]];
}

- (void)refreshAll {
	[self stopCountdown];
	self.autoLaunchDone = YES;
	if ([VerifyInstall verifyAll] && self.launchButton.enabled && ![self progressVisible]) {
		self.updateChecked = NO;
		self.forceCheck = YES;
	}
	[self updateState];
	[self checkCert];
}

- (void)pulled:(UIRefreshControl*)sender {
	[self refreshAll];
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [sender endRefreshing]; });
}

- (void)presentNav:(UIViewController*)vc {
	UINavigationController* nav = [[UINavigationController alloc] initWithRootViewController:vc];
	vc.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(closePresented)];
	[self presentViewController:nav animated:YES completion:nil];
}

- (void)closePresented {
	[self dismissViewControllerAnimated:YES completion:nil];
	[self updateState];
}

- (void)openLog:(NSURL*)file {
	if (!file) {
		[Utils showError:self title:[@"logs.error" localizeWithFormat:@"log"] error:nil];
		return;
	}
	[self stopCountdown];
	[self presentNav:[[LogsViewController alloc] initWithFile:file]];
}

- (void)showLogs {
	[self openLog:[[LCPath docPath] URLByAppendingPathComponent:@"app.log"]];
}

- (void)showMods {
	[self stopCountdown];
	ModsVC* vc = [[ModsVC alloc] init];
	vc.root = self;
	[self presentNav:vc];
}

- (void)handleShortcut:(NSString*)type {
	if (!self.didAppear) {
		self.pendingShortcut = type;
		return;
	}
	self.pendingShortcut = nil;
	[self stopCountdown];
	self.autoLaunchDone = YES;
	if (self.presentedViewController) {
		[self dismissViewControllerAnimated:NO completion:nil];
	}
	if ([type hasSuffix:@".launch"]) {
		if ([VerifyInstall verifyAll]) {
			self.updateChecked = YES;
			[self updateState];
			[self launchGame];
		} else {
			[self updateState];
		}
	} else if ([type hasSuffix:@".safe"]) {
		[self launchSafe];
	} else if ([type hasSuffix:@".logs"]) {
		[self showLogs];
	} else if ([type hasSuffix:@".mods"]) {
		[self showMods];
	}
}

- (void)maybeChangelog {
	if (self.changelogShown || [[Utils getPrefs] boolForKey:@"USE_NIGHTLY"])
		return;
	self.changelogShown = YES;
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
		NSString* ver = [Utils getGeodeVersion];
		if (![ver hasPrefix:@"v"])
			return;
		NSString* seen = [[Utils getPrefs] stringForKey:@"LAST_SEEN_GEODE"];
		[[Utils getPrefs] setObject:ver forKey:@"LAST_SEEN_GEODE"];
		if (!seen || [seen isEqualToString:ver])
			return;
		NSString* api = [NSString stringWithFormat:@"https://api.github.com/repos/geode-sdk/geode/releases/tags/%@", ver];
		NSURLSession* session = [NSURLSession sharedSession];
		[[session dataTaskWithURL:[NSURL URLWithString:api] completionHandler:^(NSData* data, NSURLResponse* response, NSError* error) {
			if (error || !data)
				return;
			id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
			if (![json isKindOfClass:[NSDictionary class]])
				return;
			NSString* body = json[@"body"];
			if (![body isKindOfClass:[NSString class]] || body.length == 0)
				return;
			dispatch_async(dispatch_get_main_queue(), ^{
				if (self.presentedViewController || self.launchTimer)
					return;
				[self presentViewController:[TextSheet sheet:[@"home.whats-new" localizeWithFormat:ver] text:body] animated:YES completion:nil];
			});
		}] resume];
	});
}

#pragma mark - Lifecycle

- (void)viewDidLoad {
	[super viewDidLoad];
	AppLog(@"== Geode Launcher - %@ (%@) ==", [NSString stringWithFormat:@"v%@", [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleVersion"]], [g_commitHash isEqualToString:@"__COMMIT_HASH__"] ? @"Local" : g_commitHash)
	[Utils increaseLaunchCount];
	self.fishTimers = [NSMutableArray array];
	self.view.backgroundColor = [Theming getBackgroundColor];

	_icons = @[
		@{ @"name" : @"Default", @"Logo" : [Utils isSapphireDay] ? @"sapphire_logo" : @"geode_logo", @"iconName" : @"AppIcon" },
		@{ @"name" : @"Geode", @"Logo" : @"new_geode_logo", @"iconName" : @"Geode" },
		@{ @"name" : @"Pride", @"Logo" : @"pride_logo", @"iconName" : @"Pride" },
		@{ @"name" : @"Lesbian", @"Logo" : @"lesbian_logo", @"iconName" : @"Lesbian" },
		@{ @"name" : @"Gay", @"Logo" : @"gay_logo", @"iconName" : @"Gay" },
		@{ @"name" : @"Bi", @"Logo" : @"bi_logo", @"iconName" : @"Bi" },
		@{ @"name" : @"Trans", @"Logo" : @"trans_logo", @"iconName" : @"Trans" },
		@{ @"name" : @"Pan", @"Logo" : @"pan_logo", @"iconName" : @"Pan" },
		@{ @"name" : @"Nonbinary", @"Logo" : @"nonbinary_logo", @"iconName" : @"Nonbinary" },
		@{ @"name" : @"Asexual", @"Logo" : @"asexual_logo", @"iconName" : @"Asexual" },
		@{ @"name" : @"Genderfluid", @"Logo" : @"genderfluid_logo", @"iconName" : @"Genderfluid" },
		@{ @"name" : @"Perfection.", @"Logo" : @"pride_logo", @"iconName" : @"Perfection" },
		@{ @"name" : @"Sapphire", @"Logo" : @"sapphire_logo", @"iconName" : @"Sapphire" }
	];

	self.impactFeedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleHeavy];
	[self.impactFeedback prepare];
	[LogUtils clearLogs:NO];
	NSError* err;
	[LCPath ensureAppGroupPaths:&err];
	if (err) {
		AppLog(@"error while making app paths: %@", err);
	}

	self.gradient = [CAGradientLayer layer];
	self.gradient.startPoint = CGPointMake(0.5, 0);
	self.gradient.endPoint = CGPointMake(0.5, 1);
	self.gradient.locations = @[ @0, @0.45, @1 ];
	[self.view.layer insertSublayer:self.gradient atIndex:0];

	self.scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
	self.scrollView.alwaysBounceVertical = YES;
	self.scrollView.showsVerticalScrollIndicator = NO;
	self.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
	self.scrollView.backgroundColor = [UIColor clearColor];
	UIRefreshControl* refresh = [[UIRefreshControl alloc] init];
	[refresh addTarget:self action:@selector(pulled:) forControlEvents:UIControlEventValueChanged];
	self.scrollView.refreshControl = refresh;
	[self.view addSubview:self.scrollView];

	NSString* iconKey = [[Utils getPrefs] stringForKey:@"CURRENT_ICON"];
	NSString* currentIcon = [UIApplication sharedApplication].alternateIconName;
	if (currentIcon == nil) {
		if (iconKey == nil) {
			[[Utils getPrefs] setValue:@"Default" forKey:@"CURRENT_ICON"];
		}
	} else if (iconKey == nil) {
		for (NSDictionary* dict in _icons) {
			if ([dict[@"iconName"] isEqualToString:currentIcon]) {
				[[Utils getPrefs] setValue:dict[@"name"] forKey:@"CURRENT_ICON"];
				iconKey = dict[@"name"];
				break;
			}
		}
	}
	NSString* logoFile = nil;
	for (NSDictionary* dict in _icons) {
		if (iconKey && [dict[@"name"] isEqualToString:iconKey]) {
			logoFile = dict[@"Logo"];
			break;
		}
	}
	self.logoImageView = [Utils imageViewFromPDF:logoFile ?: ([Utils isSapphireDay] ? @"sapphire_logo" : @"geode_logo")];
	if (!self.logoImageView) {
		AppLog(@"Image is null");
		self.logoImageView = [[UIImageView alloc] init];
	}
	self.logoImageView.layer.cornerRadius = 36;
	self.logoImageView.layer.cornerCurve = kCACornerCurveContinuous;
	self.logoImageView.clipsToBounds = YES;
	self.logoImageView.userInteractionEnabled = YES;
	[self.scrollView addSubview:self.logoImageView];
	UILongPressGestureRecognizer* longPressGR = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(fish:)];
	[self.logoImageView addGestureRecognizer:longPressGR];

	self.titleLabel = [[UILabel alloc] init];
	self.titleLabel.text = [Utils isSapphireDay] ? @"Sapphire" : @"Geode";
	self.titleLabel.textAlignment = NSTextAlignmentCenter;
	self.titleLabel.font = [UIFont systemFontOfSize:38 weight:UIFontWeightBold];
	[self.scrollView addSubview:self.titleLabel];

	self.optionalTextLabel = [[UILabel alloc] init];
	self.optionalTextLabel.numberOfLines = 2;
	self.optionalTextLabel.text = @"launcher.status.not-installed".loc;
	self.optionalTextLabel.textAlignment = NSTextAlignmentCenter;
	self.optionalTextLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
	self.optionalTextLabel.adjustsFontSizeToFitWidth = YES;
	self.optionalTextLabel.minimumScaleFactor = 0.75;
	[self.optionalTextLabel setHidden:YES];
	[self.scrollView addSubview:self.optionalTextLabel];

	self.patchStatus = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 16, 16)];
	self.patchStatus.layer.cornerRadius = 8;
	self.patchStatus.layer.borderWidth = 2;
	self.patchStatus.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.6].CGColor;
	self.patchStatus.userInteractionEnabled = YES;
	[self.view addSubview:self.patchStatus];
	UITapGestureRecognizer* pressGR = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(showPatchStatusMsg:)];
	[self.patchStatus addGestureRecognizer:pressGR];
	[self updatePatchStatus];

	self.launchButton = [Glass button:YES];
	[Glass setTitle:@"launcher.launch".loc icon:@"play.fill" on:self.launchButton];
	[self.scrollView addSubview:self.launchButton];

	self.settingsButton = [Glass button:NO];
	[Glass setTitle:nil icon:@"gearshape.fill" on:self.settingsButton];
	self.settingsButton.accessibilityLabel = @"Settings";
	[self.settingsButton addTarget:self action:@selector(showSettings) forControlEvents:UIControlEventTouchUpInside];
	[self.scrollView addSubview:self.settingsButton];

	[self buildCard];

	self.progressBar = [[ProgressBar alloc] initWithFrame:CGRectMake(0, 0, 300, 96)
											 progressText:@"launcher.progress.download.text".loc
										 showCancelButton:YES
													 root:self];
	[self.progressBar setHidden:YES];
	[self.scrollView addSubview:self.progressBar];

	[self refreshTheme];

	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.75 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		if ([RootViewController isLCTweakLoaded]) {
			[Utils showNotice:self title:@"In LiveContainer, please enable \"Launch with JIT\", \"Don't Inject TweakLoader\" & \"Don't Load TweakLoader\", otherwise Geode will "
										 @"not launch properly. JIT-Less mode may NOT work on LiveContainer."];
		} else if (![Utils isSandboxed]) {
			if (![Utils getGDDocPath]) {
				[Utils showNotice:self title:@"Couldn't find Geometry Dash's documents directory! Please ensure that Geometry Dash is installed, otherwise Geode cannot not install."];
			}
		} else if (!NSClassFromString(@"LCSharedUtils")) {
			int flags = 0;
			csops(getpid(), 0, &flags, sizeof(flags));
			if ((flags & CS_DEBUGGED) != 0) {
				AppLog(@"User tried running launcher with JIT but didn't know they had to press the launch button... Let's warn them about that.");
				if (![[Utils getPrefs] boolForKey:@"DONT_WARN_JIT"]) {
					[Utils showNotice:self title:@"jit.warning".loc];
				}
			}
		}
	});

	// so people can actually deactivate from SideStore
	NSFileManager* fm = NSFileManager.defaultManager;
	NSURL* emptyFile = [[[LCPath bundlePath] URLByAppendingPathComponent:[Utils gdBundleName]] URLByAppendingPathComponent:@"Geode"];
	if ([fm fileExistsAtPath:emptyFile.path]) {
		[fm removeItemAtURL:emptyFile error:nil];
	}
}

- (void)viewDidAppear:(BOOL)animated {
	[super viewDidAppear:animated];
	if (!self.didAppear) {
		self.didAppear = YES;
		[self updateState];
		[self checkCert];
		if (self.pendingShortcut) {
			[self handleShortcut:self.pendingShortcut];
		}
	}
}

- (void)viewDidDisappear:(BOOL)animated {
	[super viewDidDisappear:animated];
	for (NSTimer* t in self.fishTimers)
		[t invalidate];
	[self.fishTimers removeAllObjects];
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	[self layoutMain];
}

- (void)layoutMain {
	CGRect b = self.view.bounds;
	UIEdgeInsets s = self.view.safeAreaInsets;
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	self.gradient.frame = b;
	[CATransaction commit];
	self.scrollView.frame = b;

	CGFloat w = b.size.width;
	CGFloat cx = w / 2;
	BOOL showOpt = !self.optionalTextLabel.hidden;
	BOOL showProg = ![self.progressBar isHidden];
	CGFloat logo = 132;
	CGFloat cardW = MIN(380, w - 48);
	CGFloat cardH = 132;
	CGFloat total = logo + 10 + 46 + (showOpt ? 50 : 0) + 20 + 54 + 24 + cardH + (showProg ? 112 : 0);
	CGFloat avail = b.size.height - s.top - s.bottom;
	CGFloat y = s.top + MAX(20, (avail - total) / 2);

	if (!self.hasTappedFish) {
		self.logoImageView.transform = CGAffineTransformIdentity;
		self.logoImageView.frame = CGRectMake(cx - logo / 2, y, logo, logo);
	}
	y += logo + 10;
	self.titleLabel.frame = CGRectMake(0, y, w, 46);
	y += 46;
	if (showOpt) {
		self.optionalTextLabel.frame = CGRectMake(24, y + 6, w - 48, 44);
		y += 50;
	}
	y += 20;

	CGFloat btn = 54;
	CGFloat fit = [self.launchButton sizeThatFits:CGSizeMake(320, btn)].width + 28;
	CGFloat lw = MIN(MAX(fit, 160), cardW - btn - 12);
	CGFloat x0 = cx - (lw + 12 + btn) / 2;
	self.launchButton.frame = CGRectMake(x0, y, lw, btn);
	self.settingsButton.frame = CGRectMake(x0 + lw + 12, y, btn, btn);
	if (self.launchButton.backgroundColor) {
		self.launchButton.layer.cornerRadius = btn / 2;
		self.settingsButton.layer.cornerRadius = btn / 2;
	}
	y += btn + 24;

	self.statusCard.frame = CGRectMake(cx - cardW / 2, y, cardW, cardH);
	[self layoutCard];
	y += cardH;

	if (showProg) {
		self.progressBar.frame = CGRectMake(cx - cardW / 2, y + 16, cardW, 96);
		y += 112;
	}
	self.scrollView.contentSize = CGSizeMake(w, MAX(b.size.height, y + s.bottom + 24));
	self.patchStatus.frame = CGRectMake(w - s.right - 32, s.top + 12, 16, 16);
}

- (void)verifyGame {
	[VerifyInstall startVerifyGDAuth:self];
}

- (void)showSettings {
	[self updatePatchStatus];
	[self stopCountdown];
	self.autoLaunchDone = YES;
	SettingsVC* settings = [[SettingsVC alloc] initWithNibName:nil bundle:nil];
	settings.root = self;
	UINavigationController* navController = [[UINavigationController alloc] initWithRootViewController:settings];
	[self presentViewController:navController animated:YES completion:nil];
}

#pragma mark - Fish

- (void)fish:(UILongPressGestureRecognizer*)gestureRecognizer {
	if (gestureRecognizer.state != UIGestureRecognizerStateCancelled && !self.hasTappedFish) {
		self.processOfTappedFish = NO;
	}
	if (gestureRecognizer.state == UIGestureRecognizerStateBegan && !self.hasTappedFish) {
		self.processOfTappedFish = YES;
		[self loadFishAnimation];
		[self.impactFeedback impactOccurredWithIntensity:0.25];
		[self.impactFeedback prepare];
		[UIView animateWithDuration:0.5 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{ self.logoImageView.transform = CGAffineTransformMakeRotation(M_PI); }
			completion:^(BOOL finished) {
				if (finished && self.processOfTappedFish) {
					[self.impactFeedback impactOccurredWithIntensity:0.5];
					[self.impactFeedback prepare];
					[UIView animateWithDuration:0.5 delay:0 options:UIViewAnimationOptionCurveEaseOut
						animations:^{ self.logoImageView.transform = CGAffineTransformMakeRotation(M_PI_2); } completion:^(BOOL finished2) {
							if (finished2 && self.processOfTappedFish) {
								self.hasTappedFish = YES;
								self.processOfTappedFish = NO;
								[self.impactFeedback impactOccurredWithIntensity:1.0];
								[self.impactFeedback prepare];

								UIImageView* fishImageView = [[UIImageView alloc] init];
								fishImageView.image = self.cachedFishAnimation;
								fishImageView.contentMode = UIViewContentModeCenter;
								fishImageView.clipsToBounds = YES;
								fishImageView.alpha = 0.f;
								fishImageView.frame = self.logoImageView.frame;
								fishImageView.contentScaleFactor /= 3; // yes we divide instead of multiplying, that definitely makes sense apple
								[self.scrollView addSubview:fishImageView];

								[UIView animateWithDuration:0.5 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
									self.logoImageView.alpha = 0.f;
									fishImageView.alpha = 1.f;
									self.titleLabel.text = @"fish";
								} completion:^(BOOL finished3) {
									if (finished3) {
										self.fishes = [[NSMutableArray alloc] init];
										[self startFishRain];
									}
								}];
							}
						}];
				}
			}];
	}
}

- (void)loadFishAnimation {
	if (self.cachedFishAnimation)
		return;
	NSMutableArray* fishFrames = [[NSMutableArray alloc] init];
	UIImage* spriteSheet = [UIImage imageNamed:@"fish_spritesheet"];
	if (!spriteSheet) {
		AppLog(@"Failed to load spritesheet");
		return;
	}
	int columns = 11;
	int rows = 13;
	CGFloat frameWidth = spriteSheet.size.width / columns;
	CGFloat frameHeight = spriteSheet.size.height / rows;
	for (int frameIndex = 0; frameIndex <= 142; frameIndex++) {
		int col = frameIndex % columns;
		int row = frameIndex / columns;
		CGRect frameRect = CGRectMake(col * frameWidth, row * frameHeight, frameWidth, frameHeight);
		CGImageRef frameImageRef = CGImageCreateWithImageInRect(spriteSheet.CGImage, frameRect);
		if (!frameImageRef)
			continue;
		UIImage* frameImage = [UIImage imageWithCGImage:frameImageRef];
		CGImageRelease(frameImageRef);
		if (frameImage) {
			[fishFrames addObject:frameImage];
		}
	}
	self.cachedFishAnimation = [UIImage animatedImageWithImages:fishFrames duration:5.0];
}

- (void)startFishRain {
	[self createFishBurst];
	[self.fishTimers addObject:[NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(createFishBurst) userInfo:nil repeats:YES]];
	[self.fishTimers addObject:[NSTimer scheduledTimerWithTimeInterval:10.0 target:self selector:@selector(cleanupOffscreenFish) userInfo:nil repeats:YES]];
}

- (void)createFishBurst {
	if (self.fishes.count > 150)
		return;
	int fishCount = 3 + arc4random_uniform(10);
	CGFloat fishSize = 48.0;
	CGFloat width = MAX(self.view.bounds.size.width - fishSize, 1);
	for (int i = 0; i < fishCount; i++) {
		UIImageView* fishImageView = [[UIImageView alloc] init];
		fishImageView.image = self.cachedFishAnimation;
		fishImageView.contentMode = UIViewContentModeCenter;
		fishImageView.clipsToBounds = YES;

		CGFloat start = arc4random_uniform((uint32_t)width);
		fishImageView.frame = CGRectMake(start, -fishSize, fishSize, fishSize);
		[self.view insertSubview:fishImageView aboveSubview:self.scrollView];
		fishImageView.userInteractionEnabled = NO;
		[self.fishes addObject:fishImageView];

		CGFloat delay = (arc4random_uniform(10)) / 100.0;
		CGFloat duration = 3.0 + (arc4random_uniform(200)) / 100.0;

		[UIView animateWithDuration:duration delay:delay options:UIViewAnimationOptionCurveLinear animations:^{
			fishImageView.frame = CGRectMake(start, self.view.bounds.size.height + fishSize, fishSize, fishSize);
			fishImageView.transform = CGAffineTransformMakeRotation(M_PI * 0.5 * (arc4random_uniform(100) / 100.0));
		} completion:^(BOOL finished) {
			[fishImageView removeFromSuperview];
			[self.fishes removeObject:fishImageView];
		}];
	}
}

- (void)cleanupOffscreenFish {
	NSMutableArray* fishToRemove = [[NSMutableArray alloc] init];
	CGFloat screenHeight = self.view.bounds.size.height;
	for (UIImageView* fishImageView in self.fishes) {
		if (fishImageView.frame.origin.y > screenHeight + 100) {
			[fishToRemove addObject:fishImageView];
		}
	}
	for (UIImageView* fishImageView in fishToRemove) {
		[fishImageView removeFromSuperview];
		[self.fishes removeObject:fishImageView];
	}
}

#pragma mark - Install

- (void)updateGeode {
	[[[GeodeInstaller alloc] init] checkUpdates:self download:YES];
}

- (void)resetAfterFailure {
	[UIApplication sharedApplication].idleTimerDisabled = NO;
	[self.progressBar setHidden:YES];
	[self updateState];
}

- (void)downloadGame {
	if (![Utils isSandboxed]) { // since jit doesnt work anyways... why would we install it twice??
		if (![VerifyInstall verifyGeodeInstalled]) {
			self.optionalTextLabel.text = @"launcher.status.download-geode".loc;
			[[[GeodeInstaller alloc] init] startInstall:self ignoreRoot:NO];
		} else {
			[Utils showNotice:self title:@"launcher.notice.ts.install".loc];
		}
		return;
	}
	if (![VerifyInstall verifyGDAuthenticity]) {
		[Utils showError:self title:@"launcher.status.not-verified".loc error:nil];
		return;
	}
	[self.launchButton setEnabled:NO];
	[UIApplication sharedApplication].idleTimerDisabled = YES;
	if ([VerifyInstall verifyGDInstalled] && ![VerifyInstall verifyGeodeInstalled]) {
		[[[GeodeInstaller alloc] init] startInstall:self ignoreRoot:NO];
		return;
	}
	if (LOCAL_BUILD == 1) {
		AppLog(@"Downloading locally");
		NSURLSession* session = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration] delegate:self delegateQueue:nil];
		downloadTask = [session downloadTaskWithURL:[NSURL URLWithString:@LOCAL_URL]];
		[downloadTask resume];
		return;
	}
	// this is all so unnecessary, just use import IPA if you're that desperate
	NSData* b64Data = [[NSData alloc] initWithBase64EncodedString:@"__KEY_PART2__" options:0];
	NSString* b64 = b64Data ? [[NSString alloc] initWithData:b64Data encoding:NSUTF8StringEncoding] : nil;
	NSURL* keyURL = b64 ? [NSURL URLWithString:b64] : nil;
	if (!keyURL) {
		[Utils showError:self title:@"launcher.error.non".loc error:nil];
		[self resetAfterFailure];
		return;
	}
	[self.progressBar setProgress:0];
	[self.progressBar setHidden:NO];
	[self.progressBar setCancelHidden:NO];
	NSURLSessionDataTask* dataTask = [[NSURLSession sharedSession] dataTaskWithURL:keyURL completionHandler:^(NSData* data, NSURLResponse* response, NSError* error) {
		if (error || !data) {
			return dispatch_async(dispatch_get_main_queue(), ^{
				[Utils showError:self title:@"launcher.error.req-failed".loc error:error];
				AppLog(@"Error during request: %@", error);
				[self resetAfterFailure];
			});
		}
		NSString* body = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
		NSString* keyData = [[NSString stringWithFormat:@"%@__KEY_PART1__", body] stringByReplacingOccurrencesOfString:@"\n" withString:@""];
		NSString* eStr = @"__DOWNLOAD_LINK__";
		NSData* dataToDecrypt = [[NSData alloc] initWithBase64EncodedString:eStr options:0];
		NSData* plain = dataToDecrypt ? [Utils decryptData:dataToDecrypt withKey:keyData] : nil;
		NSString* decoded = plain ? [[NSString alloc] initWithData:plain encoding:NSUTF8StringEncoding] : nil;
		NSData* decodedb64Data = decoded ? [[NSData alloc] initWithBase64EncodedString:decoded options:0] : nil;
		NSString* decb64 = decodedb64Data ? [[NSString alloc] initWithData:decodedb64Data encoding:NSUTF8StringEncoding] : nil;
		NSURL* ipaURL = decb64 ? [NSURL URLWithString:decb64] : nil;
		dispatch_async(dispatch_get_main_queue(), ^{
			if (!ipaURL) {
				[Utils showError:self title:@"launcher.error.req-failed".loc error:nil];
				AppLog(@"Error during decoding, data is invalid.");
				[self resetAfterFailure];
				return;
			}
			NSURLSession* session = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration] delegate:self delegateQueue:nil];
			downloadTask = [session downloadTaskWithURL:ipaURL];
			[downloadTask resume];
		});
	}];
	[dataTask resume];
}

#pragma mark - Signing

// cert check + sign
- (void)certSign:(BOOL)force patch:(BOOL)patch mods:(BOOL)mods done:(SignDone)done {
	self.optionalTextLabel.text = @"launcher.status.signing".loc;
	if (![LCUtils certificateData]) {
		return done(NO, @"No certificate found. Please go to settings to import a certificate.");
	}
	[LCUtils validateCertificate:^(int status, NSDate* expirationDate, NSString* errorC) {
		if (errorC) {
			return done(NO, [NSString stringWithFormat:@"launcher.error.sign.invalidcert".loc, errorC]);
		}
		if (status != 0) {
			return done(NO, @"launcher.error.sign.invalidcert2".loc);
		}
		LCAppInfo* app = [[LCAppInfo alloc] initWithBundlePath:[[LCPath bundlePath] URLByAppendingPathComponent:@"com.robtop.geometryjump.app"].path];
		void (^run)(void) = ^{
			[app patchExecAndSignIfNeedWithCompletionHandler:^(BOOL signSuccess, NSString* signError) {
				if (signError)
					return done(NO, signError);
				[LCUtils signTweaks:[LCPath tweakPath] force:force progressHandler:^(NSProgress* progress) {} completion:^(NSError* error) {
					if (error != nil) {
						AppLog(@"Detailed error for signing tweaks: %@", error);
						return done(NO, @"Couldn't sign tweaks. Please make sure that you imported a certificate in settings.");
					}
					if (!mods)
						return done(YES, nil);
					NSURL* modsPath = [[LCPath dataPath] URLByAppendingPathComponent:@"game/geode"];
					[LCUtils signModsNew:modsPath force:force progressHandler:^(NSProgress* progress) {} completion:^(NSError* newError) {
						if (newError != nil) {
							AppLog(@"Signing mods (new) reported: %@", newError);
						}
						[LCUtils signMods:modsPath force:force progressHandler:^(NSProgress* progress) {} completion:^(NSError* modError) {
							if (modError != nil) {
								AppLog(@"Detailed error for signing mods: %@", modError);
								return done(NO, @"Couldn't sign mods. Please make sure that you imported a certificate in settings.");
							}
							[[Utils getPrefs] setValue:[Utils gdBundleName] forKey:@"selected"];
							[[Utils getPrefs] setValue:@"GeometryDash" forKey:@"selectedContainer"];
							done(YES, nil);
						}];
					}];
				}];
			} progressHandler:^(NSProgress* signProgress) {} forceSign:force blockMainThread:YES];
		};
		if (patch) {
			[Patcher patchGeode:^(BOOL success, NSString* error) {
				AppLog(@"Patched Geode (Success: %@, Error: %@)", success ? @"YES" : @"NO", error);
				run();
			}];
		} else {
			run();
		}
	}];
}

- (void)origThenSign:(BOOL)force mods:(BOOL)mods done:(SignDone)done {
	[Utils copyOrigBinary:^(BOOL success, NSString* error) {
		dispatch_async(dispatch_get_main_queue(), ^{
			if (!success)
				return done(NO, error);
			[self certSign:force patch:YES mods:mods done:done];
		});
	}];
}

- (void)jitlessSign:(BOOL)force safe:(BOOL)safe mods:(BOOL)mods done:(SignDone)done {
	NSURL* bundlePath = [[LCPath bundlePath] URLByAppendingPathComponent:[Utils gdBundleName]];
	[Patcher patchGDBinary:[bundlePath URLByAppendingPathComponent:@"GeometryOriginal"] to:[bundlePath URLByAppendingPathComponent:@"GeometryJump"] withHandlerAddress:0xa4c000
					 force:NO
			  withSafeMode:safe
		  withEntitlements:NO completionHandler:^(BOOL success, NSString* error) {
			  dispatch_async(dispatch_get_main_queue(), ^{
				  if (!success)
					  return done(NO, error);
				  if (![[Utils getPrefs] boolForKey:@"JITLESS"])
					  return done(YES, nil);
				  BOOL f = force;
				  if ([error isEqualToString:@"force"]) {
					  AppLog(@"Signing is forced!");
					  f = YES;
				  }
				  [self certSign:f patch:NO mods:mods done:done];
			  });
		  }];
}

- (void)signAppWithSafeMode:(SignDone)completionHandler {
	if ([[Utils getPrefs] boolForKey:@"JITLESS"]) {
		[self jitlessSign:NO safe:YES mods:NO done:completionHandler];
	} else if ([[Utils getPrefs] integerForKey:@"FORCE_CERT_JIT"]) {
		[self origThenSign:NO mods:NO done:completionHandler];
	} else if (@available(iOS 26.0, *)) {
		[self origThenSign:NO mods:NO done:completionHandler];
	} else {
		completionHandler(YES, nil);
	}
}

- (void)signApp:(BOOL)forceSign completionHandler:(SignDone)completionHandler {
	if (![[Utils getPrefs] boolForKey:@"JITLESS"] && ![[Utils getPrefs] boolForKey:@"FORCE_PATCHING"] && ![[Utils getPrefs] integerForKey:@"FORCE_CERT_JIT"]) {
		return [Patcher patchGeode:^(BOOL success, NSString* error) {
			AppLog(@"Patched Geode (Success: %@, Error: %@)", success ? @"YES" : @"NO", error);
			completionHandler(YES, nil);
		}];
	}
	if ([[Utils getPrefs] boolForKey:@"JITLESS"]) {
		[self jitlessSign:forceSign safe:NO mods:YES done:completionHandler];
	} else if ([[Utils getPrefs] integerForKey:@"FORCE_CERT_JIT"]) {
		[self origThenSign:forceSign mods:YES done:completionHandler];
	} else if (@available(iOS 26.0, *)) {
		[self origThenSign:forceSign mods:YES done:completionHandler];
	} else {
		NSURL* bundlePath = [[LCPath bundlePath] URLByAppendingPathComponent:[Utils gdBundleName]];
		[Patcher patchGDBinary:[bundlePath URLByAppendingPathComponent:@"GeometryOriginal"] to:[bundlePath URLByAppendingPathComponent:@"GeometryJump"] withHandlerAddress:0xa4c000
						 force:NO
				  withSafeMode:NO
			  withEntitlements:NO completionHandler:^(BOOL success, NSString* error) { completionHandler(success, error); }];
	}
}

#pragma mark - Enterprise helper

- (NSString*)encodedArgs:(BOOL)safeMode offset:(NSString*)offset {
	NSString* env;
	NSString* launchArgs = [[Utils getPrefs] stringForKey:@"LAUNCH_ARGS"];
	if (launchArgs && [launchArgs length] > 2) {
		env = launchArgs;
	} else if (safeMode) {
		env = [NSString stringWithFormat:@"--geode:use-common-handler-offset=%@ --geode:safe-mode", offset];
	} else {
		env = [NSString stringWithFormat:@"--geode:use-common-handler-offset=%@", offset];
	}
	NSString* b64 = [[env dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
	NSMutableString* encodedUrl = [b64 mutableCopy];
	[encodedUrl replaceOccurrencesOfString:@"+" withString:@"-" options:0 range:NSMakeRange(0, encodedUrl.length)];
	[encodedUrl replaceOccurrencesOfString:@"/" withString:@"_" options:0 range:NSMakeRange(0, encodedUrl.length)];
	while ([encodedUrl hasSuffix:@"="]) {
		[encodedUrl deleteCharactersInRange:NSMakeRange(encodedUrl.length - 1, 1)];
	}
	return encodedUrl;
}

- (void)openHelperURL:(NSString*)openURL {
	NSURL* url = [NSURL URLWithString:openURL];
	if (url && [[UIApplication sharedApplication] canOpenURL:url]) {
		[[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
	} else {
		[self.launchButton setEnabled:YES];
		UIAlertController* resultAlert = [UIAlertController alertControllerWithTitle:@"common.error".loc message:@"launcher.error.enterprise-launch".loc
																	  preferredStyle:UIAlertControllerStyleAlert];
		[resultAlert addAction:[UIAlertAction actionWithTitle:@"common.ok".loc style:UIAlertActionStyleDefault handler:nil]];
		[self presentViewController:resultAlert animated:YES completion:nil];
	}
}

- (void)launchHelper2:(BOOL)safeMode patchCheck:(BOOL)patchCheck {
	NSString* encodedUrl = [self encodedArgs:safeMode offset:@"a4c000"];
	NSString* fps = [[Utils getPrefs] boolForKey:@"USE_MAX_FPS"] ? @"&cahighfps=1" : @"";
	NSString* openURL = [NSString stringWithFormat:@"geode-helper://launch?args=%@%@", encodedUrl, fps];
	if (patchCheck) {
		NSString* checksum = [EnterpriseCompare getChecksum:NO];
		NSInteger modCount = [EnterpriseCompare getModCount:NO];
		openURL = [NSString stringWithFormat:@"geode-helper://launch?checksum=%@&count=%ld&args=%@%@", checksum, (long)modCount, encodedUrl, fps];
	}
	[self openHelperURL:openURL];
}

- (void)launchHelper:(BOOL)safeMode {
	NSString* encodedUrl = [self encodedArgs:safeMode offset:@"8b8000"];
	NSString* openURL = [NSString stringWithFormat:@"geode-helper://check?safe=%d&callback=%@&args=%@", safeMode,
												   NSBundle.mainBundle.infoDictionary[@"CFBundleURLTypes"][0][@"CFBundleURLSchemes"][0], encodedUrl];
	[self openHelperURL:openURL];
}

- (void)watchCompression {
	[self.compressTimer invalidate];
	__block CGFloat last = -1;
	__block NSDate* lastChange = [NSDate date];
	self.compressTimer = [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer* _Nonnull timer) {
		CGFloat p = getProgressCompress();
		if (p != last) {
			last = p;
			lastChange = [NSDate date];
		}
		if (p >= 100) {
			[self progressVisibility:YES];
			[UIApplication sharedApplication].idleTimerDisabled = NO;
			[timer invalidate];
			self.compressTimer = nil;
		} else if ([[NSDate date] timeIntervalSinceDate:lastChange] > 180) {
			// stuck, stop polling
			[timer invalidate];
			self.compressTimer = nil;
			[self progressVisibility:YES];
			[UIApplication sharedApplication].idleTimerDisabled = NO;
			[Utils showError:self title:@"home.compress-stuck".loc error:nil];
		} else {
			[self barProgress:p];
		}
	}];
}

- (BOOL)bundleIPAWithPatch:(BOOL)safeMode withLaunch:(BOOL)launch {
	[UIApplication sharedApplication].idleTimerDisabled = YES;
	BOOL ok = [self bundleIPAPrep];
	if (!ok) {
		[UIApplication sharedApplication].idleTimerDisabled = NO;
		[self.launchButton setEnabled:YES];
		return NO;
	}
	NSURL* bundlePath = [[LCPath bundlePath] URLByAppendingPathComponent:[Utils gdBundleName]];
	[Patcher patchGDBinary:[bundlePath URLByAppendingPathComponent:@"GeometryOriginal"] to:[bundlePath URLByAppendingPathComponent:@"GeometryJump"] withHandlerAddress:0xa4c000
					 force:[[Utils getPrefs] boolForKey:@"IS_COMPRESSING_IPA"]
			  withSafeMode:safeMode
		  withEntitlements:YES completionHandler:^(BOOL success, NSString* error) {
			  dispatch_async(dispatch_get_main_queue(), ^{
				  if (!success) {
					  [UIApplication sharedApplication].idleTimerDisabled = NO;
					  [self.launchButton setEnabled:YES];
					  [Utils showError:self title:error error:nil];
					  return;
				  }
				  if ([error isEqualToString:@"force"]) {
					  AppLog(@"Starting compression of IPA due to force...");
					  [self.progressBar setProgressText:@"launcher.progress.patch.text".loc];
					  [self.progressBar setHidden:NO];
					  [self.progressBar setCancelHidden:YES];
					  [self barProgress:0];
					  [self watchCompression];
					  dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{ [Utils bundleIPA:self]; });
				  } else if (launch) {
					  [UIApplication sharedApplication].idleTimerDisabled = NO;
					  [self launchHelper:safeMode];
				  } else {
					  [UIApplication sharedApplication].idleTimerDisabled = NO;
					  [self.launchButton setEnabled:YES];
					  [Utils showNotice:self title:@"launcher.notice.enterprise.s3".loc];
				  }
			  });
		  }];
	return YES;
}

- (BOOL)bundleIPAPrep {
	NSURL* bundlePath = [[LCPath bundlePath] URLByAppendingPathComponent:[Utils gdBundleName]];
	NSFileManager* fm = [NSFileManager defaultManager];
	NSString* infoPath = [bundlePath URLByAppendingPathComponent:@"Info.plist"].path;
	NSString* infoBackupPath = [bundlePath URLByAppendingPathComponent:@"InfoBackup.plist"].path;
	NSError* err;
	if (![fm fileExistsAtPath:infoBackupPath]) {
		if (![fm copyItemAtPath:infoPath toPath:infoBackupPath error:&err]) {
			[Utils showError:self title:@"Failed to copy Info.plist" error:err];
			return NO;
		}
	}
	NSMutableDictionary* infoDict = [NSMutableDictionary dictionaryWithContentsOfFile:infoBackupPath];
	if (!infoDict) {
		[Utils showError:self title:@"Couldn't read InfoBackup.plist" error:nil];
		return NO;
	}
	infoDict[@"CFBundleDisplayName"] = @"Geode Helper";
	infoDict[@"CFBundleIdentifier"] = @"com.geode.helper";
	infoDict[@"GCSupportsControllerUserInteraction"] = @YES;
	infoDict[@"GCSupportsGameMode"] = @YES;
	infoDict[@"LSApplicationCategoryType"] = @"public.app-category.games";
	infoDict[@"CADisableMinimumFrameDuration"] = @YES;
	infoDict[@"CADisableMinimumFrameDurationOnPhone"] = @YES;
	infoDict[@"UISupportsDocumentBrowser"] = @YES;
	infoDict[@"UIFileSharingEnabled"] = @YES;
	infoDict[@"LSSupportsOpeningDocumentsInPlace"] = @YES;
	infoDict[@"MinimumOSVersion"] = @"13.0";
	infoDict[@"NSMicrophoneUsageDescription"] = @"A mod you are using is requesting this permission.";
	infoDict[@"NSCameraUsageDescription"] = @"A mod you are using is requesting this permission.";

	for (NSString* key in @[ @"CFBundleIcons", @"CFBundleIcons~ipad" ]) {
		NSMutableDictionary* icons = [infoDict[key] mutableCopy];
		NSMutableDictionary* primary = [icons[@"CFBundlePrimaryIcon"] mutableCopy];
		if (!primary)
			continue;
		primary[@"CFBundleIconName"] = @"HelperIcon";
		NSMutableArray* files = [primary[@"CFBundleIconFiles"] mutableCopy];
		for (NSUInteger i = 0; i < files.count; i++) {
			if ([files[i] hasPrefix:@"AppIcon"]) {
				files[i] = [files[i] stringByReplacingOccurrencesOfString:@"AppIcon" withString:@"HelperIcon"];
			}
		}
		if (files)
			primary[@"CFBundleIconFiles"] = files;
		icons[@"CFBundlePrimaryIcon"] = primary;
		infoDict[key] = icons;
	}

	infoDict[@"LSApplicationQueriesSchemes"] = @[ @"geode", @"geode-helper" ];
	infoDict[@"CFBundleURLTypes"] = @[ @{ @"CFBundleURLName" : @"com.geode.helper.urlscheme", @"CFBundleURLSchemes" : @[ @"geode-helper" ] } ];
	[infoDict writeToFile:infoPath atomically:YES];

	if (![fm fileExistsAtPath:[bundlePath URLByAppendingPathComponent:@"HelperIcon60x60@2x.png"].path]) {
		NSString* res = [[NSBundle mainBundle] resourcePath];
		[fm copyItemAtPath:[res stringByAppendingPathComponent:@"GD/AppIcon76x76@2x~ipad.png"] toPath:[bundlePath URLByAppendingPathComponent:@"HelperIcon76x76@2x~ipad.png"].path error:nil];
		[fm copyItemAtPath:[res stringByAppendingPathComponent:@"GD/AppIcon60x60@2x.png"] toPath:[bundlePath URLByAppendingPathComponent:@"HelperIcon60x60@2x.png"].path error:nil];
	}

	NSString* docPath = [fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].lastObject.path;
	NSString* tweakPath = [NSString stringWithFormat:@"%@/Tweaks/Geode.ios.dylib", docPath];
	NSString* tweakBundlePath = [bundlePath URLByAppendingPathComponent:@"Geode.ios.dylib"].path;
	if ([fm fileExistsAtPath:tweakBundlePath]) {
		NSError* removeError;
		if (![fm removeItemAtPath:tweakBundlePath error:&removeError]) {
			[Utils showError:self title:@"Failed to delete old Geode library" error:removeError];
			return NO;
		}
	}
	NSString* tweakLoaderPath = [bundlePath URLByAppendingPathComponent:@"EnterpriseLoader.dylib"].path;
	NSString* target = [NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"EnterpriseLoader.dylib"];
	if ([fm fileExistsAtPath:tweakLoaderPath]) {
		[fm removeItemAtPath:tweakLoaderPath error:nil];
	}
	NSError* loaderErr;
	if (![fm copyItemAtPath:target toPath:tweakLoaderPath error:&loaderErr]) {
		AppLog(@"Failed to copy EnterpriseLoader: %@", loaderErr);
	}
	err = nil;
	if (![fm copyItemAtPath:tweakPath toPath:tweakBundlePath error:&err]) {
		[Utils showError:self title:@"Failed to copy Geode library" error:err];
		return NO;
	}

	NSData* tdata = [NSData dataWithContentsOfFile:tweakPath options:0 error:nil];
	NSData* bdata = [NSData dataWithContentsOfFile:tweakBundlePath options:0 error:nil];
	if (!tdata || !bdata) {
		[Utils showError:self title:@"Failed to read Geode.ios.dylib" error:nil];
		return NO;
	}
	NSString* bsum = [Utils sha256sumWithData:bdata];
	NSString* tsum = [Utils sha256sumWithData:tdata];
	if (![bsum isEqualToString:tsum]) {
		[Utils showError:self title:[NSString stringWithFormat:@"Checksum mismatch (%@ & %@)", bsum, tsum] error:nil];
		return NO;
	}
	NSString* uniqId = [[[UIDevice currentDevice] identifierForVendor] UUIDString] ?: @"";
	[fm createFileAtPath:[bundlePath URLByAppendingPathComponent:@"sf.bd"].path contents:[uniqId dataUsingEncoding:NSUTF8StringEncoding] attributes:@{}];
	return YES;
}

#pragma mark - Launch

- (void)launchSafe {
	[self stopCountdown];
	self.autoLaunchDone = YES;
	NSFileManager* fm = [NSFileManager defaultManager];
	if (![Utils isSandboxed]) {
		[Utils tweakLaunch_withSafeMode:true];
		return;
	}
	if (!self.launchButton.enabled) {
		[Utils showError:self title:@"The game is already launching! Please wait." error:nil];
		return;
	}
	NSUserDefaults* prefs = [Utils getPrefs];
	if ([prefs boolForKey:@"MANUAL_REOPEN"] && ![prefs boolForKey:@"JITLESS"] && ![prefs boolForKey:@"FORCE_CERT_JIT"]) {
		[prefs setValue:[Utils gdBundleName] forKey:@"selected"];
		[prefs setValue:@"GeometryDash" forKey:@"selectedContainer"];
		[prefs setBool:YES forKey:@"safemode"];
		[fm createFileAtPath:[[LCPath docPath] URLByAppendingPathComponent:@"jitflag"].path contents:[[NSData alloc] init] attributes:@{}];
		[Utils showNotice:self title:NSClassFromString(@"LCSharedUtils") ? @"launcher.relaunch-notice.lc".loc : @"launcher.relaunch-notice".loc];
		return;
	}
	void (^go)(void) = ^{
		if (NSClassFromString(@"LCSharedUtils")) {
			[prefs setValue:[Utils gdBundleName] forKey:@"selected"];
			[prefs setValue:@"GeometryDash" forKey:@"selectedContainer"];
			[prefs setBool:YES forKey:@"safemode"];
			AppLog(@"Launching in Safe Mode");
			if (![LCUtils launchToGuestApp]) {
				[self.launchButton setEnabled:YES];
				[Utils showErrorGlobal:[NSString stringWithFormat:@"launcher.error.gd".loc, @"launcher.error.app-uri".loc] error:nil];
			}
		} else {
			NSString* openURL = [NSString stringWithFormat:@"%@://safe-mode", NSBundle.mainBundle.infoDictionary[@"CFBundleURLTypes"][0][@"CFBundleURLSchemes"][0]];
			NSURL* url = [NSURL URLWithString:openURL];
			if ([[UIApplication sharedApplication] canOpenURL:url]) {
				[self.launchButton setEnabled:NO];
				[[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
			} else {
				[self.launchButton setEnabled:YES];
			}
		}
	};
	BOOL needsSign = ([prefs boolForKey:@"JITLESS"] || [prefs boolForKey:@"FORCE_CERT_JIT"]) && ![prefs boolForKey:@"DONT_PATCH_SAFEMODE"];
	if ([prefs boolForKey:@"ENTERPRISE_MODE"]) {
		[self.launchButton setEnabled:NO];
		[self launchHelper2:YES patchCheck:NO];
	} else if (needsSign) {
		[self.launchButton setEnabled:NO];
		[self signAppWithSafeMode:^(BOOL success, NSString* error) {
			dispatch_async(dispatch_get_main_queue(), ^{
				if (!success) {
					[Utils showError:self title:error error:nil];
					[self.launchButton setEnabled:YES];
					return;
				}
				go();
			});
		}];
	} else {
		go();
	}
}

- (void)launchGame {
	[self.launchTimer invalidate];
	self.launchTimer = nil;
	self.autoLaunchDone = YES;
	[self.launchButton setEnabled:NO];
	if (([[Utils getPrefs] boolForKey:@"MANUAL_REOPEN"] && [Utils isSandboxed])) {
		[[Utils getPrefs] setValue:[Utils gdBundleName] forKey:@"selected"];
		[[Utils getPrefs] setValue:@"GeometryDash" forKey:@"selectedContainer"];
		[[Utils getPrefs] setBool:NO forKey:@"safemode"];
		NSFileManager* fm = [NSFileManager defaultManager];
		[fm createFileAtPath:[[LCPath docPath] URLByAppendingPathComponent:@"jitflag"].path contents:[[NSData alloc] init] attributes:@{}];
		[Utils showNotice:self title:NSClassFromString(@"LCSharedUtils") ? @"launcher.relaunch-notice.lc".loc : @"launcher.relaunch-notice".loc];
		[self.launchButton setEnabled:YES];
		return;
	}
	NSFileManager* fm = [NSFileManager defaultManager];
	if ([[Utils getPrefs] boolForKey:@"ENTERPRISE_MODE"]) {
		if (![fm fileExistsAtPath:[[fm temporaryDirectory] URLByAppendingPathComponent:@"Helper.ipa"].path] && ![fm fileExistsAtPath:[[LCPath docPath] URLByAppendingPathComponent:@"Helper.ipa"].path]) {
			UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"common.notice".loc message:@"launcher.notice.enterprise.s1".loc
																	preferredStyle:UIAlertControllerStyleAlert];
			[alert addAction:[UIAlertAction actionWithTitle:@"common.yes".loc style:UIAlertActionStyleDefault
													handler:^(UIAlertAction* _Nonnull action) { [self bundleIPAWithPatch:NO withLaunch:NO]; }]];
			[alert addAction:[UIAlertAction actionWithTitle:@"common.no".loc style:UIAlertActionStyleCancel
													handler:^(UIAlertAction* _Nonnull action) { [self.launchButton setEnabled:YES]; }]];
			[self presentViewController:alert animated:YES completion:nil];
		} else {
			[self bundleIPAWithPatch:NO withLaunch:YES];
		}
		return;
	} else if (![Utils isDevCert]) {
		[Utils showNotice:self title:@"Geode was signed without entitlements! Please follow the guide on Enterprise Mode, or sign Geode with entitlements (recommended)."];
		[self.launchButton setEnabled:YES];
		return;
	}
	if (![Utils isSandboxed]) {
		[self.launchButton setEnabled:YES];
		[self updateState];
		[Utils tweakLaunch_withSafeMode:false];
		return;
	}
	if ([[Utils getPrefs] boolForKey:@"JITLESS"] || [[Utils getPrefs] boolForKey:@"FORCE_PATCHING"] || [[Utils getPrefs] integerForKey:@"FORCE_CERT_JIT"]) {
		[self setStatusText:@"launcher.status.patching".loc];
	}
	[self signApp:NO completionHandler:^(BOOL success, NSString* error) {
		dispatch_async(dispatch_get_main_queue(), ^{
			if (!success) {
				[Utils showError:self title:error error:nil];
				[self updateState];
				return;
			}
			if (NSClassFromString(@"LCSharedUtils")) {
				// since we told the user you cant use TweakLoader
				[[Utils getPrefs] setValue:[Utils gdBundleName] forKey:@"selected"];
				[[Utils getPrefs] setValue:@"GeometryDash" forKey:@"selectedContainer"];
				[[Utils getPrefs] setBool:NO forKey:@"safemode"];
				AppLog(@"Launching Geometry Dash");
				if (![LCUtils launchToGuestApp]) {
					[Utils showErrorGlobal:[NSString stringWithFormat:@"launcher.error.gd".loc, @"launcher.error.app-uri".loc] error:nil];
					[self updateState];
				}
			} else {
				NSString* openURL = [NSString stringWithFormat:@"%@://launch", NSBundle.mainBundle.infoDictionary[@"CFBundleURLTypes"][0][@"CFBundleURLSchemes"][0]];
				NSURL* url = [NSURL URLWithString:openURL];
				if ([[UIApplication sharedApplication] canOpenURL:url]) {
					[self setStatusText:nil];
					[[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
				} else {
					[self updateState];
				}
			}
		});
	}];
}

#pragma mark - Download delegate

- (void)URLSession:(NSURLSession*)session
				 downloadTask:(NSURLSessionDownloadTask*)task
				 didWriteData:(int64_t)bytesWritten
			totalBytesWritten:(int64_t)totalBytesWritten
	totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
	if (totalBytesExpectedToWrite <= 0)
		return;
	dispatch_async(dispatch_get_main_queue(), ^{
		CGFloat progress = (CGFloat)totalBytesWritten / (CGFloat)totalBytesExpectedToWrite * 100.0;
		[self.progressBar setProgress:progress];
	});
}

- (void)URLSession:(NSURLSession*)session downloadTask:(NSURLSessionDownloadTask*)task didFinishDownloadingToURL:(NSURL*)location {
	dispatch_async(dispatch_get_main_queue(), ^{
		AppLog(@"start installing ipa!");
		self.optionalTextLabel.text = @"launcher.status.extracting".loc;
		[self.progressBar setProgressText:@"launcher.progress.extract.text".loc];
		[self.progressBar setHidden:NO];
		[self.progressBar setCancelHidden:YES];
	});
	// temp file dies after return
	[VerifyInstall startGDInstall:self url:location];
}

- (void)URLSession:(NSURLSession*)session task:(NSURLSessionTask*)task didCompleteWithError:(NSError*)error {
	[session finishTasksAndInvalidate];
	if (!error)
		return;
	dispatch_async(dispatch_get_main_queue(), ^{
		if (!([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled)) {
			[Utils showError:self title:@"launcher.error.download-fail".loc error:error];
		}
		[self resetAfterFailure];
	});
}

- (void)cancelDownload {
	if (downloadTask != nil) {
		[downloadTask cancel];
		downloadTask = nil;
	}
	[self resetAfterFailure];
}

#pragma mark - Document picker

- (void)documentPicker:(UIDocumentPickerViewController*)controller didPickDocumentsAtURLs:(nonnull NSArray<NSURL*>*)urls {
	NSURL* folderURL = urls.firstObject;
	if (![folderURL startAccessingSecurityScopedResource])
		return;
	NSFileManager* fm = [NSFileManager defaultManager];
	NSError* error;
	NSArray<NSString*>* entries = [fm contentsOfDirectoryAtPath:folderURL.path error:&error];
	if (error) {
		[folderURL stopAccessingSecurityScopedResource];
		[Utils showError:self title:@"Couldn't read folder" error:error];
		return;
	}
	if (![entries containsObject:@"game"] || ![entries containsObject:@"save"]) {
		[folderURL stopAccessingSecurityScopedResource];
		[Utils showError:self title:@"Incorrect Geode Helper directory. Please select the correct directory." error:nil];
		return;
	}
	NSData* bookmark = [folderURL bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:NULL];
	[[Utils getPrefs] setBool:YES forKey:@"HAS_IMPORTED_BOOKMARK"];
	[[Utils getPrefs] setObject:bookmark forKey:@"GEODE_HELPER_BOOKMARK"];
	[folderURL stopAccessingSecurityScopedResource];
	[Utils showNotice:self title:@"launcher.notice.enterprise.s3".loc];
}

@end
