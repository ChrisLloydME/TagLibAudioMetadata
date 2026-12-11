static NSError *PropertyMapDeltaError(NSInteger code, NSString *description)
{
    return [NSError errorWithDomain:@"TagLibMetadataExtractor"
                               code:code
                           userInfo:@{ NSLocalizedDescriptionKey : description }];
}

static void RemoveRecognizedMP4AdvisoryFreeformItems(TagLib::MP4::Tag *tag)
{
    if (!tag) return;
    const std::initializer_list<const char *> recognizedKeys = {
        "----:COM.APPLE.ITUNES:ITUNESADVISORY",
        "----:COM.APPLE.ITUNES:ADVISORY",
        "----:COM.APPLE.ITUNES:EXPLICITCONTENT",
        "----:COM.APPLE.ITUNES:EXPLICIT",
    };
    TagLib::StringList keysToRemove;
    const TagLib::MP4::ItemMap &items = tag->itemMap();
    for (auto iterator = items.begin(); iterator != items.end(); ++iterator) {
        TagLib::String upperKey = iterator->first.upper();
        for (const char *recognizedKey : recognizedKeys) {
            if (upperKey == TagLib::String(recognizedKey, TagLib::String::UTF8)) {
                keysToRemove.append(iterator->first);
                break;
            }
        }
    }
    for (const TagLib::String &key : keysToRemove) {
        tag->removeItem(key);
    }
}

static void RemoveID3v2ExplicitAdvisoryAliases(TagLib::ID3v2::Tag *tag)
{
    if (!tag) return;
    TagLib::ID3v2::FrameList frames = tag->frameList("TXXX");
    for (auto iterator = frames.begin(); iterator != frames.end(); ++iterator) {
        auto *userText = dynamic_cast<TagLib::ID3v2::UserTextIdentificationFrame *>(*iterator);
        if (!userText) continue;
        NSString *description = [TagStringToNSString(userText->description()) uppercaseString];
        if ([description isEqualToString:@"ITUNESADVISORY"] ||
            [description isEqualToString:@"ADVISORY"] ||
            [description isEqualToString:@"EXPLICITCONTENT"] ||
            [description isEqualToString:@"EXPLICIT"]) {
            tag->removeFrame(*iterator);
        }
    }
}

static void RemoveID3v2UserTextFrames(TagLib::ID3v2::Tag *tag,
                                        NSArray<NSString *> *descriptions)
{
    if (!tag || descriptions.count == 0) return;
    // TXXX descriptions are case-insensitive identities. Normalize both sides
    // once so a mixed-case alias descriptor ("MusicBrainz Track Id") still
    // retires the native frame whose description TagLib preserves verbatim.
    NSMutableSet<NSString *> *normalizedDescriptions = [NSMutableSet set];
    for (NSString *description in descriptions) {
        NSString *normalized = UppercaseTrimmedString(description);
        if (normalized) [normalizedDescriptions addObject:normalized];
    }
    if (normalizedDescriptions.count == 0) return;
    TagLib::ID3v2::FrameList frames = tag->frameList("TXXX");
    for (auto iterator = frames.begin(); iterator != frames.end(); ++iterator) {
        auto *userText = dynamic_cast<TagLib::ID3v2::UserTextIdentificationFrame *>(*iterator);
        if (!userText) continue;
        NSString *description = UppercaseTrimmedString(TagStringToNSString(userText->description()));
        if (description && [normalizedDescriptions containsObject:description]) {
            tag->removeFrame(*iterator);
        }
    }
}

static void ApplyCanonicalID3v2Advisory(TagLib::ID3v2::Tag *tag,
                                        TagLibExplicitAdvisory advisory)
{
    if (!tag) return;
    RemoveID3v2ExplicitAdvisoryAliases(tag);
    SetID3v2UserTextFrame(tag, "ITUNESADVISORY", SerializedExplicitAdvisoryValue(advisory));
}

static void ApplyCanonicalMP4Advisory(TagLib::MP4::Tag *tag,
                                      TagLibExplicitAdvisory advisory)
{
    if (!tag) return;
    RemoveRecognizedMP4AdvisoryFreeformItems(tag);
    if (advisory == TagLibExplicitAdvisoryNotExplicit) {
        tag->setItem("rtng", TagLib::MP4::Item(0));
    } else if (advisory == TagLibExplicitAdvisoryExplicit) {
        tag->setItem("rtng", TagLib::MP4::Item(1));
    } else if (advisory == TagLibExplicitAdvisoryClean) {
        tag->setItem("rtng", TagLib::MP4::Item(2));
    } else {
        tag->removeItem("rtng");
    }
}

