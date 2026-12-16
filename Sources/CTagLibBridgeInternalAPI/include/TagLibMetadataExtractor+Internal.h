#pragma once

#import "TagLibMetadataExtractor.h"

NS_ASSUME_NONNULL_BEGIN

/// Make an exclusive sibling copy from an open source, preserving file metadata.
FOUNDATION_EXPORT int TagLibCopyTransactionFileAt(int sourceDescriptor, int directoryDescriptor,
                                                  const char *temporaryName);

/// Run the direct bridge transaction with a caller-supplied staged mutation.
FOUNDATION_EXPORT BOOL PerformAtomicTagLibMutation(
    NSURL *fileURL, NSError *_Nullable *_Nullable error, NSString *operation,
    BOOL (^mutation)(NSURL *temporaryURL, NSError *_Nullable *_Nullable mutationError));

typedef BOOL (^TagLibFileMutationCoordinationBlock)(NSError *_Nullable *_Nullable error);

/// Package-only primitives used to keep multi-step Swift verification inside
/// the bridge's atomic staging transaction. This module is not a package product.
@interface TagLibMetadataExtractor (PackageInternalMutation)

+ (BOOL)writeMetadataInPlace:(TagLibAudioMetadata *)metadata
                       toURL:(NSURL *)fileURL
                       error:(NSError *_Nullable *_Nullable)error
NS_SWIFT_NAME(writeMetadataInPlace(_:to:));
+ (BOOL)writeTrackNumberTextInPlace:(nullable NSString *)trackNumberText
                     discNumberText:(nullable NSString *)discNumberText
                              toURL:(NSURL *)fileURL
                              error:(NSError *_Nullable *_Nullable)error
NS_SWIFT_NAME(writeTrackNumberTextInPlace(_:discNumberText:to:));
+ (BOOL)writeRawPropertyMapInPlace:(NSDictionary<NSString *, NSString *> *)properties
                            toURL:(NSURL *)fileURL
                            error:(NSError *_Nullable *_Nullable)error
NS_SWIFT_NAME(writeRawPropertyMapInPlace(_:to:));
+ (BOOL)writeRawPropertyMapValuesInPlace:(NSDictionary<NSString *, NSArray<NSString *> *> *)properties
                                  toURL:(NSURL *)fileURL
                                  error:(NSError *_Nullable *_Nullable)error
NS_SWIFT_NAME(writeRawPropertyMapValuesInPlace(_:to:));
+ (BOOL)applyNativeTextKeyValuesInPlace:(NSDictionary<NSString *, NSArray<NSString *> *> *)valuesToSet
                          removingKeys:(NSArray<NSString *> *)keysToRemove
                                 toURL:(NSURL *)fileURL
                                 error:(NSError **)error
NS_SWIFT_NAME(applyNativeTextKeyValuesInPlace(_:removingKeys:to:));
+ (BOOL)applyPropertyMapValuesInPlace:(NSDictionary<NSString *, NSArray<NSString *> *> *)valuesToSet
                         removingKeys:(NSArray<NSString *> *)keysToRemove
                                toURL:(NSURL *)fileURL
                                error:(NSError *_Nullable *_Nullable)error
NS_SWIFT_NAME(applyPropertyMapValuesInPlace(_:removingKeys:to:));
+ (BOOL)applyPropertyMapValuesPreservingInfoSurfaceInPlace:(NSDictionary<NSString *, NSArray<NSString *> *> *)valuesToSet
                                             removingKeys:(NSArray<NSString *> *)keysToRemove
                                   preserveInfoOnlyValues:(BOOL)preserveInfoOnlyValues
                                                    toURL:(NSURL *)fileURL
                                                    error:(NSError *_Nullable *_Nullable)error
NS_SWIFT_NAME(applyPropertyMapValuesPreservingInfoSurfaceInPlace(_:removingKeys:preserveInfoOnlyValues:to:));
+ (BOOL)writeNumberPairsInPlaceWithTrackNumber:(NSInteger)trackNumber
                                   totalTracks:(NSInteger)totalTracks
                               updateTrackPair:(BOOL)updateTrackPair
                                     discNumber:(NSInteger)discNumber
                                     totalDiscs:(NSInteger)totalDiscs
                                updateDiscPair:(BOOL)updateDiscPair
                                          toURL:(NSURL *)fileURL
                                          error:(NSError *_Nullable *_Nullable)error
