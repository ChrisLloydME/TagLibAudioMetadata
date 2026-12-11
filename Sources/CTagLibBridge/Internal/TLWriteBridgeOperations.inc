+ (BOOL)writeMetadata:(TagLibAudioMetadata *)metadata
                toURL:(NSURL *)fileURL
                error:(NSError **)error
{
    try {
    if (metadata.artworkData.length > std::numeric_limits<unsigned int>::max()) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:244
                                     userInfo:@{ NSLocalizedDescriptionKey : @"Artwork data exceeds TagLib's supported buffer length" }];
        }
        return NO;
    }
    if (!ValidateWritableMetadataStrings(metadata, error) || !ValidateBasicMetadataNumbers(metadata, error)) {
        return NO;
    }
    if (fileURL.isFileURL && DetectTagFileFormat(fileURL) == TLTagFileFormatMP4 &&
        (metadata.movementNumber > std::numeric_limits<short>::max() || metadata.movementCount > std::numeric_limits<short>::max())) {
        if (error) *error = [NSError errorWithDomain:@"TagLibMetadataExtractor" code:9260
            userInfo:@{NSLocalizedDescriptionKey: @"MP4 movement integers must be between 0 and 32767"}];
        return NO;
    }
    if (fileURL.isFileURL) {
        const auto format = DetectTagFileFormat(fileURL);
        if (format == TLTagFileFormatMP4) {
            if (metadata.bpm > 32767) return SetNumericValidationError(error, @"MP4 BPM exceeds its signed 16-bit representation");
            for (NSArray<NSString *> *item in @[
                @[@"plID", metadata.itunesAlbumId ?: @""], @[@"atID", metadata.itunesArtistId ?: @""],
                @[@"cnID", metadata.itunesCatalogId ?: @""], @[@"geID", metadata.itunesGenreId ?: @""],
            ]) {
                NSString *text = TrimmedStringOrNil(item[1]);
                const auto maximum = MP4UnsignedDecimalItemMaximumForKey(item[0]);
                unsigned long long parsed = 0;
                if (text && !ParseUnsignedDecimalString(text, maximum, parsed)) {
                    return SetNumericValidationError(error, [NSString stringWithFormat:
                        @"MP4 store identifier %@ must be an unsigned decimal value between 0 and %llu", item[0], maximum]);
                }
            }
            NSString *media = TrimmedStringOrNil(metadata.itunesMediaType);
            unsigned long long code = 0;
            if (media && !ParseUnsignedDecimalString(media, 255, code))
                return SetNumericValidationError(error, @"MP4 media kind exceeds its byte representation");
        }
        if (!ValidateNativeNumberPair(metadata.trackNumber, metadata.totalTracks, format, error) ||
            !ValidateNativeNumberPair(metadata.discNumber, metadata.totalDiscs, format, error)) return NO;
    }
    if (TagLibAtomicMutationDepth == 0) {
        if (fileURL.isFileURL && IsRegularFileAtURL(fileURL)) {
            TAGLIB_BRIDGE_SERIAL_GUARD();
            TagLib::FileRef file(fileURL.path.fileSystemRepresentation, false);
            if (auto *tag = PrimaryID3v2Tag(file.file());
                tag && !RejectID3v22Write(tag->header()->majorVersion(), error)) return NO;
        }
        return PerformAtomicTagLibMutation(fileURL, error, @"Metadata write", ^BOOL(NSURL *temporaryURL, NSError **mutationError) {
            return [self writeMetadata:metadata toURL:temporaryURL error:mutationError];
        });
    }
    if (!fileURL || ![fileURL isFileURL]) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:10
                                     userInfo:@{ NSLocalizedDescriptionKey : @"Invalid file URL" }];
        }
        return NO;
    }

    NSString *ext = fileURL.pathExtension.lowercaseString;
    TLTagFileFormat format = DetectTagFileFormat(fileURL);
    TLMetadataContainerMask containers = ContainerMaskForFormat(format);
    bool isMPEG = format == TLTagFileFormatMPEGID3 || format == TLTagFileFormatMPEGAAC;
    bool isMP4Like = format == TLTagFileFormatMP4;

    if (!IsWritableTagFileFormat(format) || containers == TLMetadataContainerNone) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:11
                                     userInfo:@{ NSLocalizedDescriptionKey : @"This audio format does not support metadata writes." }];
        }
        TLog(@"Write skipped for '%@' (extension '%@' not supported for writing)", fileURL.lastPathComponent, ext);
        return NO;
    }

    NSDictionary *evidence = [self metadataProjectionsForURL:fileURL options:TagLibMetadataExtractionOptionStructured error:error];
    if (!evidence) return NO;
    NSDictionary *structured = (NSDictionary *)evidence[@"structured"];
    const NSInteger version = [(NSNumber *)structured[@"id3v2MajorVersion"] integerValue];
    if (!RejectID3v22Write(version, error)) return NO;
    if (version == 3) {
        if (error) *error = [NSError errorWithDomain:@"TagLibMetadataExtractor" code:9261
            userInfo:@{NSLocalizedDescriptionKey: @"ID3v2.3 Basic bridge replacement is unsupported; use typed field deltas"}];
        return NO;
    }
    // Log the incoming values so we can verify the bridge from Swift is correct
    TLog(@"[WRITE-IN] '%@' title=%@ artist=%@ album=%@ composer=%@ genre=%@ comment=%@ albumArtist=%@ year=%@ track=%ld/%ld disc=%ld/%ld",
         fileURL.lastPathComponent,
         metadata.title ?: @"<nil>",
         metadata.artist ?: @"<nil>",
         metadata.album ?: @"<nil>",
         metadata.composer ?: @"<nil>",
         metadata.genre ?: @"<nil>",
         metadata.comment ?: @"<nil>",
         metadata.albumArtist ?: @"<nil>",
         metadata.year ?: @"<nil>",
         (long)metadata.trackNumber,
         (long)metadata.totalTracks,
         (long)metadata.discNumber,
         (long)metadata.totalDiscs);

    TAGLIB_BRIDGE_SERIAL_GUARD();
    const char *filePath = fileURL.path.UTF8String;
    if (isMPEG) {
        TagLib::MPEG::File mpegFile(filePath);

        if (!mpegFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:12
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open file for writing metadata" }];
            }
            TLog(@"Failed to open '%@' for writing", fileURL.lastPathComponent);
            return NO;
        }


        {
            // Write basic and extended fields directly to ID3v2 so secondary
            // APEv2/ID3v1 tags are never modified in memory and APE/ID3v1-only
            // files still receive basic fields on the newly created ID3v2 tag.
            TagLib::ID3v2::Tag *id3v2Tag = mpegFile.ID3v2Tag(true); // create if missing
            if (!id3v2Tag) {
                if (error) {
                    *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                                 code:13
                                             userInfo:@{ NSLocalizedDescriptionKey : @"No tag found to write metadata into" }];
                }
                TLog(@"No tag object available for '%@'", fileURL.lastPathComponent);
                return NO;
            }

            // --- Basic fields via ID3v2 ---
            // nil/empty means clear; callers that need preservation should read-modify-write.
            id3v2Tag->setTitle(NSStringToTagString(metadata.title));
            id3v2Tag->setArtist(NSStringToTagString(metadata.artist));
            id3v2Tag->setAlbum(NSStringToTagString(metadata.album));
            id3v2Tag->setGenre(NSStringToTagString(metadata.genre));
            id3v2Tag->setComment(NSStringToTagString(metadata.comment));

            if (metadata.trackNumber > 0) {
                id3v2Tag->setTrack((unsigned int)metadata.trackNumber);
            } else {
                id3v2Tag->setTrack(0);
            }

            // --- ID3v2-specific extended fields ---
            if (id3v2Tag) {
                ApplyWritableTextMappingsToID3v2Tag(id3v2Tag, metadata);
                SetID3v2LyricsFrame(id3v2Tag, metadata.lyrics);
                // YEAR is exact text in the version-appropriate frame; DATE is
                // the independent TDAT / TXXX(DATE) identity.
                SetVersionedID3v2TextFrames(
                    id3v2Tag,
                    metadata.year,
                    @"TYER",
                    @"TDRC"
                );
                SetVersionedID3v2TextFrames(
                    id3v2Tag,
                    metadata.standaloneDate,
                    @"TDAT",
                    nil,
                    @"DATE"
                );

                NSString *trackString = BuildNumberTextPreservingFormatting(
                    metadata.trackNumberText,
                    metadata.trackNumber,
                    metadata.totalTracks
                );
                SetID3v2TextFrame(id3v2Tag, "TRCK", trackString);
                RemoveID3v2UserTextFrames(id3v2Tag, @[ @"TRACKTOTAL", @"TOTALTRACKS" ]);

                NSString *discString = BuildNumberTextPreservingFormatting(
                    metadata.discNumberText,
                    metadata.discNumber,
                    metadata.totalDiscs
                );
                SetID3v2TextFrame(id3v2Tag, "TPOS", discString);
                RemoveID3v2UserTextFrames(id3v2Tag, @[ @"DISCTOTAL", @"TOTALDISCS" ]);

                // ID3v2.4 carries the complete date in TDRC; writing legacy TYER
                // as well produces duplicate year/date representations.

                // Explicit advisory (absent = unspecified, 1 = explicit, 2 = clean).
                if (!(metadata.explicitAdvisory == TagLibExplicitAdvisoryUnspecified &&
                      TrimmedStringOrNil(metadata.explicitAdvisoryRawValue))) {
                    ApplyCanonicalID3v2Advisory(id3v2Tag, metadata.explicitAdvisory);
                }
                ApplyCustomFieldsToID3v2Tag(id3v2Tag, metadata.customFields);
                RemoveID3v2UserTextFrames(id3v2Tag, @[ @"CONTENTGROUP", @"GROUPING" ]);

                if (!ApplyPictureComplexProperties(id3v2Tag,
                                                   metadata,
                                                   error,
                                                   68,
                                                   @"Unable to clear artwork from the ID3v2 tag",
                                                   69,
                                                   @"Unable to write artwork into the ID3v2 tag",
                                                   [NSString stringWithFormat:@"MPEG '%@'", fileURL.lastPathComponent])) {
                    return NO;
                }
            }

            // --- Save ---
            // Save the ID3v2 surface only. A default MPEG save also rewrites
            // ID3v1 with joined single-value projections, which can inject a
            // lossy duplicate of multi-value ID3v2 fields.
            if (!SaveMetadataPreservingOtherTagSurfaces(&mpegFile)) {
                if (error) {
                    *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                                 code:14
                                             userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to file" }];
                }
                TLog(@"TagLib save() failed for '%@'", fileURL.lastPathComponent);
                return NO;
            }
        }
    } else if (isMP4Like) {
        PreservingMP4ItemFactory mp4ItemFactory;
        TagLib::MP4::File mp4File(filePath, true, TagLib::AudioProperties::Fast, &mp4ItemFactory);

        if (!mp4File.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:15
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open MP4/M4A file for writing metadata" }];
            }
            TLog(@"Failed to open MP4 '%@' for writing", fileURL.lastPathComponent);
            return NO;
        }

        TagLib::MP4::Tag *tag = mp4File.tag();
        if (!tag) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:16
                                         userInfo:@{ NSLocalizedDescriptionKey : @"No MP4 tag found to write metadata into" }];
            }
            TLog(@"No MP4 tag object available for '%@'", fileURL.lastPathComponent);
            return NO;
        }

        const TagLib::MP4::Item::IntPair originalTrackPair = tag->itemMap().contains("trkn")
            ? MP4UnsignedPair(tag->itemMap()["trkn"])
            : TagLib::MP4::Item::IntPair(0, 0);
        const TagLib::MP4::Item::IntPair originalDiscPair = tag->itemMap().contains("disk")
            ? MP4UnsignedPair(tag->itemMap()["disk"])
            : TagLib::MP4::Item::IntPair(0, 0);
        const bool trackPairChanged = originalTrackPair.first != metadata.trackNumber ||
            originalTrackPair.second != metadata.totalTracks;
        const bool discPairChanged = originalDiscPair.first != metadata.discNumber ||
            originalDiscPair.second != metadata.totalDiscs;
        RemoveRecognizedMP4NumberPairFreeformItems(tag, trackPairChanged, discPairChanged);

        // Basic fields: nil/empty means clear; callers that need preservation should read-modify-write.
        tag->setTitle(NSStringToTagString(metadata.title));
        tag->setArtist(NSStringToTagString(metadata.artist));
        tag->setAlbum(NSStringToTagString(metadata.album));
        tag->setGenre(NSStringToTagString(metadata.genre));
        tag->setComment(NSStringToTagString(metadata.comment));

        // YEAR is stored as complete text in ©day. Never truncate it to a
        // four-character year or derive it from another date field.
        SetMP4TextItem(tag, "\xA9" "day", metadata.year);

        if (metadata.trackNumber > 0) {
            tag->setTrack((unsigned int)metadata.trackNumber);
        } else {
            tag->setTrack(0);
        }

        // Extended MP4 items. The schema table above owns the atom/freeform
        // names so new formats and editor UIs can share the same mapping vocabulary.
        ApplyWritableTextMappingsToMP4Tag(tag, metadata);
        SetMP4TextItem(tag, "\xA9" "lyr", metadata.lyrics);
        SetMP4TextItem(tag, "----:com.apple.iTunes:DATE", metadata.standaloneDate);
        SetMP4TextItem(tag, "----:com.apple.iTunes:RELEASEDATE", metadata.releaseDate);
        SetMP4TextItem(tag, "----:com.apple.iTunes:ORIGINALDATE", metadata.originalReleaseDate);
        RemoveMP4OwnedAliases(tag, @[@"ITUNESALBUMID", @"ITUNESARTISTID", @"ITUNESCATALOGID", @"ITUNESGENREID", @"ITUNESMEDIATYPE", @"ITUNESPURCHASEDATE"]);
        SetMP4UnsignedDecimalItem(tag, @"plID", metadata.itunesAlbumId);
        SetMP4UnsignedDecimalItem(tag, @"atID", metadata.itunesArtistId);
        SetMP4UnsignedDecimalItem(tag, @"cnID", metadata.itunesCatalogId);
        SetMP4UnsignedDecimalItem(tag, @"geID", metadata.itunesGenreId);
        SetMP4UnsignedDecimalItem(tag, @"stik", metadata.itunesMediaType);
        SetMP4TextItem(tag, "purd", metadata.itunesPurchaseDate);

        SetMP4IntPairItem(tag, "trkn", metadata.trackNumber, metadata.totalTracks);
        SetMP4IntPairItem(tag, "disk", metadata.discNumber, metadata.totalDiscs);
        if (metadata.bpm > 0) {
            tag->setItem("tmpo", TagLib::MP4::Item((int)metadata.bpm));
        } else {
            tag->removeItem("tmpo");
        }
        if (metadata.compilation) {
            tag->setItem("cpil", TagLib::MP4::Item(true));
        } else {
            tag->removeItem("cpil");
        }

        ApplyCustomFieldsToMP4Tag(tag, metadata.customFields);
        // Keep Basic writes canonical, but never recode an unknown historic
        // code during an unrelated save.
        if (metadata.explicitAdvisory == TagLibExplicitAdvisoryUnspecified &&
            TrimmedStringOrNil(metadata.explicitAdvisoryRawValue)) {
            unsigned long long rawAdvisory = 0;
            if (ParseUnsignedDecimalString(metadata.explicitAdvisoryRawValue,
                                           std::numeric_limits<unsigned int>::max(),
                                           rawAdvisory)) {
                tag->setItem("rtng", TagLib::MP4::Item((unsigned int)rawAdvisory));
            }
        } else {
            ApplyCanonicalMP4Advisory(tag, metadata.explicitAdvisory);
        }

        if (!ApplyPictureComplexProperties(tag,
                                           metadata,
                                           error,
                                           70,
                                           @"Unable to clear artwork from the MP4 tag",
                                           71,
                                           @"Unable to write artwork into the MP4 tag",
                                           [NSString stringWithFormat:@"MP4 '%@'", fileURL.lastPathComponent])) {
            return NO;
        }

        std::vector<TagLib::String> targetedKeys = {
            TagLib::String("\xA9" "nam", TagLib::String::Latin1),
            TagLib::String("\xA9" "ART", TagLib::String::Latin1),
            TagLib::String("\xA9" "alb", TagLib::String::Latin1),
            TagLib::String("\xA9" "gen", TagLib::String::Latin1),
            TagLib::String("\xA9" "cmt", TagLib::String::Latin1),
            TagLib::String("\xA9" "day", TagLib::String::Latin1),
            TagLib::String("\xA9" "lyr", TagLib::String::Latin1),
            "plID", "atID", "cnID", "geID", "stik", "purd",
            "trkn", "disk", "tmpo", "cpil", "rtng",
        };
        for (const auto &mapping : kWritableTextMappings) {
            if (mapping.mp4Atom) {
                targetedKeys.push_back(TagLib::String(mapping.mp4Atom, TagLib::String::Latin1));
            }
        }
        if (metadata.removeArtwork || metadata.artworkData.length > 0) {
            targetedKeys.push_back("covr");
        }
        if (!mp4ItemFactory.prepareForSave(tag, targetedKeys, error)) return NO;
        if (!mp4File.save()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:17
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to MP4/M4A file" }];
            }
            TLog(@"TagLib save() failed for MP4 '%@'", fileURL.lastPathComponent);
            return NO;
        }
    } else if (format == TLTagFileFormatFLAC) {
        TagLib::FLAC::File flacFile(filePath);

        if (!flacFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:18
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open FLAC file for writing metadata" }];
            }
            TLog(@"Failed to open FLAC '%@' for writing", fileURL.lastPathComponent);
            return NO;
        }

        ApplyGenericPropertyMapToFile(flacFile, metadata);
        if (!ApplyPictureComplexProperties(&flacFile,
                                           metadata,
                                           error,
                                           72,
                                           @"Unable to clear artwork from the FLAC metadata blocks",
                                           73,
                                           @"Unable to write artwork into the FLAC metadata blocks",
                                           [NSString stringWithFormat:@"FLAC '%@'", fileURL.lastPathComponent])) {
            return NO;
        }

        if (!SaveMetadataPreservingOtherTagSurfaces(&flacFile)) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:19
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to FLAC file" }];
            }
            TLog(@"TagLib save() failed for FLAC '%@'", fileURL.lastPathComponent);
            return NO;
        }
    } else if (format == TLTagFileFormatOggVorbis) {
        TagLib::Ogg::Vorbis::File vorbisFile(filePath);

        if (!vorbisFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:118
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open Ogg Vorbis file for writing metadata" }];
            }
            TLog(@"Failed to open Ogg Vorbis '%@' for writing", fileURL.lastPathComponent);
            return NO;
        }

        ApplyGenericPropertyMapToFile(vorbisFile, metadata);
        if (!ApplyPictureComplexProperties(vorbisFile.tag(),
                                           metadata,
                                           error,
                                           120,
                                           @"Unable to clear artwork from the Ogg Vorbis comments",
                                           121,
                                           @"Unable to write artwork into the Ogg Vorbis comments",
                                           [NSString stringWithFormat:@"Ogg Vorbis '%@'", fileURL.lastPathComponent])) {
            return NO;
        }

        if (!vorbisFile.save()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:119
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to Ogg Vorbis file" }];
            }
            TLog(@"TagLib save() failed for Ogg Vorbis '%@'", fileURL.lastPathComponent);
            return NO;
        }
    } else if (format == TLTagFileFormatOggOpus) {
        TagLib::Ogg::Opus::File opusFile(filePath);

        if (!opusFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:122
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open Opus file for writing metadata" }];
            }
            TLog(@"Failed to open Opus '%@' for writing", fileURL.lastPathComponent);
            return NO;
        }

        ApplyGenericPropertyMapToFile(opusFile, metadata);
        if (!ApplyPictureComplexProperties(opusFile.tag(),
                                           metadata,
                                           error,
                                           124,
                                           @"Unable to clear artwork from the Opus comments",
                                           125,
                                           @"Unable to write artwork into the Opus comments",
                                           [NSString stringWithFormat:@"Opus '%@'", fileURL.lastPathComponent])) {
            return NO;
        }

        if (!opusFile.save()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:123
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to Opus file" }];
            }
            TLog(@"TagLib save() failed for Opus '%@'", fileURL.lastPathComponent);
            return NO;
        }
    } else if (format == TLTagFileFormatOggFlac) {
        TagLib::Ogg::FLAC::File oggFlacFile(filePath);

        if (!oggFlacFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:126
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open Ogg FLAC file for writing metadata" }];
            }
            TLog(@"Failed to open Ogg FLAC '%@' for writing", fileURL.lastPathComponent);
            return NO;
        }

        ApplyGenericPropertyMapToFile(oggFlacFile, metadata);
        if (!ApplyPictureComplexProperties(oggFlacFile.tag(),
                                           metadata,
                                           error,
                                           128,
                                           @"Unable to clear artwork from the Ogg FLAC comments",
                                           129,
                                           @"Unable to write artwork into the Ogg FLAC comments",
                                           [NSString stringWithFormat:@"Ogg FLAC '%@'", fileURL.lastPathComponent])) {
            return NO;
        }

        if (!oggFlacFile.save()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:127
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to Ogg FLAC file" }];
            }
            TLog(@"TagLib save() failed for Ogg FLAC '%@'", fileURL.lastPathComponent);
            return NO;
        }
    } else if (format == TLTagFileFormatOggSpeex) {
        TagLib::Ogg::Speex::File speexFile(filePath);

        if (!speexFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:130
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open Speex file for writing metadata" }];
            }
            TLog(@"Failed to open Speex '%@' for writing", fileURL.lastPathComponent);
            return NO;
        }

        ApplyGenericPropertyMapToFile(speexFile, metadata);
        if (!ApplyPictureComplexProperties(speexFile.tag(),
                                           metadata,
                                           error,
                                           132,
                                           @"Unable to clear artwork from the Speex comments",
                                           133,
                                           @"Unable to write artwork into the Speex comments",
                                           [NSString stringWithFormat:@"Speex '%@'", fileURL.lastPathComponent])) {
            return NO;
        }

        if (!speexFile.save()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:131
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to Speex file" }];
            }
            TLog(@"TagLib save() failed for Speex '%@'", fileURL.lastPathComponent);
            return NO;
        }
    } else if (format == TLTagFileFormatAPE) {
        TagLib::APE::File apeFile(filePath);

        if (!apeFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:134
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open APE file for writing metadata" }];
            }
            TLog(@"Failed to open APE '%@' for writing", fileURL.lastPathComponent);
            return NO;
        }

        ApplyGenericPropertyMapToFile(apeFile, metadata);
        if (!ApplyPictureComplexProperties(apeFile.APETag(true),
                                           metadata,
                                           error,
                                           136,
                                           @"Unable to clear artwork from the APE tag",
                                           137,
                                           @"Unable to write artwork into the APE tag",
                                           [NSString stringWithFormat:@"APE '%@'", fileURL.lastPathComponent])) {
            return NO;
        }

        if (!SaveMetadataPreservingOtherTagSurfaces(&apeFile)) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:135
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to APE file" }];
            }
            TLog(@"TagLib save() failed for APE '%@'", fileURL.lastPathComponent);
            return NO;
        }
    } else if (format == TLTagFileFormatWavPack) {
        TagLib::WavPack::File wavPackFile(filePath);

        if (!wavPackFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:138
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open WavPack file for writing metadata" }];
            }
            TLog(@"Failed to open WavPack '%@' for writing", fileURL.lastPathComponent);
            return NO;
        }

        ApplyGenericPropertyMapToFile(wavPackFile, metadata);
        if (!ApplyPictureComplexProperties(wavPackFile.APETag(true),
                                           metadata,
                                           error,
                                           140,
                                           @"Unable to clear artwork from the WavPack tag",
                                           141,
                                           @"Unable to write artwork into the WavPack tag",
                                           [NSString stringWithFormat:@"WavPack '%@'", fileURL.lastPathComponent])) {
            return NO;
        }

        if (!SaveMetadataPreservingOtherTagSurfaces(&wavPackFile)) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:139
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to WavPack file" }];
            }
            TLog(@"TagLib save() failed for WavPack '%@'", fileURL.lastPathComponent);
            return NO;
        }
    } else if (format == TLTagFileFormatMPC) {
        TagLib::MPC::File mpcFile(filePath);

        if (!mpcFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:142
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open Musepack file for writing metadata" }];
            }
            TLog(@"Failed to open Musepack '%@' for writing", fileURL.lastPathComponent);
            return NO;
        }

        ApplyGenericPropertyMapToFile(mpcFile, metadata);
        if (!ApplyPictureComplexProperties(mpcFile.APETag(true),
                                           metadata,
                                           error,
                                           144,
                                           @"Unable to clear artwork from the Musepack tag",
                                           145,
                                           @"Unable to write artwork into the Musepack tag",
                                           [NSString stringWithFormat:@"Musepack '%@'", fileURL.lastPathComponent])) {
            return NO;
        }

        if (!SaveMetadataPreservingOtherTagSurfaces(&mpcFile)) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:143
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to Musepack file" }];
            }
            TLog(@"TagLib save() failed for Musepack '%@'", fileURL.lastPathComponent);
            return NO;
        }
    } else if (format == TLTagFileFormatWAV) {
        TagLib::RIFF::WAV::File wavFile(filePath);

        if (!wavFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:20
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open WAV file for writing metadata" }];
            }
            TLog(@"Failed to open WAV '%@' for writing", fileURL.lastPathComponent);
            return NO;
        }

        TagLib::ID3v2::Tag *wavID3v2Tag = wavFile.ID3v2Tag();
        TagLib::PropertyMap wavExistingID3 = wavID3v2Tag->properties();
        auto wavProperties = BuildGenericPropertyMap(metadata, &wavExistingID3);
        for (const char *key : { "YEAR", "DATE", "RELEASEDATE", "ORIGINALDATE" }) wavProperties.erase(key);
        wavID3v2Tag->setProperties(wavProperties);
        ApplyWritableTextMappingsToID3v2Tag(wavID3v2Tag, metadata);
        RemoveID3v2UserTextFrames(wavID3v2Tag, @[ @"CONTENTGROUP", @"GROUPING" ]);
        SetVersionedID3v2TextFrames(wavID3v2Tag, metadata.year, @"TYER", @"TDRC");
        SetVersionedID3v2TextFrames(wavID3v2Tag, metadata.standaloneDate, @"TDAT", nil, @"DATE");
        SetVersionedID3v2TextFrames(wavID3v2Tag, metadata.originalReleaseDate, @"TORY", @"TDOR");
        SetVersionedID3v2TextFrames(wavID3v2Tag, metadata.releaseDate, @"TDRL", @"TDRL");
        SetNativeID3NumberPair(wavID3v2Tag, "TRCK", BuildNumberTextPreservingFormatting(metadata.trackNumberText, metadata.trackNumber, metadata.totalTracks), @[ @"TRACKTOTAL", @"TOTALTRACKS" ]);
        SetNativeID3NumberPair(wavID3v2Tag, "TPOS", BuildNumberTextPreservingFormatting(metadata.discNumberText, metadata.discNumber, metadata.totalDiscs), @[ @"DISCTOTAL", @"TOTALDISCS" ]);
        SetNativeID3NumberPair(wavID3v2Tag, "MVIN", BuildTRCKString(metadata.movementNumber, metadata.movementCount, 0), @[ @"MOVEMENTNUMBER", @"MOVEMENTCOUNT" ]);
        if (!ApplyPictureComplexProperties(wavID3v2Tag,
                                           metadata,
                                           error,
                                           146,
                                           @"Unable to clear artwork from the WAV ID3v2 tag",
                                           147,
                                           @"Unable to write artwork into the WAV ID3v2 tag",
                                           [NSString stringWithFormat:@"WAV '%@'", fileURL.lastPathComponent])) {
            return NO;
        }

        if (!SaveWAVPreservingID3Version(&wavFile, TagLib::RIFF::WAV::File::ID3v2, TagLib::File::StripNone)) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:21
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to WAV file" }];
            }
            TLog(@"TagLib save() failed for WAV '%@'", fileURL.lastPathComponent);
            return NO;
        }
    } else if (format == TLTagFileFormatAIFF) {
        TagLib::RIFF::AIFF::File aiffFile(filePath);

        if (!aiffFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:22
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open AIFF file for writing metadata" }];
            }
            TLog(@"Failed to open AIFF '%@' for writing", fileURL.lastPathComponent);
            return NO;
        }

        ApplyGenericPropertyMapToFile(aiffFile, metadata);
        if (TagLib::ID3v2::Tag *aiffTag = aiffFile.tag()) {
            ApplyWritableTextMappingsToID3v2Tag(aiffTag, metadata);
            RemoveID3v2UserTextFrames(aiffTag, @[ @"CONTENTGROUP", @"GROUPING" ]);
        }
        if (!ApplyPictureComplexProperties(aiffFile.tag(),
                                           metadata,
                                           error,
                                           148,
                                           @"Unable to clear artwork from the AIFF ID3v2 tag",
                                           149,
                                           @"Unable to write artwork into the AIFF ID3v2 tag",
                                           [NSString stringWithFormat:@"AIFF '%@'", fileURL.lastPathComponent])) {
            return NO;
        }

        if (!SaveAIFFPreservingID3Version(&aiffFile)) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:23
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to AIFF file" }];
            }
            TLog(@"TagLib save() failed for AIFF '%@'", fileURL.lastPathComponent);
            return NO;
        }
    } else if (format == TLTagFileFormatTTA) {
        TagLib::TrueAudio::File ttaFile(filePath);

        if (!ttaFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:150
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open TrueAudio file for writing metadata" }];
            }
            TLog(@"Failed to open TrueAudio '%@' for writing", fileURL.lastPathComponent);
            return NO;
        }

        ApplyGenericPropertyMapToFile(ttaFile, metadata);
        if (TagLib::ID3v2::Tag *ttaTag = ttaFile.ID3v2Tag(true)) {
            ApplyWritableTextMappingsToID3v2Tag(ttaTag, metadata);
            RemoveID3v2UserTextFrames(ttaTag, @[ @"CONTENTGROUP", @"GROUPING" ]);
        }
        if (!ApplyPictureComplexProperties(ttaFile.ID3v2Tag(true),
                                           metadata,
                                           error,
                                           152,
                                           @"Unable to clear artwork from the TrueAudio ID3v2 tag",
                                           153,
                                           @"Unable to write artwork into the TrueAudio ID3v2 tag",
                                           [NSString stringWithFormat:@"TrueAudio '%@'", fileURL.lastPathComponent])) {
            return NO;
        }

        if (!SaveMetadataPreservingOtherTagSurfaces(&ttaFile)) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:151
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to TrueAudio file" }];
            }
            TLog(@"TagLib save() failed for TrueAudio '%@'", fileURL.lastPathComponent);
            return NO;
        }
    } else if (format == TLTagFileFormatASF) {
        {
            TagLib::ASF::File asfFile(filePath);

            if (!asfFile.isValid()) {
                if (error) {
                    *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                                 code:154
                                             userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open ASF/WMA file for writing metadata" }];
                }
                TLog(@"Failed to open ASF/WMA '%@' for writing", fileURL.lastPathComponent);
                return NO;
            }

            const auto originalAttributes = asfFile.tag()->attributeListMap();
            ApplyGenericPropertyMapToFile(asfFile, metadata);
            if (TagLib::ASF::Tag *asfTag = asfFile.tag()) {
                // TagLib's ASF PropertyMap path does not persist arbitrary custom
                // keys or the package's advisory key. Write those as native ASF
                // attributes so Basic writes remain preservation-safe.
                for (NSString *key in metadata.customFields ?: @{}) {
                    NSString *trimmedKey = TrimmedStringOrNil(key);
                    if (!trimmedKey) continue;
                    NSString *value = TrimmedStringOrNil(metadata.customFields[key]);
                    const auto tagKey = NSStringToTagString(trimmedKey);
                    if (value) {
                        const auto existing = originalAttributes.value(tagKey);
                        TagLib::StringList text;
                        for (const auto &attribute : existing) {
                            if (attribute.type() == TagLib::ASF::Attribute::UnicodeType) text.append(attribute.toString());
                        }
                        NSString *projection = TrimmedStringOrNil(TagStringToNSString(text.toString("; ")));
                        if (text.size() > 1 && [projection isEqualToString:value]) {
                            asfTag->setAttribute(tagKey, existing);
                        } else {
                            asfTag->setAttribute(tagKey, TagLib::ASF::Attribute(NSStringToTagString(value)));
                        }
                    } else {
                        asfTag->removeItem(tagKey);
                    }
                }
                const auto attributes = asfTag->attributeListMap();
                for (const auto &entry : attributes) {
                    const auto key = entry.first.upper();
                    if (key == TagLib::String("ITUNESADVISORY") ||
                        key == TagLib::String("ADVISORY") ||
                        key == TagLib::String("EXPLICITCONTENT") ||
                        key == TagLib::String("EXPLICIT")) {
                        asfTag->removeItem(entry.first);
                    }
                }
                NSString *advisory = SerializedExplicitAdvisory(metadata);
                if (advisory) {
                    asfTag->setAttribute(
                        "ITUNESADVISORY",
                        TagLib::ASF::Attribute(NSStringToTagString(advisory))
                    );
                }
            }
            if (!ApplyPictureComplexProperties(asfFile.tag(),
                                               metadata,
                                               error,
                                               156,
                                               @"Unable to clear artwork from the ASF/WMA tag",
                                               157,
                                               @"Unable to write artwork into the ASF/WMA tag",
                                               [NSString stringWithFormat:@"ASF/WMA '%@'", fileURL.lastPathComponent])) {
                return NO;
            }

            if (!asfFile.save()) {
                if (error) {
                    *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                                 code:155
                                             userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to ASF/WMA file" }];
                }
                TLog(@"TagLib save() failed for ASF/WMA '%@'", fileURL.lastPathComponent);
                return NO;
            }
        }

        // The generic PropertyMap replay above can leave existing ASF
        // attributes at their old values. Re-open the staged file and apply
        // the canonical native attributes as a second, independent pass.
        TagLib::ASF::File nativeASF(filePath);
        if (!nativeASF.isValid() || !nativeASF.tag()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:163
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to reopen ASF/WMA file for canonical native metadata" }];
            }
            return NO;
        }
        ApplyASFCanonicalAttributes(nativeASF.tag(), metadata);
        if (!nativeASF.save()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:164
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save canonical ASF/WMA metadata" }];
            }
            return NO;
        }
    } else if (format == TLTagFileFormatDSF) {
        TagLib::DSF::File dsfFile(filePath);

        if (!dsfFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:158
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open DSF file for writing metadata" }];
            }
            TLog(@"Failed to open DSF '%@' for writing", fileURL.lastPathComponent);
            return NO;
        }

        ApplyGenericPropertyMapToFile(dsfFile, metadata);
        if (TagLib::ID3v2::Tag *dsfTag = dsfFile.tag()) {
            ApplyWritableTextMappingsToID3v2Tag(dsfTag, metadata);
            RemoveID3v2UserTextFrames(dsfTag, @[ @"CONTENTGROUP", @"GROUPING" ]);
        }
        if (!ApplyPictureComplexProperties(dsfFile.tag(),
                                           metadata,
                                           error,
                                           160,
                                           @"Unable to clear artwork from the DSF ID3v2 tag",
                                           161,
                                           @"Unable to write artwork into the DSF ID3v2 tag",
                                           [NSString stringWithFormat:@"DSF '%@'", fileURL.lastPathComponent])) {
            return NO;
        }

        if (!SaveMetadataPreservingOtherTagSurfaces(&dsfFile)) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:159
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to DSF file" }];
            }
            TLog(@"TagLib save() failed for DSF '%@'", fileURL.lastPathComponent);
            return NO;
        }
    } else if (format == TLTagFileFormatDSDIFF) {
        TagLib::DSDIFF::File dsdiffFile(filePath);

        if (!dsdiffFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:162
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open DSDIFF file for writing metadata" }];
            }
            TLog(@"Failed to open DSDIFF '%@' for writing", fileURL.lastPathComponent);
            return NO;
        }

        ApplyGenericPropertyMapToFile(dsdiffFile, metadata);
        if (TagLib::ID3v2::Tag *dsdiffTag = dsdiffFile.ID3v2Tag(true)) {
            ApplyWritableTextMappingsToID3v2Tag(dsdiffTag, metadata);
            RemoveID3v2UserTextFrames(dsdiffTag, @[ @"CONTENTGROUP", @"GROUPING" ]);
        }
        if (!ApplyPictureComplexProperties(dsdiffFile.ID3v2Tag(true),
                                           metadata,
                                           error,
                                           164,
                                           @"Unable to clear artwork from the DSDIFF ID3v2 tag",
                                           165,
                                           @"Unable to write artwork into the DSDIFF ID3v2 tag",
                                           [NSString stringWithFormat:@"DSDIFF '%@'", fileURL.lastPathComponent])) {
            return NO;
        }

        if (!SaveMetadataPreservingOtherTagSurfaces(&dsdiffFile)) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:163
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save metadata to DSDIFF file" }];
            }
            TLog(@"TagLib save() failed for DSDIFF '%@'", fileURL.lastPathComponent);
            return NO;
        }
    } else if (format == TLTagFileFormatMOD) {
        return WriteGenericPropertyMapOnlyFile<TagLib::Mod::File>(
            filePath, metadata, error,
            222, @"Unable to open MOD file for writing metadata",
            223, @"TagLib failed to save metadata to MOD file",
            [NSString stringWithFormat:@"MOD '%@'", fileURL.lastPathComponent]
        );
    } else if (format == TLTagFileFormatS3M) {
        return WriteGenericPropertyMapOnlyFile<TagLib::S3M::File>(
            filePath, metadata, error,
            224, @"Unable to open S3M file for writing metadata",
            225, @"TagLib failed to save metadata to S3M file",
            [NSString stringWithFormat:@"S3M '%@'", fileURL.lastPathComponent]
        );
    } else if (format == TLTagFileFormatIT) {
        return WriteGenericPropertyMapOnlyFile<TagLib::IT::File>(
            filePath, metadata, error,
            226, @"Unable to open IT file for writing metadata",
            227, @"TagLib failed to save metadata to IT file",
            [NSString stringWithFormat:@"IT '%@'", fileURL.lastPathComponent]
        );
    } else if (format == TLTagFileFormatXM) {
        return WriteGenericPropertyMapOnlyFile<TagLib::XM::File>(
            filePath, metadata, error,
            228, @"Unable to open XM file for writing metadata",
            229, @"TagLib failed to save metadata to XM file",
            [NSString stringWithFormat:@"XM '%@'", fileURL.lastPathComponent]
        );
    } else {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:11
                                     userInfo:@{ NSLocalizedDescriptionKey : @"This audio format does not support metadata writes." }];
        }
        return NO;
    }



    TLog(@"Successfully wrote metadata to '%@'", fileURL.lastPathComponent);
    return YES;
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"Metadata write", NO)
}

