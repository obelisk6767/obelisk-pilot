// The launcher runs the unmodified Steam app with a private Lovely directory.
// Lovely writes logs and patches there, so the signed bundle stays read-only.
#import <Cocoa/Cocoa.h>

static NSString *const gameBinary = @"Contents/MacOS/love";
static NSString *const savedPath = @"BalatroPath";

static BOOL isGame(NSString *path) {
    return [path.lastPathComponent isEqualToString:@"Balatro.app"] &&
           [NSFileManager.defaultManager isExecutableFileAtPath:
               [path stringByAppendingPathComponent:gameBinary]];
}

static int fail(NSString *message, BOOL check) {
    fprintf(stderr, "%s\n", message.UTF8String);
    if (!check) {
        [NSApplication sharedApplication];
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"Obelisk Pilot could not start";
        alert.informativeText = message;
        [alert runModal];
    }
    return 1;
}

static NSString *findGame(BOOL check) {
    NSString *override = NSProcessInfo.processInfo.environment[@"BALATRO_APP"];
    if (override.length) return override.stringByStandardizingPath;

    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSString *path = [prefs stringForKey:savedPath];
    if (isGame(path)) return path;
    path = [NSHomeDirectory() stringByAppendingPathComponent:
        @"Library/Application Support/Steam/steamapps/common/Balatro/Balatro.app"];
    if (isGame(path) || check) return path;

    [NSApplication sharedApplication];
    NSOpenPanel *panel = NSOpenPanel.openPanel;
    panel.message = @"Choose Balatro.app in your Steam library.";
    panel.prompt = @"Use this game";
    panel.treatsFilePackagesAsDirectories = NO;
    if ([panel runModal] != NSModalResponseOK) return nil;
    path = panel.URL.path;
    if (isGame(path)) [prefs setObject:path forKey:savedPath];
    return path;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        BOOL check = argc == 2 && strcmp(argv[1], "--check") == 0;
        NSString *game = findGame(check);
        if (!game) return 0;
        if (!isGame(game)) return fail(@"Select the Steam copy of Balatro.app.", check);

        NSBundle *bundle = NSBundle.mainBundle;
        NSString *loader = [bundle.privateFrameworksPath stringByAppendingPathComponent:@"liblovely.dylib"];
        NSString *pilot = [bundle.resourcePath stringByAppendingPathComponent:@"Pilot"];
        NSFileManager *files = NSFileManager.defaultManager;
        if (![files isReadableFileAtPath:loader] ||
            ![files isReadableFileAtPath:[pilot stringByAppendingPathComponent:@"lovely.toml"]]) {
            return fail(@"The launcher is incomplete. Copy it again from the disk image.", check);
        }
        if ([loader containsString:@":"]) {
            return fail(@"Move Obelisk Pilot to a path without a colon.", check);
        }

        NSString *mods = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSError *error = nil;
        if (![files createDirectoryAtPath:mods withIntermediateDirectories:NO
                            attributes:@{NSFilePosixPermissions: @0700} error:&error]) {
            return fail(error.localizedDescription, check);
        }

        int status = 0;
        NSString *destination = [mods stringByAppendingPathComponent:@"Pilot"];
        if (![files copyItemAtPath:pilot toPath:destination error:&error]) {
            status = fail(error.localizedDescription, check);
        } else if (check) {
            printf("Obelisk Pilot is ready for %s\n", game.UTF8String);
        } else {
            NSMutableDictionary *env = [NSProcessInfo.processInfo.environment mutableCopy];
            env[@"DYLD_INSERT_LIBRARIES"] = loader;
            env[@"LOVELY_MOD_DIR"] = mods;
            NSTask *task = [NSTask new];
            task.executableURL = [NSURL fileURLWithPath:[game stringByAppendingPathComponent:gameBinary]];
            task.currentDirectoryURL = [NSURL fileURLWithPath:game.stringByDeletingLastPathComponent];
            task.environment = env;
            if ([task launchAndReturnError:&error]) {
                [task waitUntilExit];
                status = task.terminationStatus;
            } else {
                status = fail(error.localizedDescription, NO);
            }
        }
        [files removeItemAtPath:mods error:nil];
        return status;
    }
}
