// Tells Mirage what is playing, in any app, and passes on play, pause and skip.
//
// macOS has no public way to do this. Its private MediaRemote framework answers only Apple's own programs, so Mirage has
// /usr/bin/perl load this library (see now-playing.pl). The idea comes from github.com/ungive/mediaremote-adapter.
//
// Writes one line of JSON per change to stdout: {} when nothing plays. Reads one command number per line from stdin:
// 2 play or pause, 4 next, 5 previous. Ends when stdin closes, so it never outlives Mirage.

#import <Foundation/Foundation.h>
#import <dlfcn.h>

typedef void (*Register)(dispatch_queue_t);
typedef void (*GetInfo)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*GetPlaying)(dispatch_queue_t, void (^)(Boolean));
typedef void (*GetClient)(dispatch_queue_t, void (^)(id));
typedef Boolean (*Send)(int, NSDictionary *);

static GetInfo getInfo;
static GetPlaying getPlaying;
static GetClient getClient;
static NSData *lastLine, *lastArtwork;
static BOOL isWaiting;

static void write_line(NSMutableDictionary *state, NSData *artwork) {
    // The cover is large, so it's only sent when it changed.
    BOOL isNewArtwork = artwork != lastArtwork && ![artwork isEqual:lastArtwork];
    if (isNewArtwork) state[@"artwork"] = artwork ? [artwork base64EncodedStringWithOptions:0] : @"";
    NSData *line = [NSJSONSerialization dataWithJSONObject:state options:NSJSONWritingSortedKeys error:nil];
    if (!line || [line isEqual:lastLine]) return;
    lastLine = line;
    lastArtwork = artwork;
    fwrite(line.bytes, 1, line.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static void read_state(void) {
    dispatch_queue_t queue = dispatch_get_main_queue();
    getInfo(queue, ^(NSDictionary *info) {
        getPlaying(queue, ^(Boolean isPlaying) {
            getClient(queue, ^(id client) {
                NSMutableDictionary *state = [NSMutableDictionary dictionary];
                id (^value)(NSString *, Class) = ^id(NSString *key, Class kind) {
                    id found = info[[@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:key]];
                    return [found isKindOfClass:kind] ? found : nil;
                };
                NSString *title = value(@"Title", NSString.class);
                if (title.length) {
                    state[@"title"] = title;
                    state[@"artist"] = value(@"Artist", NSString.class);
                    state[@"isPlaying"] = @(isPlaying != 0);
                    for (NSString *key in @[@"Duration", @"ElapsedTime"]) {
                        NSNumber *number = value(key, NSNumber.class);
                        if (number && isfinite(number.doubleValue)) state[key.lowercaseString] = number;
                    }
                    NSDate *time = value(@"Timestamp", NSDate.class);
                    if (time) state[@"timestamp"] = @(time.timeIntervalSince1970);
                    for (NSString *key in @[@"bundleIdentifier", @"parentApplicationBundleIdentifier"]) {
                        if (![client respondsToSelector:NSSelectorFromString(key)]) continue;
                        NSString *app = [client valueForKey:key];
                        if (app.length) state[@"app"] = app; // a browser's parent wins over its helper process
                    }
                }
                write_line(state, title.length ? value(@"ArtworkData", NSData.class) : nil);
            });
        });
    });
}

static void changed(void) {
    if (isWaiting) return; // several notifications arrive for one change
    isWaiting = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        isWaiting = NO;
        read_state();
    });
}

__attribute__((visibility("default"))) void mirage_now_playing(void) {
    void *remote = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    Register registerForChanges = remote ? (Register)dlsym(remote, "MRMediaRemoteRegisterForNowPlayingNotifications") : NULL;
    Send send = remote ? (Send)dlsym(remote, "MRMediaRemoteSendCommand") : NULL;
    getInfo = remote ? (GetInfo)dlsym(remote, "MRMediaRemoteGetNowPlayingInfo") : NULL;
    getPlaying = remote ? (GetPlaying)dlsym(remote, "MRMediaRemoteGetNowPlayingApplicationIsPlaying") : NULL;
    getClient = remote ? (GetClient)dlsym(remote, "MRMediaRemoteGetNowPlayingClient") : NULL;
    if (!registerForChanges || !send || !getInfo || !getPlaying || !getClient) exit(2);

    registerForChanges(dispatch_get_main_queue());
    for (NSString *name in @[@"InfoDidChange", @"ApplicationIsPlayingDidChange", @"ApplicationDidChange"]) {
        [NSNotificationCenter.defaultCenter
            addObserverForName:[NSString stringWithFormat:@"kMRMediaRemoteNowPlaying%@Notification", name]
                        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { changed(); }];
    }
    NSThread *input = [[NSThread alloc] initWithBlock:^{
        char line[16];
        while (fgets(line, sizeof line, stdin)) {
            int command = atoi(line);
            if (command == 2 || command == 4 || command == 5) dispatch_async(dispatch_get_main_queue(), ^{ send(command, nil); });
        }
        exit(0);
    }];
    [input start];
    read_state();
    CFRunLoopRun();
}
