#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import "ChannelsVC.h"
#import "HomeVC.h"
#import "Library.h"
#import "SourcesVC.h"
#import "UI.h"

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation AppDelegate

static UINavigationController *Tab(UIViewController *root, NSString *title, NSString *icon) {
    UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:root];
    n.tabBarItem = [[UITabBarItem alloc] initWithTitle:title image:TabIcon(icon) tag:0];
    return n;
}

- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)opts {
    // Playback : le son passe même avec le switch silencieux activé.
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:nil];
    [UINavigationBar appearance].barStyle = UIBarStyleBlack;
    [UITabBar appearance].barStyle = UIBarStyleBlack;

    UITabBarController *tabs = [UITabBarController new];
    SourcesVC *sources = [SourcesVC new];
    __weak UITabBarController *w = tabs;
    sources.onChange = ^{ [Library.shared reset]; w.selectedIndex = 0; };
    tabs.viewControllers = @[Tab([HomeVC new], @"Accueil", @"home"),
                             Tab([[ChannelsVC alloc] initWithKind:@"live"], @"Direct", @"live"),
                             Tab([[ChannelsVC alloc] initWithKind:@"movie"], @"Films", @"movie"),
                             Tab([[ChannelsVC alloc] initWithKind:@"series"], @"Séries", @"series"),
                             Tab(sources, @"Paramètres", @"settings")];
    tabs.selectedIndex = CurrentSource() ? 0 : 4; // première ouverture : l'écran des sources demande d'ajouter la première

    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.tintColor = AppAccent();
    self.window.rootViewController = tabs;
    [self.window makeKeyAndVisible];
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class));
    }
}
