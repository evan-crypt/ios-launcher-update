#import "../RootViewController.h"
#import <UIKit/UIKit.h>

@interface ProgressBar : UIView

@property(nonatomic, assign) CGFloat progress;
@property(nonatomic, copy) NSString* progressText;
@property(nonatomic, assign) BOOL showCancelButton;
@property(nonatomic, weak) RootViewController* root;

- (instancetype)initWithFrame:(CGRect)frame progressText:(NSString*)progressText showCancelButton:(BOOL)showCancelButton root:(RootViewController*)root;
- (void)setCancelHidden:(BOOL)hidden;
- (void)refreshTheme;

@end
