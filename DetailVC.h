#import <UIKit/UIKit.h>
#import "M3U.h"

// Film : fiche + bouton Lecture. Série : fiche + épisodes par saison (chargés depuis le panel).
@interface DetailVC : UITableViewController
- (instancetype)initWithChannel:(Channel *)ch;
@end

// Film ou série : ouvre la fiche (navigation de `from`). Chaîne ou épisode : lance la lecture.
void OpenChannel(UIViewController *from, Channel *ch);
