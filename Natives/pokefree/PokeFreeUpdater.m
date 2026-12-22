#import "PokeFreeUpdater.h"
#import "PLProfiles.h"

#import <CommonCrypto/CommonDigest.h>
#import <stdatomic.h>

NSString * const PokeFreeManifestURL = @"https://www.pokefree.fr/launcher_pokefree/mobile/manifest.json";
NSString * const PokeFreeProfileName = @"Pokefree";
static NSString * const PokeFreeForgeMavenMetadata = @"https://maven.minecraftforge.net/net/minecraftforge/forge/maven-metadata.xml";
static NSString * const PokeFreeForgeInstallerFormat = @"https://maven.minecraftforge.net/net/minecraftforge/forge/%1$@/forge-%1$@-installer.jar";
static NSString * const PokeFreeErrorDomain = @"PokeFree";
static const NSInteger PokeFreeMaxParallelDownloads = 4;

static atomic_bool sUpdating = false;

#pragma mark - Status

@implementation PokeFreeStatus
@end

#pragma mark - Manifest model

@interface PFManifestFile : NSObject
@property(nonatomic, copy) NSString *path;
@property(nonatomic, copy) NSString *sha1;
@property(nonatomic) long long size;
@end
@implementation PFManifestFile
@end

@interface PFManifest : NSObject
@property(nonatomic, copy) NSString *packVersion;
@property(nonatomic, copy) NSString *minecraftVersion;
@property(nonatomic, copy) NSString *forgeVersion;
@property(nonatomic) NSInteger iosVersionCode;
@property(nonatomic, copy) NSString *iosVersionName;
@property(nonatomic, copy) NSString *iosUpdateURL;
@property(nonatomic) NSMutableArray<PFManifestFile *> *files;
@end
@implementation PFManifest
@end

#pragma mark - One file download with progress

@interface PFDownload : NSObject <NSURLSessionDownloadDelegate>
@property(nonatomic, copy) NSString *destination;
@property(nonatomic, copy) void (^progress)(int64_t written, int64_t expected);
@property(nonatomic) NSError *error;
@property(nonatomic) dispatch_semaphore_t done;
@end

@implementation PFDownload

- (BOOL)download:(NSURL *)url error:(NSError **)outError {
    self.done = dispatch_semaphore_create(0);
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.requestCachePolicy = NSURLRequestReloadIgnoringLocalAndRemoteCacheData;
    config.timeoutIntervalForRequest = 60;
    config.HTTPAdditionalHeaders = @{
        @"User-Agent": @"Pokefree-Mobile-Updater/2.0 (iOS)",
        @"Cache-Control": @"no-cache",
        @"Pragma": @"no-cache"
    };
    NSOperationQueue *queue = [NSOperationQueue new];
    queue.maxConcurrentOperationCount = 1;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:queue];
    [[session downloadTaskWithURL:url] resume];
    dispatch_semaphore_wait(self.done, DISPATCH_TIME_FOREVER);
    [session finishTasksAndInvalidate];
    if (self.error && outError) *outError = self.error;
    return self.error == nil;
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task
      didWriteData:(int64_t)bytesWritten totalBytesWritten:(int64_t)totalWritten