// Exact Xiph/APE text-key mutation. The engine PropertyMap dialect does not
// expose every native key (for example Vorbis YEAR alongside DATE), so a date
// edit must address the native field list directly instead of round-tripping
// the whole projection.
+ (BOOL)applyNativeTextKeyValuesInPlace:(NSDictionary<NSString *, NSArray<NSString *> *> *)valuesToSet
                          removingKeys:(NSArray<NSString *> *)keysToRemove
                                 toURL:(NSURL *)fileURL
                                 error:(NSError **)error
{
    try {
    if (!fileURL || !fileURL.isFileURL) {
        if (error) *error = PropertyMapDeltaError(9280, @"Native text-key changes require a file URL");
        return NO;
    }
    const char *filePath = fileURL.path.UTF8String;
    if (!filePath) {
        if (error) *error = PropertyMapDeltaError(9281, @"Invalid audio file path");
        return NO;
    }
    TAGLIB_BRIDGE_SERIAL_GUARD();
    TagLib::FileRef fileRef(filePath, true, TagLib::AudioProperties::Fast);
    TagLib::File *file = fileRef.file();
    if (fileRef.isNull() || !file || !file->isValid()) {
        if (error) *error = PropertyMapDeltaError(9282, @"Unable to open audio file for native text-key mutation");
        return NO;
    }

    auto *xiph = NativeXiphComment(file);
    auto *ape = NativeAPETag(file, true);
    if (HasNonEmptySecondaryXiphOrAPETag(file) && !NonEmptyTag(xiph) && !NonEmptyTag(ape)) {
        // An exact native edit can be the first write to the preferred tag.
        // Carry forward the effective legacy fields before applying the delta.
        auto *primary = xiph ? static_cast<TagLib::Tag *>(xiph) : static_cast<TagLib::Tag *>(ape);
        auto properties = EditableMetadataProperties(file);
        const auto flacDates = LegacyFLACID3Dates(file, true);
        for (const char *key : { "YEAR", "DATE" }) {
            if (flacDates.contains(key)) properties.erase(key);
        }
        const auto legacyYear = AuthoritativeID3v1Year(file);
        if (!legacyYear.isEmpty()) properties.erase("DATE");
        if (!primary->setProperties(properties).isEmpty()) {
            throw TagLibUnsupportedWritePolicy("Cannot faithfully promote legacy metadata to the primary tag");
        }
        if (!flacDates.isEmpty()) SetExactNativeDateKeys(file, flacDates);
        if (!legacyYear.isEmpty()) {
            TagLib::PropertyMap promoted;
            promoted.replace("YEAR", legacyYear);
            SetExactNativeDateKeys(file, promoted, "YEAR");
        }
    }
    bool changed = false;
    if (xiph) {
        for (NSString *key in keysToRemove ?: @[]) {
            NSString *trimmed = TrimmedStringOrNil(key);
            if (trimmed) { xiph->removeFields(NSStringToTagString(trimmed)); changed = true; }
        }
        for (NSString *key in valuesToSet ?: @{}) {
            NSString *trimmed = TrimmedStringOrNil(key);
            if (!trimmed) continue;
            xiph->removeFields(NSStringToTagString(trimmed));
            for (NSString *value in valuesToSet[key]) {
                NSString *trimmedValue = value;
                if (trimmedValue) xiph->addField(NSStringToTagString(trimmed), NSStringToTagString(trimmedValue), false);
            }
            changed = true;
        }
    } else if (ape) {
        for (NSString *key in keysToRemove ?: @[]) {
            NSString *trimmed = TrimmedStringOrNil(key);
            if (trimmed) { ape->removeItem(NSStringToTagString(trimmed)); changed = true; }
        }
        for (NSString *key in valuesToSet ?: @{}) {
            NSString *trimmed = TrimmedStringOrNil(key);
            if (!trimmed) continue;
            ape->removeItem(NSStringToTagString(trimmed));
            TagLib::StringList values;
            for (NSString *value in valuesToSet[key]) {
                NSString *trimmedValue = value;
                if (trimmedValue) values.append(NSStringToTagString(trimmedValue));
            }
            if (!values.isEmpty()) {
                ape->setItem(NSStringToTagString(trimmed), TagLib::APE::Item(NSStringToTagString(trimmed), values));
            }
            changed = true;
        }
    } else if (auto *asf = dynamic_cast<TagLib::ASF::File *>(file)) {
        ValidateASFTextWrite(*asf, BuildRawPropertyMapValues(valuesToSet), true);
        TagLib::ASF::Tag *tag = asf->tag();
        for (NSString *key in keysToRemove ?: @[]) {
            NSString *trimmed = TrimmedStringOrNil(key);
            if (trimmed) { RemoveASFCommonAttributeAlias(tag, trimmed.uppercaseString.UTF8String); changed = true; }
        }
        for (NSString *key in valuesToSet ?: @{}) {
            NSString *trimmed = TrimmedStringOrNil(key);
            if (!trimmed) continue;
            RemoveASFCommonAttributeAlias(tag, trimmed.uppercaseString.UTF8String);
            for (NSString *value in valuesToSet[key]) {
                NSString *trimmedValue = value;
                if (trimmedValue) {
                    tag->addAttribute(
                        NSStringToTagString(trimmed),
                        TagLib::ASF::Attribute(NSStringToTagString(trimmedValue))
                    );
                }
            }
            changed = true;
        }
    } else {
        if (error) *error = PropertyMapDeltaError(9283, @"The selected format has no native text-key surface");
        return NO;
    }
    if (changed && !SaveMetadataPreservingOtherTagSurfaces(file)) {
        if (error) *error = PropertyMapDeltaError(9284, @"TagLib could not save native text-key changes");
        return NO;
    }
    return YES;
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"Native text-key mutation", NO)
}

