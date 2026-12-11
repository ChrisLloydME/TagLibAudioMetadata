static BOOL ValidateTrackerCommentRequest(NSURL *url, NSString *text, NSUInteger valueCount, NSError **error)
{
    const auto format = DetectTagFileFormat(url.pathExtension.lowercaseString);
    if (format != TLTagFileFormatXM && format != TLTagFileFormatIT && format != TLTagFileFormatS3M) return YES;
    if (valueCount > 1) throw TagLibUnsupportedWritePolicy("A tracker comment accepts one text value");
    auto stream = OpenTagLibPreflightStream(url, error);
    if (!stream) return NO;
    TAGLIB_BRIDGE_SERIAL_GUARD();
    TagLib::FileRef ref(stream.get(), false);
    if (ref.isNull() || !ref.file()->isValid() || !HasTrackerCommentSlots(ref.file())) {
        throw TagLibUnsupportedWritePolicy("Cannot open the tracker to inspect its comment slots");
    }
    ProjectedTrackerComment(*ref.file(), text ?: @"");
    return YES;
}

static NSArray<NSString *> *TrackerCommentRequest(NSDictionary<NSString *, NSArray<NSString *> *> *properties)
{
    for (NSString *key in properties) {
        if ([UppercaseTrimmedString(key) isEqualToString:@"COMMENT"]) return properties[key];
    }
    return nil;
}

+ (nullable NSString *)projectedTrackerComment:(NSString *)text atURL:(NSURL *)url error:(NSError **)error
{
    try {
        auto stream = OpenTagLibPreflightStream(url, error);
        if (!stream) return nil;
        TAGLIB_BRIDGE_SERIAL_GUARD();
        TagLib::FileRef ref(stream.get(), false);
        if (ref.isNull() || !ref.file()->isValid() || !HasTrackerCommentSlots(ref.file())) {
            throw TagLibUnsupportedWritePolicy("Cannot open the tracker to inspect its comment slots");
        }
        return ProjectedTrackerComment(*ref.file(), text);
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"Tracker comment preflight", nil)
}

+ (BOOL)validateLegacyFLACDatePromotionAtURL:(NSURL *)url error:(NSError **)error
{
    try {
        return ValidateLegacyFLACDatePromotion(url, error);
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"FLAC date migration preflight", NO)
}

+ (BOOL)validateMP4PropertyValues:(NSDictionary<NSString *, NSArray<NSString *> *> *)properties
                           error:(NSError **)error
{
    try {
    if (!ValidateMetadataObjectStrings(properties, error)) return NO;
    TAGLIB_BRIDGE_SERIAL_GUARD();
    return ValidateMP4RequestedProperties(BuildRawPropertyMapValues(properties), error);
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"MP4 property validation", NO)
}

+ (BOOL)validateASFTextValues:(NSDictionary<NSString *, NSArray<NSString *> *> *)values
                       native:(BOOL)native
                        atURL:(NSURL *)fileURL
                        error:(NSError **)error
{
    try {
    if (!ValidateMetadataObjectStrings(values, error)) return NO;
    auto stream = OpenTagLibPreflightStream(fileURL, error);
    if (!stream) return NO;
    TAGLIB_BRIDGE_SERIAL_GUARD();
    TagLib::ASF::File file(stream.get(), false);
    if (!file.isValid()) {
        if (error) *error = PropertyMapDeltaError(9281, @"Unable to inspect ASF for text writes");
        return NO;
    }
    ValidateASFTextWrite(file, BuildRawPropertyMapValues(values), native);
    return YES;
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"ASF text validation", NO)
}

