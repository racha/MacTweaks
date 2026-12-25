// Tells MacTweaks what macOS says is playing. macOS answers only its own programs, so /usr/bin/perl loads this library and calls `run`.
//
// Output: one JSON object per line, and an empty one when nothing plays. `cover` names the picture, `coverData` comes only with a new one.
// Input: "seek <seconds>" or "read". Ends when the input closes, so nothing is left behind when MacTweaks quits or crashes.

#import <CommonCrypto/CommonDigest.h>
#import <Foundation/Foundation.h>
#import <dlfcn.h>

static const double burstLength = 0.1;
/// How long an app gets to follow a command before we look again.
static const double answerTime = 1;
enum { maxCoverBytes = 5 * 1024 * 1024, maxCommandBytes = 1024 };

static void (*getClient)(dispatch_queue_t, void (^)(id));
static void (*getIsPlaying)(dispatch_queue_t, void (^)(Boolean));
static void (*getInfo)(dispatch_queue_t, void (^)(CFDictionaryRef));
static CFStringRef (*getBundleID)(id);
static CFStringRef (*getParentBundleID)(id);
static void (*setElapsedTime)(double);

// All of this is used on the queue only.
static dispatch_queue_t queue;
static BOOL isScheduled, mustSend;
static NSData *lastLine;
static NSString *lastCover;

static void schedule(double delay, BOOL force);

static void writeLine(NSData *json) {
	NSMutableData *line = [json mutableCopy];
	[line appendBytes:"\n" length:1];
	const char *bytes = line.bytes;
	for (NSUInteger done = 0; done < line.length;) {
		ssize_t count = write(STDOUT_FILENO, bytes + done, line.length - done);
		if (count < 0 && errno == EINTR) continue;
		if (count <= 0) _exit(0);
		done += count;
	}
}

/// Safari plays in a WebKit process, which names Safari as its parent.
static NSString *appOf(id client) {
	if (!client) return nil;

	NSString *parent = (__bridge NSString *)getParentBundleID(client);
	return parent.length ? parent : (__bridge NSString *)getBundleID(client);
}

static NSString *digest(NSData *data) {
	unsigned char bytes[CC_SHA256_DIGEST_LENGTH];
	CC_SHA256(data.bytes, (CC_LONG)data.length, bytes);
	return [[NSData dataWithBytes:bytes length:sizeof bytes] base64EncodedStringWithOptions:0];
}

static void send(NSString *app, BOOL isPlaying, NSDictionary *info) {
	id (^value)(NSString *, Class) = ^id(NSString *key, Class type) {
		id value = info[[@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:key]];
		return [value isKindOfClass:type] ? value : nil;
	};
	// JSON has no NaN or infinity, and a live stream can have an endless duration.
	NSNumber *(^number)(NSString *) = ^NSNumber *(NSString *key) {
		NSNumber *number = value(key, NSNumber.class);
		return number && isfinite(number.doubleValue) ? number : nil;
	};

	NSMutableDictionary *news = [NSMutableDictionary dictionary];
	NSData *cover;
	if (app && info.count) {
		cover = value(@"ArtworkData", NSData.class);
		if (!cover.length || cover.length > maxCoverBytes) cover = nil;
		news[@"app"] = app;
		news[@"playing"] = @(isPlaying);
		news[@"title"] = value(@"Title", NSString.class);
		news[@"artist"] = value(@"Artist", NSString.class);
		news[@"duration"] = number(@"Duration");
		news[@"elapsed"] = number(@"ElapsedTime");
		news[@"rate"] = number(@"PlaybackRate");
		news[@"date"] = [value(@"Timestamp", NSDate.class) valueForKey:@"timeIntervalSince1970"];
		if (number(@"IsAlwaysLive").boolValue) news[@"live"] = @YES;
		if (cover) news[@"cover"] = digest(cover);
	}
	NSData *line = [NSJSONSerialization dataWithJSONObject:news options:NSJSONWritingSortedKeys error:nil];
	if (!line || (!mustSend && [line isEqual:lastLine])) return;

	mustSend = NO;
	lastLine = line;
	if (cover && ![news[@"cover"] isEqual:lastCover]) {
		news[@"coverData"] = [cover base64EncodedStringWithOptions:0];
		line = [NSJSONSerialization dataWithJSONObject:news options:0 error:nil];
	}
	lastCover = news[@"cover"];
	writeLine(line);
}