// Apply a targeted MP4 PropertyMap delta while enforcing single-owner storage,
// rejecting non-canonical native-atom aliases, preserving untouched/shadowed
// freeforms (including mixed-case names and original Item values/locales), and
// recording every touched native 4-char atom key for unparsed-atom checks.
static BOOL ApplyMP4PropertyMapDelta(TagLib::MP4::File &mp4File,
                                     NSDictionary<NSString *, NSArray<NSString *> *> * _Nullable valuesToSet,
                                     NSArray<NSString *> * _Nullable keysToRemove,
                                     std::vector<TagLib::String> &targetedKeys,
                                     NSError **error)
{
    TagLib::MP4::Tag *mp4 = mp4File.tag();
    if (!mp4) return YES;

    const TagLib::MP4::ItemMap originalMP4Items = mp4->itemMap();
    NSMutableDictionary<NSString *, NSArray<NSString *> *> *upperValues = [NSMutableDictionary dictionary];
    NSMutableSet<NSString *> *upperRemovals = [NSMutableSet set];
    NSMutableSet<NSString *> *requestedKeys = [NSMutableSet set];

    for (NSString *key in valuesToSet ?: @{}) {
        NSString *trimmed = TrimmedStringOrNil(key);
        if (!trimmed) continue;
        if ([trimmed hasPrefix:@"----:"]) {
            if (error) {
                *error = PropertyMapDeltaError(9285, @"Native MP4 atom keys require structured mp4Atoms; PropertyMap surfaces use prefixless keys");
            }
            return NO;
        }
        NSString *normalized = trimmed.uppercaseString;
        upperValues[normalized] = valuesToSet[key];
        [requestedKeys addObject:normalized];
    }
    for (NSString *key in keysToRemove ?: @[]) {
        NSString *trimmed = TrimmedStringOrNil(key);
        if (!trimmed) continue;
        if ([trimmed hasPrefix:@"----:"]) {
            if (error) {
                *error = PropertyMapDeltaError(9285, @"Native MP4 atom keys require structured mp4Atoms; PropertyMap surfaces use prefixless keys");
            }
            return NO;
        }
        NSString *normalized = trimmed.uppercaseString;
        [upperRemovals addObject:normalized];
        [requestedKeys addObject:normalized];
    }
    if (!RejectNonCanonicalMP4RawAliasKeys(originalMP4Items, requestedKeys, error)) {
        return NO;
    }

    auto *factory = TagLib::MP4::ItemFactory::instance();
    struct OrigFreeform {
        TagLib::String key;
        TagLib::MP4::Item item;
        TagLib::String nativeKey;
    };
    std::vector<OrigFreeform> shadowedFreeforms;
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
            shadowedFreeforms.push_back(OrigFreeform{origKey, origItem, nativeKey});
            continue;
        }
        nonShadowedGroups[propKey].push_back(OrigFreeform{origKey, origItem, nativeKey});
    }

    // Reject ambiguous PropertyMap edits or removals targeting a projected key
    // backed by multiple physical non-shadowed iTunes freeforms (whether
    // case-distinct spellings or mapped/raw aliases such as
    // "MusicBrainz Album Type" + "RELEASETYPE").
    for (NSString *reqKey in requestedKeys) {
        auto it = nonShadowedGroups.find(NSStringToTagString(reqKey));
        if (it != nonShadowedGroups.end() && it->second.size() > 1) {
            if (error) {
                *error = PropertyMapDeltaError(
                    9285,
                    [NSString stringWithFormat:
                        @"MP4 PropertyMap key '%@' matches multiple iTunes freeforms; use structured mp4Atoms to edit or remove each atom explicitly.",
                        reqKey]
                );
            }
            return NO;
        }
    }

    TagLib::PropertyMap properties = mp4File.properties();
    for (NSString *key in keysToRemove ?: @[]) {
        NSString *trimmedKey = TrimmedStringOrNil(key);
        if (trimmedKey) properties.erase(NSStringToTagString(trimmedKey));
    }
    TagLib::PropertyMap replacements;
    for (NSString *key in valuesToSet ?: @{}) {
        NSString *trimmedKey = TrimmedStringOrNil(key);
        if (!trimmedKey) continue;
        TagLib::StringList values;
        for (NSString *value in valuesToSet[key]) {
            values.append(NSStringToTagString(value));
        }
        replacements.replace(NSStringToTagString(trimmedKey), values);
    }
    for (auto iterator = replacements.begin(); iterator != replacements.end(); ++iterator) {
        properties.replace(iterator->first, iterator->second);
    }
    SetPropertiesPreservingNativeDates(&mp4File, properties);

    // Preserve shadowed iTunes freeforms verbatim; PropertyMap projects only
    // their coexisting 4-char native atom.
    for (const auto &entry : shadowedFreeforms) {
        mp4->setItem(entry.key, entry.item);
    }

    // Reconcile every non-shadowed iTunes freeform strictly by its TagLib-
    // projected PropertyMap key:
    // - Untouched groups (including multi-atom collisions and binary freeforms)
    //   are restored verbatim without synthesized duplicates.
    // - Edited/removed groups (size == 1) update or remove only their exact
    //   freeform key, leaving separate visible keys byte-for-byte intact.
    for (const auto &[propKey, group] : nonShadowedGroups) {
        NSString *upperProp = TagStringToNSString(propKey).uppercaseString ?: @"";
        const TagLib::ByteVector canonicalName = factory->nameForPropertyKey(propKey);
        const TagLib::String synthesizedKey =
            (!canonicalName.isEmpty() && canonicalName.startsWith("----:"))
            ? TagLib::String(canonicalName, TagLib::String::UTF8)
            : (canonicalName.isEmpty()
               ? NSStringToTagString([@"----:com.apple.iTunes:" stringByAppendingString:upperProp])
               : TagLib::String());

        for (const auto &entry : group) {
            if (!entry.nativeKey.isEmpty() && !originalMP4Items.contains(entry.nativeKey)) {
                mp4->removeItem(entry.nativeKey);
            }
            if (!synthesizedKey.isEmpty() &&
                synthesizedKey != entry.key &&
                !originalMP4Items.contains(synthesizedKey)) {
                mp4->removeItem(synthesizedKey);
            }
        }

        NSArray<NSString *> *replacement = upperValues[upperProp];
        const bool removed = [upperRemovals containsObject:upperProp];
        if (!replacement && !removed) {
            for (const auto &entry : group) {
                mp4->setItem(entry.key, entry.item);
            }
            continue;
        }

        const auto &entry = group[0];
        if (replacement) {
            TagLib::StringList values;
            for (NSString *value in replacement) values.append(NSStringToTagString(value));
            if (entry.item.type() == TagLib::MP4::Item::Type::StringList &&
                entry.item.toStringList() == values) {
                mp4->setItem(entry.key, entry.item);
            } else {
                mp4->setItem(entry.key, TagLib::MP4::Item(values));
            }
        } else {
            mp4->removeItem(entry.key);
        }
    }
    for (NSString *setKey in upperValues) {
        const TagLib::String nativeKey = MP4NativeFourCCAtomForPropertyKey(setKey);
        if (!nativeKey.isEmpty()) targetedKeys.push_back(nativeKey);
    }
    for (NSString *removedKey in upperRemovals) {
        const TagLib::String nativeKey = MP4NativeFourCCAtomForPropertyKey(removedKey);
        if (!nativeKey.isEmpty()) targetedKeys.push_back(nativeKey);
    }
    return YES;
}

// Apply a WAV property delta to its existing owners. Newly introduced keys
// belong to ID3v2. A key owned by both surfaces updates both in one save.
struct WAVPropertyMapChanges {
    bool info = false;
    bool id3 = false;

    TagLib::RIFF::WAV::File::TagTypes tags() const
    {
        using WAV = TagLib::RIFF::WAV::File;
        return static_cast<WAV::TagTypes>((info ? WAV::Info : 0) | (id3 ? WAV::ID3v2 : 0));
    }
};

static BOOL ApplyWAVPropertyMapDelta(TagLib::RIFF::WAV::File &wav,
                                    NSDictionary<NSString *, NSArray<NSString *> *> *valuesToSet,
                                    NSArray<NSString *> *keysToRemove,
                                    WAVPropertyMapChanges &changes,
                                    NSError **error)
{
    if (!ValidateWAVInfoMultiValueRequest(&wav, valuesToSet, error)) return NO;
    const auto originalInfo = wav.InfoTag()->properties();
    const auto originalID3 = wav.ID3v2Tag()->properties();
    auto info = originalInfo;
    auto id3 = originalID3;

    for (NSString *key in keysToRemove ?: @[]) {
        if (NSString *trimmed = TrimmedStringOrNil(key)) {
            const auto tagKey = NSStringToTagString(trimmed);
            info.erase(tagKey);
            id3.erase(tagKey);
        }
    }
    for (NSString *key in valuesToSet ?: @{}) {
        NSString *trimmed = TrimmedStringOrNil(key);
        if (!trimmed) continue;
        const auto tagKey = NSStringToTagString(trimmed);
        TagLib::StringList values;
        for (NSString *value in valuesToSet[key]) {
            values.append(NSStringToTagString(value));
        }
        if (values.isEmpty()) {
            info.erase(tagKey);
            id3.erase(tagKey);
            continue;
        }
        const bool inInfo = originalInfo.contains(tagKey);
        if (inInfo) info.replace(tagKey, values);
        if (!inInfo || originalID3.contains(tagKey)) id3.replace(tagKey, values);
    }

    changes.info = !(info == originalInfo);
    changes.id3 = !(id3 == originalID3);
    if (changes.info) wav.InfoTag()->setProperties(info);
    if (changes.id3) SetID3PropertiesPreservingNativeDates(wav.ID3v2Tag(), id3);
    return YES;
}