+ (BOOL)writeRawPropertyMap:(NSDictionary<NSString *, NSString *> *)properties
                     toURL:(NSURL *)fileURL
                     error:(NSError **)error
{
    try {
    if (!ValidateMetadataObjectStrings(properties, error)) return NO;
    for (NSString *key in properties) {
        if ([TrimmedStringOrNil(key) hasPrefix:@"----:"]) {
            if (error) *error = PropertyMapDeltaError(9280, @"Native MP4 atom keys require structured mp4Atoms; raw APIs use prefixless PropertyMap keys");
            return NO;
        }
    }
    if (TagLibAtomicMutationDepth == 0) {
        if (fileURL.isFileURL && DetectTagFileFormat(fileURL) == TLTagFileFormatMP4) {
            TAGLIB_BRIDGE_SERIAL_GUARD();
            if (!ValidateMP4RequestedProperties(BuildRawPropertyMap(properties), error)) return NO;
        }
        if (fileURL.isFileURL && DetectTagFileFormat(fileURL) == TLTagFileFormatASF) {
            auto stream = OpenTagLibPreflightStream(fileURL, error);
            if (!stream) return NO;
            TAGLIB_BRIDGE_SERIAL_GUARD();
            TagLib::ASF::File file(stream.get(), false);
            if (!file.isValid()) {
                if (error) *error = PropertyMapDeltaError(9281, @"Unable to inspect ASF for text writes");
                return NO;
            }
            ValidateASFTextWrite(file, BuildRawPropertyMap(NormalizedRawPropertiesForWrite(
                properties, fileURL.pathExtension.lowercaseString)), false);
        }
        if (fileURL.isFileURL && properties.count == 0) {
            if (!ValidateCertainPrimaryTextRemoval(fileURL, @[], @[], true, error)) return NO;
        }
        for (NSString *key in properties) {
            if ([UppercaseTrimmedString(key) isEqualToString:@"COMMENT"]) {
                if (!ValidateTrackerCommentRequest(fileURL, TrimmedStringOrNil(properties[key]), 1, error)) return NO;
            }
        }
        if (!ValidateLegacyFLACDatePromotion(fileURL, error)) return NO;
        if (!ValidateDirectID3Write(fileURL, @"raw PropertyMap", error)) return NO;
        return PerformAtomicTagLibMutation(fileURL, error, @"Raw property-map write", ^BOOL(NSURL *temporaryURL, NSError **mutationError) {
            if (!ValidateDirectID3Write(temporaryURL, @"raw PropertyMap", mutationError)) return NO;
            return [self writeRawPropertyMap:properties toURL:temporaryURL error:mutationError];
        });
    }
    if (!fileURL || !fileURL.isFileURL) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:100
                                     userInfo:@{ NSLocalizedDescriptionKey : @"Invalid file URL" }];
        }
        return NO;
    }

    NSString *ext = fileURL.pathExtension.lowercaseString;
    TLTagFileFormat format = DetectTagFileFormat(fileURL);
    if (!IsWritableTagFileFormat(format)) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:101
                                     userInfo:@{ NSLocalizedDescriptionKey : @"Unsupported audio format" }];
        }
        return NO;
    }

    const char *filePath = fileURL.path.UTF8String;
    if (!filePath) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:102
                                     userInfo:@{ NSLocalizedDescriptionKey : @"Invalid file path" }];
        }
        return NO;
    }

    NSDictionary<NSString *, NSString *> *normalizedProperties = NormalizedRawPropertiesForWrite(properties ?: @{}, ext);

    TAGLIB_BRIDGE_SERIAL_GUARD();
    if (format == TLTagFileFormatMPEGID3 || format == TLTagFileFormatMPEGAAC) {
        TagLib::MPEG::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         166,
                                         @"Unable to open MPEG audio file for metadata editing",
                                         167,
                                         @"TagLib failed to save MPEG metadata property changes",
                                         [NSString stringWithFormat:@"MPEG '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatMP4) {
        NSMutableSet<NSString *> *explicitEmptyInputKeys = [NSMutableSet set];
        for (NSString *rawKey in properties ?: @{}) {
            NSString *normalized = UppercaseTrimmedString(rawKey);
            if (normalized && properties[rawKey].length == 0) {
                [explicitEmptyInputKeys addObject:normalized];
            }
        }
        PreservingMP4ItemFactory mp4ItemFactory;
        TagLib::MP4::File file(filePath, true, TagLib::AudioProperties::Fast, &mp4ItemFactory);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         168,
                                         @"Unable to open MP4/M4A file for metadata editing",
                                         169,
                                         @"TagLib failed to save MP4/M4A metadata property changes",
                                         [NSString stringWithFormat:@"MP4 '%@'", fileURL.lastPathComponent],
                                         &mp4ItemFactory,
                                         explicitEmptyInputKeys);
    }

    if (format == TLTagFileFormatFLAC) {
        TagLib::FLAC::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         170,
                                         @"Unable to open FLAC file for metadata editing",
                                         171,
                                         @"TagLib failed to save FLAC metadata property changes",
                                         [NSString stringWithFormat:@"FLAC '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatOggVorbis) {
        TagLib::Ogg::Vorbis::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         172,
                                         @"Unable to open Ogg Vorbis file for metadata editing",
                                         173,
                                         @"TagLib failed to save Ogg Vorbis metadata property changes",
                                         [NSString stringWithFormat:@"Ogg Vorbis '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatOggOpus) {
        TagLib::Ogg::Opus::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         174,
                                         @"Unable to open Opus file for metadata editing",
                                         175,
                                         @"TagLib failed to save Opus metadata property changes",
                                         [NSString stringWithFormat:@"Opus '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatOggFlac) {
        TagLib::Ogg::FLAC::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         176,
                                         @"Unable to open Ogg FLAC file for metadata editing",
                                         177,
                                         @"TagLib failed to save Ogg FLAC metadata property changes",
                                         [NSString stringWithFormat:@"Ogg FLAC '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatOggSpeex) {
        TagLib::Ogg::Speex::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         178,
                                         @"Unable to open Speex file for metadata editing",
                                         179,
                                         @"TagLib failed to save Speex metadata property changes",
                                         [NSString stringWithFormat:@"Speex '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatAPE) {
        TagLib::APE::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         180,
                                         @"Unable to open APE file for metadata editing",
                                         181,
                                         @"TagLib failed to save APE metadata property changes",
                                         [NSString stringWithFormat:@"APE '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatWavPack) {
        TagLib::WavPack::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         182,
                                         @"Unable to open WavPack file for metadata editing",
                                         183,
                                         @"TagLib failed to save WavPack metadata property changes",
                                         [NSString stringWithFormat:@"WavPack '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatMPC) {
        TagLib::MPC::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         184,
                                         @"Unable to open Musepack file for metadata editing",
                                         185,
                                         @"TagLib failed to save Musepack metadata property changes",
                                         [NSString stringWithFormat:@"Musepack '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatWAV) {
        TagLib::RIFF::WAV::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         186,
                                         @"Unable to open WAV file for metadata editing",
                                         187,
                                         @"TagLib failed to save WAV metadata property changes",
                                         [NSString stringWithFormat:@"WAV '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatAIFF) {
        TagLib::RIFF::AIFF::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         188,
                                         @"Unable to open AIFF file for metadata editing",
                                         189,
                                         @"TagLib failed to save AIFF metadata property changes",
                                         [NSString stringWithFormat:@"AIFF '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatTTA) {
        TagLib::TrueAudio::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         190,
                                         @"Unable to open TrueAudio file for metadata editing",
                                         191,
                                         @"TagLib failed to save TrueAudio metadata property changes",
                                         [NSString stringWithFormat:@"TrueAudio '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatASF) {
        TagLib::ASF::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         192,
                                         @"Unable to open ASF/WMA file for metadata editing",
                                         193,
                                         @"TagLib failed to save ASF/WMA metadata property changes",
                                         [NSString stringWithFormat:@"ASF/WMA '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatDSF) {
        TagLib::DSF::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         194,
                                         @"Unable to open DSF file for metadata editing",
                                         195,
                                         @"TagLib failed to save DSF metadata property changes",
                                         [NSString stringWithFormat:@"DSF '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatDSDIFF) {
        TagLib::DSDIFF::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         196,
                                         @"Unable to open DSDIFF file for metadata editing",
                                         197,
                                         @"TagLib failed to save DSDIFF metadata property changes",
                                         [NSString stringWithFormat:@"DSDIFF '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatMOD) {
        TagLib::Mod::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         214,
                                         @"Unable to open MOD file for metadata editing",
                                         215,
                                         @"TagLib failed to save MOD metadata property changes",
                                         [NSString stringWithFormat:@"MOD '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatS3M) {
        TagLib::S3M::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         216,
                                         @"Unable to open S3M file for metadata editing",
                                         217,
                                         @"TagLib failed to save S3M metadata property changes",
                                         [NSString stringWithFormat:@"S3M '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatIT) {
        TagLib::IT::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         218,
                                         @"Unable to open IT file for metadata editing",
                                         219,
                                         @"TagLib failed to save IT metadata property changes",
                                         [NSString stringWithFormat:@"IT '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatXM) {
        TagLib::XM::File file(filePath);
        return WriteRawPropertyMapToFile(file,
                                         normalizedProperties,
                                         error,
                                         220,
                                         @"Unable to open XM file for metadata editing",
                                         221,
                                         @"TagLib failed to save XM metadata property changes",
                                         [NSString stringWithFormat:@"XM '%@'", fileURL.lastPathComponent]);
    }

    if (error) {
        *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                     code:101
                                 userInfo:@{ NSLocalizedDescriptionKey : @"Unsupported audio format" }];
    }
    return NO;
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"Raw property-map write", NO)
}

+ (BOOL)writeRawPropertyMapValues:(NSDictionary<NSString *, NSArray<NSString *> *> *)properties
                            toURL:(NSURL *)fileURL
                            error:(NSError **)error
{
    try {
    if (!ValidateMetadataObjectStrings(properties, error)) return NO;
    for (NSString *key in properties) {
        if ([TrimmedStringOrNil(key) hasPrefix:@"----:"]) {
            if (error) *error = PropertyMapDeltaError(9280, @"Native MP4 atom keys require structured mp4Atoms; raw APIs use prefixless PropertyMap keys");
            return NO;
        }
    }
    if (TagLibAtomicMutationDepth == 0) {
        if (fileURL.isFileURL && DetectTagFileFormat(fileURL) == TLTagFileFormatMP4 &&
            ![self validateMP4PropertyValues:properties error:error]) return NO;
        if (fileURL.isFileURL && DetectTagFileFormat(fileURL) == TLTagFileFormatASF &&
            ![self validateASFTextValues:properties native:NO atURL:fileURL error:error]) return NO;
        if (fileURL.isFileURL && properties.count == 0) {
            if (!ValidateCertainPrimaryTextRemoval(fileURL, @[], @[], true, error)) return NO;
        }
        NSArray<NSString *> *comment = TrackerCommentRequest(properties);
        if (comment && !ValidateTrackerCommentRequest(fileURL, TrimmedStringOrNil(comment.firstObject), comment.count, error)) return NO;
        if (!ValidateLegacyFLACDatePromotion(fileURL, error)) return NO;
        if (!ValidateDirectID3Write(fileURL, @"raw multi-value PropertyMap", error)) return NO;
        return PerformAtomicTagLibMutation(fileURL, error, @"Raw multi-value property-map write", ^BOOL(NSURL *temporaryURL, NSError **mutationError) {
            if (!ValidateDirectID3Write(temporaryURL, @"raw multi-value PropertyMap", mutationError)) return NO;
            return [self writeRawPropertyMapValues:properties toURL:temporaryURL error:mutationError];
        });
    }
    if (!fileURL || !fileURL.isFileURL) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:222
                                     userInfo:@{ NSLocalizedDescriptionKey : @"Invalid file URL" }];
        }
        return NO;
    }

    NSString *ext = fileURL.pathExtension.lowercaseString;
    TLTagFileFormat format = DetectTagFileFormat(fileURL);
    if (!IsWritableTagFileFormat(format)) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:223
                                     userInfo:@{ NSLocalizedDescriptionKey : @"Unsupported audio format" }];
        }
        return NO;
    }

    const char *filePath = fileURL.path.UTF8String;
    if (!filePath) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:224
                                     userInfo:@{ NSLocalizedDescriptionKey : @"Invalid file path" }];
        }
        return NO;
    }

    TAGLIB_BRIDGE_SERIAL_GUARD();
#define WRITE_VALUES_FOR_FILE(TYPE, LABEL) \
    do { \
        TYPE file(filePath); \
        return WriteRawPropertyMapValuesToFile(file, properties ?: @{}, error, 225, \
            [NSString stringWithFormat:@"Unable to open %@ file for metadata editing", LABEL], 226, \
            [NSString stringWithFormat:@"TagLib failed to save %@ metadata property changes", LABEL], \
            [NSString stringWithFormat:@"%@ '%@'", LABEL, fileURL.lastPathComponent]); \
    } while (false)

    switch (format) {
        case TLTagFileFormatMPEGID3:
        case TLTagFileFormatMPEGAAC:
            WRITE_VALUES_FOR_FILE(TagLib::MPEG::File, @"MPEG");
        case TLTagFileFormatMP4: {
            PreservingMP4ItemFactory mp4ItemFactory;
            TagLib::MP4::File file(filePath, true, TagLib::AudioProperties::Fast, &mp4ItemFactory);
            return WriteRawPropertyMapValuesToFile(file, properties ?: @{}, error, 225,
                @"Unable to open MP4 file for metadata editing", 226,
                @"TagLib failed to save MP4 metadata property changes",
                [NSString stringWithFormat:@"MP4 '%@'", fileURL.lastPathComponent],
                &mp4ItemFactory);
        }
        case TLTagFileFormatFLAC:
            WRITE_VALUES_FOR_FILE(TagLib::FLAC::File, @"FLAC");
        case TLTagFileFormatOggVorbis:
            WRITE_VALUES_FOR_FILE(TagLib::Ogg::Vorbis::File, @"Ogg Vorbis");
        case TLTagFileFormatOggOpus:
            WRITE_VALUES_FOR_FILE(TagLib::Ogg::Opus::File, @"Opus");
        case TLTagFileFormatOggFlac:
            WRITE_VALUES_FOR_FILE(TagLib::Ogg::FLAC::File, @"Ogg FLAC");
        case TLTagFileFormatOggSpeex:
            WRITE_VALUES_FOR_FILE(TagLib::Ogg::Speex::File, @"Speex");
        case TLTagFileFormatAPE:
            WRITE_VALUES_FOR_FILE(TagLib::APE::File, @"APE");
        case TLTagFileFormatWavPack:
            WRITE_VALUES_FOR_FILE(TagLib::WavPack::File, @"WavPack");
        case TLTagFileFormatMPC:
            WRITE_VALUES_FOR_FILE(TagLib::MPC::File, @"Musepack");
        case TLTagFileFormatWAV:
            WRITE_VALUES_FOR_FILE(TagLib::RIFF::WAV::File, @"WAV");
        case TLTagFileFormatAIFF:
            WRITE_VALUES_FOR_FILE(TagLib::RIFF::AIFF::File, @"AIFF");
        case TLTagFileFormatTTA:
            WRITE_VALUES_FOR_FILE(TagLib::TrueAudio::File, @"TrueAudio");
        case TLTagFileFormatASF:
            WRITE_VALUES_FOR_FILE(TagLib::ASF::File, @"ASF/WMA");
        case TLTagFileFormatDSF:
            WRITE_VALUES_FOR_FILE(TagLib::DSF::File, @"DSF");
        case TLTagFileFormatDSDIFF:
            WRITE_VALUES_FOR_FILE(TagLib::DSDIFF::File, @"DSDIFF");
        case TLTagFileFormatMOD:
            WRITE_VALUES_FOR_FILE(TagLib::Mod::File, @"MOD");
        case TLTagFileFormatS3M:
            WRITE_VALUES_FOR_FILE(TagLib::S3M::File, @"S3M");
        case TLTagFileFormatIT:
            WRITE_VALUES_FOR_FILE(TagLib::IT::File, @"IT");
        case TLTagFileFormatXM:
            WRITE_VALUES_FOR_FILE(TagLib::XM::File, @"XM");
        case TLTagFileFormatUnknown:
        case TLTagFileFormatShorten:
            break;
    }

#undef WRITE_VALUES_FOR_FILE

    if (error) {
        *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                     code:223
                                 userInfo:@{ NSLocalizedDescriptionKey : @"Unsupported audio format" }];
    }
    return NO;
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"Raw multi-value property-map write", NO)
}

// Parse an NSString like "03/12" or "03" into numeric components and an inferred pad width.
// padWidth is inferred only from the *track/disc part* (before '/'): if it contains leading zeros,
// we treat its string length as the desired pad width.
static void ParseNumberPairFromNSString(NSString *text,
                                       NSInteger &number,
                                       NSInteger &total,
                                       NSInteger &padWidth)
{
    number = 0;
    total = 0;
    padWidth = 0;

    if (!text || text.length == 0) {
        return;
    }

    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        return;
    }

    NSArray<NSString *> *parts = [trimmed componentsSeparatedByString:@"/"];
    NSString *left = parts.count > 0 ? parts[0] : trimmed;

    // Infer padding width from leading zeros in the left part.
    // Example: "01" -> padWidth=2, "1" -> padWidth=0.
    NSString *leftTrim = [left stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (leftTrim.length > 1 && [leftTrim hasPrefix:@"0"]) {
        padWidth = (NSInteger)leftTrim.length;
    }

    // Parse numbers.
    number = leftTrim.integerValue;
    if (parts.count >= 2) {
        NSString *right = [parts[1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        total = right.integerValue;
    }
}

// Destination-aware checks for the public number-text writer. These run
// before the atomic staging copy, not only after the destination is open.
static BOOL ValidateNumberPairTextForDestination(NSString * _Nullable text,
                                                 TLTagFileFormat format,
                                                 NSString *fieldName,
                                                 NSError **error)
{
    NSString *trimmed = TrimmedStringOrNil(text);
    if (!trimmed) return YES;
    NSArray<NSString *> *parts = [trimmed componentsSeparatedByString:@"/"];
    if (parts.count == 0 || parts.count > 2) return YES; // base validator owns this error
    unsigned long long number = 0;
    unsigned long long total = 0;
    if (!ParseUnsignedDecimalString(parts[0], std::numeric_limits<unsigned long long>::max(), number)) return YES;
    if (parts.count == 2 &&
        !ParseUnsignedDecimalString(parts[1], std::numeric_limits<unsigned long long>::max(), total)) return YES;
    if (format == TLTagFileFormatMP4 && (number > 65535 || total > 65535)) {
        return SetNumericValidationError(
            error,
            [NSString stringWithFormat:@"%@ components must be unsigned 16-bit values between 0 and 65535 for MP4", fieldName]
        );
    }
    if (format == TLTagFileFormatASF && number == 0 && total > 0) {
        return SetNumericValidationError(
            error,
            [NSString stringWithFormat:@"%@ cannot store a zero number with a positive total for ASF", fieldName]
        );
    }
    return YES;
}

static BOOL ValidateNumberPairTextForWrite(NSString *text,
                                           NSString *fieldName,
                                           NSError **error)
{
    NSString *trimmed = TrimmedStringOrNil(text);
    if (!trimmed) {
        return YES;
    }

    NSArray<NSString *> *parts = [trimmed componentsSeparatedByString:@"/"];
    if (parts.count > 2) {
        return SetNumericValidationError(error, [NSString stringWithFormat:@"%@ must contain at most one '/' separator", fieldName]);
    }

    for (NSString *part in parts) {
        unsigned long long ignored = 0;
        if (!ParseUnsignedDecimalString(part, std::numeric_limits<int>::max(), ignored)) {
            return SetNumericValidationError(
                error,
                [NSString stringWithFormat:@"%@ components must be unsigned decimal values no greater than %d",
                                           fieldName, std::numeric_limits<int>::max()]
            );
        }
    }
    return YES;
}

// Write only track/disc number text. This is useful for auto-renumbering where the UI
// may already have produced a padded representation like "01/10".
+ (BOOL)writeTrackNumberText:(NSString *)trackNumberText
              discNumberText:(NSString *)discNumberText
                       toURL:(NSURL *)fileURL
                       error:(NSError **)error
{
    try {
    if (!ValidateNumberPairTextForWrite(trackNumberText, @"Track number text", error) ||
        !ValidateNumberPairTextForWrite(discNumberText, @"Disc number text", error)) {
        return NO;
    }
    if (fileURL && fileURL.isFileURL) {
        const TLTagFileFormat requestedFormat = DetectTagFileFormat(fileURL);
        if (IsTrackerModuleFormat(requestedFormat)) {
            if (trackNumberText || discNumberText) {
                return SetNumericValidationError(error, @"Tracker modules do not store track or disc numbers");
            }
            return [self metadataProjectionsForURL:fileURL options:0 error:error] != nil;
        }
        if (!ValidateNumberPairTextForDestination(trackNumberText, requestedFormat, @"Track number text", error) ||
            !ValidateNumberPairTextForDestination(discNumberText, requestedFormat, @"Disc number text", error)) {
            return NO;
        }
    }
    if (TagLibAtomicMutationDepth == 0) {
        if (fileURL.isFileURL && (!trackNumberText || !TrimmedStringOrNil(trackNumberText)) &&
            (!discNumberText || !TrimmedStringOrNil(discNumberText))) {
            if (!ValidateCertainPrimaryTextRemoval(fileURL, @[], ClearNumberTextPropertyKeys(trackNumberText, discNumberText), false, error)) return NO;
        }
        if (!ValidateDirectID3Write(fileURL, @"track/disc-number", error)) return NO;
        return PerformAtomicTagLibMutation(fileURL, error, @"Track/disc-number write", ^BOOL(NSURL *temporaryURL, NSError **mutationError) {
            if (!ValidateDirectID3Write(temporaryURL, @"track/disc-number", mutationError)) return NO;
            return [self writeTrackNumberText:trackNumberText
                               discNumberText:discNumberText
                                        toURL:temporaryURL
                                        error:mutationError];
        });
    }
    if (!fileURL || ![fileURL isFileURL]) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:50
                                     userInfo:@{ NSLocalizedDescriptionKey : @"Invalid file URL" }];
        }
        return NO;
    }

    NSString *ext = fileURL.pathExtension.lowercaseString;
    TLTagFileFormat format = DetectTagFileFormat(fileURL);
    if (!IsWritableTagFileFormat(format)) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:51
                                     userInfo:@{ NSLocalizedDescriptionKey : @"This audio format does not support track/disc-number writes." }];
        }
        TLog(@"Track/disc write skipped for '%@' (extension '%@' not supported)", fileURL.lastPathComponent, ext);
        return NO;
    }

    TAGLIB_BRIDGE_SERIAL_GUARD();
    const char *filePath = fileURL.path.UTF8String;
    TagLib::FileRef nativeRef(filePath, true, TagLib::AudioProperties::Fast);
    if (!nativeRef.isNull() && nativeRef.file()->isValid()) {
        if (auto *id3 = NativeID3v2TagForWrite(nativeRef.file())) {
            auto writePair = [&](NSString *text, const char *frameID, const char *numberKey,
                                 const char *totalKey, const char *totalAlias) {
                if (!text) return;
                NSString *trimmed = TrimmedStringOrNil(text);
                NSInteger number = 0, total = 0, width = 0;
                ParseNumberPairFromNSString(trimmed, number, total, width);
                if (trimmed && ![trimmed containsString:@"/"]) {
                    total = PropertyMapNumberTotal(id3->properties(), numberKey, totalKey, totalAlias);
                    if (total > 0) trimmed = [NSString stringWithFormat:@"%@/%ld", trimmed, (long)total];
                }
                SetNativeID3NumberPair(id3, frameID, trimmed, @[ @(totalKey), @(totalAlias) ]);
            };
            writePair(trackNumberText, "TRCK", "TRACKNUMBER", "TRACKTOTAL", "TOTALTRACKS");
            writePair(discNumberText, "TPOS", "DISCNUMBER", "DISCTOTAL", "TOTALDISCS");
            if (!SaveMetadataPreservingOtherTagSurfaces(nativeRef.file())) {
                if (error) *error = PropertyMapDeltaError(54, @"TagLib failed to save native ID3 number text");
                return NO;
            }
            return YES;
        }
    }
    if (format == TLTagFileFormatMP4) {
        PreservingMP4ItemFactory mp4ItemFactory;
        TagLib::MP4::File mp4File(filePath, true, TagLib::AudioProperties::Fast, &mp4ItemFactory);

        if (!mp4File.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:55
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open MP4/M4A file for writing track/disc numbers" }];
            }
            TLog(@"Failed to open MP4 '%@' for track/disc write", fileURL.lastPathComponent);
            return NO;
        }

        TagLib::MP4::Tag *mp4Tag = mp4File.tag();
        if (!mp4Tag) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:56
                                         userInfo:@{ NSLocalizedDescriptionKey : @"No MP4 tag found to write track/disc numbers into" }];
            }
            TLog(@"No MP4 tag object available for '%@' (track/disc write)", fileURL.lastPathComponent);
            return NO;
        }

        RemoveRecognizedMP4NumberPairFreeformItems(
            mp4Tag,
            trackNumberText != nil,
            discNumberText != nil
        );

        if (trackNumberText != nil) {
            NSString *trimmedTrackText = TrimmedStringOrNil(trackNumberText);
            if (trimmedTrackText) {
            NSInteger trackNumber = 0;
            NSInteger totalTracks = 0;
            NSInteger padWidth = 0;
            ParseNumberPairFromNSString(trimmedTrackText, trackNumber, totalTracks, padWidth);
            // A slash makes the total explicit, including explicit zero. Only
            // an omitted total preserves the existing native total.
            if (![trimmedTrackText containsString:@"/"] && totalTracks <= 0 &&
                mp4Tag->itemMap().contains("trkn")) {
                totalTracks = MP4UnsignedPair(mp4Tag->itemMap()["trkn"]).second;
            }
            (void)padWidth;
            mp4Tag->setTrack(trackNumber > 0 ? (unsigned int)trackNumber : 0);
            SetMP4IntPairItem(mp4Tag, "trkn", trackNumber, totalTracks);
            // Exact MP4 text padding is not portable metadata; report native
            // normalization instead of persisting a private atom.
            } else {
                mp4Tag->removeItem("trkn");
                mp4Tag->setTrack(0);
            }
        }

        if (discNumberText) {
            NSString *trimmedDiscText = TrimmedStringOrNil(discNumberText);
            if (trimmedDiscText) {
                NSInteger discNumber = 0;
                NSInteger totalDiscs = 0;
                NSInteger padWidth = 0;
                ParseNumberPairFromNSString(trimmedDiscText, discNumber, totalDiscs, padWidth);
                if (![trimmedDiscText containsString:@"/"] && totalDiscs <= 0 &&
                    mp4Tag->itemMap().contains("disk")) {
                    totalDiscs = MP4UnsignedPair(mp4Tag->itemMap()["disk"]).second;
                }
                (void)padWidth;
                SetMP4IntPairItem(mp4Tag, "disk", discNumber, totalDiscs);
            } else {
                mp4Tag->removeItem("disk");
            }
        }

        std::vector<TagLib::String> targetedKeys;
        if (trackNumberText != nil) targetedKeys.push_back("trkn");
        if (discNumberText != nil) targetedKeys.push_back("disk");
        if (!mp4ItemFactory.prepareForSave(mp4Tag, targetedKeys, error)) return NO;
        if (!mp4File.save()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:57
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save MP4/M4A track/disc numbers" }];
            }
            TLog(@"TagLib save() failed after MP4 track/disc write for '%@'", fileURL.lastPathComponent);
            return NO;
        }
    } else if (format == TLTagFileFormatFLAC) {
        TagLib::FLAC::File flacFile(filePath);
        if (!WritePropertyMapNumberTextToFile(flacFile,
                                              trackNumberText,
                                              discNumberText,
                                              error,
                                              58,
                                              @"Unable to open FLAC file for writing track/disc numbers",
                                              59,
                                              @"TagLib failed to save FLAC track/disc numbers",
                                              [NSString stringWithFormat:@"FLAC '%@'", fileURL.lastPathComponent])) {
            return NO;
        }
    } else if (format == TLTagFileFormatOggVorbis) {
        TagLib::Ogg::Vorbis::File vorbisFile(filePath);
        if (!WritePropertyMapNumberTextToFile(vorbisFile,
                                              trackNumberText,
                                              discNumberText,
                                              error,
                                              96,
                                              @"Unable to open Ogg Vorbis file for writing track/disc numbers",
                                              97,
                                              @"TagLib failed to save Ogg Vorbis track/disc numbers",
                                              [NSString stringWithFormat:@"Ogg Vorbis '%@'", fileURL.lastPathComponent])) {
            return NO;
        }
    } else if (format == TLTagFileFormatOggOpus) {
        TagLib::Ogg::Opus::File opusFile(filePath);
        if (!WritePropertyMapNumberTextToFile(opusFile,
                                              trackNumberText,
                                              discNumberText,
                                              error,
                                              98,
                                              @"Unable to open Opus file for writing track/disc numbers",
                                              99,
                                              @"TagLib failed to save Opus track/disc numbers",
                                              [NSString stringWithFormat:@"Opus '%@'", fileURL.lastPathComponent])) {
            return NO;
        }
    } else if (format == TLTagFileFormatOggFlac) {
        TagLib::Ogg::FLAC::File oggFlacFile(filePath);
        if (!WritePropertyMapNumberTextToFile(oggFlacFile,
                                              trackNumberText,
                                              discNumberText,
                                              error,
                                              100,
                                              @"Unable to open Ogg FLAC file for writing track/disc numbers",
                                              101,
                                              @"TagLib failed to save Ogg FLAC track/disc numbers",
                                              [NSString stringWithFormat:@"Ogg FLAC '%@'", fileURL.lastPathComponent])) {
            return NO;
        }
    } else if (format == TLTagFileFormatOggSpeex) {
        TagLib::Ogg::Speex::File speexFile(filePath);
        if (!WritePropertyMapNumberTextToFile(speexFile,
                                              trackNumberText,
                                              discNumberText,
                                              error,
                                              102,
                                              @"Unable to open Speex file for writing track/disc numbers",
                                              103,
                                              @"TagLib failed to save Speex track/disc numbers",
                                              [NSString stringWithFormat:@"Speex '%@'", fileURL.lastPathComponent])) {
            return NO;
        }
    } else if (format == TLTagFileFormatAPE) {
        TagLib::APE::File apeFile(filePath);
        if (!WritePropertyMapNumberTextToFile(apeFile,
                                              trackNumberText,
                                              discNumberText,
                                              error,
                                              104,
                                              @"Unable to open APE file for writing track/disc numbers",
                                              105,
                                              @"TagLib failed to save APE track/disc numbers",
                                              [NSString stringWithFormat:@"APE '%@'", fileURL.lastPathComponent])) {
            return NO;
        }
    } else if (format == TLTagFileFormatWavPack) {
        TagLib::WavPack::File wavPackFile(filePath);
        if (!WritePropertyMapNumberTextToFile(wavPackFile,
                                              trackNumberText,
                                              discNumberText,
                                              error,
                                              106,
                                              @"Unable to open WavPack file for writing track/disc numbers",
                                              107,
                                              @"TagLib failed to save WavPack track/disc numbers",
                                              [NSString stringWithFormat:@"WavPack '%@'", fileURL.lastPathComponent])) {
            return NO;
        }
    } else if (format == TLTagFileFormatMPC) {
        TagLib::MPC::File mpcFile(filePath);
        if (!WritePropertyMapNumberTextToFile(mpcFile,
                                              trackNumberText,
                                              discNumberText,
                                              error,
                                              108,
                                              @"Unable to open Musepack file for writing track/disc numbers",
                                              109,
                                              @"TagLib failed to save Musepack track/disc numbers",
                                              [NSString stringWithFormat:@"Musepack '%@'", fileURL.lastPathComponent])) {
            return NO;
        }
    } else if (format == TLTagFileFormatWAV) {
        TagLib::RIFF::WAV::File wavFile(filePath);
        if (!wavFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:64
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open WAV file for writing track/disc numbers" }];
            }
            return NO;
        }
        TagLib::ID3v2::Tag *id3v2Tag = wavFile.ID3v2Tag();
        if (trackNumberText != nil) {
            SetID3v2TextFrame(id3v2Tag, "TRCK", TrimmedStringOrNil(trackNumberText));
            RemoveID3v2UserTextFrames(id3v2Tag, @[ @"TRACKTOTAL", @"TOTALTRACKS" ]);
        }
        if (discNumberText != nil) {
            SetID3v2TextFrame(id3v2Tag, "TPOS", TrimmedStringOrNil(discNumberText));
            RemoveID3v2UserTextFrames(id3v2Tag, @[ @"DISCTOTAL", @"TOTALDISCS" ]);
        }
        if (!SaveWAVPreservingID3Version(&wavFile, TagLib::RIFF::WAV::File::ID3v2, TagLib::File::StripNone)) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:65
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save WAV track/disc numbers" }];
            }
            return NO;
        }
    } else if (format == TLTagFileFormatAIFF) {
        TagLib::RIFF::AIFF::File aiffFile(filePath);
        if (!WritePropertyMapNumberTextToFile(aiffFile,
                                              trackNumberText,
                                              discNumberText,
                                              error,
                                              66,
                                              @"Unable to open AIFF file for writing track/disc numbers",
                                              67,
                                              @"TagLib failed to save AIFF track/disc numbers",
                                              [NSString stringWithFormat:@"AIFF '%@'", fileURL.lastPathComponent])) {
            return NO;
        }
    } else if (format == TLTagFileFormatTTA) {
        TagLib::TrueAudio::File ttaFile(filePath);
        if (!WritePropertyMapNumberTextToFile(ttaFile,
                                              trackNumberText,
                                              discNumberText,
                                              error,
                                              110,
                                              @"Unable to open TrueAudio file for writing track/disc numbers",
                                              111,
                                              @"TagLib failed to save TrueAudio track/disc numbers",
                                              [NSString stringWithFormat:@"TrueAudio '%@'", fileURL.lastPathComponent])) {
            return NO;
        }
    } else if (format == TLTagFileFormatASF) {
        TagLib::ASF::File asfFile(filePath);
        if (!WritePropertyMapNumberTextToFile(asfFile,
                                              trackNumberText,
                                              discNumberText,
                                              error,
                                              112,
                                              @"Unable to open ASF/WMA file for writing track/disc numbers",
                                              113,
                                              @"TagLib failed to save ASF/WMA track/disc numbers",
                                              [NSString stringWithFormat:@"ASF/WMA '%@'", fileURL.lastPathComponent])) {
            return NO;
        }
    } else if (format == TLTagFileFormatDSF) {
        TagLib::DSF::File dsfFile(filePath);
        if (!WritePropertyMapNumberTextToFile(dsfFile,
                                              trackNumberText,
                                              discNumberText,
                                              error,
                                              114,
                                              @"Unable to open DSF file for writing track/disc numbers",
                                              115,
                                              @"TagLib failed to save DSF track/disc numbers",
                                              [NSString stringWithFormat:@"DSF '%@'", fileURL.lastPathComponent])) {
            return NO;
        }
    } else if (format == TLTagFileFormatDSDIFF) {
        TagLib::DSDIFF::File dsdiffFile(filePath);
        if (!WritePropertyMapNumberTextToFile(dsdiffFile,
                                              trackNumberText,
                                              discNumberText,
                                              error,
                                              116,
                                              @"Unable to open DSDIFF file for writing track/disc numbers",
                                              117,
                                              @"TagLib failed to save DSDIFF track/disc numbers",
                                              [NSString stringWithFormat:@"DSDIFF '%@'", fileURL.lastPathComponent])) {
            return NO;
        }
    } else {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:51
                                     userInfo:@{ NSLocalizedDescriptionKey : @"This audio format does not support track/disc-number writes." }];
        }
        return NO;
    }

    TLog(@"Successfully wrote track/disc text to '%@' (TRCK=%@, TPOS=%@)",
         fileURL.lastPathComponent,
         trackNumberText ?: @"<nil>",
         discNumberText ?: @"<nil>");

    return YES;
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"Track/disc-number write", NO)
}
// Write metadata to file (MPEG, MP4/M4A, FLAC, WAV, AIFF supported)
