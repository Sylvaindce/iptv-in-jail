#import <UIKit/UIKit.h>
#import "M3U.h"

UIColor *AppBG(void);
UIColor *AppAccent(void);
UIColor *ColorForTitle(NSString *s); // couleur stable par titre : fond d'affiche quand l'image manque
NSString *RatingText(NSString *rating); // "★ 7.5", nil si absente ou nulle
// Icône d'onglet dessinée en code (pas de SF Symbols avant iOS 13, pas d'assets dans le dépôt) : @"home", @"live", @"movie", @"series", @"settings".
UIImage *TabIcon(NSString *name);
UIButton *Pill(NSString *title, BOOL primary);

// Hauteur en pixels des affiches décodées (grille, rangées, fiche) : une seule taille, donc une seule entrée de cache par affiche.
static const CGFloat kPosterPx = 540;

// Charge `url` réduite à `maxPixel` pixels (cache mémoire + disque). `done` est appelé sur le thread principal,
// avec nil en cas d'échec. Retourne la tâche à annuler (nil si l'image était en cache : `done` a déjà été appelé).
// `poster` : l'image est recadrée en 2:3 et ses coins arrondis sont dessinés dans l'image (hors thread principal),
// ce qui évite le rendu hors écran d'un cornerRadius + clipsToBounds sur chaque cellule.
NSURLSessionTask *LoadImage(NSURL *url, CGFloat maxPixel, BOOL poster, void (^done)(UIImage *));

// Affiche (grille / rangée) ou, en mode compact, ligne de liste avec logo (chaînes en direct).
@interface PosterCell : UICollectionViewCell
- (void)configure:(Channel *)ch compact:(BOOL)compact;
@property (nonatomic, copy) NSString *epgID; // chaîne affichée, pour savoir si une réponse EPG tardive est encore pour cette cellule
- (void)showEPG:(NSString *)text;            // programme en cours à la place des badges ; texte vide : rien à changer
@end

// Hauteur d'une cellule affiche pour une largeur donnée.
CGFloat PosterHeight(CGFloat width);

// Rangée horizontale d'affiches (accueil, "même catégorie" d'une fiche film).
static const CGFloat kPosterW = 130;
static const CGFloat kRowTop = 38;
@interface RowCell : UITableViewCell <UICollectionViewDataSource, UICollectionViewDelegate>
@property (nonatomic, strong) UILabel *head;
@property (nonatomic, strong) UICollectionView *cv;
@property (nonatomic, copy) NSArray<Channel *> *items;
@property (nonatomic, copy) void (^onSelect)(Channel *);
@end

@interface SectionHeader : UICollectionReusableView
@property (nonatomic, strong) UILabel *label;
@property (nonatomic, copy) void (^onTap)(void); // toucher l'en-tête (réduire / déplier la section)
@end