+ (BOOL)applyPropertyMapValuesInPlace:(NSDictionary<NSString *, NSArray<NSString *> *> *)valuesToSet
                         removingKeys:(NSArray<NSString *> *)keysToRemove
                                toURL:(NSURL *)fileURL
                                error:(NSError **)error
{
    try {
    if (!fileURL || !fileURL.isFileURL) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:9250
                                     userInfo:@{ NSLocalizedDescriptionKey : @"Property-map changes require a file URL" }];
        }
        return NO;
    }

    const char *filePath = fileURL.path.UTF8String;
    if (!filePath) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:9251
                                     userInfo:@{ NSLocalizedDescriptionKey : @"Invalid audio file path" }];
        }
        return NO;
    }

    TAGLIB_BRIDGE_SERIAL_GUARD();
    PreservingMP4ItemFactory mp4ItemFactory;
    std::unique_ptr<TagLib::MP4::File> mp4OwnedFile;
    TagLib::FileRef fileRef;
    TagLib::File *file = nullptr;
    if (DetectTagFileFormat(fileURL) == TLTagFileFormatMP4) {
        mp4OwnedFile = std::make_unique<TagLib::MP4::File>(
            filePath, true, TagLib::AudioProperties::Fast, &mp4ItemFactory);
        file = mp4OwnedFile.get();
    } else {
        fileRef = TagLib::FileRef(filePath, true, TagLib::AudioProperties::Fast);
        file = fileRef.file();
    }
    if (!file || !file->isValid()) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:9252
                                     userInfo:@{ NSLocalizedDescriptionKey : @"Unable to open audio file for targeted property-map mutation" }];
        }
        return NO;
    }

    if (dynamic_cast<TagLib::MP4::File *>(file) &&
        !ValidateMP4RequestedProperties(BuildRawPropertyMapValues(valuesToSet), error)) return NO;

    // WAV exposes RIFF INFO and ID3v2 through the same file-level
    // PropertyMap. Applying a file-level setProperties call writes everything
    // into ID3v2 and duplicates INFO values. Apply the delta to the surface(s)
    // that actually own each key, and create new keys in ID3v2.
    if (auto *wav = dynamic_cast<TagLib::RIFF::WAV::File *>(file)) {
        WAVPropertyMapChanges changes;
        if (!ApplyWAVPropertyMapDelta(*wav, valuesToSet, keysToRemove, changes, error)) return NO;
        const auto tags = changes.tags();
        if (tags && !SaveWAVPreservingID3Version(wav, tags, TagLib::File::StripNone)) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:9253
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib could not save WAV property-map changes" }];
            }
            return NO;
        }
        return YES;
    }

    if (auto *mp4File = dynamic_cast<TagLib::MP4::File *>(file)) {
        std::vector<TagLib::String> targetedKeys;
        if (!ApplyMP4PropertyMapDelta(*mp4File, valuesToSet, keysToRemove, targetedKeys, error)) {
            return NO;
        }
        if (!mp4ItemFactory.prepareForSave(mp4File->tag(), targetedKeys, error)) return NO;
        if (!SaveMetadataPreservingOtherTagSurfaces(file)) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:9253
                                         userInfo:@{ NSLocalizedDescriptionKey : @"TagLib could not save targeted property-map changes" }];
            }
            return NO;
        }
        return YES;
    }

    TagLib::PropertyMap properties = EditableMetadataProperties(file);
    for (NSString *key in keysToRemove ?: @[]) {
        NSString *trimmedKey = TrimmedStringOrNil(key);
        if (!trimmedKey) continue;
        const auto propertyKey = NSStringToTagString(trimmedKey);
        properties.erase(propertyKey);
        // The old Raw snapshot exposes the ID3v1 year under DATE. Preserve
        // removal of that visible key, before applying any explicit YEAR set.
        if (propertyKey.upper() == "DATE" && MPEGHasAuthoritativeID3v1(file)) properties.erase("YEAR");
    }

    // Delta callers specify actual value arrays, not a display projection.
    // Preserve whitespace, empty strings, duplicates, and value boundaries.
    TagLib::PropertyMap replacements;
    for (NSString *key in valuesToSet ?: @{}) {
        TagLib::StringList values;
        for (NSString *value in valuesToSet[key]) {
            values.append(NSStringToTagString(value));
        }
        replacements.replace(NSStringToTagString(key), values);
    }
    for (auto iterator = replacements.begin(); iterator != replacements.end(); ++iterator) {
        properties.replace(iterator->first, iterator->second);
    }

    if (auto *asf = dynamic_cast<TagLib::ASF::File *>(file)) {
        const auto beforeProperties = file->properties();
        for (const char *key : { "TITLE", "ARTIST", "ALBUM", "COMMENT", "GENRE" }) {
            NSString *name = @(key);
            if ([keysToRemove containsObject:name] && !valuesToSet[name]) {
                RemoveASFCommonAttributeAlias(asf->tag(), key);
            } else if (valuesToSet[name]) {
                TagLib::StringList requested;
                for (NSString *value in valuesToSet[name]) requested.append(NSStringToTagString(value));
                auto current = beforeProperties;
                if (current[key] != requested) RemoveASFCommonAttributeAlias(asf->tag(), key);
            }
        }
    }
    SetPropertiesPreservingNativeDates(file, properties);
    if (NativeXiphComment(file) || NativeAPETag(file)) {
        auto dates = VisibleMetadataProperties(file);
        NSMutableSet<NSString *> *changedDates = [NSMutableSet set];
        for (NSString *key in keysToRemove ?: @[]) {
            NSString *upper = key.uppercaseString;
            if ([upper isEqualToString:@"YEAR"] || [upper isEqualToString:@"DATE"]) {
                dates.erase(NSStringToTagString(upper));
                [changedDates addObject:upper];
            }
        }
        for (NSString *key in valuesToSet ?: @{}) {
            NSString *upper = key.uppercaseString;
            if ([upper isEqualToString:@"YEAR"] || [upper isEqualToString:@"DATE"]) {
                TagLib::StringList values;
                for (NSString *value in valuesToSet[key]) values.append(NSStringToTagString(value));
                dates.replace(NSStringToTagString(upper), values);
                [changedDates addObject:upper];
            }
        }
        for (NSString *key in changedDates) SetExactNativeDateKeys(file, dates, key.UTF8String);
    }
    if (!SaveMetadataPreservingOtherTagSurfaces(file)) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:9253
                                     userInfo:@{ NSLocalizedDescriptionKey : @"TagLib could not save targeted property-map changes" }];
        }
        return NO;
    }
    return YES;
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"Targeted property-map mutation", NO)
}