NS_SWIFT_NAME(writeNumberPairsInPlace(trackNumber:totalTracks:updateTrackPair:discNumber:totalDiscs:updateDiscPair:to:));
+ (BOOL)writeNumberPairsInPlaceWithTrackNumber:(NSInteger)trackNumber
                                   totalTracks:(NSInteger)totalTracks
                               updateTrackPair:(BOOL)updateTrackPair
                                    discNumber:(NSInteger)discNumber
                                     totalDiscs:(NSInteger)totalDiscs
                                updateDiscPair:(BOOL)updateDiscPair
                                movementNumber:(NSInteger)movementNumber
                                  movementCount:(NSInteger)movementCount
                             updateMovementPair:(BOOL)updateMovementPair
                                          toURL:(NSURL *)fileURL
                                          error:(NSError *_Nullable *_Nullable)error
NS_SWIFT_NAME(writeNumberPairsInPlace(trackNumber:totalTracks:updateTrackPair:discNumber:totalDiscs:updateDiscPair:movementNumber:movementCount:updateMovementPair:to:));
+ (BOOL)writeExplicitAdvisoryInPlace:(TagLibExplicitAdvisory)advisory
                               toURL:(NSURL *)fileURL
                               error:(NSError *_Nullable *_Nullable)error
NS_SWIFT_NAME(writeExplicitAdvisoryInPlace(_:to:));
+ (BOOL)writeStructuredMetadataInPlace:(NSDictionary<NSString *, NSObject *> *)metadata
                                 toURL:(NSURL *)fileURL
                                 error:(NSError *_Nullable *_Nullable)error
NS_SWIFT_NAME(writeStructuredMetadataInPlace(_:to:));
+ (BOOL)wipeMetadataInPlaceFromURL:(NSURL *)fileURL
                             error:(NSError *_Nullable *_Nullable)error
NS_SWIFT_NAME(wipeMetadataInPlace(from:));

+ (BOOL)coordinateMutationAtURL:(NSURL *)fileURL
                          error:(NSError *_Nullable *_Nullable)error
                       mutation:(TagLibFileMutationCoordinationBlock)mutation
NS_SWIFT_NAME(coordinateMutation(at:_:));

+ (NSDictionary<NSString *, NSString *> *)mp4NativeAtomPropertyKeys;
+ (nullable NSString *)mp4PropertyKeyForAtomKey:(NSString *)atomKey;
+ (BOOL)validateMP4PropertyValues:(NSDictionary<NSString *, NSArray<NSString *> *> *)properties
                           error:(NSError *_Nullable *_Nullable)error
NS_SWIFT_NAME(validateMP4PropertyValues(_:));

+ (BOOL)validateASFTextValues:(NSDictionary<NSString *, NSArray<NSString *> *> *)values
                       native:(BOOL)native
                        atURL:(NSURL *)fileURL
                        error:(NSError **)error
NS_SWIFT_NAME(validateASFTextValues(_:native:at:));
+ (BOOL)validateASFStructuredWrite:(NSDictionary<NSString *, NSObject *> *)metadata
                            atURL:(NSURL *)fileURL
                            error:(NSError **)error
NS_SWIFT_NAME(validateASFStructuredWrite(_:at:));
+ (nullable NSString *)projectedTrackerComment:(NSString *)text
                                         atURL:(NSURL *)fileURL
                                         error:(NSError **)error
NS_SWIFT_NAME(projectedTrackerComment(_:at:));
+ (BOOL)validateLegacyFLACDatePromotionAtURL:(NSURL *)fileURL error:(NSError **)error
NS_SWIFT_NAME(validateLegacyFLACDatePromotion(at:));
+ (nullable NSNumber *)primaryID3v2VersionAtURL:(NSURL *)fileURL
                                         error:(NSError *_Nullable *_Nullable)error
NS_SWIFT_NAME(primaryID3v2Version(at:));
+ (nullable NSSet<NSString *> *)wavInfoPropertyKeysAtURL:(NSURL *)fileURL
                                                   error:(NSError *_Nullable *_Nullable)error
NS_SWIFT_NAME(wavInfoPropertyKeys(at:));
+ (nullable NSNumber *)wouldEmptyPrimaryTextTagAtURL:(NSURL *)fileURL
                                       removingKeys:(NSArray<NSString *> *)keys
                                 removingProperties:(NSArray<NSString *> *)properties
                                  replaceProperties:(BOOL)replaceProperties
                                              error:(NSError **)error
NS_SWIFT_NAME(wouldEmptyPrimaryTextTag(at:removingKeys:removingProperties:replaceProperties:));
+ (nullable NSNumber *)hasSecondaryLegacyTagAtURL:(NSURL *)fileURL
                                            error:(NSError *_Nullable *_Nullable)error
NS_SWIFT_NAME(hasSecondaryLegacyTag(at:));

@end

NS_ASSUME_NONNULL_END
