#import <AppKit/AppKit.h>
#import <Sparkle/Sparkle.h>

// Use Sparkle's normal update driver. In this disposable fixture, answer
// the same prompts a user would accept during an interactive installation.
@interface TestDriver : SPUStandardUserDriver <SPUUpdaterDelegate>
@property(copy) NSString *feed;
@end

@implementation TestDriver
- (NSString *)feedURLStringForUpdater:(SPUUpdater *)updater
{
    return self.feed;
}

- (BOOL)updaterShouldRelaunchApplication:(SPUUpdater *)updater
{
    return NO;
}

- (void)showUpdateFoundWithAppcastItem:(SUAppcastItem *)item
                               state:(SPUUserUpdateState *)state
                               reply:(void (^)(SPUUserUpdateChoice))reply
{
    NSLog(@"Sparkle offered version %@", item.versionString);
    reply(SPUUserUpdateChoiceInstall);
}

- (void)showReadyToInstallAndRelaunch:(void (^)(SPUUserUpdateChoice))reply
{
    reply(SPUUserUpdateChoiceInstall);
}

- (void)showUpdaterError:(NSError *)error acknowledgement:(void (^)(void))acknowledgement
{
    NSLog(@"Sparkle rejected the test update: %@ %@", error, error.userInfo);
    exit(EXIT_FAILURE);
}

- (void)showUpdateInstalledAndRelaunched:(BOOL)relaunched acknowledgement:(void (^)(void))acknowledgement
{
    NSLog(@"Sparkle installed the update");
    acknowledgement();
    exit(EXIT_SUCCESS);
}

- (void)updater:(SPUUpdater *)updater didFinishUpdateCycleForUpdateCheck:(SPUUpdateCheck)kind error:(NSError *)error
{
    if (error != nil) {
        NSLog(@"Sparkle update cycle failed: %@ %@", error, error.userInfo);
        exit(EXIT_FAILURE);
    }
}
@end

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc != 3) { return EXIT_FAILURE; }
        NSApplication *application = NSApplication.sharedApplication;
        NSBundle *host = [NSBundle bundleWithPath:@(argv[1])];
        TestDriver *driver = [[TestDriver alloc] initWithHostBundle:host delegate:nil];
        driver.feed = @(argv[2]);
        SPUUpdater *updater = [[SPUUpdater alloc] initWithHostBundle:host applicationBundle:host userDriver:driver delegate:driver];
        NSError *error = nil;
        if (![updater startUpdater:&error] || !updater.automaticallyChecksForUpdates) {
            NSLog(@"Sparkle could not start automatic checks: %@", error);
            return EXIT_FAILURE;
        }
        [updater checkForUpdatesInBackground];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 75 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            NSLog(@"Timed out waiting for Sparkle");
            exit(EXIT_FAILURE);
        });
        [application run];
    }
    return EXIT_FAILURE;
}