+ (nullable NSSet<NSString *> *)wavInfoPropertyKeysAtURL:(NSURL *)fileURL error:(NSError **)error
{
    try {
    TAGLIB_BRIDGE_SERIAL_GUARD();
    TagLib::RIFF::WAV::File wav(fileURL.path.fileSystemRepresentation, false);
    if (!wav.isValid()) {
        if (error) *error = PropertyMapDeltaError(9281, @"Unable to inspect RIFF INFO properties");
        return nil;
    }
    NSMutableSet<NSString *> *keys = [NSMutableSet set];
    if (wav.hasInfoTag() && wav.InfoTag()) {
        const TagLib::PropertyMap infoProps = wav.InfoTag()->properties();
        for (const auto &[key, values] : infoProps) {
            if (values.isEmpty()) continue;
            bool hasNonEmpty = false;
            for (const auto &value : values) {
                if (TrimmedStringOrNil(TagStringToNSString(value)) != nil) {
                    hasNonEmpty = true;
                    break;
                }
            }
            if (!hasNonEmpty) continue;
            NSString *upper = UppercaseTrimmedString(TagStringToNSString(key));
            if (upper.length > 0) [keys addObject:upper];
        }
        if (TrimmedStringOrNil(TagStringToNSString(wav.InfoTag()->fieldText("ICRD"))) != nil) {
            [keys addObject:@"DATE"];
            [keys addObject:@"ICRD"];
        }
    }
    return [keys copy];
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"RIFF INFO property lookup", nil)
}

// Prove that every currently authoritative item is removed. Opaque items
// only count when explicitly removed by native identity. The save guard
// handles cases that cannot be decided from this inventory.
static bool PrimaryTextTagWouldEmpty(TagLib::File *file, NSSet<NSString *> *nativeKeys,
                                    NSSet<NSString *> *propertyKeys, bool replaceProperties)
{
    if (!HasNonEmptySecondaryXiphOrAPETag(file)) return false;
    auto contains = [](NSSet<NSString *> *keys, const TagLib::String &key) {
        NSString *name = TagStringToNSString(key);
        return name && [keys containsObject:name.uppercaseString];
    };
    if (auto *xiph = NativeXiphComment(file); NonEmptyTag(xiph)) {
        const auto &fields = xiph->fieldListMap();
        return std::all_of(fields.begin(), fields.end(), [&](const auto &entry) {
            return entry.second.isEmpty() || replaceProperties ||
                contains(nativeKeys, entry.first) || contains(propertyKeys, entry.first);
        });
    }
    if (auto *ape = NativeAPETag(file); NonEmptyTag(ape)) {
        const auto &items = ape->itemListMap();
        return std::all_of(items.begin(), items.end(), [&](const auto &entry) {
            const auto &[key, item] = entry;
            if (contains(nativeKeys, key)) return true;
            if (item.type() != TagLib::APE::Item::Text || (propertyKeys.count == 0 && !replaceProperties)) return false;
            if (key.upper() == "YEAR" || key.upper() == "DATE") {
                return replaceProperties || contains(propertyKeys, key);
            }
            // Read the exact engine key the existing item contributes. APE
            // can project a native name under a different PropertyMap key.
            TagLib::APE::Tag owner;
            owner.setItem(key, item);
            const auto projection = owner.properties();
            return projection.size() == 1 &&
                (replaceProperties || contains(propertyKeys, projection.begin()->first));
        });
    }
    return false;
}

static NSArray<NSString *> *ClearNumberTextPropertyKeys(NSString *track, NSString *disc)
{
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    if (track && !TrimmedStringOrNil(track)) {
        [keys addObjectsFromArray:@[@"TRACKNUMBER", @"TRACKTOTAL", @"TOTALTRACKS"]];
    }
    if (disc && !TrimmedStringOrNil(disc)) {
        [keys addObjectsFromArray:@[@"DISCNUMBER", @"DISCTOTAL", @"TOTALDISCS"]];
    }
    return keys;
}

static BOOL ValidateCertainPrimaryTextRemoval(NSURL *url, NSArray<NSString *> *nativeKeys,
                                             NSArray<NSString *> *propertyKeys, bool replaceProperties, NSError **error)
{
    if (!replaceProperties && nativeKeys.count == 0 && propertyKeys.count == 0) return YES;
    auto stream = OpenTagLibPreflightStream(url, error);
    if (!stream) return NO;
    TAGLIB_BRIDGE_SERIAL_GUARD();
    TagLib::FileRef reference(stream.get(), false);
    auto *file = reference.file();
    if (file && file->isValid() &&
        PrimaryTextTagWouldEmpty(file, [NSSet setWithArray:nativeKeys], [NSSet setWithArray:propertyKeys], replaceProperties)) {
        throw TagLibUnsupportedWritePolicy("Removing the last primary Xiph or APEv2 item would expose preserved secondary ID3 metadata");
    }
    return YES;
}

+ (nullable NSNumber *)wouldEmptyPrimaryTextTagAtURL:(NSURL *)fileURL
                                       removingKeys:(NSArray<NSString *> *)keys
                                 removingProperties:(NSArray<NSString *> *)properties
                                  replaceProperties:(BOOL)replaceProperties
                                              error:(NSError **)error
{
    try {
    auto stream = OpenTagLibPreflightStream(fileURL, error);
    if (!stream) return nil;
    TAGLIB_BRIDGE_SERIAL_GUARD();
    TagLib::FileRef reference(stream.get(), false);
    auto *file = reference.file();
    if (!file || !file->isValid()) {
        if (error) *error = PropertyMapDeltaError(9281, @"Unable to inspect primary tag");
        return nil;
    }
    return @(PrimaryTextTagWouldEmpty(file, [NSSet setWithArray:keys], [NSSet setWithArray:properties], replaceProperties));
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"Primary tag removal preflight", nil)
}

