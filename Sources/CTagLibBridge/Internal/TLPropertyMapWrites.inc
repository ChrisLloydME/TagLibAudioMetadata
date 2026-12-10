static BOOL ReconcileMP4ReplacedFreeforms(TagLib::MP4::Tag *mp4,
                                          const TagLib::MP4::ItemMap &originalMP4Items,
                                          const TagLib::PropertyMap &beforeProperties,
                                          const TagLib::PropertyMap &requested,
                                          NSSet<NSString *> * _Nullable explicitEmptyInputKeys,
                                          NSError **error)
{
    if (!mp4) return YES;
    auto *factory = TagLib::MP4::ItemFactory::instance();
    struct OrigFreeform {
        TagLib::String key;
        TagLib::MP4::Item item;
        TagLib::String nativeKey;
    };
    std::map<TagLib::String, std::vector<OrigFreeform>> nonShadowedGroups;
    for (const auto &[origKey, origItem] : originalMP4Items) {
        NSString *description = MP4FreeformDescriptionForItemKey(origKey);
        if (!description) continue;
        NSString *upperDesc = description.uppercaseString;
        TagLib::String propKey = factory->propertyKeyForName(origKey.data(TagLib::String::UTF8)).upper();
        if (propKey.isEmpty()) propKey = NSStringToTagString(upperDesc);
        NSString *upperProp = TagStringToNSString(propKey).uppercaseString ?: @"";
        const TagLib::String nativeKey = MP4NativeFourCCAtomForPropertyKey(upperProp);

        if (!nativeKey.isEmpty() && originalMP4Items.contains(nativeKey)) {
            // Preserve shadowed iTunes freeforms unconditionally; PropertyMap
            // projects only their coexisting 4-char native owner.
            mp4->setItem(origKey, origItem);
            continue;
        }
        nonShadowedGroups[propKey].push_back(OrigFreeform{origKey, origItem, nativeKey});
    }

    for (const auto &[propKey, group] : nonShadowedGroups) {
        bool hasBinary = false;
        for (const auto &entry : group) {
            if (!entry.nativeKey.isEmpty() && !originalMP4Items.contains(entry.nativeKey)) {
                // Do not let TagLib synthesize a duplicate 4-char atom when only
                // the freeform existed originally.
                mp4->removeItem(entry.nativeKey);
            }
            if (entry.item.type() != TagLib::MP4::Item::Type::StringList) {
                hasBinary = true;
            }
        }
        NSString *upperProp = TagStringToNSString(propKey).uppercaseString ?: @"";
        const TagLib::ByteVector canonicalName = factory->nameForPropertyKey(propKey);
        const TagLib::String synthesizedKey =
            (!canonicalName.isEmpty() && canonicalName.startsWith("----:"))
            ? TagLib::String(canonicalName, TagLib::String::UTF8)
            : (canonicalName.isEmpty()
               ? NSStringToTagString([@"----:com.apple.iTunes:" stringByAppendingString:upperProp])
               : TagLib::String());
        const bool inRequested = requested.contains(propKey);
        const bool replayedEmptyBinary = hasBinary && !inRequested &&
            explicitEmptyInputKeys && [explicitEmptyInputKeys containsObject:upperProp];
        const bool unchanged =
            (inRequested && beforeProperties.contains(propKey) && requested[propKey] == beforeProperties[propKey]) ||
            replayedEmptyBinary;

        if (unchanged) {
            for (const auto &entry : group) {
                if (!synthesizedKey.isEmpty() &&
                    synthesizedKey != entry.key &&
                    !originalMP4Items.contains(synthesizedKey)) {
                    mp4->removeItem(synthesizedKey);
                }
            }
            for (const auto &entry : group) {
                mp4->setItem(entry.key, entry.item);
            }
            continue;
        }

        if (group.size() > 1) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:9285
                                         userInfo:@{
                                             NSLocalizedDescriptionKey : [NSString stringWithFormat:
                                                 @"MP4 PropertyMap key '%@' matches multiple iTunes freeforms; use structured mp4Atoms to edit or remove each atom explicitly.",
                                                 upperProp]
                                         }];
            }
            return NO;
        }

        const auto &entry = group[0];
        if (!synthesizedKey.isEmpty() &&
            synthesizedKey != entry.key &&
            !originalMP4Items.contains(synthesizedKey)) {
            mp4->removeItem(synthesizedKey);
        }
        if (inRequested) {
            const TagLib::StringList desired = requested[propKey];
            if (desired.isEmpty()) {
                if (entry.item.type() != TagLib::MP4::Item::Type::StringList) {
                    mp4->setItem(entry.key, entry.item);
                } else {
                    mp4->removeItem(entry.key);
                }
            } else if (entry.item.type() == TagLib::MP4::Item::Type::StringList &&
                       entry.item.toStringList() == desired) {
                mp4->setItem(entry.key, entry.item);
            } else {
                mp4->setItem(entry.key, TagLib::MP4::Item(desired));
            }
        } else {
            mp4->removeItem(entry.key);
        }
    }
    return YES;
}

template <typename FileType>
static BOOL WriteRawPropertyMapToFile(FileType &file,
                                      NSDictionary<NSString *, NSString *> *properties,
                                      NSError **error,
                                      NSInteger openErrorCode,
                                      NSString *openErrorMessage,
                                      NSInteger saveErrorCode,
                                      NSString *saveErrorMessage,
                                      NSString *logContext,
                                      const PreservingMP4ItemFactory *mp4ItemFactory = nullptr,
                                      NSSet<NSString *> * _Nullable explicitEmptyInputKeys = nil)
{
    if (!file.isValid()) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:openErrorCode
                                     userInfo:@{ NSLocalizedDescriptionKey : openErrorMessage }];
        }
        TLog(@"Failed to open %@ for raw property-map writing", logContext);
        return NO;
    }

    const auto requested = BuildRawPropertyMap(properties);
    auto *mp4File = dynamic_cast<TagLib::MP4::File *>(&file);
    TagLib::MP4::ItemMap originalMP4Items;
    TagLib::PropertyMap beforeProperties;
    if (mp4File) {
        originalMP4Items = mp4File->tag()->itemMap();
        beforeProperties = mp4File->properties();
        if (!ValidateMP4RequestedProperties(requested, error)) return NO;
        NSMutableSet<NSString *> *requestedKeys = [NSMutableSet set];
        for (NSString *key in properties ?: @{}) {
            NSString *normalized = UppercaseTrimmedString(key);
            if (normalized) [requestedKeys addObject:normalized];
        }
        if (!RejectNonCanonicalMP4RawAliasKeys(originalMP4Items, requestedKeys, error)) return NO;
    }
    SetPropertiesPreservingNativeDates(&file, requested, true);
    if (mp4File) {
        if (!ReconcileMP4ReplacedFreeforms(mp4File->tag(), originalMP4Items, beforeProperties, requested, explicitEmptyInputKeys, error)) {
            return NO;
        }
    }
    if (mp4File && mp4ItemFactory) {
        std::vector<TagLib::String> targetedKeys;
        for (NSString *atomKey in NativeMP4Codec::nativeAtomPropertyKeys()) {
            targetedKeys.push_back(NSStringToTagString(atomKey));
        }
        if (!mp4ItemFactory->prepareForSave(mp4File->tag(), targetedKeys, error)) return NO;
    }

    if (!SaveMetadataPreservingOtherTagSurfaces(&file)) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:saveErrorCode
                                     userInfo:@{ NSLocalizedDescriptionKey : saveErrorMessage }];
        }
        TLog(@"TagLib save() failed after raw property-map write for %@", logContext);
        return NO;
    }

    return YES;
}

static BOOL ValidateWAVInfoMultiValueRequest(
    TagLib::RIFF::WAV::File *wav,
    NSDictionary<NSString *, NSArray<NSString *> *> *properties,
    NSError **error)
{
    if (!wav || !wav->InfoTag()) return YES;
    const TagLib::PropertyMap info = wav->InfoTag()->properties();
    for (NSString *key in properties ?: @{}) {
        NSString *trimmed = TrimmedStringOrNil(key);
        if (!trimmed || properties[key].count <= 1) continue;
        if (!info.contains(NSStringToTagString(trimmed))) continue;
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:9255
                                     userInfo:@{ NSLocalizedDescriptionKey :
                [NSString stringWithFormat:@"RIFF INFO property %@ cannot store multiple values; use a single value or an ID3v2-only key", trimmed] }];
        }
        return NO;
    }
    return YES;
}

