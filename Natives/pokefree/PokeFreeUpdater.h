#import <Foundation/Foundation.h>

/**
 * Pokefree update/install backend (iOS port of the Android PokeFreeUpdater).
 *
 * The pokefree.fr web server is the source of truth for the pack files
 * (manifest.json + files next to it). Forge itself comes from the official
 * Forge Maven repository.
 */

NS_ASSUME_NONNULL_BEGIN

extern NSString * const PokeFreeManifestURL;
extern NSString * const PokeFreeProfileName;

@interface PokeFreeStatus : NSObject
@property(nonatomic) BOOL installed;          // pack + Forge version present
@property(nonatomic) BOOL updateAvailable;    // files to download (or not installed)
@property(nonatomic, copy) NSString *minecraftVersion;
@property(nonatomic, copy) NSString *forgeVersion;
@property(nonatomic) NSInteger iosVersionCode;   // 0 = not set in manifest
@property(nonatomic, copy, nullable) NSString *iosVersionName;
@property(nonatomic, copy, nullable) NSString *iosUpdateURL;
@property(nonatomic) BOOL appUpdateAvailable;
@end

typedef void (^PokeFreeProgressBlock)(double fraction, NSInteger doneFiles, NSInteger totalFiles, NSString *currentFile);

@interface PokeFreeUpdater : NSObject

/// "1.16.5-forge-36.2.34"
+ (NSString *)versionIdForMinecraft:(NSString *)mc forge:(NSString *)forge;
/// <GAME_DIR>/custom_instances/pokefree
+ (NSString *)instanceDirectory;
+ (BOOL)isForgeInstalledForMinecraft:(NSString *)mc forge:(NSString *)forge;
+ (BOOL)isUpdating;

/// Light check (manifest + SHA-1 of the files), no download. Completion on main queue.
+ (void)checkWithCompletion:(void (^)(PokeFreeStatus * _Nullable status, NSError * _Nullable error))completion;

/// Full sync: downloads changed files, writes the "Pokefree" profile, and
/// downloads the Forge installer when Forge is not installed yet.
/// forgeInstallerPath is non-nil when the Forge installer must be run.
/// Callbacks on main queue.
+ (void)syncWithProgress:(PokeFreeProgressBlock)progress
              completion:(void (^)(PokeFreeStatus * _Nullable status, NSInteger changedFiles,
                                   NSString * _Nullable forgeInstallerPath, NSError * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