+ (nullable NSNumber *)hasSecondaryLegacyTagAtURL:(NSURL *)fileURL error:(NSError **)error
{
    try {
    TAGLIB_BRIDGE_SERIAL_GUARD();
    const TLTagFileFormat format = DetectTagFileFormat(fileURL);
    if (format == TLTagFileFormatMPEGID3 || format == TLTagFileFormatMPEGAAC) {
        TagLib::MPEG::File mpeg(fileURL.path.fileSystemRepresentation, false);
        if (!mpeg.isValid()) {
            if (error) *error = PropertyMapDeltaError(9281, @"Unable to inspect MPEG secondary tags");
            return nil;
        }
        return @(HasNonEmptySecondaryMPEGTag(&mpeg));
    }
    if (format == TLTagFileFormatTTA) {
        TagLib::TrueAudio::File tta(fileURL.path.fileSystemRepresentation, false);
        if (!tta.isValid()) {
            if (error) *error = PropertyMapDeltaError(9281, @"Unable to inspect TrueAudio secondary tags");
            return nil;
        }
        return @(HasNonEmptySecondaryTrueAudioTag(&tta));
    }
    return @NO;
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"Secondary legacy tag lookup", nil)
}

+ (BOOL)applyPropertyMapValuesPreservingInfoSurfaceInPlace:(NSDictionary<NSString *, NSArray<NSString *> *> *)valuesToSet
                                             removingKeys:(NSArray<NSString *> *)keysToRemove
                                   preserveInfoOnlyValues:(BOOL)preserveInfoOnlyValues
                                                    toURL:(NSURL *)fileURL
                                                    error:(NSError **)error
{
    try {
    TAGLIB_BRIDGE_SERIAL_GUARD();
    if (DetectTagFileFormat(fileURL.pathExtension) != TLTagFileFormatWAV) {
        return [self applyPropertyMapValuesInPlace:valuesToSet removingKeys:keysToRemove toURL:fileURL error:error];
    }
    TagLib::RIFF::WAV::File wav(fileURL.path.UTF8String);
    if (!wav.isValid()) {
        return [self applyPropertyMapValuesInPlace:valuesToSet removingKeys:keysToRemove toURL:fileURL error:error];
    }

    TagLib::PropertyMap info = wav.InfoTag()->properties();
    TagLib::PropertyMap id3 = wav.ID3v2Tag()->properties();
    for (NSString *key in keysToRemove ?: @[]) {
        NSString *trimmedKey = TrimmedStringOrNil(key);
        if (!trimmedKey) continue;
        id3.erase(NSStringToTagString(trimmedKey));
    }
    for (NSString *key in valuesToSet ?: @{}) {
        NSString *trimmedKey = TrimmedStringOrNil(key);
        if (!trimmedKey) continue;
        TagLib::String tagKey = NSStringToTagString(trimmedKey);
        // RIFF INFO is already preserved by the Basic writer leaving that
        // surface untouched. Do not copy INFO-only values into ID3.
        if (preserveInfoOnlyValues && info.contains(tagKey) && !id3.contains(tagKey)) {
            continue;
        }
        TagLib::StringList values;
        for (NSString *value in valuesToSet[key]) {
            values.append(NSStringToTagString(value));
        }
        id3.replace(tagKey, values);
    }
    SetID3PropertiesPreservingNativeDates(wav.ID3v2Tag(), id3);
    if (!SaveWAVPreservingID3Version(&wav, TagLib::RIFF::WAV::File::ID3v2, TagLib::File::StripNone)) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:9254
                                     userInfo:@{ NSLocalizedDescriptionKey : @"TagLib could not save ID3v2 metadata changes" }];
        }
        return NO;
    }
    return YES;
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"INFO-preserving property-map mutation", NO)
}