template <typename FileType>
static BOOL WriteRawPropertyMapValuesToFile(FileType &file,
                                            NSDictionary<NSString *, NSArray<NSString *> *> *properties,
                                            NSError **error,
                                            NSInteger openErrorCode,
                                            NSString *openErrorMessage,
                                            NSInteger saveErrorCode,
                                            NSString *saveErrorMessage,
                                            NSString *logContext,
                                            const PreservingMP4ItemFactory *mp4ItemFactory = nullptr)
{
    if (!file.isValid()) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:openErrorCode
                                     userInfo:@{ NSLocalizedDescriptionKey : openErrorMessage }];
        }
        TLog(@"Failed to open %@ for raw multi-value property-map writing", logContext);
        return NO;
    }
    if (auto *wav = dynamic_cast<TagLib::RIFF::WAV::File *>(&file)) {
        if (!ValidateWAVInfoMultiValueRequest(wav, properties, error)) return NO;
    }

    const auto existing = VisibleMetadataProperties(&file);
    const auto requested = BuildRawPropertyMapValues(properties, &existing);
    auto *mp4File = dynamic_cast<TagLib::MP4::File *>(&file);
    TagLib::MP4::ItemMap originalMP4Items;
    TagLib::PropertyMap beforeProperties;
    NSMutableSet<NSString *> *explicitEmptyInputKeys = nil;
    if (mp4File) {
        originalMP4Items = mp4File->tag()->itemMap();
        beforeProperties = mp4File->properties();
        if (!ValidateMP4RequestedProperties(requested, error)) return NO;
        NSMutableSet<NSString *> *requestedKeys = [NSMutableSet set];
        explicitEmptyInputKeys = [NSMutableSet set];
        for (NSString *key in properties ?: @{}) {
            NSString *normalized = UppercaseTrimmedString(key);
            if (!normalized) continue;
            [requestedKeys addObject:normalized];
            if (properties[key].count == 0) {
                [explicitEmptyInputKeys addObject:normalized];
            }
        }
        if (!RejectNonCanonicalMP4RawAliasKeys(originalMP4Items, requestedKeys, error)) return NO;
    }
    SetPropertiesPreservingNativeDates(&file, requested, true);
    if (mp4File) {
        if (!ReconcileMP4ReplacedFreeforms(mp4File->tag(), originalMP4Items, beforeProperties, requested, explicitEmptyInputKeys, error)) {
            return NO;
        }
    }
    if (mp4File && mp4ItemFactory) {
        std::vector<TagLib::String> targetedKeys;
        for (NSString *atomKey in NativeMP4Codec::nativeAtomPropertyKeys()) {
            targetedKeys.push_back(NSStringToTagString(atomKey));
        }
        if (!mp4ItemFactory->prepareForSave(mp4File->tag(), targetedKeys, error)) return NO;
    }

    if (!SaveMetadataPreservingOtherTagSurfaces(&file)) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:saveErrorCode
                                     userInfo:@{ NSLocalizedDescriptionKey : saveErrorMessage }];
        }
        TLog(@"TagLib save() failed after raw multi-value property-map write for %@", logContext);
        return NO;
    }

    return YES;
}

// Version-preserving save overloads for container formats whose generic
// save() default is ID3v2.4. The generic template below keeps the historical
// behavior for every other TagLib file type.
static bool SaveNumberTextFile(TagLib::RIFF::WAV::File &file)
{
    return SaveWAVPreservingID3Version(
        &file, TagLib::RIFF::WAV::File::ID3v2, TagLib::File::StripNone);
}

static bool SaveNumberTextFile(TagLib::RIFF::AIFF::File &file)
{
    return SaveAIFFPreservingID3Version(&file);
}

template <typename FileType>
static bool SaveNumberTextFile(FileType &file)
{
    return file.save();
}

template <typename FileType>
static bool WritePropertyMapNumberTextToFile(FileType &file,
                                             NSString * _Nullable trackNumberText,
                                             NSString * _Nullable discNumberText,
                                             NSError **error,
                                             NSInteger openErrorCode,
                                             NSString *openErrorMessage,
                                             NSInteger saveErrorCode,
                                             NSString *saveErrorMessage,
                                             NSString *logContext)
{
    if (!file.isValid()) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:openErrorCode
                                     userInfo:@{ NSLocalizedDescriptionKey : openErrorMessage }];
        }
        TLog(@"Failed to open %@ for track/disc write", logContext);
        return false;
    }

    TagLib::PropertyMap properties = file.properties();
    if (trackNumberText != nil) {
        NSString *trimmedTrackNumberText = TrimmedStringOrNil(trackNumberText);
        if (trimmedTrackNumberText) {
        NSInteger explicitTrackNumber = 0;
        NSInteger explicitTrackTotal = 0;
        NSInteger padWidth = 0;
        ParseNumberPairFromNSString(trimmedTrackNumberText, explicitTrackNumber, explicitTrackTotal, padWidth);
        (void)padWidth;
        // A slash makes the total explicit, including explicit zero. Only an
        // omitted total preserves/resolves the existing generic-storage total.
        BOOL trackTotalExplicit = [trimmedTrackNumberText containsString:@"/"];
        NSInteger effectiveTrackTotal = trackTotalExplicit
            ? explicitTrackTotal
            : PropertyMapNumberTotal(properties, "TRACKNUMBER", "TRACKTOTAL", "TOTALTRACKS");

        SetPropertyMapNumberText(
            properties,
            "TRACKNUMBER",
            BuildPropertyMapNumberTextPreservingFormatting(trimmedTrackNumberText, explicitTrackNumber)
        );
        if (effectiveTrackTotal > 0) {
            SetPropertyMapString(
                properties,
                "TRACKTOTAL",
                [NSString stringWithFormat:@"%ld", (long)effectiveTrackTotal]
            );
            SetPropertyMapString(properties, "TOTALTRACKS", nil);
        } else {
            SetPropertyMapString(properties, "TRACKTOTAL", nil);
            SetPropertyMapString(properties, "TOTALTRACKS", nil);
        }
        } else {
            SetPropertyMapNumberText(properties, "TRACKNUMBER", nil);
            SetPropertyMapString(properties, "TRACKTOTAL", nil);
            SetPropertyMapString(properties, "TOTALTRACKS", nil);
        }
    }

    if (discNumberText != nil) {
        NSString *trimmedDiscNumberText = TrimmedStringOrNil(discNumberText);
        if (trimmedDiscNumberText) {
            NSInteger explicitDiscNumber = 0;
            NSInteger explicitDiscTotal = 0;
            NSInteger padWidth = 0;
            ParseNumberPairFromNSString(trimmedDiscNumberText, explicitDiscNumber, explicitDiscTotal, padWidth);
            (void)padWidth;
            BOOL discTotalExplicit = [trimmedDiscNumberText containsString:@"/"];
            NSInteger effectiveDiscTotal = discTotalExplicit
                ? explicitDiscTotal
                : PropertyMapNumberTotal(properties, "DISCNUMBER", "DISCTOTAL", "TOTALDISCS");

            SetPropertyMapNumberText(
                properties,
                "DISCNUMBER",
                BuildPropertyMapNumberTextPreservingFormatting(trimmedDiscNumberText, explicitDiscNumber)
            );
            if (effectiveDiscTotal > 0) {
                SetPropertyMapString(
                    properties,
                    "DISCTOTAL",
                    [NSString stringWithFormat:@"%ld", (long)effectiveDiscTotal]
                );
                SetPropertyMapString(properties, "TOTALDISCS", nil);
            } else {
                SetPropertyMapString(properties, "DISCTOTAL", nil);
                SetPropertyMapString(properties, "TOTALDISCS", nil);
            }
        } else {
            SetPropertyMapNumberText(properties, "DISCNUMBER", nil);
            SetPropertyMapString(properties, "DISCTOTAL", nil);
            SetPropertyMapString(properties, "TOTALDISCS", nil);
        }
    }
    if (dynamic_cast<TagLib::ASF::File *>(&file)) CombineASFNumberTotals(properties);
    SetPropertiesPreservingNativeDates(&file, properties);

    if (!SaveNumberTextFile(file)) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:saveErrorCode
                                     userInfo:@{ NSLocalizedDescriptionKey : saveErrorMessage }];
        }
        TLog(@"TagLib save() failed after track/disc write for %@", logContext);
        return false;
    }

    return true;
}

