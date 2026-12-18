#import <UIKit/UIKit.h>

// Catalogue d'un type de contenu (@"live", @"movie" ou @"series") de la source active :
// grille d'affiches (films, séries) ou liste de logos (direct), regroupées par catégorie.
@interface ChannelsVC : UICollectionViewController
- (instancetype)initWithKind:(NSString *)kind;
@end