+ (BOOL)writeNumberPairsInPlaceWithTrackNumber:(NSInteger)trackNumber
                                   totalTracks:(NSInteger)totalTracks
                               updateTrackPair:(BOOL)updateTrackPair
                                    discNumber:(NSInteger)discNumber
                                     totalDiscs:(NSInteger)totalDiscs
                                updateDiscPair:(BOOL)updateDiscPair
                                          toURL:(NSURL *)fileURL
                                          error:(NSError **)error
{
    return [self writeNumberPairsInPlaceWithTrackNumber:trackNumber
                                            totalTracks:totalTracks
                                        updateTrackPair:updateTrackPair
                                             discNumber:discNumber
                                              totalDiscs:totalDiscs
                                         updateDiscPair:updateDiscPair
                                         movementNumber:0
                                           movementCount:0
                                      updateMovementPair:NO
                                                   toURL:fileURL
                                                   error:error];
}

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
                                          error:(NSError **)error
{
    try {
    if (!fileURL || !fileURL.isFileURL || trackNumber < 0 || totalTracks < 0 ||
        discNumber < 0 || totalDiscs < 0 || movementNumber < 0 || movementCount < 0 ||
        trackNumber > std::numeric_limits<int>::max() || totalTracks > std::numeric_limits<int>::max() ||
        discNumber > std::numeric_limits<int>::max() || totalDiscs > std::numeric_limits<int>::max() ||
        movementNumber > std::numeric_limits<int>::max() || movementCount > std::numeric_limits<int>::max()) {
        if (error) {
            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                         code:9260
                                     userInfo:@{ NSLocalizedDescriptionKey : @"Number-pair changes require a file URL and values between 0 and INT_MAX" }];
        }
        return NO;
    }

    const char *filePath = fileURL.path.UTF8String;
    if (!filePath) {
        if (error) *error = PropertyMapDeltaError(9261, @"Invalid audio file path");
        return NO;
    }

    TAGLIB_BRIDGE_SERIAL_GUARD();
    TLTagFileFormat format = DetectTagFileFormat(fileURL);
    if (format == TLTagFileFormatMP4) {
        // Native trkn/disk components are unsigned 16-bit. Reject before the
        // TagLib Item(int, int) conversion would truncate them.
        if ((updateTrackPair && (trackNumber > 65535 || totalTracks > 65535)) ||
            (updateDiscPair && (discNumber > 65535 || totalDiscs > 65535))) {
            if (error) *error = PropertyMapDeltaError(9260,
                @"MP4 track/disc components must be unsigned 16-bit values between 0 and 65535");
            return NO;
        }
    }
    if (format == TLTagFileFormatASF) {
        // WM/TrackNumber and WM/PartOfSet are single values; a zero number
        // with a positive total is the same unsupported partial pair the typed
        // planner rejects.
        if ((updateTrackPair && trackNumber == 0 && totalTracks > 0) ||
            (updateDiscPair && discNumber == 0 && totalDiscs > 0)) {
            if (error) *error = PropertyMapDeltaError(9260,
                @"ASF number pairs cannot store a zero number with a positive total");
            return NO;
        }
    }
    NSString *trackText = BuildTRCKString(trackNumber, totalTracks, 0);
    NSString *discText = BuildTRCKString(discNumber, totalDiscs, 0);
    NSString *movementText = BuildTRCKString(movementNumber, movementCount, 0);

    if (format == TLTagFileFormatMP4) {
        if (updateMovementPair && (movementNumber > std::numeric_limits<short>::max() || movementCount > std::numeric_limits<short>::max())) {
            if (error) *error = PropertyMapDeltaError(9260, @"MP4 movement integers must be between 0 and 32767");
            return NO;
        }
        PreservingMP4ItemFactory mp4ItemFactory;
        TagLib::MP4::File file(filePath, true, TagLib::AudioProperties::Fast, &mp4ItemFactory);
        if (!file.isValid() || !file.tag()) {
            if (error) *error = PropertyMapDeltaError(9262, @"Unable to open MP4/M4A file for native number-pair mutation");
            return NO;
        }
        TagLib::MP4::Tag *tag = file.tag();
        if (updateTrackPair) {
            // Never create or rename private number-text provenance. Native
            // trkn/disk are the only totals. Legacy atoms are read-only until an
            // explicit, version-guarded normalization plan retires them.
            RemoveRecognizedMP4NumberPairFreeformItems(tag, true, false);
            tag->setTrack(trackNumber > 0 ? (unsigned int)trackNumber : 0);
            SetMP4IntPairItem(tag, "trkn", trackNumber, totalTracks);
        }
        if (updateDiscPair) {
            RemoveRecognizedMP4NumberPairFreeformItems(tag, false, true);
            SetMP4IntPairItem(tag, "disk", discNumber, totalDiscs);
        }
        if (updateMovementPair) {
            SetMP4MovementItem(tag, "\xA9" "mvi", @"MOVEMENTNUMBER", movementNumber);
            SetMP4MovementItem(tag, "\xA9" "mvc", @"MOVEMENTCOUNT", movementCount);
        }
        std::vector<TagLib::String> targetedKeys;
        if (updateTrackPair) targetedKeys.push_back("trkn");
        if (updateDiscPair) targetedKeys.push_back("disk");
        if (updateMovementPair) {
            targetedKeys.push_back(TagLib::String("\xA9" "mvi", TagLib::String::Latin1));
            targetedKeys.push_back(TagLib::String("\xA9" "mvc", TagLib::String::Latin1));
        }
        if (!mp4ItemFactory.prepareForSave(tag, targetedKeys, error)) return NO;
        if (!file.save()) {
            if (error) *error = PropertyMapDeltaError(9263, @"TagLib could not save native MP4/M4A number pairs");
            return NO;
        }
        return YES;
    }

    TagLib::FileRef fileRef(filePath, true, TagLib::AudioProperties::Fast);
    TagLib::File *file = fileRef.file();
    if (fileRef.isNull() || !file || !file->isValid()) {
        if (error) *error = PropertyMapDeltaError(9266, @"Unable to open audio file for number-pair mutation");
        return NO;
    }
    if (auto *tag = NativeID3v2TagForWrite(file)) {
        if (updateTrackPair) SetNativeID3NumberPair(tag, "TRCK", trackText, @[ @"TRACKTOTAL", @"TOTALTRACKS" ]);
        if (updateDiscPair) SetNativeID3NumberPair(tag, "TPOS", discText, @[ @"DISCTOTAL", @"TOTALDISCS" ]);
        if (updateMovementPair) SetNativeID3NumberPair(tag, "MVIN", movementText, @[ @"MOVEMENTNUMBER", @"MOVEMENTCOUNT" ]);
        if (!SaveMetadataPreservingOtherTagSurfaces(file)) {
            if (error) *error = PropertyMapDeltaError(9265, @"TagLib could not save native ID3 number pairs");
            return NO;
        }
        return YES;
    }
    TagLib::PropertyMap properties = EditableMetadataProperties(file);
    const bool isAPE = dynamic_cast<TagLib::APE::File *>(file) != nullptr ||
        dynamic_cast<TagLib::WavPack::File *>(file) != nullptr ||
        dynamic_cast<TagLib::MPC::File *>(file) != nullptr;
    if (updateTrackPair) {
        NSString *existingTrackNumber = FirstStringFromProperty(properties, {"TRACKNUMBER", "TRACK"});
        properties.erase("TRACK");
        properties.erase("TRACKNUMBER");
        properties.erase("TOTALTRACKS");
        SetPropertyMapDynamicString(
            properties,
            isAPE ? @"TRACK" : @"TRACKNUMBER",
            BuildPropertyMapNumberTextPreservingFormatting(existingTrackNumber, trackNumber)
        );
        SetPropertyMapDynamicString(properties, @"TRACKTOTAL", totalTracks > 0 ? [NSString stringWithFormat:@"%ld", (long)totalTracks] : nil);
    }
    if (updateDiscPair) {
        NSString *existingDiscNumber = FirstStringFromProperty(properties, {"DISCNUMBER", "DISC"});
        properties.erase("DISC");
        properties.erase("DISCNUMBER");
        properties.erase("TOTALDISCS");
        SetPropertyMapDynamicString(
            properties,
            isAPE ? @"DISC" : @"DISCNUMBER",
            BuildPropertyMapNumberTextPreservingFormatting(existingDiscNumber, discNumber)
        );
        SetPropertyMapDynamicString(properties, @"DISCTOTAL", totalDiscs > 0 ? [NSString stringWithFormat:@"%ld", (long)totalDiscs] : nil);
    }
    if (updateMovementPair) {
        SetPropertyMapDynamicString(
            properties,
            @"MOVEMENTNUMBER",
            movementNumber > 0 ? [NSString stringWithFormat:@"%ld", (long)movementNumber] : nil
        );
        SetPropertyMapDynamicString(
            properties,
            @"MOVEMENTCOUNT",
            movementCount > 0 ? [NSString stringWithFormat:@"%ld", (long)movementCount] : nil
        );
    }
    if (dynamic_cast<TagLib::ASF::File *>(file)) CombineASFNumberTotals(properties);
    SetPropertiesPreservingNativeDates(file, properties);
    if (!SaveMetadataPreservingOtherTagSurfaces(file)) {
        if (error) *error = PropertyMapDeltaError(9267, @"TagLib could not save number-pair changes");
        return NO;
    }
    return YES;
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"Number-pair mutation", NO)
}

