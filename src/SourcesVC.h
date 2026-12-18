#import <UIKit/UIKit.h>

// Sources enregistrées : @{id, name, type: "m3u"|"xtream", url | server,user,pass}
NSArray<NSDictionary *> *Sources(void);
NSDictionary *CurrentSource(void); // nil si aucune
NSString *CurrentSourceID(void);

// Liste des sources : choisir (tap), ajouter (+), modifier / supprimer (Modifier).
@interface SourcesVC : UITableViewController
// Appelé quand la source active change, est modifiée ou supprimée : l'appelant doit tout recharger.
@property (nonatomic, copy) void (^onChange)(void);
@end
