#import <UIKit/UIKit.h>
#import "M3U.h"

@interface ChannelsVC : UITableViewController
// Écran figé (épisodes d'une série) : ni source, ni recherche, ni rafraîchissement.
- (instancetype)initWithChannels:(NSArray<Channel *> *)channels title:(NSString *)title;
@end