totalBytesExpectedToWrite:(int64_t)expected {
    if (self.progress) self.progress(totalWritten, expected);
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task
didFinishDownloadingToURL:(NSURL *)location {
    NSInteger code = [(NSHTTPURLResponse *)task.response statusCode];
    if (code < 200 || code >= 300) {
        self.error = [NSError errorWithDomain:PokeFreeErrorDomain code:code userInfo:@{
            NSLocalizedDescriptionKey: [NSString stringWithFormat:@"HTTP %ld pour %@", (long)code, task.originalRequest.URL.absoluteString]}];
        return;
    }
    // The temporary file is deleted when this method returns: move it now.
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtPath:self.destination.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    [fm removeItemAtPath:self.destination error:nil];
    NSError *moveError;
    if (![fm moveItemAtURL:location toURL:[NSURL fileURLWithPath:self.destination] error:&moveError]) {
        self.error = moveError;
    }
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (error && !self.error) self.error = error;
    dispatch_semaphore_signal(self.done);
}

@end

#pragma mark - Updater

@implementation PokeFreeUpdater

+ (BOOL)isUpdating {
    return atomic_load(&sUpdating);
}

+ (NSString *)gameDirectory {
    const char *dir = getenv("GAME_DIR");
    return dir ? @(dir) : NSTemporaryDirectory();
}

+ (NSString *)instanceDirectory {
    return [[self gameDirectory] stringByAppendingPathComponent:@"custom_instances/pokefree"];
}

+ (NSString *)versionIdForMinecraft:(NSString *)mc forge:(NSString *)forge {
    return [NSString stringWithFormat:@"%@-forge-%@", mc, forge];
}

+ (BOOL)isForgeInstalledForMinecraft:(NSString *)mc forge:(NSString *)forge {
    NSString *versionId = [self versionIdForMinecraft:mc forge:forge];
    NSString *json = [NSString stringWithFormat:@"%@/versions/%@/%@.json", [self gameDirectory], versionId, versionId];
    return [NSFileManager.defaultManager fileExistsAtPath:json];
}

+ (BOOL)hasInstalledPack {
    NSString *versionFile = [[self gameDirectory] stringByAppendingPathComponent:@"pokefree-version.txt"];
    BOOL isDir = NO;
    return [NSFileManager.defaultManager fileExistsAtPath:versionFile]
        && [NSFileManager.defaultManager fileExistsAtPath:[self instanceDirectory] isDirectory:&isDir] && isDir;
}

+ (NSInteger)installedBuildNumber {
    return [[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleVersion"] integerValue];
}

#pragma mark Networking helpers

+ (NSData *)getData:(NSString *)urlString error:(NSError **)outError {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlString]
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalAndRemoteCacheData
                                                       timeoutInterval:30];
    [request setValue:@"Pokefree-Mobile-Updater/2.0 (iOS)" forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"no-cache" forHTTPHeaderField:@"Cache-Control"];
    [request setValue:@"no-cache" forHTTPHeaderField:@"Pragma"];

    __block NSData *result = nil;
    __block NSError *error = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    NSURLSession *session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration];
    [[session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *taskError) {
        NSInteger code = [(NSHTTPURLResponse *)response statusCode];
        if (taskError) {
            error = taskError;
        } else if (code < 200 || code >= 300) {
            error = [NSError errorWithDomain:PokeFreeErrorDomain code:code userInfo:@{
                NSLocalizedDescriptionKey: [NSString stringWithFormat:@"HTTP %ld pour %@", (long)code, urlString]}];
        } else {
            result = data;
        }
        dispatch_semaphore_signal(sem);
    }] resume];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
    [session finishTasksAndInvalidate];
    if (error && outError) *outError = error;
    return result;
}