static void report(void) {
	getClient(queue, ^(id client) {
		NSString *app = [appOf(client) copy];
		getIsPlaying(queue, ^(Boolean isPlaying) {
			getInfo(queue, ^(CFDictionaryRef info) {
				NSDictionary *copy = [(__bridge NSDictionary *)info copy];
				// Another app may have taken over between the answers, and its song must not get this app's name.
				getClient(queue, ^(id client) {
					NSString *now = appOf(client);
					if (now == app || [now isEqual:app]) send(app, isPlaying, copy); else schedule(burstLength, NO);
				});
			});
		});
	});
}

/// Changes come in bursts, and one look at the end of a burst is enough.
static void schedule(double delay, BOOL force) {
	if (force) mustSend = YES;
	if (isScheduled) return;

	isScheduled = YES;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), queue, ^{
		isScheduled = NO;
		report();
	});
}

static void obey(NSString *command) {
	if ([command hasPrefix:@"seek "]) {
		double seconds = [command substringFromIndex:5].doubleValue;
		if (isfinite(seconds) && seconds >= 0) setElapsedTime(seconds);
	} else if (![command isEqual:@"read"]) {
		return;
	}
	// Sent even when nothing changed, because MacTweaks already shows what it asked for.
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(answerTime * NSEC_PER_SEC)), queue, ^{ schedule(0, YES); });
}

static void readCommands(void) {
	static dispatch_source_t input;
	NSMutableData *rest = [NSMutableData data];
	input = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0, queue);
	dispatch_source_set_event_handler(input, ^{
		char bytes[maxCommandBytes];
		ssize_t count = read(STDIN_FILENO, bytes, sizeof bytes);
		if (count < 0 && errno == EINTR) return;
		if (count <= 0) _exit(0);

		[rest appendBytes:bytes length:count];
		for (NSRange end; (end = [rest rangeOfData:[NSData dataWithBytes:"\n" length:1] options:0 range:NSMakeRange(0, rest.length)]).location != NSNotFound;) {
			obey([[NSString alloc] initWithData:[rest subdataWithRange:NSMakeRange(0, end.location)] encoding:NSUTF8StringEncoding]);
			[rest replaceBytesInRange:NSMakeRange(0, NSMaxRange(end)) withBytes:NULL length:0];
		}
		if (rest.length > maxCommandBytes) rest.length = 0;
	});
	dispatch_resume(input);
}

__attribute__((visibility("default"))) void run(void) {
	void *library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
	void (*listen)(dispatch_queue_t) = library ? dlsym(library, "MRMediaRemoteRegisterForNowPlayingNotifications") : NULL;
	getClient = library ? dlsym(library, "MRMediaRemoteGetNowPlayingClient") : NULL;
	getIsPlaying = library ? dlsym(library, "MRMediaRemoteGetNowPlayingApplicationIsPlaying") : NULL;
	getInfo = library ? dlsym(library, "MRMediaRemoteGetNowPlayingInfo") : NULL;
	getBundleID = library ? dlsym(library, "MRNowPlayingClientGetBundleIdentifier") : NULL;
	getParentBundleID = library ? dlsym(library, "MRNowPlayingClientGetParentAppBundleIdentifier") : NULL;
	setElapsedTime = library ? dlsym(library, "MRMediaRemoteSetElapsedTime") : NULL;
	if (!listen || !getClient || !getIsPlaying || !getInfo || !getBundleID || !getParentBundleID || !setElapsedTime) _exit(1);

	queue = dispatch_queue_create("app.mactweaks.playback", DISPATCH_QUEUE_SERIAL_WITH_AUTORELEASE_POOL);
	for (NSString *change in @[@"Info", @"Application", @"ApplicationIsPlaying"]) {
		NSString *name = [NSString stringWithFormat:@"kMRMediaRemoteNowPlaying%@DidChangeNotification", change];
		[NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
			dispatch_async(queue, ^{ schedule(burstLength, NO); });
		}];
	}
	listen(queue);
	dispatch_async(queue, ^{
		readCommands();
		schedule(0, YES);
	});
	dispatch_main();
}
