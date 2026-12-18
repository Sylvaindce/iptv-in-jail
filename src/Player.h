#import <UIKit/UIKit.h>
#import "History.h"

// Lance la lecture avec le lecteur choisi (intégré ou VLC). `resume` : reprend à la dernière position connue.
// La position n'est mémorisée qu'avec le lecteur intégré.
void PlayChannel(UIViewController *from, Channel *ch, BOOL resume);
// Idem pour `queue[index]` : à la fin de la lecture intégrée, propose l'élément suivant (épisodes d'une série).
void PlayQueue(UIViewController *from, NSArray<Channel *> *queue, NSInteger index, BOOL resume);

// Sélecteur "Lecteur intégré / VLC" lié au réglage global. Segment VLC désactivé si VLC n'est pas installé.
UISegmentedControl *PlayerPicker(void);