// Ensure an ID3v2 text frame exists and set its text
static void SetID3v2TextFrame(TagLib::ID3v2::Tag *tag,
                              const char *frameID,
                              NSString * _Nullable value) {
    if (!tag || !frameID || std::strlen(frameID) != 4) {
        return;
    }
    NSString *trimmed = TrimmedStringOrNil(value);
    TagLib::ID3v2::FrameList frames = tag->frameList(frameID);

    if (!trimmed) {
        for (auto it = frames.begin(); it != frames.end(); ++it) {
            tag->removeFrame(*it);
        }
        return;
    }

    TagLib::ID3v2::TextIdentificationFrame *textFrame = nullptr;

    if (!frames.isEmpty()) {
        textFrame = dynamic_cast<TagLib::ID3v2::TextIdentificationFrame *>(frames.front());
    }

    TagLib::String tValue(trimmed.UTF8String, TagLib::String::UTF8);

    if (!textFrame) {
        TagLib::ByteVector id(frameID, 4);
        textFrame = new TagLib::ID3v2::TextIdentificationFrame(id, TagLib::String::UTF8);
        tag->addFrame(textFrame);
    }

    // setText(const String&) appends in TagLib 2.x; use the list overload so an
    // ordinary set replaces the frame's complete value array.
    TagLib::StringList textList;
    textList.append(tValue);
    textFrame->setText(textList);
}

// Ensure an ID3v2 user text frame (TXXX) with given description exists and set its text
static TagLib::StringList ID3v2UserTextValues(const TagLib::ID3v2::UserTextIdentificationFrame &frame)
{
    auto fields = frame.fieldList();
    if (!fields.isEmpty() && fields.front() == frame.description()) fields.erase(fields.begin());
    return fields;
}

static void SetID3v2UserTextFrame(TagLib::ID3v2::Tag *tag,
                                  const char *description,
                                  NSString * _Nullable value)
{
    if (!tag || !description) {
        return;
    }

    TagLib::String descStr(description, TagLib::String::UTF8);

    // Find existing TXXX frame with matching description
    TagLib::ID3v2::FrameList frames = tag->frameList("TXXX");
    TagLib::ID3v2::UserTextIdentificationFrame *userFrame = nullptr;

    for (auto it = frames.begin(); it != frames.end(); ++it) {
        auto *f = dynamic_cast<TagLib::ID3v2::UserTextIdentificationFrame *>(*it);
        if (!f) continue;
        if (f->description().upper() == descStr.upper()) {
            userFrame = f;
            break;
        }
    }

    // If the value is empty or nil, remove the frame (clear the field)
    if (!value || value.length == 0) {
        if (userFrame) {
            tag->removeFrame(userFrame);
        }
        return;
    }

    TagLib::String tValue(value.UTF8String, TagLib::String::UTF8);
    if (userFrame) {
        const auto existing = ID3v2UserTextValues(*userFrame);
        if (existing.size() > 1 && existing.toString(", ") == tValue) return;
    }
    TagLib::StringList textList;
    textList.append(tValue);

    if (!userFrame) {
        // Create a new TXXX frame with the given description
        userFrame = new TagLib::ID3v2::UserTextIdentificationFrame(TagLib::String::UTF8);
        userFrame->setDescription(descStr);
        tag->addFrame(userFrame);
    }

    userFrame->setText(textList);
}

static void SetID3v2LyricsFrame(TagLib::ID3v2::Tag *tag,
                                NSString * _Nullable value)
{
    if (!tag) {
        return;
    }

    NSString *trimmed = TrimmedStringOrNil(value);
    TagLib::ID3v2::FrameList frames = tag->frameList("USLT");
    for (auto it = frames.begin(); it != frames.end(); ++it) {
        tag->removeFrame(*it);
    }

    if (!trimmed) {
        return;
    }

    auto *lyricsFrame = new TagLib::ID3v2::UnsynchronizedLyricsFrame(TagLib::String::UTF8);
    lyricsFrame->setDescription(TagLib::String());
    lyricsFrame->setLanguage(TagLib::ByteVector("eng", 3));
    lyricsFrame->setText(NSStringToTagString(trimmed));
    tag->addFrame(lyricsFrame);
}

typedef NSString * _Nullable (*TLMetadataStringGetter)(TagLibAudioMetadata *metadata);

static NSString * _Nullable StringFromIntegerField(NSInteger value) {
    return value > 0 ? [NSString stringWithFormat:@"%ld", (long)value] : nil;
}