+ (BOOL)writeExplicitAdvisoryInPlace:(TagLibExplicitAdvisory)advisory
                               toURL:(NSURL *)fileURL
                               error:(NSError **)error
{
    try {
    const bool validAdvisory = advisory == TagLibExplicitAdvisoryUnspecified ||
        advisory == TagLibExplicitAdvisoryNotExplicit ||
        advisory == TagLibExplicitAdvisoryExplicit ||
        advisory == TagLibExplicitAdvisoryClean;
    if (!fileURL || !fileURL.isFileURL || !validAdvisory) {
        if (error) *error = PropertyMapDeltaError(9270, @"Explicit-advisory changes require a file URL and valid advisory state");
        return NO;
    }

    const char *filePath = fileURL.path.UTF8String;
    if (!filePath) {
        if (error) *error = PropertyMapDeltaError(9271, @"Invalid audio file path");
        return NO;
    }

    TAGLIB_BRIDGE_SERIAL_GUARD();
    TLTagFileFormat format = DetectTagFileFormat(fileURL);
    NSString *serialized = nil;
    switch (advisory) {
        case TagLibExplicitAdvisoryNotExplicit: serialized = @"0"; break;
        case TagLibExplicitAdvisoryExplicit: serialized = @"1"; break;
        case TagLibExplicitAdvisoryClean: serialized = @"2"; break;
        case TagLibExplicitAdvisoryUnspecified: break;
    }

    if (format == TLTagFileFormatMP4) {
        PreservingMP4ItemFactory mp4ItemFactory;
        TagLib::MP4::File file(filePath, true, TagLib::AudioProperties::Fast, &mp4ItemFactory);
        if (!file.isValid() || !file.tag()) {
            if (error) *error = PropertyMapDeltaError(9272, @"Unable to open MP4/M4A file for native advisory mutation");
            return NO;
        }
        TagLib::MP4::Tag *tag = file.tag();
        ApplyCanonicalMP4Advisory(tag, advisory);
        const std::vector<TagLib::String> targetedKeys = { "rtng" };
        if (!mp4ItemFactory.prepareForSave(tag, targetedKeys, error)) return NO;
        if (!file.save()) {
            if (error) *error = PropertyMapDeltaError(9273, @"TagLib could not save native MP4/M4A advisory metadata");
            return NO;
        }
        return YES;
    }

    if (format == TLTagFileFormatMPEGID3 || format == TLTagFileFormatMPEGAAC) {
        TagLib::MPEG::File file(filePath);
        if (!file.isValid()) {
            if (error) *error = PropertyMapDeltaError(9274, @"Unable to open MPEG file for advisory mutation");
            return NO;
        }
        TagLib::ID3v2::Tag *tag = PrepareMPEGID3v2Tag(file);
        const std::initializer_list<const char *> descriptions = {
            "ITUNESADVISORY", "ADVISORY", "EXPLICITCONTENT", "EXPLICIT"
        };
        TagLib::ID3v2::FrameList frames = tag->frameList("TXXX");
        for (auto iterator = frames.begin(); iterator != frames.end(); ++iterator) {
            auto *frame = dynamic_cast<TagLib::ID3v2::UserTextIdentificationFrame *>(*iterator);
            if (!frame) continue;
            for (const char *description : descriptions) {
                if (frame->description().upper() == TagLib::String(description, TagLib::String::UTF8)) {
                    tag->removeFrame(frame);
                    break;
                }
            }
        }
        if (serialized) SetID3v2UserTextFrame(tag, "ITUNESADVISORY", serialized);
        if (!SaveMetadataPreservingOtherTagSurfaces(&file)) {
            if (error) *error = PropertyMapDeltaError(9275, @"TagLib could not save MPEG advisory metadata");
            return NO;
        }
        return YES;
    }

    TagLib::FileRef fileRef(filePath, true, TagLib::AudioProperties::Fast);
    TagLib::File *file = fileRef.file();
    if (fileRef.isNull() || !file || !file->isValid()) {
        if (error) *error = PropertyMapDeltaError(9276, @"Unable to open audio file for advisory mutation");
        return NO;
    }
    if (auto *asf = dynamic_cast<TagLib::ASF::File *>(file)) {
        const auto attributes = asf->tag()->attributeListMap();
        for (const auto &entry : attributes) {
            const auto key = entry.first.upper();
            if (key == "ITUNESADVISORY" || key == "ADVISORY" || key == "EXPLICITCONTENT" || key == "EXPLICIT")
                asf->tag()->removeItem(entry.first);
        }
        if (serialized) asf->tag()->setAttribute("ITUNESADVISORY", TagLib::ASF::Attribute(NSStringToTagString(serialized)));
        if (!SaveMetadataPreservingOtherTagSurfaces(file)) {
            if (error) *error = PropertyMapDeltaError(9277, @"Could not save native ASF advisory");
            return NO;
        }
        return YES;
    }
    TagLib::PropertyMap properties = EditableMetadataProperties(file);
    for (const char *key : { "ITUNESADVISORY", "ADVISORY", "EXPLICITCONTENT", "EXPLICIT", "RTNG" }) {
        properties.erase(key);
    }
    SetPropertyMapDynamicString(properties, @"ITUNESADVISORY", serialized);
    SetPropertiesPreservingNativeDates(file, properties);
    if (!SaveMetadataPreservingOtherTagSurfaces(file)) {
        if (error) *error = PropertyMapDeltaError(9277, @"TagLib could not save advisory metadata");
        return NO;
    }
    return YES;
    TAGLIB_BRIDGE_CATCH_WITH_ERROR(error, @"Explicit-advisory mutation", NO)
}
