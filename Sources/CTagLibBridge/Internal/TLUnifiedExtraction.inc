static void AppendUnifiedRawID3v2Frames(
    TagLib::ID3v2::Tag *tag,
    NSMutableArray<NSDictionary<NSString *, NSObject *> *> *framesOut
)
{
    if (!tag) return;
    TagLib::ID3v2::FrameList frames = tag->frameList();
    for (auto iterator = frames.begin(); iterator != frames.end(); ++iterator) {
        TagLib::ID3v2::Frame *frame = *iterator;
        if (!frame) continue;

        TagLib::ByteVector frameIDBytes = frame->frameID();
        std::string frameIDString(frameIDBytes.data(), frameIDBytes.size());
        NSString *frameID = frameIDString.empty() ? @"" : [NSString stringWithUTF8String:frameIDString.c_str()];
        NSMutableDictionary<NSString *, NSObject *> *entry = [@{
            @"id": frameID ?: @"",
            @"value": TagStringToNSString(frame->toString()) ?: @"",
        } mutableCopy];

        if (auto *userText = dynamic_cast<TagLib::ID3v2::UserTextIdentificationFrame *>(frame)) {
            NSString *description = TagStringToNSString(userText->description()) ?: @"";
            if (description.length > 0) entry[@"description"] = description;
        }
        if (auto *comment = dynamic_cast<TagLib::ID3v2::CommentsFrame *>(frame)) {
            NSString *description = TagStringToNSString(comment->description()) ?: @"";
            NSString *language = TagStringToNSString(comment->language()) ?: @"";
            if (description.length > 0) entry[@"description"] = description;
            if (language.length > 0) entry[@"language"] = language;
        }
        [framesOut addObject:entry];
    }
}

static NSError *UnifiedExtractionError(NSInteger code, NSString *description)
{
    return [NSError errorWithDomain:@"TagLibMetadataExtractor"
                               code:code
                           userInfo:@{ NSLocalizedDescriptionKey : description }];
}

+ (nullable NSNumber *)primaryID3v2VersionAtURL:(NSURL *)fileURL error:(NSError **)error
{
    if (!IsRegularFileAtURL(fileURL)) {
        if (error) *error = UnifiedExtractionError(9204, @"ID3 version lookup requires an existing regular file");
        return nil;
    }
    try {
        TAGLIB_BRIDGE_SERIAL_GUARD();
        TagLib::FileRef fileRef(fileURL.path.fileSystemRepresentation, false);
        if (fileRef.isNull() || !fileRef.file()->isValid()) {
            if (error) *error = UnifiedExtractionError(9203, @"Unable to open audio file for ID3 version lookup");
            return nil;
        }
        auto *tag = PrimaryID3v2Tag(fileRef.file());
        return @(tag ? tag->header()->majorVersion() : 0);
    } catch (const std::exception &exception) {
        if (error) *error = UnifiedExtractionError(9203, @(exception.what()));
        return nil;
    }
}

+ (nullable NSDictionary<NSString *, NSObject *> *)metadataProjectionsForURL:(NSURL *)fileURL
                                                                       error:(NSError **)error
{
    return [self metadataProjectionsForURL:fileURL
                                   options:TagLibMetadataExtractionOptionAll
                                     error:error];
}