static NSString * _Nullable GetAlbumArtist(TagLibAudioMetadata *m) { return m.albumArtist; }
static NSString * _Nullable GetComposer(TagLibAudioMetadata *m) { return m.composer; }
static NSString * _Nullable GetCopyright(TagLibAudioMetadata *m) { return m.copyright; }
static NSString * _Nullable GetSortTitle(TagLibAudioMetadata *m) { return m.sortTitle; }
static NSString * _Nullable GetSortArtist(TagLibAudioMetadata *m) { return m.sortArtist; }
static NSString * _Nullable GetSortAlbum(TagLibAudioMetadata *m) { return m.sortAlbum; }
static NSString * _Nullable GetSortAlbumArtist(TagLibAudioMetadata *m) { return m.sortAlbumArtist; }
static NSString * _Nullable GetSortComposer(TagLibAudioMetadata *m) { return m.sortComposer; }
static NSString * _Nullable GetConductor(TagLibAudioMetadata *m) { return m.conductor; }
static NSString * _Nullable GetRemixer(TagLibAudioMetadata *m) { return m.remixer; }
static NSString * _Nullable GetLyricist(TagLibAudioMetadata *m) { return m.lyricist; }
static NSString * _Nullable GetEncodedBy(TagLibAudioMetadata *m) { return m.encodedBy; }
static NSString * _Nullable GetEncoderSettings(TagLibAudioMetadata *m) { return m.encoderSettings; }
static NSString * _Nullable GetISRC(TagLibAudioMetadata *m) { return m.isrc; }
static NSString * _Nullable GetSubtitle(TagLibAudioMetadata *m) { return m.subtitle; }
static NSString * _Nullable GetGrouping(TagLibAudioMetadata *m) { return m.grouping; }
static NSString * _Nullable GetLanguage(TagLibAudioMetadata *m) { return m.language; }
static NSString * _Nullable GetMusicalKey(TagLibAudioMetadata *m) { return m.musicalKey; }
static NSString * _Nullable GetMood(TagLibAudioMetadata *m) { return m.mood; }
static NSString * _Nullable GetMediaType(TagLibAudioMetadata *m) { return m.mediaType; }
static NSString * _Nullable GetMovement(TagLibAudioMetadata *m) { return m.movement; }
static NSString * _Nullable GetCompilation(TagLibAudioMetadata *m) { return m.compilation ? @"1" : nil; }
static NSString * _Nullable GetDate(TagLibAudioMetadata *m) { return m.year; }
static NSString * _Nullable GetReleaseDate(TagLibAudioMetadata *m) { return m.releaseDate; }
static NSString * _Nullable GetOriginalReleaseDate(TagLibAudioMetadata *m) { return m.originalReleaseDate; }
static NSString * _Nullable GetLabel(TagLibAudioMetadata *m) { return m.label; }
static NSString * _Nullable GetReleaseType(TagLibAudioMetadata *m) { return m.releaseType; }
static NSString * _Nullable GetReleaseStatus(TagLibAudioMetadata *m) { return m.releaseStatus; }
static NSString * _Nullable GetBarcode(TagLibAudioMetadata *m) { return m.barcode; }
static NSString * _Nullable GetCatalogNumber(TagLibAudioMetadata *m) { return m.catalogNumber; }
static NSString * _Nullable GetASIN(TagLibAudioMetadata *m) { return m.asin; }
static NSString * _Nullable GetOriginalAlbum(TagLibAudioMetadata *m) { return m.originalAlbum; }
static NSString * _Nullable GetOriginalArtist(TagLibAudioMetadata *m) { return m.originalArtist; }
static NSString * _Nullable GetDiscSubtitle(TagLibAudioMetadata *m) { return m.discSubtitle; }
static NSString * _Nullable GetWork(TagLibAudioMetadata *m) { return m.work; }
static NSString * _Nullable GetItunesAlbumId(TagLibAudioMetadata *m) { return m.itunesAlbumId; }
static NSString * _Nullable GetItunesArtistId(TagLibAudioMetadata *m) { return m.itunesArtistId; }
static NSString * _Nullable GetItunesCatalogId(TagLibAudioMetadata *m) { return m.itunesCatalogId; }
static NSString * _Nullable GetItunesGenreId(TagLibAudioMetadata *m) { return m.itunesGenreId; }
static NSString * _Nullable GetItunesMediaType(TagLibAudioMetadata *m) { return m.itunesMediaType; }
static NSString * _Nullable GetItunesPurchaseDate(TagLibAudioMetadata *m) { return m.itunesPurchaseDate; }
static NSString * _Nullable GetItunesNorm(TagLibAudioMetadata *m) { return m.itunesNorm; }
static NSString * _Nullable GetItunesSmpb(TagLibAudioMetadata *m) { return m.itunesSmpb; }
static NSString * _Nullable GetReleaseCountry(TagLibAudioMetadata *m) { return m.releaseCountry; }
static NSString * _Nullable GetArtistType(TagLibAudioMetadata *m) { return m.artistType; }
static NSString * _Nullable GetMusicBrainzArtistId(TagLibAudioMetadata *m) { return m.musicBrainzArtistId; }
static NSString * _Nullable GetMusicBrainzAlbumId(TagLibAudioMetadata *m) { return m.musicBrainzAlbumId; }
static NSString * _Nullable GetMusicBrainzAlbumArtistId(TagLibAudioMetadata *m) { return m.musicBrainzAlbumArtistId; }
static NSString * _Nullable GetMusicBrainzTrackId(TagLibAudioMetadata *m) { return m.musicBrainzTrackId; }
static NSString * _Nullable GetMusicBrainzReleaseGroupId(TagLibAudioMetadata *m) { return m.musicBrainzReleaseGroupId; }
static NSString * _Nullable GetMusicBrainzReleaseTrackId(TagLibAudioMetadata *m) { return m.musicBrainzReleaseTrackId; }
static NSString * _Nullable GetMusicBrainzWorkId(TagLibAudioMetadata *m) { return m.musicBrainzWorkId; }
static NSString * _Nullable GetAcoustId(TagLibAudioMetadata *m) { return m.acoustId; }
static NSString * _Nullable GetAcoustIdFingerprint(TagLibAudioMetadata *m) { return m.acoustIdFingerprint; }
static NSString * _Nullable GetMusicIpPuid(TagLibAudioMetadata *m) { return m.musicIpPuid; }
static NSString * _Nullable GetReplayGainTrack(TagLibAudioMetadata *m) { return m.replayGainTrack; }
static NSString * _Nullable GetReplayGainAlbum(TagLibAudioMetadata *m) { return m.replayGainAlbum; }
static NSString * _Nullable GetReplayGainTrackPeak(TagLibAudioMetadata *m) { return m.replayGainTrackPeak; }
static NSString * _Nullable GetReplayGainAlbumPeak(TagLibAudioMetadata *m) { return m.replayGainAlbumPeak; }
static NSString * _Nullable GetStandaloneDate(TagLibAudioMetadata *m) { return m.standaloneDate; }
static NSString * _Nullable GetContentGroup(TagLibAudioMetadata *m) { return m.contentGroup; }
static NSString * _Nullable GetArtists(TagLibAudioMetadata *m) { return m.artists; }
static NSString * _Nullable GetProducer(TagLibAudioMetadata *m) { return m.producer; }
static NSString * _Nullable GetEngineer(TagLibAudioMetadata *m) { return m.engineer; }
static NSString * _Nullable GetBPM(TagLibAudioMetadata *m) { return StringFromIntegerField(m.bpm); }
static NSString * _Nullable GetMovementNumber(TagLibAudioMetadata *m) { return StringFromIntegerField(m.movementNumber); }
static NSString * _Nullable GetMovementCount(TagLibAudioMetadata *m) { return StringFromIntegerField(m.movementCount); }
static NSString * _Nullable GetMovementNumberPair(TagLibAudioMetadata *m) {
    if (m.movementNumber <= 0 && m.movementCount <= 0) return nil;
    if (m.movementCount > 0) {
        return [NSString stringWithFormat:@"%ld/%ld", (long)MAX(0, m.movementNumber), (long)m.movementCount];
    }
    return StringFromIntegerField(m.movementNumber);
}

typedef struct {
    const char *id3v2TextFrame;
    const char *id3v2UserTextDescription;
    const char *mp4Atom;
    const char *mp4FreeformDescription;
    TLMetadataStringGetter getter;
} TLWritableTextMapping;