// Saving an empty AIFF or DSF ID3 tag removes its native container.
template <typename FileType>
static BOOL WipeEmbeddedID3v2Tag(FileType &file, NSError **error)
{
    auto *tag = file.isValid() ? file.tag() : nullptr;
    if (!tag) {
        if (error) *error = PropertyMapDeltaError(9281, @"Unable to open the embedded ID3v2 container for metadata wipe");
        return NO;
    }
    while (!tag->frameList().isEmpty()) {
        tag->removeFrame(tag->frameList().front());
    }
    if (file.save()) return YES;
    if (error) *error = PropertyMapDeltaError(9282, @"TagLib could not remove the embedded ID3v2 container");
    return NO;
}

// Wipe (remove) native metadata containers from a file.
+ (BOOL)wipeMetadataFromURL:(NSURL *)fileURL
                      error:(NSError **)error
{
    try {
    if (TagLibAtomicMutationDepth == 0) {
        return PerformAtomicTagLibMutation(fileURL, error, @"Metadata wipe", ^BOOL(NSURL *temporaryURL, NSError **mutationError) {
            return [self wipeMetadataFromURL:temporaryURL error:mutationError];
        });
    }
    if (!fileURL || ![fileURL isFileURL]) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:30
                                     userInfo:@{ NSLocalizedDescriptionKey : @"Invalid file URL" }];
        }
        return NO;
    }

    const char *filePath = fileURL.path.UTF8String;
    if (!filePath) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:31
                                     userInfo:@{ NSLocalizedDescriptionKey : @"Invalid file path" }];
        }
        return NO;
    }

    NSString *ext = fileURL.pathExtension.lowercaseString;
    TLTagFileFormat format = DetectTagFileFormat(fileURL);

    TAGLIB_BRIDGE_SERIAL_GUARD();
    if (format == TLTagFileFormatMPEGID3 || format == TLTagFileFormatMPEGAAC) {
        TagLib::MPEG::File mpegFile(filePath);
        if (!mpegFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:33
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open file for wiping metadata" }];
            }
            TLog(@"Failed to open '%@' for wiping", fileURL.lastPathComponent);
            return NO;
        }

        // Remove all tag containers that TagLib can strip from MPEG files.
        // This typically removes ID3v1, ID3v2 and APE tags.
        if (!mpegFile.strip(TagLib::MPEG::File::AllTags, true)) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:34
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to save after wiping metadata" }];
            }
            TLog(@"TagLib save() failed after wiping for '%@'", fileURL.lastPathComponent);
            return NO;
        }

        TLog(@"Successfully wiped metadata for '%@'", fileURL.lastPathComponent);
        return YES;
    }

    if (format == TLTagFileFormatAIFF) {
        TagLib::RIFF::AIFF::File file(filePath);
        return WipeEmbeddedID3v2Tag(file, error);
    }
    if (format == TLTagFileFormatDSF) {
        TagLib::DSF::File file(filePath);
        return WipeEmbeddedID3v2Tag(file, error);
    }

    if (format == TLTagFileFormatMP4) {
        TagLib::MP4::File mp4File(filePath);
        if (!mp4File.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:35
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open MP4/M4A file for wiping metadata" }];
            }
            TLog(@"Failed to open MP4 '%@' for wiping", fileURL.lastPathComponent);
            return NO;
        }

        if (!mp4File.strip(TagLib::MP4::File::MP4)) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:36
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib failed to strip MP4/M4A metadata" }];
            }
            TLog(@"TagLib strip() failed while wiping MP4 '%@'", fileURL.lastPathComponent);
            return NO;
        }

        TLog(@"Successfully wiped metadata for MP4 '%@'", fileURL.lastPathComponent);
        return YES;
    }

    if (format == TLTagFileFormatASF) {
        TagLib::ASF::File file(filePath);
        if (!file.isValid() || !file.tag()) {
            if (error) *error = PropertyMapDeltaError(9281, @"Unable to open ASF file for metadata wipe");
            return NO;
        }
        file.setProperties(TagLib::PropertyMap());
        const auto attributes = file.tag()->attributeListMap();
        for (const auto &[key, values] : attributes) file.tag()->removeItem(key);
        if (!file.save()) {
            if (error) *error = PropertyMapDeltaError(9282, @"TagLib could not save the ASF metadata wipe");
            return NO;
        }
        return YES;
    }

    if (format == TLTagFileFormatFLAC) {
        TagLib::FLAC::File flacFile(filePath);
        if (!flacFile.isValid()) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:37
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open FLAC file for wiping metadata" }];
            }
            TLog(@"Failed to open FLAC '%@' for wiping", fileURL.lastPathComponent);
            return NO;
        }
        // FLAC pictures are native METADATA_BLOCK_PICTURE blocks, not tag
        // attachments; strip() alone leaves them in place. Remove them first so
        // a low-level wipe cannot report success while retaining embedded art.
        ValidateWritablePrimaryTagSurface(&flacFile);
        flacFile.removePictures();
        return StripAllTagsAndSave(flacFile,
                                   error,
                                   37,
                                   @"Unable to open FLAC file for wiping metadata",
                                   38,
                                   @"TagLib failed to save FLAC after wiping metadata",
                                   [NSString stringWithFormat:@"FLAC '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatAPE) {
        TagLib::APE::File apeFile(filePath);
        return StripAllTagsAndSave(apeFile,
                                   error,
                                   39,
                                   @"Unable to open APE file for wiping metadata",
                                   72,
                                   @"TagLib failed to save APE after wiping metadata",
                                   [NSString stringWithFormat:@"APE '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatWavPack) {
        TagLib::WavPack::File wavPackFile(filePath);
        return StripAllTagsAndSave(wavPackFile,
                                   error,
                                   73,
                                   @"Unable to open WavPack file for wiping metadata",
                                   118,
                                   @"TagLib failed to save WavPack after wiping metadata",
                                   [NSString stringWithFormat:@"WavPack '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatMPC) {
        TagLib::MPC::File mpcFile(filePath);
        return StripAllTagsAndSave(mpcFile,
                                   error,
                                   119,
                                   @"Unable to open Musepack file for wiping metadata",
                                   120,
                                   @"TagLib failed to save Musepack after wiping metadata",
                                   [NSString stringWithFormat:@"Musepack '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatWAV) {
        TagLib::RIFF::WAV::File wavFile(filePath);
        return StripAllTagsAndSave(wavFile,
                                   error,
                                   121,
                                   @"Unable to open WAV file for wiping metadata",
                                   122,
                                   @"TagLib failed to save WAV after wiping metadata",
                                   [NSString stringWithFormat:@"WAV '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatTTA) {
        TagLib::TrueAudio::File ttaFile(filePath);
        return StripAllTagsAndSave(ttaFile,
                                   error,
                                   123,
                                   @"Unable to open TrueAudio file for wiping metadata",
                                   124,
                                   @"TagLib failed to save TrueAudio after wiping metadata",
                                   [NSString stringWithFormat:@"TrueAudio '%@'", fileURL.lastPathComponent]);
    }

    if (format == TLTagFileFormatDSDIFF) {
        TagLib::DSDIFF::File dsdiffFile(filePath);
        return StripAllTagsAndSave(dsdiffFile,
                                   error,
                                   125,
                                   @"Unable to open DSDIFF file for wiping metadata",
                                   126,
                                   @"TagLib failed to save DSDIFF after wiping metadata",
                                   [NSString stringWithFormat:@"DSDIFF '%@'", fileURL.lastPathComponent]);
    }

    if (error) {
        NSString *message = @"Wiping metadata is not implemented for this format; clear uses the generic property-map path instead";
        *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                     code:32
                                 userInfo:@{ NSLocalizedDescriptionKey : message }];
    }
    TLog(@"Wipe skipped for '%@' (extension '%@' not supported)", fileURL.lastPathComponent, ext);
    return NO;
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"Metadata wipe", NO)
}

#pragma mark - Raw Metadata Dump (GUI feature)

// Helpers for building a stable, user-facing dump.