+ (NSError *)errorWithMessage:(NSString *)message {
    return [NSError errorWithDomain:PokeFreeErrorDomain code:-1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

#pragma mark Manifest

+ (NSString *)string:(NSDictionary *)dict key:(NSString *)key fallback:(NSString *)fallback {
    id value = dict[key];
    if (value == nil || value == NSNull.null) return fallback;
    return [value description];
}

+ (BOOL)isLocalOnlyPath:(NSString *)path {
    NSString *p = [path stringByReplacingOccurrencesOfString:@"\\" withString:@"/"].lowercaseString;
    return [p hasPrefix:@"logs/"] || [p hasPrefix:@"crash-reports/"] || [p hasPrefix:@"screenshots/"]
        || [p hasPrefix:@"saves/"] || [p hasSuffix:@"/lastlogin"] || [p hasSuffix:@"/launcher_profiles.json"];
}

/// Installed only when missing, then owned by the player (never SHA-1 checked).
/// config/pixelmon/* is server-owned and is repaired when its SHA-1 changes.
+ (BOOL)isPlayerManagedIfMissingPath:(NSString *)path {
    NSString *p = [path stringByReplacingOccurrencesOfString:@"\\" withString:@"/"].lowercaseString;
    NSString *name = p.lastPathComponent;
    if ([p hasPrefix:@"config/pixelmon/"]) return NO;
    return [name isEqualToString:@"options.txt"] || [name isEqualToString:@"servers.dat"]
        || [name isEqualToString:@"servers.dat_old"] || [p hasPrefix:@"config/"];
}

+ (PFManifest *)loadManifest:(NSError **)outError {
    NSData *data = [self getData:PokeFreeManifestURL error:outError];
    if (!data) return nil;
    NSError *jsonError;
    NSDictionary *root = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
    if (![root isKindOfClass:NSDictionary.class]) {
        if (outError) *outError = jsonError ?: [self errorWithMessage:@"manifest.json invalide"];
        return nil;
    }

    PFManifest *manifest = [PFManifest new];
    manifest.packVersion = [self string:root key:@"version" fallback:[self string:root key:@"packVersion" fallback:@"unknown"]];
    // iOS-only keys, so the Android launcherVersionCode never triggers anything here
    manifest.iosVersionCode = [root[@"iosVersionCode"] integerValue];
    manifest.iosVersionName = [self string:root key:@"iosVersionName" fallback:@""];
    manifest.iosUpdateURL = [self string:root key:@"iosUpdateUrl" fallback:@"https://www.pokefree.fr"];

    NSDictionary *minecraft = [root[@"minecraft"] isKindOfClass:NSDictionary.class] ? root[@"minecraft"] : nil;
    if (minecraft) {
        manifest.minecraftVersion = [self string:minecraft key:@"version" fallback:nil];
        manifest.forgeVersion = [self string:minecraft key:@"forge" fallback:[self string:minecraft key:@"forgeVersion" fallback:@"latest"]];
    } else {
        manifest.minecraftVersion = [self string:root key:@"minecraftVersion" fallback:nil];
        manifest.forgeVersion = [self string:root key:@"forgeVersion" fallback:[self string:root key:@"forge" fallback:@"latest"]];
    }
    if (manifest.minecraftVersion.length == 0) {
        if (outError) *outError = [self errorWithMessage:@"manifest.json : version de Minecraft manquante"];
        return nil;
    }

    manifest.files = [NSMutableArray new];
    NSArray *files = [root[@"files"] isKindOfClass:NSArray.class] ? root[@"files"] : @[];
    for (NSDictionary *obj in files) {
        if (![obj isKindOfClass:NSDictionary.class]) continue;
        PFManifestFile *file = [PFManifestFile new];
        file.path = [self string:obj key:@"path" fallback:nil];
        file.sha1 = [self string:obj key:@"sha1" fallback:nil];
        file.size = obj[@"size"] ? [obj[@"size"] longLongValue] : -1;
        if (file.path.length == 0 || file.sha1.length == 0) continue;
        if ([self isLocalOnlyPath:file.path]) continue;
        NSString *normalized = [file.path stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
        // Server-side tools are never part of the mobile pack
        if ([normalized.lastPathComponent caseInsensitiveCompare:@"generate_pokefree_manifest.py"] == NSOrderedSame) continue;
        if ([normalized caseInsensitiveCompare:@"manifest.json"] == NSOrderedSame) continue;
        [manifest.files addObject:file];
    }
    return manifest;
}

#pragma mark Forge version

+ (NSComparisonResult)compareVersion:(NSString *)a to:(NSString *)b {
    NSCharacterSet *sep = [NSCharacterSet characterSetWithCharactersInString:@"-."];
    NSArray *aa = [a componentsSeparatedByCharactersInSet:sep], *bb = [b componentsSeparatedByCharactersInSet:sep];
    NSUInteger max = MAX(aa.count, bb.count);
    for (NSUInteger i = 0; i < max; i++) {
        NSString *x = i < aa.count ? aa[i] : @"0", *y = i < bb.count ? bb[i] : @"0";
        NSScanner *sx = [NSScanner scannerWithString:x], *sy = [NSScanner scannerWithString:y];
        NSInteger ix, iy;
        if ([sx scanInteger:&ix] && sx.isAtEnd && [sy scanInteger:&iy] && sy.isAtEnd) {
            if (ix != iy) return ix < iy ? NSOrderedAscending : NSOrderedDescending;
        } else {
            NSComparisonResult c = [x caseInsensitiveCompare:y];
            if (c != NSOrderedSame) return c;
        }
    }
    return NSOrderedSame;
}

+ (NSString *)resolveForgeVersion:(NSString *)requested minecraft:(NSString *)mc error:(NSError **)outError {
    if (requested.length > 0 && [requested caseInsensitiveCompare:@"latest"] != NSOrderedSame) {
        NSString *prefix = [mc stringByAppendingString:@"-"];
        return [requested hasPrefix:prefix] ? [requested substringFromIndex:prefix.length] : requested;
    }
    NSData *data = [self getData:PokeFreeForgeMavenMetadata error:outError];
    if (!data) return nil;
    NSString *xml = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"<version>([^<]+)</version>" options:0 error:nil];
    NSString *prefix = [mc stringByAppendingString:@"-"];
    NSMutableArray<NSString *> *matches = [NSMutableArray new];
    for (NSTextCheckingResult *m in [regex matchesInString:xml options:0 range:NSMakeRange(0, xml.length)]) {
        NSString *v = [xml substringWithRange:[m rangeAtIndex:1]];
        if ([v hasPrefix:prefix]) [matches addObject:[v substringFromIndex:prefix.length]];
    }
    if (matches.count == 0) {
        if (outError) *outError = [self errorWithMessage:[NSString stringWithFormat:@"Aucune version de Forge trouvée pour Minecraft %@", mc]];
        return nil;
    }
    [matches sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) { return [self compareVersion:a to:b]; }];
    return matches.lastObject;
}

#pragma mark Files

+ (NSString *)safeResolve:(NSString *)root relative:(NSString *)relative error:(NSError **)outError {
    if (relative.length == 0 || [relative containsString:@"\\"] || [relative hasPrefix:@"/"]
        || [relative.pathComponents containsObject:@".."]) {
        if (outError) *outError = [self errorWithMessage:[NSString stringWithFormat:@"Chemin invalide dans le manifest : %@", relative]];
        return nil;
    }
    NSString *rootPath = root.stringByStandardizingPath;
    NSString *result = [rootPath stringByAppendingPathComponent:relative].stringByStandardizingPath;
    if (![result hasPrefix:[rootPath stringByAppendingString:@"/"]]) {
        if (outError) *outError = [self errorWithMessage:[NSString stringWithFormat:@"Chemin hors de l'instance : %@", relative]];
        return nil;
    }
    return result;
}

+ (NSString *)sha1OfFile:(NSString *)path {
    NSInputStream *stream = [NSInputStream inputStreamWithFileAtPath:path];
    if (!stream) return nil;
    [stream open];
    CC_SHA1_CTX ctx;
    CC_SHA1_Init(&ctx);
    uint8_t *buffer = malloc(64 * 1024);
    NSInteger read;
    while ((read = [stream read:buffer maxLength:64 * 1024]) > 0) {
        CC_SHA1_Update(&ctx, buffer, (CC_LONG)read);
    }
    free(buffer);
    [stream close];
    if (read < 0) return nil;
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1_Final(digest, &ctx);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA1_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

+ (BOOL)isRegularFile:(NSString *)path {
    BOOL isDir = NO;
    return [NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&isDir] && !isDir;
}

+ (BOOL)fileNeedsUpdate:(PFManifestFile *)entry instance:(NSString *)instance error:(NSError **)outError {
    NSString *local = [self safeResolve:instance relative:entry.path error:outError];
    if (!local) return NO;
    BOOL isDir = NO;
    if ([NSFileManager.defaultManager fileExistsAtPath:local isDirectory:&isDir] && isDir) return NO;
    BOOL exists = [self isRegularFile:local];
    // Existing player-managed files are never verified or replaced
    if ([self isPlayerManagedIfMissingPath:entry.path] && exists) return NO;
    if (!exists) return YES;
    NSString *actual = [self sha1OfFile:local];
    return actual == nil || [entry.sha1 caseInsensitiveCompare:actual] != NSOrderedSame;
}

+ (NSURL *)urlForPackPath:(NSString *)path {
    NSString *base = [PokeFreeManifestURL substringToIndex:[PokeFreeManifestURL rangeOfString:@"/" options:NSBackwardsSearch].location + 1];
    NSString *encoded = [path stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet];
    return [NSURL URLWithString:[base stringByAppendingString:encoded]];
}

+ (NSInteger)syncFiles:(PFManifest *)manifest instance:(NSString *)instance
              progress:(PokeFreeProgressBlock)progress error:(NSError **)outError {
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtPath:instance withIntermediateDirectories:YES attributes:nil error:outError]) return -1;

    NSMutableArray<PFManifestFile *> *changed = [NSMutableArray new];
    long long totalBytes = 0;
    for (PFManifestFile *entry in manifest.files) {
        NSError *checkError = nil;
        BOOL needs = [self fileNeedsUpdate:entry instance:instance error:&checkError];
        if (checkError) { if (outError) *outError = checkError; return -1; }
        if (needs) {
            [changed addObject:entry];
            if (entry.size > 0) totalBytes += entry.size;
        }
    }
    if (changed.count == 0) {
        dispatch_async(dispatch_get_main_queue(), ^{ progress(1.0, 0, 0, @"À jour"); });
        return 0;
    }

    const NSInteger total = changed.count;
    const long long expected = MAX(1LL, totalBytes);
    NSMutableDictionary<NSString *, NSNumber *> *perFile = [NSMutableDictionary new];
    __block NSInteger doneFiles = 0;
    __block NSError *firstError = nil;
    NSObject *lock = [NSObject new];

    dispatch_group_t group = dispatch_group_create();
    dispatch_semaphore_t slots = dispatch_semaphore_create(PokeFreeMaxParallelDownloads);
    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);

    void (^report)(NSString *) = ^(NSString *current) {
        long long sum = 0;
        NSInteger done;
        @synchronized (lock) {
            for (NSNumber *n in perFile.allValues) sum += n.longLongValue;
            done = doneFiles;
        }
        double fraction = MIN(0.99, (double)sum / (double)expected);
        dispatch_async(dispatch_get_main_queue(), ^{ progress(fraction, done, total, current); });
    };

    for (PFManifestFile *entry in changed) {
        dispatch_semaphore_wait(slots, DISPATCH_TIME_FOREVER);
        BOOL stop;
        @synchronized (lock) { stop = firstError != nil; }
        if (stop) {
            dispatch_semaphore_signal(slots);
            break;
        }
        dispatch_group_async(group, queue, ^{
            NSError *error = nil;
            NSString *target = [self safeResolve:instance relative:entry.path error:&error];
            NSString *temp = [target stringByAppendingString:@".part"];
            if (target) {
                PFDownload *download = [PFDownload new];
                download.destination = temp;
                download.progress = ^(int64_t written, int64_t expectedBytes) {
                    @synchronized (lock) { perFile[entry.path] = @(written); }
                    report(entry.path);
                };
                if ([download download:[self urlForPackPath:entry.path] error:&error]) {
                    // Player-managed defaults are not SHA-1 checked (installed only when missing)
                    if (![self isPlayerManagedIfMissingPath:entry.path]) {
                        NSString *actual = [self sha1OfFile:temp];
                        if (!actual || [entry.sha1 caseInsensitiveCompare:actual] != NSOrderedSame) {
                            error = [self errorWithMessage:[NSString stringWithFormat:@"SHA-1 incorrect : %@", entry.path]];
                        }
                    }
                    if (!error) {
                        [fm removeItemAtPath:target error:nil];
                        [fm moveItemAtPath:temp toPath:target error:&error];
                    }
                }
                [fm removeItemAtPath:temp error:nil];
            }
            @synchronized (lock) {
                if (error && !firstError) firstError = error;
                if (!error) {
                    doneFiles++;
                    perFile[entry.path] = @(MAX(entry.size, 0));
                }
            }
            report(entry.path);
            dispatch_semaphore_signal(slots);
        });
    }
    dispatch_group_wait(group, DISPATCH_TIME_FOREVER);

    if (firstError) {
        if (outError) *outError = firstError;
        return -1;
    }
    dispatch_async(dispatch_get_main_queue(), ^{ progress(1.0, total, total, @""); });
    return total;
}

