#import <UIKit/UIKit.h>
#import "M3U.h"

// Lance la lecture avec le lecteur choisi (intégré ou VLC). `resume` : reprend à la dernière position connue.
// La position n'est mémorisée qu'avec le lecteur intégré.
void PlayChannel(UIViewController *from, Channel *ch, BOOL resume);
// Idem pour `queue[index]` : à la fin de la lecture intégrée, propose l'élément suivant (épisodes d'une série).
void PlayQueue(UIViewController *from, NSArray<Channel *> *queue, NSInteger index, BOOL resume);

// "Vu" : posé automatiquement à 95 % avec le lecteur intégré, ou à la main (VLC n'est pas suivi). Une ligne regroupée est vue si l'une de ses versions l'est.
BOOL IsWatched(Channel *ch);
void SetWatched(Channel *ch, BOOL watched);
double ResumeFraction(Channel *ch);           // 0 à 1, progression d'une lecture inachevée (0 si aucune)

NSTimeInterval ResumePosition(Channel *ch);   // 0 si rien à reprendre
NSArray<Channel *> *ResumeList(void);         // lectures inachevées, la plus récente d'abord

// Sélecteur "Lecteur intégré / VLC" lié au réglage global. Segment VLC désactivé si VLC n'est pas installé.
UISegmentedControl *PlayerPicker(void);
