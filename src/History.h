#import <Foundation/Foundation.h>
#import "M3U.h"

// Historique de reprise et marques "vu" : Foundation seulement, donc testé sur l'hôte (tests/m3u_test.m).

// URL sans identifiants : chez Xtream ils sont dans le chemin (.../movie/<user>/<pass>/12.mp4). Sert de clé pour que
// changer le mot de passe ne fasse pas perdre les marques. Les anciennes clés (URL complète) sont reconnues aussi.
NSString *MediaKey(NSString *url);

// Appelé par le lecteur toutes les 10 s et à la fermeture. Garde 20 lectures entamées ; "vu" posé à 95 %.
void RememberPosition(Channel *ch, double pos, double dur);

// "Vu" : posé automatiquement à 95 % avec le lecteur intégré, ou à la main (VLC n'est pas suivi). Une ligne regroupée est vue si l'une de ses versions l'est.
BOOL IsWatched(Channel *ch);
void SetWatched(Channel *ch, BOOL watched);
double ResumeFraction(Channel *ch);           // 0 à 1, progression d'une lecture inachevée (0 si aucune)

NSTimeInterval ResumePosition(Channel *ch);   // 0 si rien à reprendre
NSArray<Channel *> *ResumeList(void);         // lectures inachevées, la plus récente d'abord