#pragma mark Profile

+ (void)ensureProfileForVersion:(NSString *)versionId {
    void (^write)(void) = ^{
        [PLProfiles updateCurrent];
        PLProfiles *profiles = PLProfiles.current;
        NSMutableDictionary *all = [profiles.profileDict[@"profiles"] mutableCopy] ?: [NSMutableDictionary new];
        NSMutableDictionary *profile = [all[PokeFreeProfileName] mutableCopy] ?: [NSMutableDictionary new];
        profile[@"name"] = PokeFreeProfileName;
        profile[@"lastVersionId"] = versionId;
        profile[@"gameDir"] = @"./custom_instances/pokefree";
        all[PokeFreeProfileName] = profile;
        profiles.profileDict[@"profiles"] = all;
        profiles.profileDict[@"selectedProfile"] = PokeFreeProfileName;
        [profiles save];
    };
    if (NSThread.isMainThread) write(); else dispatch_sync(dispatch_get_main_queue(), write);
}

+ (void)writePackVersion:(NSString *)version {
    NSString *path = [[self gameDirectory] stringByAppendingPathComponent:@"pokefree-version.txt"];
    [version writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

+ (NSString *)ensureForgeInstallerForMinecraft:(NSString *)mc forge:(NSString *)forge error:(NSError **)outError {
    NSString *cache = NSTemporaryDirectory();
    NSString *keep = [NSString stringWithFormat:@"pokefree-forge-%@-%@-installer.jar", mc, forge];
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:cache error:nil]) {
        if ([name hasPrefix:@"pokefree-forge-"] && ![name isEqualToString:keep]) {
            [NSFileManager.defaultManager removeItemAtPath:[cache stringByAppendingPathComponent:name] error:nil];
        }
    }
    NSString *installer = [cache stringByAppendingPathComponent:keep];
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:installer error:nil];
    if (attrs && attrs.fileSize > 0) return installer;

    NSString *full = [NSString stringWithFormat:@"%@-%@", mc, forge];
    PFDownload *download = [PFDownload new];
    download.destination = installer;
    if (![download download:[NSURL URLWithString:[NSString stringWithFormat:PokeFreeForgeInstallerFormat, full]] error:outError]) {
        [NSFileManager.defaultManager removeItemAtPath:installer error:nil];
        return nil;
    }
    return installer;
}