static const TLWritableTextMapping kWritableTextMappings[] = {
    { "TPE2", nullptr, "aART", nullptr, GetAlbumArtist },
    { "TCOM", nullptr, "\xA9" "wrt", nullptr, GetComposer },
    { "TBPM", nullptr, nullptr, nullptr, GetBPM },
    { "TSOT", nullptr, "sonm", nullptr, GetSortTitle },
    { "TSOP", nullptr, "soar", nullptr, GetSortArtist },
    { "TSOA", nullptr, "soal", nullptr, GetSortAlbum },
    { "TSO2", nullptr, "soaa", nullptr, GetSortAlbumArtist },
    { "TSOC", nullptr, "soco", nullptr, GetSortComposer },
    { "TPE3", nullptr, "\xA9" "con", nullptr, GetConductor },
    { "TPE4", nullptr, nullptr, "REMIXER", GetRemixer },
    { "TEXT", nullptr, nullptr, "LYRICIST", GetLyricist },
    { "TENC", nullptr, "\xA9" "enc", nullptr, GetEncodedBy },
    { "TSSE", nullptr, "\xA9" "too", nullptr, GetEncoderSettings },
    { "TSRC", nullptr, nullptr, "ISRC", GetISRC },
    { "TCOP", nullptr, "cprt", nullptr, GetCopyright },
    { "TIT3", nullptr, nullptr, "SUBTITLE", GetSubtitle },
    { "GRP1", nullptr, nullptr, "GROUPING", GetGrouping },
    { "TIT1", nullptr, "\xA9" "grp", nullptr, GetContentGroup },
    { "TLAN", nullptr, nullptr, "LANGUAGE", GetLanguage },
    { "TKEY", nullptr, nullptr, "INITIALKEY", GetMusicalKey },
    { "TMOO", nullptr, nullptr, "MOOD", GetMood },
    { "TMED", nullptr, nullptr, "MEDIA", GetMediaType },
    { "MVNM", nullptr, "\xA9" "mvn", nullptr, GetMovement },
    { "MVIN", nullptr, nullptr, nullptr, GetMovementNumberPair },
    { nullptr, nullptr, "\xA9" "mvi", nullptr, GetMovementNumber },
    { nullptr, nullptr, "\xA9" "mvc", nullptr, GetMovementCount },
    { "TCMP", nullptr, nullptr, nullptr, GetCompilation },
    { "TDRL", nullptr, nullptr, "RELEASEDATE", GetReleaseDate },
    { "TDRC", nullptr, nullptr, nullptr, GetDate },
    { nullptr, nullptr, nullptr, "DATE", GetStandaloneDate },
    { "TDOR", nullptr, nullptr, "ORIGINALDATE", GetOriginalReleaseDate },
    { "TPUB", nullptr, "\xA9" "pub", nullptr, GetLabel },
    { nullptr, "MusicBrainz Album Type", nullptr, "MusicBrainz Album Type", GetReleaseType },
    { nullptr, "MusicBrainz Album Status", nullptr, "MusicBrainz Album Status", GetReleaseStatus },
    { nullptr, "BARCODE", nullptr, "BARCODE", GetBarcode },
    { nullptr, "CATALOGNUMBER", nullptr, "CATALOGNUMBER", GetCatalogNumber },
    { nullptr, "ASIN", nullptr, "ASIN", GetASIN },
    { "TOAL", nullptr, nullptr, "ORIGINALALBUM", GetOriginalAlbum },
    { "TOPE", nullptr, nullptr, "ORIGINALARTIST", GetOriginalArtist },
    { "TSST", nullptr, nullptr, "DISCSUBTITLE", GetDiscSubtitle },
    { nullptr, "WORK", "\xA9" "wrk", nullptr, GetWork },
    { nullptr, "ITUNESALBUMID", nullptr, nullptr, GetItunesAlbumId },
    { nullptr, "ITUNESARTISTID", nullptr, nullptr, GetItunesArtistId },
    { nullptr, "ITUNESCATALOGID", nullptr, nullptr, GetItunesCatalogId },
    { nullptr, "ITUNESGENREID", nullptr, nullptr, GetItunesGenreId },
    { nullptr, "ITUNESMEDIATYPE", nullptr, nullptr, GetItunesMediaType },
    { nullptr, "ITUNESPURCHASEDATE", nullptr, nullptr, GetItunesPurchaseDate },
    { nullptr, "iTunNORM", nullptr, "iTunNORM", GetItunesNorm },
    { nullptr, "iTunSMPB", nullptr, "iTunSMPB", GetItunesSmpb },
    { nullptr, "MusicBrainz Album Release Country", nullptr, "MusicBrainz Album Release Country", GetReleaseCountry },
    { nullptr, "MusicBrainz Artist Type", nullptr, "MusicBrainz Artist Type", GetArtistType },
    { nullptr, "MusicBrainz Artist Id", nullptr, "MusicBrainz Artist Id", GetMusicBrainzArtistId },
    { nullptr, "MusicBrainz Album Id", nullptr, "MusicBrainz Album Id", GetMusicBrainzAlbumId },
    { nullptr, "MusicBrainz Album Artist Id", nullptr, "MusicBrainz Album Artist Id", GetMusicBrainzAlbumArtistId },
    { nullptr, nullptr, nullptr, "MusicBrainz Track Id", GetMusicBrainzTrackId },
    { nullptr, "MusicBrainz Release Group Id", nullptr, "MusicBrainz Release Group Id", GetMusicBrainzReleaseGroupId },
    { nullptr, "MusicBrainz Release Track Id", nullptr, "MusicBrainz Release Track Id", GetMusicBrainzReleaseTrackId },
    { nullptr, "MusicBrainz Work Id", nullptr, "MusicBrainz Work Id", GetMusicBrainzWorkId },
    { nullptr, "Acoustid Id", nullptr, "Acoustid Id", GetAcoustId },
    { nullptr, "Acoustid Fingerprint", nullptr, "Acoustid Fingerprint", GetAcoustIdFingerprint },
    { nullptr, "MusicIP PUID", nullptr, "MusicIP PUID", GetMusicIpPuid },
    { nullptr, "PRODUCER", nullptr, "PRODUCER", GetProducer },
    { nullptr, "ENGINEER", nullptr, "ENGINEER", GetEngineer },
    { nullptr, "REPLAYGAIN_TRACK_GAIN", nullptr, "REPLAYGAIN_TRACK_GAIN", GetReplayGainTrack },
    { nullptr, "REPLAYGAIN_ALBUM_GAIN", nullptr, "REPLAYGAIN_ALBUM_GAIN", GetReplayGainAlbum },
    { nullptr, "REPLAYGAIN_TRACK_PEAK", nullptr, "REPLAYGAIN_TRACK_PEAK", GetReplayGainTrackPeak },
    { nullptr, "REPLAYGAIN_ALBUM_PEAK", nullptr, "REPLAYGAIN_ALBUM_PEAK", GetReplayGainAlbumPeak },
    { nullptr, "ARTISTS", nullptr, "ARTISTS", GetArtists },
};

static BOOL ValidateWritableMetadataStrings(TagLibAudioMetadata *metadata, NSError **error)
{
    auto validate = [&](NSString *value) -> BOOL {
        if (value && [value rangeOfString:@"\0"].location != NSNotFound) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor" code:245
                                         userInfo:@{ NSLocalizedDescriptionKey : @"Metadata text contains an unsupported null character" }];
            }
            return NO;
        }
        return YES;
    };
    for (NSString *value in @[metadata.title ?: @"", metadata.artist ?: @"",
                              metadata.album ?: @"", metadata.genre ?: @"",
                              metadata.comment ?: @"", metadata.lyrics ?: @"",
                              metadata.trackNumberText ?: @"", metadata.discNumberText ?: @"",
                              metadata.artworkMimeType ?: @""]) {
        if (!validate(value)) return NO;
    }
    for (const auto &mapping : kWritableTextMappings) {
        if (mapping.getter && !validate(mapping.getter(metadata))) return NO;
    }
    for (NSString *key in metadata.customFields ?: @{}) {
        if (!validate(key) || !validate(metadata.customFields[key])) return NO;
    }
    return YES;
}

static unsigned long long MP4UnsignedDecimalItemMaximum(NativeMP4Codec::Kind kind)
{
    return kind == NativeMP4Codec::Kind::LongLong
        ? std::numeric_limits<long long>::max()
        : std::numeric_limits<unsigned int>::max();
}

static unsigned long long MP4UnsignedDecimalItemMaximumForKey(NSString *key)
{
    return IsMP4Signed32BitIdentifierKey(key)
        ? MP4Signed32BitIdentifierMaximum()
        : MP4UnsignedDecimalItemMaximum(NativeMP4Codec::forKey(key));
}

static void SetMP4UnsignedDecimalItem(TagLib::MP4::Tag *tag,
                                      NSString *key,
                                      NSString * _Nullable value)
{
    if (!tag || !key) return;
    const auto nativeKey = NSStringToTagString(key);
    NSString *trimmed = TrimmedStringOrNil(value);
    if (!trimmed) {
        tag->removeItem(nativeKey);
        return;
    }
    const auto kind = NativeMP4Codec::forKey(key);
    unsigned long long parsed = 0;
    if (!ParseUnsignedDecimalString(trimmed, MP4UnsignedDecimalItemMaximumForKey(key), parsed)) {
        return;
    }
    tag->setItem(nativeKey, kind == NativeMP4Codec::Kind::LongLong
        ? TagLib::MP4::Item(static_cast<long long>(parsed))
        : TagLib::MP4::Item(static_cast<unsigned int>(parsed)));
}

// Writes exact YEAR/DATE text without four-character truncation. The bridge
// picks the frame identity that matches the existing tag version and removes
// the other version's identity so a stale copy cannot resurface.
static void SetVersionedID3v2TextFrames(TagLib::ID3v2::Tag *tag,
                                        NSString * _Nullable value,
                                        NSString * v23Identifier,
                                        NSString * _Nullable v24Identifier,
                                        NSString * _Nullable v24UserTextDescription)
{
    if (!tag) return;
    if (v23Identifier.length == 4) SetID3v2TextFrame(tag, v23Identifier.UTF8String, nil);
    if (v24Identifier.length == 4) SetID3v2TextFrame(tag, v24Identifier.UTF8String, nil);
    if (v24UserTextDescription.length > 0) {
        RemoveID3v2UserTextFrames(tag, @[ v24UserTextDescription ]);
    }
    if (!TrimmedStringOrNil(value)) return;
    const bool version3 = tag->header() && tag->header()->majorVersion() == 3;
    if (!version3 && v24UserTextDescription.length > 0) {
        SetID3v2UserTextFrame(tag, v24UserTextDescription.UTF8String, value);
        return;
    }
    NSString *chosen = version3 ? v23Identifier : (v24Identifier ?: v23Identifier);
    if (chosen.length == 4) SetID3v2TextFrame(tag, chosen.UTF8String, value);
}

