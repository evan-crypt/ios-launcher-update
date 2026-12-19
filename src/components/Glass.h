#import <UIKit/UIKit.h>

@interface Glass : NSObject
+ (BOOL)available;
+ (UIButton*)button:(BOOL)prominent;
+ (void)style:(UIButton*)btn prominent:(BOOL)prominent;
+ (void)style:(UIButton*)btn prominent:(BOOL)prominent tint:(UIColor*)tint;
+ (void)setTitle:(NSString*)title icon:(NSString*)icon on:(UIButton*)btn;
+ (UIVisualEffectView*)card:(CGFloat)radius;
+ (UIVisualEffectView*)tintedCard:(CGFloat)radius tint:(UIColor*)tint;
+ (void)addPress:(UIButton*)btn;
@end
