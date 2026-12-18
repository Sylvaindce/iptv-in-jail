#import <UIKit/UIKit.h>
#import "M3U.h"

// Lance la lecture avec le lecteur choisi (intégré ou VLC). `resume` : reprend à la dernière position connue.
// La position n'est mémorisée qu'avec le lecteur intégré.
void PlayChannel(UIViewController *from, Channel *ch, BOOL resume);

NSTimeInterval ResumePosition(Channel *ch);   // 0 si rien à reprendre
NSArray<Channel *> *ResumeList(void);         // lectures inachevées, la plus récente d'abord

// Sélecteur "Lecteur intégré / VLC" lié au réglage global. Segment VLC désactivé si VLC n'est pas installé.
UISegmentedControl *PlayerPicker(void);