static void ApplyWritableTextMappingsToID3v2Tag(TagLib::ID3v2::Tag *tag,
                                                TagLibAudioMetadata *metadata)
{
    if (!tag || !metadata) {
        return;
    }

    for (const auto &mapping : kWritableTextMappings) {
        NSString *value = mapping.getter ? mapping.getter(metadata) : nil;
        if (mapping.id3v2TextFrame) {
            SetID3v2TextFrame(tag, mapping.id3v2TextFrame, value);
        }
        if (mapping.id3v2UserTextDescription) {
            SetID3v2UserTextFrame(tag, mapping.id3v2UserTextDescription, value);
        }
    }
    RemoveID3v2UserTextFrames(tag, @[ @"MusicBrainz Track Id" ]);
    auto *ufid = TagLib::ID3v2::UniqueFileIdentifierFrame::findByOwner(tag, "http://musicbrainz.org");
    if (ufid) tag->removeFrame(ufid);
    NSString *identifier = TrimmedStringOrNil(metadata.musicBrainzTrackId);
    if (identifier) {
        NSData *bytes = [identifier dataUsingEncoding:NSUTF8StringEncoding];
        tag->addFrame(new TagLib::ID3v2::UniqueFileIdentifierFrame("http://musicbrainz.org",
            TagLib::ByteVector((const char *)bytes.bytes, (unsigned int)bytes.length)));
    }

}

static void ApplyWritableTextMappingsToMP4Tag(TagLib::MP4::Tag *tag,
                                              TagLibAudioMetadata *metadata)
{
    if (!tag || !metadata) {
        return;
    }

    for (const auto &mapping : kWritableTextMappings) {
        NSString *value = mapping.getter ? mapping.getter(metadata) : nil;
        if (mapping.mp4Atom) {
            NSMutableArray<NSString *> *aliases = [NSMutableArray array];
            for (const auto &field : kMetadataFieldMappings) {
                if (!field.mp4Atom || std::strcmp(field.mp4Atom, mapping.mp4Atom) != 0) continue;
                [aliases addObject:@(field.canonicalPropertyKey)];
                for (const char *alias : field.propertyAliases) { if (alias) [aliases addObject:@(alias)]; }
            }
            RemoveMP4OwnedAliases(tag, aliases);
            if (std::strcmp(mapping.mp4Atom, "\xA9" "mvi") == 0)
                SetMP4MovementItem(tag, mapping.mp4Atom, @"MOVEMENTNUMBER", metadata.movementNumber);
            else if (std::strcmp(mapping.mp4Atom, "\xA9" "mvc") == 0)
                SetMP4MovementItem(tag, mapping.mp4Atom, @"MOVEMENTCOUNT", metadata.movementCount);
            else SetMP4TextItem(tag, mapping.mp4Atom, value);
        }
        if (mapping.mp4FreeformDescription) {
            const TLMetadataFieldMapping *field = nullptr;
            for (const auto &candidate : kMetadataFieldMappings) {
                if (candidate.mp4FreeformDescription && std::strcmp(candidate.mp4FreeformDescription, mapping.mp4FreeformDescription) == 0) {
                    field = &candidate;
                    break;
                }
            }
            TagLib::StringList aliases;
            NSString *existingValue = nil;
            for (const auto &[key, item] : tag->itemMap()) {
                if (field && MP4ItemMatchesField(key, *field)) {
                    aliases.append(key);
                    existingValue = TagStringToNSString(item.toStringList().toString(", "));
                }
            }
            if ([TrimmedStringOrNil(existingValue) ?: @"" isEqualToString:TrimmedStringOrNil(value) ?: @""]) continue;
            for (const auto &key : aliases) tag->removeItem(key);
            SetMP4FreeformTextItem(tag, @(mapping.mp4FreeformDescription), value);
        }
    }
}

static void ApplyCustomFieldsToID3v2Tag(TagLib::ID3v2::Tag *tag,
                                        NSDictionary<NSString *, NSString *> * _Nullable customFields)
{
    if (!tag) {
        return;
    }

    if (!customFields || customFields.count == 0) {
        return;
    }

    // Preserve unknown TXXX frames by default; only upsert keys explicitly
    // provided by the current edit payload.
    for (NSString *key in customFields) {
        if (IsKnownMetadataFieldKey(key)) {
            continue;
        }

        SetID3v2UserTextFrame(tag, key.UTF8String, customFields[key]);
    }
}

static void ApplyCustomFieldsToMP4Tag(TagLib::MP4::Tag *tag,
                                      NSDictionary<NSString *, NSString *> * _Nullable customFields)
{
    if (!tag) {
        return;
    }

    if (!customFields || customFields.count == 0) {
        return;
    }

    // Preserve unknown freeform atoms by default; only upsert keys explicitly
    // provided by the current edit payload.
    for (NSString *key in customFields) {
        if (IsKnownMetadataFieldKey(key)) {
            continue;
        }

        bool unchangedProjection = false;
        NSString *writeName = key;
        bool foundName = false;
        for (const auto &[nativeKey, item] : tag->itemMap()) {
            NSString *name = MP4FreeformDescriptionForItemKey(nativeKey);
            if (!name || [name caseInsensitiveCompare:key] != NSOrderedSame) continue;
            if (!foundName) { writeName = name; foundName = true; }
            NSString *projection = TrimmedStringOrNil(TagStringToNSString(item.toStringList().toString(", ")));
            if ([projection ?: @"" isEqualToString:TrimmedStringOrNil(customFields[key]) ?: @""]) unchangedProjection = true;
        }
        // A scalar read/modify/write cannot express an intentional collapse
        // of an unchanged native array. Preserve its value boundaries.
        if (unchangedProjection) continue;
        RemoveMP4OwnedAliases(tag, @[ key ]);
        SetMP4FreeformTextItem(tag, writeName, customFields[key]);
    }
}

static NSString * _Nullable FirstStringFromProperty(const TagLib::PropertyMap &properties,
                                                    std::initializer_list<const char *> keys,
                                                    bool joinMultipleValues = false)
{
    for (const char *key : keys) {
        if (!key) continue;
        if (properties.contains(key) && !properties[key].isEmpty()) {
            NSMutableArray<NSString *> *trimmedValues = [NSMutableArray array];
            for (const auto &value : properties[key]) {
                NSString *trimmed = TrimmedStringOrNil(TagStringToNSString(value));
                if (trimmed) {
                    [trimmedValues addObject:trimmed];
                }
            }

            if (trimmedValues.count == 0) {
                continue;
            }

            if (joinMultipleValues && trimmedValues.count > 1) {
                return [trimmedValues componentsJoinedByString:@"; "];
            }

            return trimmedValues.firstObject;
        }
    }
    return nil;
}

static NSString * _Nullable FirstStringFromPropertyWithPrefix(const TagLib::PropertyMap &properties,
                                                                  NSString *prefix)
{
    if (!prefix || prefix.length == 0 || properties.isEmpty()) {
        return nil;
    }

    for (auto iterator = properties.begin(); iterator != properties.end(); ++iterator) {
        NSString *key = TagStringToNSString(iterator->first);
        if (!key || ![key hasPrefix:prefix]) {
            continue;
        }
        for (const auto &value : iterator->second) {
            NSString *trimmed = TrimmedStringOrNil(TagStringToNSString(value));
            if (trimmed) {
                return trimmed;
            }
        }
    }
    return nil;
}

