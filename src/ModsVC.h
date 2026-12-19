#import "RootViewController.h"
#import <UIKit/UIKit.h>

@interface ModsVC : UITableViewController <UIDocumentPickerDelegate, UISearchResultsUpdating>
@property(nonatomic, weak) RootViewController* root;
+ (NSString*)modsDir;
@end