#pragma mark Public API

+ (PokeFreeStatus *)statusForManifest:(PFManifest *)manifest forge:(NSString *)forge {
    PokeFreeStatus *status = [PokeFreeStatus new];
    status.minecraftVersion = manifest.minecraftVersion;
    status.forgeVersion = forge;
    status.iosVersionCode = manifest.iosVersionCode;
    status.iosVersionName = manifest.iosVersionName;
    status.iosUpdateURL = manifest.iosUpdateURL;
    status.appUpdateAvailable = manifest.iosVersionCode > 0 && manifest.iosVersionCode > [self installedBuildNumber];
    return status;
}

+ (void)checkWithCompletion:(void (^)(PokeFreeStatus *, NSError *))completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSError *error = nil;
        PFManifest *manifest = [self loadManifest:&error];
        NSString *forge = manifest ? [self resolveForgeVersion:manifest.forgeVersion minecraft:manifest.minecraftVersion error:&error] : nil;
        if (!manifest || !forge) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, error); });
            return;
        }
        PokeFreeStatus *status = [self statusForManifest:manifest forge:forge];
        NSString *instance = [self instanceDirectory];
        status.installed = [self hasInstalledPack] && [self isForgeInstalledForMinecraft:manifest.minecraftVersion forge:forge];
        BOOL update = NO;
        if (status.installed) {
            for (PFManifestFile *entry in manifest.files) {
                if ([self isPlayerManagedIfMissingPath:entry.path]) continue;
                if ([self fileNeedsUpdate:entry instance:instance error:nil]) { update = YES; break; }
            }
        }
        status.updateAvailable = !status.installed || update;
        dispatch_async(dispatch_get_main_queue(), ^{ completion(status, nil); });
    });
}