+ (nullable NSDictionary<NSString *, NSObject *> *)metadataProjectionsForURL:(NSURL *)fileURL
                                                                     options:(TagLibMetadataExtractionOptions)options
                                                                       error:(NSError **)error
{
    try {
    if (!fileURL || !fileURL.isFileURL) {
        if (error) *error = UnifiedExtractionError(9200, @"Metadata extraction requires a file URL");
        return nil;
    }
    if (!IsRegularFileAtURL(fileURL)) {
        if (error) *error = UnifiedExtractionError(9204, @"Metadata extraction requires an existing regular file");
        return nil;
    }

    NSString *extension = fileURL.pathExtension.lowercaseString;
    TLTagFileFormat format = DetectTagFileFormat(fileURL);
    if (format == TLTagFileFormatUnknown) {
        if (error) *error = UnifiedExtractionError(9201, @"Unsupported audio format");
        return nil;
    }

    const char *filePath = fileURL.path.UTF8String;
    if (!filePath) {
        if (error) *error = UnifiedExtractionError(9202, @"Invalid audio file path");
        return nil;
    }

    TAGLIB_BRIDGE_SERIAL_GUARD();
    TagLib::FileRef fileRef(filePath, true, TagLib::AudioProperties::Accurate);
    TagLib::File *baseFile = fileRef.file();
    const bool isDetectedOgg = format == TLTagFileFormatOggVorbis ||
        format == TLTagFileFormatOggOpus ||
        format == TLTagFileFormatOggFlac ||
        format == TLTagFileFormatOggSpeex;
    if (!isDetectedOgg && (fileRef.isNull() || !baseFile || !baseFile->isValid())) {
        if (error) *error = UnifiedExtractionError(9203, @"Unable to open audio file with its extension-selected parser");
        return nil;
    }

    TagLibAudioMetadata *basic = [[TagLibAudioMetadata alloc] init];
    NSMutableArray<NSDictionary<NSString *, NSObject *> *> *propertiesOut = [NSMutableArray array];
    NSMutableArray<NSDictionary<NSString *, NSObject *> *> *rawFramesOut = [NSMutableArray array];
    NSMutableArray<NSDictionary<NSString *, NSObject *> *> *structuredFramesOut = [NSMutableArray array];
    NSMutableArray<NSDictionary<NSString *, NSObject *> *> *mp4AtomsOut = [NSMutableArray array];
    NSMutableArray<NSDictionary<NSString *, NSObject *> *> *asfAttributesOut = [NSMutableArray array];
    NSMutableArray<NSDictionary<NSString *, NSObject *> *> *artworkOut = [NSMutableArray array];
    NSMutableArray<NSDictionary<NSString *, NSObject *> *> *lyricsOut = [NSMutableArray array];
    NSMutableArray<NSDictionary<NSString *, NSObject *> *> *commentsOut = [NSMutableArray array];
    NSMutableArray<NSString *> *warningsOut = [NSMutableArray array];
    const bool wantsBasic = (options & TagLibMetadataExtractionOptionBasic) != 0;
    const bool wantsRaw = (options & TagLibMetadataExtractionOptionRaw) != 0;
    const bool wantsStructured = (options & TagLibMetadataExtractionOptionStructured) != 0;
    const bool explicitlyWantsPropertyMap =
        (options & TagLibMetadataExtractionOptionPropertyMap) != 0;
    const bool explicitlyWantsRawFrames =
        (options & TagLibMetadataExtractionOptionRawFrames) != 0;
    const bool wantsPropertyMap = wantsRaw || wantsStructured || explicitlyWantsPropertyMap;
    const bool wantsRawFrames = wantsRaw || explicitlyWantsRawFrames;

    bool openedExpectedType = false;
    bool commonUsesBaseFile = false;
    TagLib::PropertyMap commonProperties;
    auto applyCommon = [&](TagLib::File *file) {
        // Preserve full extraction order; unrequested views skip their work.
        if (wantsBasic) ApplyBasicTagMetadata(file->tag(), basic);
        commonUsesBaseFile = file == baseFile;
        if (wantsBasic || wantsPropertyMap) {
            commonProperties = VisibleMetadataProperties(file);
        }
        if (wantsBasic) ApplyGenericPropertyMapMetadata(commonProperties, basic);
        // Audio credibility is mandatory even when no metadata view is requested.
        ApplyAudioPropertiesMetadata(file->audioProperties(), basic);
        if (wantsPropertyMap) AppendRawPropertyEntries(propertiesOut, commonProperties);
    };

    if (format == TLTagFileFormatMPEGID3 || format == TLTagFileFormatMPEGAAC) {
        if (auto *file = dynamic_cast<TagLib::MPEG::File *>(baseFile)) {
            openedExpectedType = true;
            if (format == TLTagFileFormatMPEGID3) {
                const bool hasNonEmptyID3v2 = file->hasID3v2Tag() && file->ID3v2Tag(false) && !file->ID3v2Tag(false)->isEmpty();
                const bool hasNonEmptyAPE = file->hasAPETag() && file->APETag(false) && !file->APETag(false)->isEmpty();
                // Precedence for MPEG containers: ID3v2 > APEv2 > ID3v1.
                // Read only the single authoritative tag so secondary tags
                // cannot overwrite canonical ID3v2 values or leak absent fields
                // while remaining preserved on disk.
                TagLib::Tag *authoritativeTag = hasNonEmptyID3v2
                    ? static_cast<TagLib::Tag *>(file->ID3v2Tag(false))
                    : (hasNonEmptyAPE
                       ? static_cast<TagLib::Tag *>(file->APETag(false))
                       : static_cast<TagLib::Tag *>(file->ID3v1Tag(false)));
                if (wantsBasic) ApplyBasicTagMetadata(authoritativeTag, basic);
                commonUsesBaseFile = true;
                if (wantsBasic || wantsPropertyMap) {
                    commonProperties = VisibleMetadataProperties(file);
                }
                if (wantsBasic) ApplyGenericPropertyMapMetadata(commonProperties, basic);
                ApplyAudioPropertiesMetadata(file->audioProperties(), basic);
                if (wantsPropertyMap) AppendRawPropertyEntries(propertiesOut, commonProperties);
                basic.codec = [extension isEqualToString:@"mp2"] ? @"MP2" : @"MP3";
                if (wantsBasic) {
                    if (hasNonEmptyID3v2) {
                        ExtractID3v2Metadata(file->ID3v2Tag(false), basic);
                    } else if (hasNonEmptyAPE) {
                        ExtractAPEMetadata(file->APETag(false), basic);
                    } else if (file->hasID3v1Tag()) {
                        ApplyBasicTagMetadata(file->ID3v1Tag(false), basic);
                    }
                }
                if (wantsRawFrames && file->hasID3v2Tag()) AppendUnifiedRawID3v2Frames(file->ID3v2Tag(false), rawFramesOut);
                if (wantsStructured && file->hasID3v2Tag()) {
                    AppendStructuredID3v2(file->ID3v2Tag(false), structuredFramesOut, artworkOut, lyricsOut, commentsOut);
                }
            } else {
                applyCommon(file);
                basic.codec = @"AAC";
                if (file->hasID3v2Tag()) {
                    // Raw AAC carries ID3v2 metadata through TagLib's MPEG parser.
                    if (wantsBasic) ExtractID3v2Metadata(file->ID3v2Tag(false), basic);
                    if (wantsStructured) {
                        AppendStructuredID3v2(file->ID3v2Tag(false), structuredFramesOut, artworkOut, lyricsOut, commentsOut);
                    }
                }
            }
        }
    } else if (format == TLTagFileFormatMP4) {
        if (auto *file = dynamic_cast<TagLib::MP4::File *>(baseFile)) {
            openedExpectedType = true;
            applyCommon(file);
            basic.codec = [extension isEqualToString:@"mp4"] ? @"MP4" : @"AAC";
            if (auto *properties = dynamic_cast<TagLib::MP4::Properties *>(file->audioProperties())) {
                switch (properties->codec()) {
                    case TagLib::MP4::Properties::AAC: basic.codec = @"AAC"; break;
                    case TagLib::MP4::Properties::ALAC: basic.codec = @"ALAC"; break;
                    case TagLib::MP4::Properties::Unknown: break;
                }
                if (properties->bitsPerSample() > 0) {
                    basic.bitDepth = properties->bitsPerSample();
                }
            }
            if (file->tag()) {
                if (wantsBasic) ExtractMP4Metadata(file->tag(), basic);
                if (wantsStructured) AppendStructuredMP4(file->tag(), mp4AtomsOut, artworkOut);
            }
        }
    } else if (format == TLTagFileFormatFLAC) {
        if (auto *file = dynamic_cast<TagLib::FLAC::File *>(baseFile)) {
            openedExpectedType = true;
            applyCommon(file);
            basic.codec = @"FLAC";
            if (wantsBasic && file->xiphComment()) ExtractXiphCommentMetadata(file->xiphComment(), basic);
            if (file->audioProperties()) basic.bitDepth = file->audioProperties()->bitsPerSample();
            if (wantsBasic) ExtractFLACPicture(file, basic);
            if (wantsStructured) AppendStructuredComplexPictures(file, @"flac", artworkOut);
        }
    } else if (format == TLTagFileFormatOggVorbis) {
        TagLib::Ogg::Vorbis::File detectedFile(filePath);
        if (detectedFile.isValid()) {
            auto *file = &detectedFile;
            openedExpectedType = true;
            applyCommon(file);
            basic.codec = @"Vorbis";
            if (file->tag()) {
                if (wantsBasic) ExtractXiphCommentMetadata(file->tag(), basic);
                if (wantsBasic) ExtractArtworkFromComplexProperties(file->tag(), basic);
                if (wantsStructured) AppendStructuredComplexPictures(file->tag(), @"xiph", artworkOut);
            }
        }
    } else if (format == TLTagFileFormatOggOpus) {
        TagLib::Ogg::Opus::File detectedFile(filePath);
        if (detectedFile.isValid()) {
            auto *file = &detectedFile;
            openedExpectedType = true;
            applyCommon(file);
            basic.codec = @"Opus";
            if (file->tag()) {
                if (wantsBasic) ExtractXiphCommentMetadata(file->tag(), basic);
                if (wantsBasic) ExtractArtworkFromComplexProperties(file->tag(), basic);
                if (wantsStructured) AppendStructuredComplexPictures(file->tag(), @"xiph", artworkOut);
            }
        }
    } else if (format == TLTagFileFormatOggFlac) {
        TagLib::Ogg::FLAC::File detectedFile(filePath);
        if (detectedFile.isValid()) {
            auto *file = &detectedFile;
            openedExpectedType = true;
            applyCommon(file);
            basic.codec = @"OGG FLAC";
            if (file->audioProperties()) basic.bitDepth = file->audioProperties()->bitsPerSample();
            if (file->tag()) {
                if (wantsBasic) ExtractXiphCommentMetadata(file->tag(), basic);
                if (wantsBasic) ExtractArtworkFromComplexProperties(file->tag(), basic);
                if (wantsStructured) AppendStructuredComplexPictures(file->tag(), @"xiph", artworkOut);
            }
        }
    } else if (format == TLTagFileFormatOggSpeex) {
        TagLib::Ogg::Speex::File detectedFile(filePath);
        if (detectedFile.isValid()) {
            auto *file = &detectedFile;
            openedExpectedType = true;
            applyCommon(file);
            basic.codec = @"Speex";
            if (file->tag()) {
                if (wantsBasic) ExtractXiphCommentMetadata(file->tag(), basic);
                if (wantsBasic) ExtractArtworkFromComplexProperties(file->tag(), basic);
                if (wantsStructured) AppendStructuredComplexPictures(file->tag(), @"xiph", artworkOut);
            }
        }
    } else if (format == TLTagFileFormatAPE) {
        if (auto *file = dynamic_cast<TagLib::APE::File *>(baseFile)) {
            openedExpectedType = true;
            applyCommon(file);
            basic.codec = @"APE";
            if (file->audioProperties()) basic.bitDepth = file->audioProperties()->bitsPerSample();
            if (wantsBasic && file->APETag()) ExtractAPEMetadata(file->APETag(), basic);
            if (wantsStructured) AppendStructuredAPEPictures(file->APETag(), artworkOut);
        }
    } else if (format == TLTagFileFormatWavPack) {
        if (auto *file = dynamic_cast<TagLib::WavPack::File *>(baseFile)) {
            openedExpectedType = true;
            applyCommon(file);
            basic.codec = @"WavPack";
            if (file->audioProperties()) basic.bitDepth = file->audioProperties()->bitsPerSample();
            if (wantsBasic && file->APETag()) ExtractAPEMetadata(file->APETag(), basic);
            if (wantsStructured) AppendStructuredAPEPictures(file->APETag(), artworkOut);
        }
    } else if (format == TLTagFileFormatMPC) {
        if (auto *file = dynamic_cast<TagLib::MPC::File *>(baseFile)) {
            openedExpectedType = true;
            applyCommon(file);
            basic.codec = @"Musepack";
            if (wantsBasic && file->APETag()) ExtractAPEMetadata(file->APETag(), basic);
            if (wantsStructured) AppendStructuredAPEPictures(file->APETag(), artworkOut);
        }
    } else if (format == TLTagFileFormatWAV) {
        if (auto *file = dynamic_cast<TagLib::RIFF::WAV::File *>(baseFile)) {
            openedExpectedType = true;
            applyCommon(file);
            basic.codec = @"WAV";
            if (wantsBasic && file->hasID3v2Tag()) ExtractID3v2Metadata(file->ID3v2Tag(), basic);
            if (file->audioProperties()) basic.bitDepth = file->audioProperties()->bitsPerSample();
            if (wantsRawFrames && file->hasID3v2Tag()) AppendUnifiedRawID3v2Frames(file->ID3v2Tag(), rawFramesOut);
            if (wantsStructured) {
                if (file->hasID3v2Tag()) {
                    AppendStructuredID3v2(file->ID3v2Tag(), structuredFramesOut, artworkOut, lyricsOut, commentsOut);
                }
                [warningsOut addObject:@"WAV structured properties update existing RIFF INFO or ID3v2 owners; native frames use ID3v2."];
            }
        }
    } else if (format == TLTagFileFormatAIFF) {
        if (auto *file = dynamic_cast<TagLib::RIFF::AIFF::File *>(baseFile)) {
            openedExpectedType = true;
            applyCommon(file);
            basic.codec = @"AIFF";
            if (wantsBasic && file->tag()) ExtractID3v2Metadata(file->tag(), basic);
            if (file->audioProperties()) basic.bitDepth = file->audioProperties()->bitsPerSample();
            if (wantsRawFrames) AppendUnifiedRawID3v2Frames(file->tag(), rawFramesOut);
            if (wantsStructured) {
                AppendStructuredID3v2(file->tag(), structuredFramesOut, artworkOut, lyricsOut, commentsOut);
                [warningsOut addObject:@"AIFF structured writes use ID3v2."];
            }
        }
    } else if (format == TLTagFileFormatTTA) {
        if (auto *file = dynamic_cast<TagLib::TrueAudio::File *>(baseFile)) {
            openedExpectedType = true;
            const bool hasNonEmptyID3v2 = file->hasID3v2Tag() && file->ID3v2Tag(false) && !file->ID3v2Tag(false)->isEmpty();
            // Precedence for TrueAudio containers: ID3v2 > ID3v1.
            // Read only the single authoritative tag so a secondary ID3v1 tag
            // cannot leak absent fields or resurrect deleted values while
            // remaining preserved on disk.
            TagLib::Tag *authoritativeTag = hasNonEmptyID3v2
                ? static_cast<TagLib::Tag *>(file->ID3v2Tag(false))
                : static_cast<TagLib::Tag *>(file->ID3v1Tag(false));
            if (wantsBasic) ApplyBasicTagMetadata(authoritativeTag, basic);
            commonUsesBaseFile = true;
            if (wantsBasic || wantsPropertyMap) {
                commonProperties = VisibleMetadataProperties(file);
            }
            if (wantsBasic) ApplyGenericPropertyMapMetadata(commonProperties, basic);
            ApplyAudioPropertiesMetadata(file->audioProperties(), basic);
            if (wantsPropertyMap) AppendRawPropertyEntries(propertiesOut, commonProperties);
            basic.codec = @"TrueAudio";
            if (wantsBasic && hasNonEmptyID3v2) ExtractID3v2Metadata(file->ID3v2Tag(false), basic);
            if (file->audioProperties()) basic.bitDepth = file->audioProperties()->bitsPerSample();
            if (wantsRawFrames) AppendUnifiedRawID3v2Frames(file->ID3v2Tag(false), rawFramesOut);
            if (wantsStructured) AppendStructuredID3v2(file->ID3v2Tag(false), structuredFramesOut, artworkOut, lyricsOut, commentsOut);
        }
    } else if (format == TLTagFileFormatASF) {
        if (auto *file = dynamic_cast<TagLib::ASF::File *>(baseFile)) {
            openedExpectedType = true;
            applyCommon(file);
            basic.codec = @"WMA";
            if (file->audioProperties()) basic.bitDepth = file->audioProperties()->bitsPerSample();
            if (file->tag()) {
                if (wantsBasic) ExtractASFPicture(file->tag(), basic);
                if (wantsBasic) ExtractASFCustomAttributes(file->tag(), basic);
                if (wantsBasic) {
                    auto nativeText = [&](const char *key) -> NSString * {
                        TagLib::StringList values;
                        for (const auto &attribute : file->tag()->attributeListMap()[key]) {
                            if (attribute.type() == TagLib::ASF::Attribute::UnicodeType) values.append(attribute.toString());
                        }
                        return values.isEmpty() ? nil : TagStringToNSString(values.toString(", "));
                    };
                    basic.year = nativeText("WM/Year");
                    basic.standaloneDate = nativeText("DATE");
                    basic.originalReleaseDate = nativeText("WM/OriginalReleaseYear");
                }
                if (wantsBasic) ExtractArtworkFromComplexProperties(file->tag(), basic);
                if (wantsStructured) AppendStructuredASF(file->tag(), asfAttributesOut, artworkOut);
            }
        }
    } else if (format == TLTagFileFormatDSF) {
        if (auto *file = dynamic_cast<TagLib::DSF::File *>(baseFile)) {
            openedExpectedType = true;
            applyCommon(file);
            basic.codec = @"DSF";
            if (auto *tag = dynamic_cast<TagLib::ID3v2::Tag *>(file->tag())) {
                if (wantsBasic) ExtractID3v2Metadata(tag, basic);
                if (wantsStructured) AppendStructuredID3v2(tag, structuredFramesOut, artworkOut, lyricsOut, commentsOut);
            }
        }
    } else if (format == TLTagFileFormatDSDIFF) {
        if (auto *file = dynamic_cast<TagLib::DSDIFF::File *>(baseFile)) {
            openedExpectedType = true;
            applyCommon(file);
            basic.codec = @"DSDIFF";
            if (file->hasID3v2Tag()) {
                if (wantsBasic) ExtractID3v2Metadata(file->ID3v2Tag(), basic);
                if (wantsStructured) AppendStructuredID3v2(file->ID3v2Tag(), structuredFramesOut, artworkOut, lyricsOut, commentsOut);
            }
        }
    } else if (format == TLTagFileFormatShorten) {
        if (auto *file = dynamic_cast<TagLib::Shorten::File *>(baseFile)) {
            openedExpectedType = true;
            applyCommon(file);
            basic.codec = @"Shorten";
            if (wantsStructured) [warningsOut addObject:@"Structured container metadata is not available for Shorten; PropertyMap entries are returned when possible."];
        }
    } else if (format == TLTagFileFormatMOD) {
        if (auto *file = dynamic_cast<TagLib::Mod::File *>(baseFile)) {
            openedExpectedType = true; applyCommon(file); basic.codec = @"MOD";
        }
    } else if (format == TLTagFileFormatS3M) {
        if (auto *file = dynamic_cast<TagLib::S3M::File *>(baseFile)) {
            openedExpectedType = true; applyCommon(file); basic.codec = @"S3M";
        }
    } else if (format == TLTagFileFormatIT) {
        if (auto *file = dynamic_cast<TagLib::IT::File *>(baseFile)) {
            openedExpectedType = true; applyCommon(file); basic.codec = @"IT";
        }
    } else if (format == TLTagFileFormatXM) {
        if (auto *file = dynamic_cast<TagLib::XM::File *>(baseFile)) {
            openedExpectedType = true; applyCommon(file); basic.codec = @"XM";
        }
    }

    if (wantsBasic && (NativeXiphComment(baseFile) || NativeAPETag(baseFile))) {
        // Tag::year() may derive a four-digit year from native DATE. The
        // low-level model must expose the independent native owners instead.
        // Reuse only evidence from this exact open file. Explicitly selected
        // Ogg parsers may differ from FileRef; retain their existing fallback.
        const auto nativeDates = commonUsesBaseFile ? commonProperties : VisibleMetadataProperties(baseFile);
        basic.year = FirstStringFromProperty(nativeDates, { "YEAR" }, true);
        basic.standaloneDate = FirstStringFromProperty(nativeDates, { "DATE" }, true);
    }

    const bool isTrackerFormat = IsTrackerModuleFormat(format);
    const bool hasFormatCredibleProperties = isTrackerFormat
        ? basic.channels > 0
        : HasCredibleAudioProperties(basic);
    if (!openedExpectedType || !hasFormatCredibleProperties) {
        if (error) *error = UnifiedExtractionError(9204, @"The extension-selected parser did not produce credible audio properties");
        return nil;
    }

    if (isTrackerFormat) {
        if (wantsStructured) [warningsOut addObject:@"Tracker fields vary by module format; only PropertyMap entries exposed by TagLib are returned."];
    }

    auto *primaryID3 = PrimaryID3v2Tag(baseFile);
    if (primaryID3 && primaryID3->header()->majorVersion() == 3 && (wantsBasic || wantsRawFrames || wantsStructured)) {
        NSArray *dates = LiteralV23DateFrames(fileURL, error);
        if (!dates) return nil;
        NSSet *owners = [NSSet setWithArray:@[@"TYER", @"TDAT", @"TORY", @"TDRC", @"TDRL", @"TDOR"]];
        for (NSMutableArray *frames in @[rawFramesOut, structuredFramesOut]) {
            for (NSUInteger index = frames.count; index > 0; --index) {
                NSDictionary *frame = frames[index - 1];
                if ([owners containsObject:frame[@"id"]]) [frames removeObjectAtIndex:index - 1];
            }
        }
        if (wantsRawFrames) [rawFramesOut addObjectsFromArray:dates];
        if (wantsStructured) [structuredFramesOut addObjectsFromArray:dates];
        if (wantsBasic) {
            auto value = [&](NSString *identifier) -> NSString * {
                for (NSDictionary *frame in dates) if ([frame[@"id"] isEqual:identifier]) return (NSString *)frame[@"value"];
                return nil;
            };
            basic.year = value(@"TYER") ?: value(@"TDRC");
            basic.standaloneDate = value(@"TDAT") ?: basic.standaloneDate;
            basic.originalReleaseDate = value(@"TORY") ?: value(@"TDOR");
        }
    }
    if (wantsBasic && (!primaryID3 || !basic.year.length)) {
        if (auto *wav = dynamic_cast<TagLib::RIFF::WAV::File *>(baseFile); wav && wav->hasInfoTag()) {
            basic.year = TagStringToNSString(wav->InfoTag()->fieldText("ICRD"));
        }
    }
    NSDictionary<NSString *, NSObject *> *raw = @{
        @"properties": propertiesOut,
        @"id3v2Frames": rawFramesOut,
    };
    NSMutableDictionary<NSString *, NSObject *> *result = [NSMutableDictionary dictionary];
    if (wantsBasic) result[@"basic"] = basic;
    if (wantsRaw || explicitlyWantsPropertyMap || explicitlyWantsRawFrames) result[@"raw"] = raw;
    if (wantsStructured) {
        NSDictionary<NSString *, NSObject *> *structured = @{
            @"properties": propertiesOut,
            @"id3v2Frames": structuredFramesOut,
            @"id3v2MajorVersion": primaryID3 && primaryID3->header() ? @(primaryID3->header()->majorVersion()) : @0,
            @"mp4Atoms": mp4AtomsOut,
            @"asfAttributes": asfAttributesOut,
            @"artwork": artworkOut,
            @"lyrics": lyricsOut,
            @"comments": commentsOut,
            @"warnings": warningsOut,
        };
        result[@"structured"] = structured;
    }
    return result;
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"Unified metadata extraction", nil)
}
