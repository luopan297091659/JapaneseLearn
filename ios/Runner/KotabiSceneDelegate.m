#import "KotabiSceneDelegate.h"

@implementation KotabiSceneDelegate

- (void)rememberWidgetURL:(NSURL *)url {
  if (![url.scheme.lowercaseString isEqualToString:@"kotabi"]) return;
  [[NSUserDefaults standardUserDefaults] setObject:url.absoluteString
                                            forKey:@"kotabi_pending_deep_link"];
  [[NSNotificationCenter defaultCenter] postNotificationName:@"KotabiDeepLinkReceived"
                                                      object:url.absoluteString];
}

- (void)scene:(UIScene *)scene
    willConnectToSession:(UISceneSession *)session
                 options:(UISceneConnectionOptions *)connectionOptions {
  for (UIOpenURLContext *context in connectionOptions.URLContexts) {
    [self rememberWidgetURL:context.URL];
  }
  [super scene:scene willConnectToSession:session options:connectionOptions];
}

- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)URLContexts {
  for (UIOpenURLContext *context in URLContexts) {
    [self rememberWidgetURL:context.URL];
  }
  [super scene:scene openURLContexts:URLContexts];
}

@end