+ (void)syncWithProgress:(PokeFreeProgressBlock)progress
              completion:(void (^)(PokeFreeStatus *, NSInteger, NSString *, NSError *))completion {
    bool expectedFalse = false;
    if (!atomic_compare_exchange_strong(&sUpdating, &expectedFalse, true)) return;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        PokeFreeStatus *status = nil;
        NSInteger changed = -1;
        NSString *installer = nil;

        PFManifest *manifest = [self loadManifest:&error];
        NSString *forge = manifest ? [self resolveForgeVersion:manifest.forgeVersion minecraft:manifest.minecraftVersion error:&error] : nil;
        if (manifest && forge) {
            status = [self statusForManifest:manifest forge:forge];
            changed = [self syncFiles:manifest instance:[self instanceDirectory] progress:progress error:&error];
            if (changed >= 0) {
                NSString *versionId = [self versionIdForMinecraft:manifest.minecraftVersion forge:forge];
                [self ensureProfileForVersion:versionId];
                [self writePackVersion:manifest.packVersion ?: @"unknown"];
                if (![self isForgeInstalledForMinecraft:manifest.minecraftVersion forge:forge]) {
                    installer = [self ensureForgeInstallerForMinecraft:manifest.minecraftVersion forge:forge error:&error];
                }
                status.installed = installer == nil && error == nil;
                status.updateAvailable = NO;
            }
        }
        atomic_store(&sUpdating, false);
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(error ? nil : status, changed, installer, error);
        });
    });
}

@end