static void ApplyGenericPropertyMapMetadata(const TagLib::PropertyMap &properties,
                                            TagLibAudioMetadata *metadata)
{
    if (!metadata || properties.isEmpty()) return;

    metadata.title = FirstStringFromProperty(properties, {"TITLE"}) ?: metadata.title;
    metadata.artist = FirstStringFromProperty(properties, {"ARTIST"}, true) ?: metadata.artist;
    metadata.album = FirstStringFromProperty(properties, {"ALBUM"}) ?: metadata.album;
    metadata.comment = FirstStringFromProperty(properties, {"COMMENT"})
        ?: FirstStringFromPropertyWithPrefix(properties, @"COMMENT:")
        ?: metadata.comment;
    metadata.genre = FirstStringFromProperty(properties, {"GENRE"}, true) ?: metadata.genre;
    metadata.composer = FirstStringFromProperty(properties, {"COMPOSER"}, true) ?: metadata.composer;
    metadata.albumArtist = FirstStringFromProperty(properties, {"ALBUMARTIST", "ALBUM ARTIST"}, true) ?: metadata.albumArtist;

    NSString *dateValue = FirstStringFromProperty(properties, {"YEAR"});
    if (dateValue.length > 0 && metadata.year.length == 0) {
        metadata.year = dateValue;
    }
    NSString *standaloneDate = FirstStringFromProperty(properties, {"DATE"});
    if (standaloneDate.length > 0) {
        metadata.standaloneDate = standaloneDate;
    }

    NSString *releaseDateValue = FirstStringFromProperty(properties, {"RELEASEDATE"});
    if (releaseDateValue.length > 0) {
        metadata.releaseDate = releaseDateValue;
    }

    NSString *originalDate = FirstStringFromProperty(properties, {"ORIGINALDATE", "ORIGINAL YEAR"});
    if (originalDate.length > 0) {
        metadata.originalReleaseDate = originalDate;
    }

    const char *trackKey = nullptr;
    if (properties.contains("TRACKNUMBER") && !properties["TRACKNUMBER"].isEmpty()) {
        trackKey = "TRACKNUMBER";
    } else if (properties.contains("TRACK") && !properties["TRACK"].isEmpty()) {
        trackKey = "TRACK";
    }
    if (trackKey) {
        for (const auto &trackValue : properties[trackKey]) {
            NSString *trackText = TrimmedStringOrNil(TagStringToNSString(trackValue));
            NSInteger trackNum = 0, trackTotal = 0;
            ParseNumberPair(trackValue, trackNum, trackTotal);
            metadata.trackNumberText = PreferredNumberText(metadata.trackNumberText, trackText);
            if (trackNum > 0) metadata.trackNumber = trackNum;
            if (trackTotal > 0) metadata.totalTracks = trackTotal;
        }
    }
    NSString *trackTotalValue = FirstStringFromProperty(properties, {"TRACKTOTAL", "TOTALTRACKS"});
    if (trackTotalValue.length > 0) metadata.totalTracks = trackTotalValue.integerValue;

    const char *discKey = nullptr;
    if (properties.contains("DISCNUMBER") && !properties["DISCNUMBER"].isEmpty()) {
        discKey = "DISCNUMBER";
    } else if (properties.contains("DISC") && !properties["DISC"].isEmpty()) {
        discKey = "DISC";
    }
    if (discKey) {
        for (const auto &discValue : properties[discKey]) {
            NSString *discText = TrimmedStringOrNil(TagStringToNSString(discValue));
            NSInteger discNum = 0, discTotal = 0;
            ParseNumberPair(discValue, discNum, discTotal);
            metadata.discNumberText = PreferredNumberText(metadata.discNumberText, discText);
            if (discNum > 0) metadata.discNumber = discNum;
            if (discTotal > 0) metadata.totalDiscs = discTotal;
        }
    }
    NSString *discTotalValue = FirstStringFromProperty(properties, {"DISCTOTAL", "TOTALDISCS"});
    if (discTotalValue.length > 0) metadata.totalDiscs = discTotalValue.integerValue;

    NSString *copyrightValue = FirstStringFromProperty(properties, {"COPYRIGHT"});
    if (copyrightValue.length > 0) metadata.copyright = copyrightValue;

    NSString *lyricsValue = FirstStringFromProperty(properties, {"LYRICS"}, true)
        ?: FirstStringFromPropertyWithPrefix(properties, @"LYRICS:");
    if (lyricsValue.length > 0) metadata.lyrics = lyricsValue;

    NSString *labelValue = FirstStringFromProperty(properties, {"LABEL", "PUBLISHER"});
    if (labelValue.length > 0) metadata.label = labelValue;

    NSString *isrcValue = FirstStringFromProperty(properties, {"ISRC"});
    if (isrcValue.length > 0) metadata.isrc = isrcValue;

    NSString *encodedByValue = FirstStringFromProperty(properties, {"ENCODEDBY"});
    if (encodedByValue.length > 0) metadata.encodedBy = encodedByValue;
    NSString *encoderSettingsValue = FirstStringFromProperty(properties, {"ENCODING", "ENCODERSETTINGS"});
    if (encoderSettingsValue.length > 0) metadata.encoderSettings = encoderSettingsValue;

    NSString *sortTitle = FirstStringFromProperty(properties, {"TITLESORT"});
    if (sortTitle.length > 0) metadata.sortTitle = sortTitle;
    NSString *sortArtist = FirstStringFromProperty(properties, {"ARTISTSORT"});
    if (sortArtist.length > 0) metadata.sortArtist = sortArtist;
    NSString *sortAlbum = FirstStringFromProperty(properties, {"ALBUMSORT"});
    if (sortAlbum.length > 0) metadata.sortAlbum = sortAlbum;
    NSString *sortAlbumArtist = FirstStringFromProperty(properties, {"ALBUMARTISTSORT"});
    if (sortAlbumArtist.length > 0) metadata.sortAlbumArtist = sortAlbumArtist;
    NSString *sortComposer = FirstStringFromProperty(properties, {"COMPOSERSORT"});
    if (sortComposer.length > 0) metadata.sortComposer = sortComposer;

    NSString *groupingValue = FirstStringFromProperty(properties, {"GROUPING"}, true);
    if (groupingValue.length > 0) metadata.grouping = groupingValue;
    NSString *contentGroupValue = FirstStringFromProperty(properties, {"CONTENTGROUP"});
    if (contentGroupValue.length > 0) metadata.contentGroup = contentGroupValue;
    NSString *artistsValue = FirstStringFromProperty(properties, {"ARTISTS"}, true);
    if (artistsValue.length > 0) metadata.artists = artistsValue;

    NSString *subtitleValue = FirstStringFromProperty(properties, {"SUBTITLE"});
    if (subtitleValue.length > 0) metadata.subtitle = subtitleValue;
    NSString *discSubtitleValue = FirstStringFromProperty(properties, {"DISCSUBTITLE"});
    if (discSubtitleValue.length > 0) metadata.discSubtitle = discSubtitleValue;

    NSString *lyricistValue = FirstStringFromProperty(properties, {"LYRICIST"}, true);
    if (lyricistValue.length > 0) metadata.lyricist = lyricistValue;

    NSString *conductorValue = FirstStringFromProperty(properties, {"CONDUCTOR"}, true);
    if (conductorValue.length > 0) metadata.conductor = conductorValue;

    NSString *remixerValue = FirstStringFromProperty(properties, {"REMIXER"}, true);
    if (remixerValue.length > 0) metadata.remixer = remixerValue;

    NSString *producerValue = FirstStringFromProperty(properties, {"PRODUCER"}, true);
    if (producerValue.length > 0) metadata.producer = producerValue;

    NSString *engineerValue = FirstStringFromProperty(properties, {"ENGINEER"}, true);
    if (engineerValue.length > 0) metadata.engineer = engineerValue;
    NSString *movementValue = FirstStringFromProperty(properties, {"MOVEMENT", "MOVEMENTNAME"});
    if (movementValue.length > 0) metadata.movement = movementValue;
    NSString *movementNumberValue = FirstStringFromProperty(properties, {"MOVEMENTNUMBER"});
    if (movementNumberValue.length > 0) metadata.movementNumber = movementNumberValue.integerValue;
    NSString *movementCountValue = FirstStringFromProperty(properties, {"MOVEMENTCOUNT"});
    if (movementCountValue.length > 0) metadata.movementCount = movementCountValue.integerValue;
    NSString *workValue = FirstStringFromProperty(properties, {"WORK"});
    if (workValue.length > 0) metadata.work = workValue;

    NSString *moodValue = FirstStringFromProperty(properties, {"MOOD"}, true);
    if (moodValue.length > 0) metadata.mood = moodValue;

    NSString *languageValue = FirstStringFromProperty(properties, {"LANGUAGE"}, true);
    if (languageValue.length > 0) metadata.language = languageValue;
    NSString *musicalKeyValue = FirstStringFromProperty(properties, {"INITIALKEY", "KEY"});
    if (musicalKeyValue.length > 0) metadata.musicalKey = musicalKeyValue;

    NSString *releaseTypeValue = FirstStringFromProperty(properties, {"RELEASETYPE", "MUSICBRAINZ_ALBUMTYPE", "MUSICBRAINZ ALBUM TYPE"});
    if (releaseTypeValue.length > 0) metadata.releaseType = releaseTypeValue;
    NSString *releaseStatusValue = FirstStringFromProperty(properties, {"RELEASESTATUS", "MUSICBRAINZ_ALBUMSTATUS", "MUSICBRAINZ ALBUM STATUS"});
    if (releaseStatusValue.length > 0) metadata.releaseStatus = releaseStatusValue;

    NSString *barcodeValue = FirstStringFromProperty(properties, {"BARCODE", "UPC", "EAN"});
    if (barcodeValue.length > 0) metadata.barcode = barcodeValue;

    NSString *catalogValue = FirstStringFromProperty(properties, {"CATALOGNUMBER", "CATALOG NUMBER", "CATALOG"});
    if (catalogValue.length > 0) metadata.catalogNumber = catalogValue;

    NSString *releaseCountryValue = FirstStringFromProperty(properties, {"RELEASECOUNTRY", "MUSICBRAINZ_ALBUMRELEASECOUNTRY", "MUSICBRAINZ ALBUM RELEASE COUNTRY"});
    if (releaseCountryValue.length > 0) metadata.releaseCountry = releaseCountryValue;
    NSString *asinValue = FirstStringFromProperty(properties, {"ASIN"});
    if (asinValue.length > 0) metadata.asin = asinValue;
    NSString *originalAlbumValue = FirstStringFromProperty(properties, {"ORIGINALALBUM"});
    if (originalAlbumValue.length > 0) metadata.originalAlbum = originalAlbumValue;
    NSString *originalArtistValue = FirstStringFromProperty(properties, {"ORIGINALARTIST"});
    if (originalArtistValue.length > 0) metadata.originalArtist = originalArtistValue;
    NSString *artistTypeValue = FirstStringFromProperty(properties, {"MUSICBRAINZ_ARTISTTYPE", "ARTISTTYPE", "MUSICBRAINZ ARTIST TYPE"});
    if (artistTypeValue.length > 0) metadata.artistType = artistTypeValue;

    NSString *mbArtistValue = FirstStringFromProperty(properties, {"MUSICBRAINZ_ARTISTID", "MUSICBRAINZ ARTISTID", "MUSICBRAINZ ARTIST ID"});
    if (mbArtistValue.length > 0) metadata.musicBrainzArtistId = mbArtistValue;
    NSString *mbAlbumValue = FirstStringFromProperty(properties, {"MUSICBRAINZ_ALBUMID", "MUSICBRAINZ ALBUMID", "MUSICBRAINZ ALBUM ID"});
    if (mbAlbumValue.length > 0) metadata.musicBrainzAlbumId = mbAlbumValue;
    NSString *mbAlbumArtistValue = FirstStringFromProperty(properties, {"MUSICBRAINZ_ALBUMARTISTID", "MUSICBRAINZ ALBUMARTISTID", "MUSICBRAINZ ALBUM ARTIST ID"});
    if (mbAlbumArtistValue.length > 0) metadata.musicBrainzAlbumArtistId = mbAlbumArtistValue;
    NSString *mbTrackValue = FirstStringFromProperty(properties, {"MUSICBRAINZ_TRACKID", "MUSICBRAINZ TRACKID", "MUSICBRAINZ TRACK ID"});
    if (mbTrackValue.length > 0) metadata.musicBrainzTrackId = mbTrackValue;
    NSString *mbReleaseGroupValue = FirstStringFromProperty(properties, {"MUSICBRAINZ_RELEASEGROUPID", "MUSICBRAINZ RELEASEGROUPID", "MUSICBRAINZ RELEASE GROUP ID"});
    if (mbReleaseGroupValue.length > 0) metadata.musicBrainzReleaseGroupId = mbReleaseGroupValue;
    NSString *mbReleaseTrackValue = FirstStringFromProperty(properties, {"MUSICBRAINZ_RELEASETRACKID", "MUSICBRAINZ RELEASETRACKID", "MUSICBRAINZ RELEASE TRACK ID"});
    if (mbReleaseTrackValue.length > 0) metadata.musicBrainzReleaseTrackId = mbReleaseTrackValue;
    NSString *mbWorkValue = FirstStringFromProperty(properties, {"MUSICBRAINZ_WORKID", "MUSICBRAINZ WORKID", "MUSICBRAINZ WORK ID"});
    if (mbWorkValue.length > 0) metadata.musicBrainzWorkId = mbWorkValue;
    NSString *acoustIdValue = FirstStringFromProperty(properties, {"ACOUSTID_ID", "ACOUSTID ID"});
    if (acoustIdValue.length > 0) metadata.acoustId = acoustIdValue;
    NSString *acoustFingerprintValue = FirstStringFromProperty(properties, {"ACOUSTID_FINGERPRINT", "ACOUSTID FINGERPRINT"});
    if (acoustFingerprintValue.length > 0) metadata.acoustIdFingerprint = acoustFingerprintValue;
    NSString *musicIpPuidValue = FirstStringFromProperty(properties, {"MUSICIP_PUID"});
    if (musicIpPuidValue.length > 0) metadata.musicIpPuid = musicIpPuidValue;

    NSString *replayGainTrackValue = FirstStringFromProperty(properties, {"REPLAYGAIN_TRACK_GAIN"});
    if (replayGainTrackValue.length > 0) metadata.replayGainTrack = replayGainTrackValue;
    NSString *replayGainAlbumValue = FirstStringFromProperty(properties, {"REPLAYGAIN_ALBUM_GAIN"});
    if (replayGainAlbumValue.length > 0) metadata.replayGainAlbum = replayGainAlbumValue;
    NSString *replayGainTrackPeakValue = FirstStringFromProperty(properties, {"REPLAYGAIN_TRACK_PEAK"});
    if (replayGainTrackPeakValue.length > 0) metadata.replayGainTrackPeak = replayGainTrackPeakValue;
    NSString *replayGainAlbumPeakValue = FirstStringFromProperty(properties, {"REPLAYGAIN_ALBUM_PEAK"});
    if (replayGainAlbumPeakValue.length > 0) metadata.replayGainAlbumPeak = replayGainAlbumPeakValue;

    NSString *mediaTypeValue = FirstStringFromProperty(properties, {"MEDIATYPE", "MEDIA", "MEDIA TYPE"});
    if (mediaTypeValue.length > 0) metadata.mediaType = mediaTypeValue;

    NSString *itunesAlbumIdValue = FirstStringFromProperty(properties, {"ITUNESALBUMID"});
    if (itunesAlbumIdValue.length > 0) metadata.itunesAlbumId = itunesAlbumIdValue;
    NSString *itunesArtistIdValue = FirstStringFromProperty(properties, {"ITUNESARTISTID"});
    if (itunesArtistIdValue.length > 0) metadata.itunesArtistId = itunesArtistIdValue;
    NSString *itunesCatalogIdValue = FirstStringFromProperty(properties, {"ITUNESCATALOGID"});
    if (itunesCatalogIdValue.length > 0) metadata.itunesCatalogId = itunesCatalogIdValue;
    NSString *itunesGenreIdValue = FirstStringFromProperty(properties, {"ITUNESGENREID"});
    if (itunesGenreIdValue.length > 0) metadata.itunesGenreId = itunesGenreIdValue;
    NSString *itunesMediaTypeValue = FirstStringFromProperty(properties, {"ITUNESMEDIATYPE"});
    if (itunesMediaTypeValue.length > 0) metadata.itunesMediaType = itunesMediaTypeValue;
    NSString *itunesPurchaseDateValue = FirstStringFromProperty(properties, {"ITUNESPURCHASEDATE"});
    if (itunesPurchaseDateValue.length > 0) metadata.itunesPurchaseDate = itunesPurchaseDateValue;
    NSString *itunesNormValue = FirstStringFromProperty(properties, {"ITUNNORM"});
    if (itunesNormValue.length > 0) metadata.itunesNorm = itunesNormValue;
    NSString *itunesSmpbValue = FirstStringFromProperty(properties, {"ITUNSMPB"});
    if (itunesSmpbValue.length > 0) metadata.itunesSmpb = itunesSmpbValue;

    if (properties.contains("BPM") && !properties["BPM"].isEmpty()) {
        metadata.bpm = ExtractNumber(properties["BPM"].front());
    }

    if (properties.contains("COMPILATION") && !properties["COMPILATION"].isEmpty()) {
        TagLib::String comp = properties["COMPILATION"].front();
        metadata.compilation = (comp == "1" || comp.upper() == "TRUE");
    }

    ApplyExplicitPropertyKeys(properties, metadata);
    MergeCustomPropertyMapFields(properties, metadata);
}

#pragma mark - Format-Specific Extraction

// Extract ID3v2 metadata (MP3)
