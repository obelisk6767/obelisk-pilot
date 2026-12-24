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

static int fail(NSString *message, BOOL silent) {
    fprintf(stderr, "%s\n", message.UTF8String);
    if (!silent) {
        [NSApplication sharedApplication];
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"Obelisk Pilot";
        alert.alertStyle = NSAlertStyleWarning;
        alert.informativeText = message;
        [alert runModal];
    }
    return 1;
}

// Keep one private report, including at most the last 64 KiB of the newest log.
static NSString *saveDiagnostic(NSString *mods, NSString *reason) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSString *logs = [mods stringByAppendingPathComponent:@"lovely/log"];
    NSString *latest = nil;
    NSDate *modified = nil;
    for (NSString *name in [files contentsOfDirectoryAtPath:logs error:nil]) {
        NSString *path = [logs stringByAppendingPathComponent:name];
        NSDictionary *info = [files attributesOfItemAtPath:path error:nil];
        if (![info.fileType isEqualToString:NSFileTypeRegular]) continue;
        if (!latest || [info.fileModificationDate compare:modified] == NSOrderedDescending) {
            latest = path;
            modified = info.fileModificationDate;
        }
    }

    NSString *header = [NSString stringWithFormat:@"%@\n%@\n\n", NSDate.date, reason];
    NSMutableData *report = [[header dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    if (latest) {
        NSFileHandle *log = [NSFileHandle fileHandleForReadingAtPath:latest];
        unsigned long long length = 0;
        NSUInteger limit = 64 * 1024 - report.length;
        if ([log seekToEndReturningOffset:&length error:nil] &&
            [log seekToOffset:(length > limit ? length - limit : 0) error:nil]) {
            NSData *tail = [log readDataUpToLength:limit error:nil];
            if (tail) [report appendData:tail];
        }
        [log closeAndReturnError:nil];
    }

    NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Logs/Obelisk Pilot"];
    if (![files createDirectoryAtPath:dir withIntermediateDirectories:YES
                            attributes:@{NSFilePosixPermissions: @0700} error:nil]) return nil;
    NSString *path = [dir stringByAppendingPathComponent:@"last-failure.log"];
    return [report writeToFile:path options:NSDataWritingAtomic error:nil] ? path : nil;
}

static NSString *findGame(BOOL silent) {
    NSString *override = NSProcessInfo.processInfo.environment[@"BALATRO_APP"];
    if (override.length) return override.stringByStandardizingPath;

    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSString *path = [prefs stringForKey:savedPath];
    if (isGame(path)) return path;
    path = [NSHomeDirectory() stringByAppendingPathComponent:
        @"Library/Application Support/Steam/steamapps/common/Balatro/Balatro.app"];
    if (isGame(path) || silent) return path;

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
        BOOL silent = check || (argc == 2 && strcmp(argv[1], "--no-dialog") == 0);
        NSString *game = findGame(silent);
        if (!game) return 0;
        if (!isGame(game)) return fail(@"Select the Steam copy of Balatro.app.", silent);

        NSBundle *bundle = NSBundle.mainBundle;
        NSString *loader = [bundle.privateFrameworksPath stringByAppendingPathComponent:@"liblovely.dylib"];
        NSString *pilot = [bundle.resourcePath stringByAppendingPathComponent:@"Pilot"];
        NSFileManager *files = NSFileManager.defaultManager;
        if (![files isReadableFileAtPath:loader] ||
            ![files isReadableFileAtPath:[pilot stringByAppendingPathComponent:@"lovely.toml"]]) {
            return fail(@"The launcher is incomplete. Copy it again from the disk image.", silent);
        }
        if ([loader containsString:@":"]) {
            return fail(@"Move Obelisk Pilot to a path without a colon.", silent);
        }

        NSString *mods = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSError *error = nil;
        if (![files createDirectoryAtPath:mods withIntermediateDirectories:NO
                            attributes:@{NSFilePosixPermissions: @0700} error:&error]) {
            return fail(error.localizedDescription, silent);
        }

        int status = 0;
        NSString *failure = nil;
        NSString *destination = [mods stringByAppendingPathComponent:@"Pilot"];
        if (![files copyItemAtPath:pilot toPath:destination error:&error]) {
            status = 1;
            failure = error.localizedDescription;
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
                if (status != 0) {
                    BOOL signaled = task.terminationReason == NSTaskTerminationReasonUncaughtSignal;
                    failure = [NSString stringWithFormat:@"Balatro exited unexpectedly (%@ %d).",
                               signaled ? @"signal" : @"exit code", status];
                    NSString *path = saveDiagnostic(mods, failure);
                    failure = path ? [failure stringByAppendingFormat:@"\n\nDiagnostic saved to\n%@", path]
                                   : [failure stringByAppendingString:@"\n\nCould not save a diagnostic log."];
                }
            } else {
                status = 1;
                failure = error.localizedDescription;
            }
        }
        [files removeItemAtPath:mods error:nil];
        if (failure) fail(failure, silent);
        return status;
    }
}
