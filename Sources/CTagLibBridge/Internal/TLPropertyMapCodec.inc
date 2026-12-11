static NSString * _Nullable BuildTRCKString(NSInteger number, NSInteger total, NSInteger padWidth);
static NSString * _Nullable BuildNumberTextPreservingFormatting(NSString * _Nullable text, NSInteger number, NSInteger total);

static void SetMP4TextItem(TagLib::MP4::Tag *tag,
                           const char *key,
                           NSString * _Nullable value)
{
    if (!tag || !key) return;

    NSString *trimmed = TrimmedStringOrNil(value);
    if (!trimmed) {
        tag->removeItem(key);
        return;
    }

    TagLib::StringList list;
    list.append(NSStringToTagString(trimmed));
    tag->setItem(key, TagLib::MP4::Item(list));
}

static NSString * _Nullable MP4TextItemValue(const TagLib::MP4::ItemMap &items,
                                             const char *key)
{
    if (!key || !items.contains(key)) {
        return nil;
    }

    return TrimmedStringOrNil(TagStringToNSString(items[key].toStringList().toString(", ")));
}

// trkn/disk contain unsigned 16-bit components. TagLib's IntPair
// projection sign-extends them; normalize at every bridge read surface.
static TagLib::MP4::Item::IntPair MP4UnsignedPair(const TagLib::MP4::Item &item)
{
    auto pair = item.toIntPair();
    pair.first = static_cast<unsigned short>(pair.first);
    pair.second = static_cast<unsigned short>(pair.second);
    return pair;
}

static void SetMP4IntPairItem(TagLib::MP4::Tag *tag,
                              const char *key,
                              NSInteger number,
                              NSInteger total)
{
    if (!tag || !key) return;

    int first = (number > 0) ? (int)number : 0;
    int second = (total > 0) ? (int)total : 0;

    if (first <= 0 && second <= 0) {
        tag->removeItem(key);
        return;
    }

    tag->setItem(key, TagLib::MP4::Item(first, second));
}

static NSString * _Nullable MP4FreeformDescriptionForItemKey(const TagLib::String &itemKey)
{
    static const std::string prefix = "----:com.apple.iTunes:";
    std::string rawKey = itemKey.to8Bit(true);
    if (rawKey.rfind(prefix, 0) != 0) {
        return nil;
    }

    return TrimmedStringOrNil([NSString stringWithUTF8String:rawKey.substr(prefix.size()).c_str()]);
}

static NSString * _Nullable MP4FreeformValueString(const TagLib::MP4::Item &item)
{
    return TrimmedStringOrNil(TagStringToNSString(item.toStringList().toString(", ")));
}

// Registered MP4 freeform aliases are matched case-insensitively. The exact
// canonical spelling wins first, in registered alias order; otherwise the
// first matching atom in native item order is used. Callers apply this only
// when the corresponding native atom is absent.
static NSString * _Nullable MP4PreferredAliasValue(
    const TagLib::MP4::ItemMap &items,
    NSArray<NSString *> *aliases)
{
    if (aliases.count == 0) return nil;

    for (NSString *alias in aliases) {
        TagLib::String key = NSStringToTagString(
            [@"----:com.apple.iTunes:" stringByAppendingString:alias]
        );
        if (!items.contains(key)) continue;
        NSString *value = MP4FreeformValueString(items[key]);
        if (value.length) return value;
    }

    for (const auto &[key, item] : items) {
        NSString *description = MP4FreeformDescriptionForItemKey(key);
        if (!description.length) continue;
        for (NSString *alias in aliases) {
            if ([description caseInsensitiveCompare:alias] != NSOrderedSame) continue;
            NSString *value = MP4FreeformValueString(item);
            if (value.length) return value;
        }
    }
    return nil;
}

static void RemoveMP4OwnedAliases(TagLib::MP4::Tag *tag, NSArray<NSString *> *names)
{
    TagLib::StringList removals;
    for (const auto &[key, item] : tag->itemMap()) {
        NSString *description = MP4FreeformDescriptionForItemKey(key);
        for (NSString *name in names) {
            if (description && [description caseInsensitiveCompare:name] == NSOrderedSame) { removals.append(key); break; }
        }
    }
    for (const auto &key : removals) tag->removeItem(key);
}

static void SetMP4FreeformTextItem(TagLib::MP4::Tag *tag,
                                   NSString * _Nullable description,
                                   NSString * _Nullable value)
{
    NSString *trimmedDescription = TrimmedStringOrNil(description);
    if (!trimmedDescription) {
        return;
    }

    // Basic custom-field identity is case-insensitive, while native keys keep
    // their original spelling. Collapse case aliases only for this edited key.
    TagLib::String target = NSStringToTagString([@"----:com.apple.iTunes:" stringByAppendingString:trimmedDescription]);
    TagLib::StringList matches;
    for (const auto &[key, item] : tag->itemMap()) {
        NSString *existing = MP4FreeformDescriptionForItemKey(key);
        if (existing && [existing caseInsensitiveCompare:trimmedDescription] == NSOrderedSame) matches.append(key);
    }
    if (!matches.isEmpty()) target = matches.front();
    for (const auto &key : matches) tag->removeItem(key);
    SetMP4TextItem(tag, target.to8Bit(true).c_str(), value);
}

// Movement components are independent native integers in MP4, not a pair
// and not text/freeform provenance. Basic/low-level zero means removal.
static void SetMP4MovementItem(TagLib::MP4::Tag *tag, const char *key,
                               NSString *legacyDescription, NSInteger value)
{
    if (!tag) return;
    SetMP4FreeformTextItem(tag, legacyDescription, nil);
    const TagLib::String nativeKey(key, TagLib::String::Latin1);
    if (value > 0) tag->setItem(nativeKey, TagLib::MP4::Item(static_cast<int>(value)));
    else tag->removeItem(nativeKey);
}

static bool MP4ItemMatchesField(const TagLib::String &key, const TLMetadataFieldMapping &mapping)
{
    if (mapping.mp4Atom && key == TagLib::String(mapping.mp4Atom, TagLib::String::Latin1)) return true;
    // TagLib's native WORK representation is also an alias of our WORK freeform.
    if (std::strcmp(mapping.canonicalPropertyKey, "WORK") == 0 && key == TagLib::String("\xA9" "wrk", TagLib::String::Latin1)) return true;
    NSString *description = UppercaseTrimmedString(MP4FreeformDescriptionForItemKey(key));
    if (!description) return false;
    if ([description isEqualToString:@(mapping.canonicalPropertyKey)] ||
        (mapping.mp4FreeformDescription && [description isEqualToString:[@(mapping.mp4FreeformDescription) uppercaseString]])) return true;
    for (const char *alias : mapping.propertyAliases) {
        if (alias && [description isEqualToString:@(alias)]) return true;
    }
    return false;
}

static TagLib::String MP4NativeFourCCAtomForPropertyKey(NSString * _Nullable upperPropertyKey)
{
    if (!upperPropertyKey.length) return TagLib::String();
    const TagLib::ByteVector name =
        TagLib::MP4::ItemFactory::instance()->nameForPropertyKey(NSStringToTagString(upperPropertyKey));
    if (name.isEmpty() || name.startsWith("----:")) return TagLib::String();
    return TagLib::String(name, TagLib::String::Latin1);
}

static NSString * _Nullable MP4CanonicalPropertyKeyForNativeAtomAlias(
    NSString * _Nullable upperKey,
    NSString * _Nullable * _Nullable nativeAtomOut)
{
    if (!upperKey.length) return nil;
    if (!MP4NativeFourCCAtomForPropertyKey(upperKey).isEmpty()) return nil;
    auto *factory = TagLib::MP4::ItemFactory::instance();
    for (const auto &mapping : kMetadataFieldMappings) {
        if (!mapping.mp4Atom) continue;
        const TagLib::String canonicalProp =
            factory->propertyKeyForName(TagLib::ByteVector(mapping.mp4Atom));
        if (canonicalProp.isEmpty()) continue;
        NSString *canonical = UppercaseTrimmedString(TagStringToNSString(canonicalProp));
        if (!canonical.length || [canonical isEqualToString:upperKey]) continue;
        bool matches = [@(mapping.canonicalPropertyKey) isEqualToString:upperKey];
        for (const char *alias : mapping.propertyAliases) {
            if (!matches && alias && [@(alias) isEqualToString:upperKey]) matches = true;
        }
        if (matches) {
            if (nativeAtomOut) {
                *nativeAtomOut = TagStringToNSString(TagLib::String(mapping.mp4Atom, TagLib::String::Latin1));
            }
            return canonical;
        }
    }
    return nil;
}

static BOOL RejectNonCanonicalMP4RawAliasKeys(
    const TagLib::MP4::ItemMap &originalMP4Items,
    NSSet<NSString *> *requestedUpperKeys,
    NSError **error)
{
    NSMutableSet<NSString *> *existingFreeforms = [NSMutableSet set];
    for (const auto &[key, item] : originalMP4Items) {
        NSString *description = MP4FreeformDescriptionForItemKey(key);
        if (description.length) [existingFreeforms addObject:description.uppercaseString];
    }
    for (NSString *upperKey in requestedUpperKeys) {
        if ([existingFreeforms containsObject:upperKey]) continue;
        NSString *nativeAtom = nil;
        NSString *canonical = MP4CanonicalPropertyKeyForNativeAtomAlias(upperKey, &nativeAtom);
        if (canonical.length) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:9285
                                         userInfo:@{
                                             NSLocalizedDescriptionKey : [NSString stringWithFormat:
                                                 @"Raw MP4 PropertyMap key '%@' aliases native atom '%@'; use canonical PropertyMap key '%@' or typed MetadataPatch instead of creating a duplicate freeform.",
                                                 upperKey, nativeAtom ?: @"", canonical]
                                         }];
            }
            return NO;
        }
    }
    return YES;
}

static bool IsMP4TrackNumberPairAlias(NSString * _Nullable description)
{
    NSString *normalized = UppercaseTrimmedString(description);
    return normalized && (
        [normalized isEqualToString:@"TRACKNUMBER"] ||
        [normalized isEqualToString:@"TRACK"] ||
        [normalized isEqualToString:@"TRACKTOTAL"] ||
        [normalized isEqualToString:@"TOTALTRACKS"]
    );
}

static bool IsMP4DiscNumberPairAlias(NSString * _Nullable description)
{
    NSString *normalized = UppercaseTrimmedString(description);
    return normalized && (
        [normalized isEqualToString:@"DISCNUMBER"] ||
        [normalized isEqualToString:@"DISC"] ||
        [normalized isEqualToString:@"DISCTOTAL"] ||
        [normalized isEqualToString:@"TOTALDISCS"]
    );
}

static void RemoveRecognizedMP4NumberPairFreeformItems(TagLib::MP4::Tag *tag,
                                                        bool removeTrackAliases,
                                                        bool removeDiscAliases)
{
    if (!tag || (!removeTrackAliases && !removeDiscAliases)) return;

    TagLib::StringList keysToRemove;
    const TagLib::MP4::ItemMap &items = tag->itemMap();
    for (auto iterator = items.begin(); iterator != items.end(); ++iterator) {
        NSString *description = MP4FreeformDescriptionForItemKey(iterator->first);
        if ((removeTrackAliases && IsMP4TrackNumberPairAlias(description)) ||
            (removeDiscAliases && IsMP4DiscNumberPairAlias(description))) {
            keysToRemove.append(iterator->first);
        }
    }
    for (const TagLib::String &key : keysToRemove) {
        tag->removeItem(key);
    }
}

static void SetPropertyMapString(TagLib::PropertyMap &properties,
                                 const char *key,
                                 NSString * _Nullable value)
{
    if (!key) return;

    NSString *trimmed = TrimmedStringOrNil(value);
    if (!trimmed) {
        properties.erase(key);
        return;
    }

    TagLib::StringList values;
    values.append(NSStringToTagString(trimmed));
    properties.replace(key, values);
}

static void SetPropertyMapNumberText(TagLib::PropertyMap &properties,
                                     const char *key,
                                     NSString * _Nullable value)
{
    SetPropertyMapString(properties, key, value);
}

static void ParseNumberPairFromNSString(NSString *text,
                                        NSInteger &number,
                                        NSInteger &total,
                                        NSInteger &padWidth);

static NSInteger PropertyMapNumberTotal(TagLib::PropertyMap properties,
                                        const char *numberKey,
                                        const char *primaryTotalKey,
                                        const char *alternateTotalKey)
{
    if (numberKey && properties.contains(numberKey)) {
        NSInteger number = 0;
        NSInteger total = 0;
        NSInteger padWidth = 0;
        ParseNumberPairFromNSString(
            TrimmedStringOrNil(TagStringToNSString(properties[numberKey].toString(", "))),
            number,
            total,
            padWidth
        );
        if (total > 0) {
            return total;
        }
    }

    if (primaryTotalKey && properties.contains(primaryTotalKey)) {
        return ExtractNumber(properties[primaryTotalKey].toString(", "));
    }

    if (alternateTotalKey && properties.contains(alternateTotalKey)) {
        return ExtractNumber(properties[alternateTotalKey].toString(", "));
    }

    return 0;
}

static void SetPropertyMapDynamicString(TagLib::PropertyMap &properties,
                                        NSString * _Nullable key,
                                        NSString * _Nullable value)
{
    NSString *trimmedKey = TrimmedStringOrNil(key);
    if (!trimmedKey) {
        return;
    }

    TagLib::String dynamicKey(trimmedKey.UTF8String, TagLib::String::UTF8);
    NSString *trimmedValue = TrimmedStringOrNil(value);
    if (!trimmedValue) {
        properties.erase(dynamicKey);
        return;
    }

    TagLib::StringList values;
    values.append(NSStringToTagString(trimmedValue));
    properties.replace(dynamicKey, values);
}

static void SetCustomMetadataField(TagLibAudioMetadata *metadata,
                                   NSString * _Nullable key,
                                   NSString * _Nullable value)
{
    if (!metadata) {
        return;
    }

    NSString *trimmedKey = TrimmedStringOrNil(key);
    NSString *trimmedValue = TrimmedStringOrNil(value);
    if (!trimmedKey || !trimmedValue || IsKnownMetadataFieldKey(trimmedKey)) {
        return;
    }

    NSMutableDictionary<NSString *, NSString *> *customFields =
        metadata.customFields ? [metadata.customFields mutableCopy] : [NSMutableDictionary dictionary];
    customFields[trimmedKey] = trimmedValue;
    metadata.customFields = customFields.count > 0 ? [customFields copy] : nil;
}

static void MergeCustomPropertyMapFields(const TagLib::PropertyMap &properties,
                                         TagLibAudioMetadata *metadata)
{
    if (!metadata || properties.isEmpty()) {
        return;
    }

    for (const auto &[key, values] : properties) {
        if (values.isEmpty()) {
            continue;
        }

        NSString *fieldKey = TrimmedStringOrNil(TagStringToNSString(key));
        if (!fieldKey || IsKnownMetadataFieldKey(fieldKey)) {
            continue;
        }

        NSString *fieldValue = TrimmedStringOrNil(TagStringToNSString(values.toString("; ")));
        SetCustomMetadataField(metadata, fieldKey, fieldValue);
    }
}

static void ApplyCustomFieldsToPropertyMap(TagLib::PropertyMap &properties,
                                           NSDictionary<NSString *, NSString *> * _Nullable customFields)
{
    if (!customFields || customFields.count == 0) {
        return;
    }

    for (NSString *key in customFields) {
        if (IsKnownMetadataFieldKey(key)) {
            continue;
        }

        const auto nativeKey = NSStringToTagString(key).upper();
        if (properties.contains(nativeKey)) {
            NSString *projection = TrimmedStringOrNil(TagStringToNSString(properties[nativeKey].toString("; ")));
            if ([projection ?: @"" isEqualToString:TrimmedStringOrNil(customFields[key]) ?: @""]) continue;
        }
        SetPropertyMapDynamicString(properties, key, customFields[key]);
    }
}

static bool ParseExplicitTagValue(const TagLib::String &value,
                                  TagLibExplicitAdvisory &advisory)
{
    if (value.isEmpty()) {
        return false;
    }

    TagLib::String upper = value.upper();
    std::string raw = upper.to8Bit(true);

    if (upper == "EXPLICIT" || upper == "TRUE" || upper == "YES") {
        advisory = TagLibExplicitAdvisoryExplicit;
        return true;
    }

    if (upper == "CLEAN") {
        advisory = TagLibExplicitAdvisoryClean;
        return true;
    }

    if (upper == "FALSE" || upper == "NO" || upper == "NONE") {
        advisory = TagLibExplicitAdvisoryNotExplicit;
        return true;
    }

    if (raw == "1") {
        advisory = TagLibExplicitAdvisoryExplicit;
        return true;
    }

    if (raw == "2") {
        advisory = TagLibExplicitAdvisoryClean;
        return true;
    }

    if (raw == "0") {
        advisory = TagLibExplicitAdvisoryNotExplicit;
        return true;
    }

    return false;
}

static NSString * _Nullable SerializedExplicitAdvisoryValue(TagLibExplicitAdvisory advisory);

static void SetParsedExplicitAdvisory(TagLibAudioMetadata *metadata,
                                      TagLibExplicitAdvisory advisory)
{
    metadata.explicitAdvisory = advisory;
    // Known 0/1/2 values are fully represented by the semantic state; only an
    // unrepresentable native code needs separate raw provenance.
    metadata.explicitAdvisoryRawValue = nil;
}

static void SetExplicitAdvisoryFromRawValue(TagLibAudioMetadata *metadata,
                                            const TagLib::String &value)
{
    TagLibExplicitAdvisory advisory = TagLibExplicitAdvisoryUnspecified;
    if (ParseExplicitTagValue(value, advisory)) {
        SetParsedExplicitAdvisory(metadata, advisory);
        return;
    }
    // Unknown historic codes (for example 4) stay raw. Do not recode them as
    // clean, explicit, or absent.
    metadata.explicitAdvisory = TagLibExplicitAdvisoryUnspecified;
    metadata.explicitAdvisoryRawValue = TagStringToNSString(value);
}

static NSString * _Nullable SerializedExplicitAdvisoryValue(TagLibExplicitAdvisory advisory)
{
    switch (advisory) {
        case TagLibExplicitAdvisoryNotExplicit: return @"0";
        case TagLibExplicitAdvisoryExplicit: return @"1";
        case TagLibExplicitAdvisoryClean: return @"2";
        case TagLibExplicitAdvisoryUnspecified: return nil;
    }
}

static NSString * _Nullable SerializedExplicitAdvisory(TagLibAudioMetadata *metadata)
{
    if (metadata.explicitAdvisory == TagLibExplicitAdvisoryUnspecified) {
        NSString *raw = TrimmedStringOrNil(metadata.explicitAdvisoryRawValue);
        if (raw) return raw;
    }
    return SerializedExplicitAdvisoryValue(metadata.explicitAdvisory);
}

static void ApplyExplicitPropertyKeys(const TagLib::PropertyMap &properties,
                                      TagLibAudioMetadata *metadata)
{
    if (!metadata || properties.isEmpty()) return;

    static const char *kExplicitKeys[] = {
        "ITUNESADVISORY",
        "ADVISORY",
        "EXPLICITCONTENT",
        "EXPLICIT"
    };

    for (const char *key : kExplicitKeys) {
        if (!properties.contains(key) || properties[key].isEmpty()) {
            continue;
        }

        for (const auto &explicitCandidate : properties[key]) {
            TagLibExplicitAdvisory explicitValue = TagLibExplicitAdvisoryUnspecified;
            SetExplicitAdvisoryFromRawValue(metadata, explicitCandidate);
            if (ParseExplicitTagValue(explicitCandidate, explicitValue)) {
                return;
            }
        }
    }
}

static bool ApplyKnownCustomMetadataField(NSString * _Nullable key,
                                          NSString * _Nullable value,
                                          TagLibAudioMetadata *metadata)
{
    if (!metadata) {
        return false;
    }

    NSString *normalizedKey = UppercaseTrimmedString(key);
    NSString *trimmedValue = TrimmedStringOrNil(value);
    if (!normalizedKey) {
        return false;
    }

    if ([normalizedKey isEqualToString:@"RELEASETYPE"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ ALBUM TYPE"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ_ALBUMTYPE"]) {
        metadata.releaseType = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"RELEASESTATUS"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ ALBUM STATUS"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ_ALBUMSTATUS"]) {
        metadata.releaseStatus = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"BARCODE"] ||
        [normalizedKey isEqualToString:@"UPC"] ||
        [normalizedKey isEqualToString:@"EAN"]) {
        metadata.barcode = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"CATALOGNUMBER"] ||
        [normalizedKey isEqualToString:@"CATALOG NUMBER"] ||
        [normalizedKey isEqualToString:@"CATALOG"]) {
        metadata.catalogNumber = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"RELEASECOUNTRY"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ ALBUM RELEASE COUNTRY"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ_ALBUMRELEASECOUNTRY"]) {
        metadata.releaseCountry = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ARTISTTYPE"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ ARTIST TYPE"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ_ARTISTTYPE"]) {
        metadata.artistType = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"MUSICBRAINZ ARTIST ID"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ ARTISTID"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ_ARTISTID"]) {
        metadata.musicBrainzArtistId = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"MUSICBRAINZ ALBUM ID"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ ALBUMID"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ_ALBUMID"]) {
        metadata.musicBrainzAlbumId = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"MUSICBRAINZ ALBUM ARTIST ID"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ ALBUMARTISTID"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ_ALBUMARTISTID"]) {
        metadata.musicBrainzAlbumArtistId = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"MUSICBRAINZ TRACK ID"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ TRACKID"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ_TRACKID"]) {
        metadata.musicBrainzTrackId = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"MUSICBRAINZ RELEASE GROUP ID"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ RELEASEGROUPID"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ_RELEASEGROUPID"]) {
        metadata.musicBrainzReleaseGroupId = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"MUSICBRAINZ RELEASE TRACK ID"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ RELEASETRACKID"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ_RELEASETRACKID"]) {
        metadata.musicBrainzReleaseTrackId = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"MUSICBRAINZ WORK ID"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ WORKID"] ||
        [normalizedKey isEqualToString:@"MUSICBRAINZ_WORKID"]) {
        metadata.musicBrainzWorkId = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ACOUSTID ID"] ||
        [normalizedKey isEqualToString:@"ACOUSTID_ID"]) {
        metadata.acoustId = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ACOUSTID FINGERPRINT"] ||
        [normalizedKey isEqualToString:@"ACOUSTID_FINGERPRINT"]) {
        metadata.acoustIdFingerprint = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"MUSICIP_PUID"] || [normalizedKey isEqualToString:@"MUSICIP PUID"]) {
        metadata.musicIpPuid = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ASIN"]) {
        metadata.asin = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ORIGINALALBUM"]) {
        metadata.originalAlbum = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ORIGINALARTIST"]) {
        metadata.originalArtist = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"LABEL"] ||
        [normalizedKey isEqualToString:@"PUBLISHER"]) {
        metadata.label = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"YEAR"]) {
        metadata.year = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"TRACKNUMBER"] ||
        [normalizedKey isEqualToString:@"TRACK"]) {
        metadata.trackNumberText = PreferredNumberText(metadata.trackNumberText, trimmedValue);
        if (trimmedValue.length > 0) {
            NSInteger trackNum = 0, trackTotal = 0;
            ParseNumberPair(NSStringToTagString(trimmedValue), trackNum, trackTotal);
            if (trackNum > 0) metadata.trackNumber = trackNum;
            if (trackTotal > 0) metadata.totalTracks = trackTotal;
        }
        return true;
    }

    if ([normalizedKey isEqualToString:@"TRACKTOTAL"] ||
        [normalizedKey isEqualToString:@"TOTALTRACKS"]) {
        metadata.totalTracks = trimmedValue.length > 0 ? trimmedValue.integerValue : 0;
        return true;
    }

    if ([normalizedKey isEqualToString:@"DISCNUMBER"] ||
        [normalizedKey isEqualToString:@"DISC"]) {
        metadata.discNumberText = PreferredNumberText(metadata.discNumberText, trimmedValue);
        if (trimmedValue.length > 0) {
            NSInteger discNum = 0, discTotal = 0;
            ParseNumberPair(NSStringToTagString(trimmedValue), discNum, discTotal);
            if (discNum > 0) metadata.discNumber = discNum;
            if (discTotal > 0) metadata.totalDiscs = discTotal;
        }
        return true;
    }

    if ([normalizedKey isEqualToString:@"DISCTOTAL"] ||
        [normalizedKey isEqualToString:@"TOTALDISCS"]) {
        metadata.totalDiscs = trimmedValue.length > 0 ? trimmedValue.integerValue : 0;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ISRC"]) {
        metadata.isrc = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ENCODEDBY"]) {
        metadata.encodedBy = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ENCODING"] || [normalizedKey isEqualToString:@"ENCODERSETTINGS"]) {
        metadata.encoderSettings = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"SUBTITLE"]) {
        metadata.subtitle = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"DISCSUBTITLE"]) {
        metadata.discSubtitle = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"GROUPING"]) {
        metadata.grouping = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"CONTENTGROUP"] ||
        [normalizedKey isEqualToString:@"WM/CONTENTGROUPDESCRIPTION"]) {
        metadata.contentGroup = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ARTISTS"] ||
        [normalizedKey isEqualToString:@"WM/ARTISTS"]) {
        metadata.artists = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"REPLAYGAIN_TRACK_PEAK"]) {
        metadata.replayGainTrackPeak = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"REPLAYGAIN_ALBUM_PEAK"]) {
        metadata.replayGainAlbumPeak = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"LYRICIST"]) {
        metadata.lyricist = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"CONDUCTOR"]) {
        metadata.conductor = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"REMIXER"]) {
        metadata.remixer = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"PRODUCER"]) {
        metadata.producer = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ENGINEER"]) {
        metadata.engineer = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"MOVEMENT"] ||
        [normalizedKey isEqualToString:@"MOVEMENTNAME"]) {
        metadata.movement = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"MOVEMENTNUMBER"]) {
        metadata.movementNumber = trimmedValue.length > 0 ? trimmedValue.integerValue : 0;
        return true;
    }

    if ([normalizedKey isEqualToString:@"MOVEMENTCOUNT"]) {
        metadata.movementCount = trimmedValue.length > 0 ? trimmedValue.integerValue : 0;
        return true;
    }

    if ([normalizedKey isEqualToString:@"WORK"]) {
        metadata.work = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"MOOD"]) {
        metadata.mood = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"LANGUAGE"]) {
        metadata.language = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"INITIALKEY"] ||
        [normalizedKey isEqualToString:@"KEY"]) {
        metadata.musicalKey = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ORIGINAL YEAR"]) {
        metadata.originalReleaseDate = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"MEDIATYPE"] ||
        [normalizedKey isEqualToString:@"MEDIA TYPE"] ||
        [normalizedKey isEqualToString:@"MEDIA"]) {
        metadata.mediaType = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ITUNESALBUMID"]) {
        metadata.itunesAlbumId = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ITUNESARTISTID"]) {
        metadata.itunesArtistId = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ITUNESCATALOGID"]) {
        metadata.itunesCatalogId = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ITUNESGENREID"]) {
        metadata.itunesGenreId = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ITUNESMEDIATYPE"]) {
        metadata.itunesMediaType = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ITUNESPURCHASEDATE"]) {
        metadata.itunesPurchaseDate = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ITUNNORM"]) {
        metadata.itunesNorm = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ITUNSMPB"]) {
        metadata.itunesSmpb = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"REPLAYGAIN_TRACK_GAIN"]) {
        metadata.replayGainTrack = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"REPLAYGAIN_ALBUM_GAIN"]) {
        metadata.replayGainAlbum = trimmedValue;
        return true;
    }

    if ([normalizedKey isEqualToString:@"ITUNESADVISORY"] ||
        [normalizedKey isEqualToString:@"ADVISORY"] ||
        [normalizedKey isEqualToString:@"EXPLICITCONTENT"] ||
        [normalizedKey isEqualToString:@"EXPLICIT"]) {
        TagLib::String explicitString(trimmedValue.UTF8String, TagLib::String::UTF8);
        SetExplicitAdvisoryFromRawValue(metadata, explicitString);
        return true;
    }

    return false;
}

// Schema-known identities that TagLibAudioMetadata does not model as scalar
// properties. A full-model write owns only the fields it can actually set, so
// these owners (and unknown/private owners) must survive a title-only write.
static bool IsUnmodeledKnownMetadataFieldKey(NSString * _Nullable key)
{
    NSString *normalized = UppercaseTrimmedString(key);
    if (!normalized) return false;
    for (NSString *prefix in @[ @"PERFORMER:", @"INVOLVEDPEOPLE:", @"MUSICIANCREDITS:" ]) {
        if ([normalized hasPrefix:prefix]) return true;
    }
    static NSSet<NSString *> *keys = [NSSet setWithArray:@[
        @"PERFORMER", @"INVOLVEDPEOPLE", @"MUSICIANCREDITS",
        @"DIRECTOR", @"ITUNESACCOUNT", @"ITUNESCOMPOSERID", @"ITUNESCOUNTRYID",
        @"ITUNESGAPLESS", @"GAPLESSPLAYBACK", @"ITUNESHDVIDEO", @"HDVIDEO",
        @"ITUNESOWNER", @"OWNER", @"RATE", @"SHOWMOVEMENT", @"SHOWWORKMOVEMENT",
        @"STOREDESCRIPTION", @"TRACKERNAME",
        @"TVEPISODE", @"TVEPISODEID", @"TVNETWORK", @"TVSEASON", @"TVSHOW",
        @"TVSHOWSORT", @"SHOWSORT",
    ]];
    return [keys containsObject:normalized];
}

// True only for a key owned by the scalar full-model writer. Every other key
// (unknown, private provenance, or schema-known but unmodeled) is preserved.
static bool IsGenericModelOwnedPropertyMapKey(NSString * _Nullable key)
{
    if (IsHiddenInternalMetadataFieldKey(key)) return false;
    // Role-qualified collections have no scalar model property. IsKnown treats
    // their "PREFIX:" spellings as known, so reject them before that check.
    if (IsUnmodeledKnownMetadataFieldKey(key)) return false;
    return IsKnownMetadataFieldKey(key);
}

static TagLib::PropertyMap PreservedUnknownPropertyMapEntries(const TagLib::PropertyMap &existingProperties)
{
    TagLib::PropertyMap properties;
    if (existingProperties.isEmpty()) {
        return properties;
    }

    for (const auto &[key, values] : existingProperties) {
        if (values.isEmpty()) {
            continue;
        }

        NSString *fieldKey = TrimmedStringOrNil(TagStringToNSString(key));
        if (!fieldKey) {
            continue;
        }

        if (IsGenericModelOwnedPropertyMapKey(fieldKey)) {
            continue;
        }

        properties.replace(key, values);
    }

    return properties;
}

static TagLib::PropertyMap BuildGenericPropertyMap(
    TagLibAudioMetadata *metadata,
    const TagLib::PropertyMap * _Nullable existingProperties = nullptr
)
{
    TagLib::PropertyMap properties;
    if (existingProperties) {
        properties = PreservedUnknownPropertyMapEntries(*existingProperties);
    }
    if (!metadata) return properties;

    SetPropertyMapString(properties, "TITLE", metadata.title);
    SetPropertyMapString(properties, "ARTIST", metadata.artist);
    SetPropertyMapString(properties, "ALBUM", metadata.album);
    SetPropertyMapString(properties, "COMPOSER", metadata.composer);
    SetPropertyMapString(properties, "GENRE", metadata.genre);
    SetPropertyMapString(properties, "COMMENT", metadata.comment);
    SetPropertyMapString(properties, "ALBUMARTIST", metadata.albumArtist);
    SetPropertyMapString(properties, "YEAR", metadata.year);
    SetPropertyMapString(properties, "DATE", metadata.standaloneDate);
    SetPropertyMapString(properties, "RELEASEDATE", metadata.releaseDate);
    SetPropertyMapString(properties, "ORIGINALDATE", metadata.originalReleaseDate);
    SetPropertyMapString(properties, "COPYRIGHT", metadata.copyright);
    SetPropertyMapString(properties, "LABEL", metadata.label);
    SetPropertyMapString(properties, "LYRICS", metadata.lyrics);
    SetPropertyMapString(properties, "ISRC", metadata.isrc);
    SetPropertyMapString(properties, "ENCODEDBY", metadata.encodedBy);
    SetPropertyMapString(properties, "ENCODING", metadata.encoderSettings);
    SetPropertyMapString(properties, "TITLESORT", metadata.sortTitle);
    SetPropertyMapString(properties, "ARTISTSORT", metadata.sortArtist);
    SetPropertyMapString(properties, "ALBUMSORT", metadata.sortAlbum);
    SetPropertyMapString(properties, "ALBUMARTISTSORT", metadata.sortAlbumArtist);
    SetPropertyMapString(properties, "COMPOSERSORT", metadata.sortComposer);
    SetPropertyMapString(properties, "CONDUCTOR", metadata.conductor);
    SetPropertyMapString(properties, "REMIXER", metadata.remixer);
    SetPropertyMapString(properties, "PRODUCER", metadata.producer);
    SetPropertyMapString(properties, "ENGINEER", metadata.engineer);
    SetPropertyMapString(properties, "LYRICIST", metadata.lyricist);
    SetPropertyMapString(properties, "SUBTITLE", metadata.subtitle);
    SetPropertyMapString(properties, "DISCSUBTITLE", metadata.discSubtitle);
    SetPropertyMapString(properties, "GROUPING", metadata.grouping);
    SetPropertyMapString(properties, "CONTENTGROUP", metadata.contentGroup);
    SetPropertyMapString(properties, "ARTISTS", metadata.artists);
    SetPropertyMapString(properties, "MOVEMENTNAME", metadata.movement);
    SetPropertyMapString(
        properties,
        "MOVEMENTNUMBER",
        metadata.movementNumber > 0 ? [NSString stringWithFormat:@"%ld", (long)metadata.movementNumber] : nil
    );
    SetPropertyMapString(
        properties,
        "MOVEMENTCOUNT",
        metadata.movementCount > 0 ? [NSString stringWithFormat:@"%ld", (long)metadata.movementCount] : nil
    );
    SetPropertyMapString(properties, "WORK", metadata.work);
    SetPropertyMapString(properties, "MOOD", metadata.mood);
    SetPropertyMapString(properties, "LANGUAGE", metadata.language);
    SetPropertyMapString(properties, "INITIALKEY", metadata.musicalKey);
    SetPropertyMapString(properties, "RELEASETYPE", metadata.releaseType);
    SetPropertyMapString(properties, "RELEASESTATUS", metadata.releaseStatus);
    SetPropertyMapString(properties, "BARCODE", metadata.barcode);
    SetPropertyMapString(properties, "CATALOGNUMBER", metadata.catalogNumber);
    SetPropertyMapString(properties, "RELEASECOUNTRY", metadata.releaseCountry);
    SetPropertyMapString(properties, "ASIN", metadata.asin);
    SetPropertyMapString(properties, "ORIGINALALBUM", metadata.originalAlbum);
    SetPropertyMapString(properties, "ORIGINALARTIST", metadata.originalArtist);
    SetPropertyMapString(properties, "MUSICBRAINZ_ARTISTTYPE", metadata.artistType);
    SetPropertyMapString(properties, "MUSICBRAINZ_ARTISTID", metadata.musicBrainzArtistId);
    SetPropertyMapString(properties, "MUSICBRAINZ_ALBUMID", metadata.musicBrainzAlbumId);
    SetPropertyMapString(properties, "MUSICBRAINZ_ALBUMARTISTID", metadata.musicBrainzAlbumArtistId);
    SetPropertyMapString(properties, "MUSICBRAINZ_TRACKID", metadata.musicBrainzTrackId);
    SetPropertyMapString(properties, "MUSICBRAINZ_RELEASEGROUPID", metadata.musicBrainzReleaseGroupId);
    SetPropertyMapString(properties, "MUSICBRAINZ_RELEASETRACKID", metadata.musicBrainzReleaseTrackId);
    SetPropertyMapString(properties, "MUSICBRAINZ_WORKID", metadata.musicBrainzWorkId);
    SetPropertyMapString(properties, "ACOUSTID_ID", metadata.acoustId);
    SetPropertyMapString(properties, "ACOUSTID_FINGERPRINT", metadata.acoustIdFingerprint);
    SetPropertyMapString(properties, "MUSICIP_PUID", metadata.musicIpPuid);
    SetPropertyMapString(properties, "REPLAYGAIN_TRACK_GAIN", metadata.replayGainTrack);
    SetPropertyMapString(properties, "REPLAYGAIN_ALBUM_GAIN", metadata.replayGainAlbum);
    SetPropertyMapString(properties, "REPLAYGAIN_TRACK_PEAK", metadata.replayGainTrackPeak);
    SetPropertyMapString(properties, "REPLAYGAIN_ALBUM_PEAK", metadata.replayGainAlbumPeak);
    SetPropertyMapString(properties, "MEDIA", metadata.mediaType);
    SetPropertyMapString(properties, "ITUNESALBUMID", metadata.itunesAlbumId);
    SetPropertyMapString(properties, "ITUNESARTISTID", metadata.itunesArtistId);
    SetPropertyMapString(properties, "ITUNESCATALOGID", metadata.itunesCatalogId);
    SetPropertyMapString(properties, "ITUNESGENREID", metadata.itunesGenreId);
    SetPropertyMapString(properties, "ITUNESMEDIATYPE", metadata.itunesMediaType);
    SetPropertyMapString(properties, "ITUNESPURCHASEDATE", metadata.itunesPurchaseDate);
    SetPropertyMapString(properties, "ITUNNORM", metadata.itunesNorm);
    SetPropertyMapString(properties, "ITUNSMPB", metadata.itunesSmpb);
    SetPropertyMapString(
        properties,
        "BPM",
        metadata.bpm > 0 ? [NSString stringWithFormat:@"%ld", (long)metadata.bpm] : nil
    );
    SetPropertyMapString(properties, "COMPILATION", metadata.compilation ? @"1" : nil);
    SetPropertyMapString(properties, "ITUNESADVISORY", SerializedExplicitAdvisory(metadata));

    NSString *trackText = BuildPropertyMapNumberTextPreservingFormatting(
        metadata.trackNumberText,
        metadata.trackNumber
    );
    if (!trackText && metadata.trackNumber > 0) {
        trackText = [NSString stringWithFormat:@"%ld", (long)metadata.trackNumber];
    }
    SetPropertyMapNumberText(properties, "TRACKNUMBER", trackText);
    SetPropertyMapString(
        properties,
        "TRACKTOTAL",
        metadata.totalTracks > 0 ? [NSString stringWithFormat:@"%ld", (long)metadata.totalTracks] : nil
    );

    NSString *discText = BuildPropertyMapNumberTextPreservingFormatting(
        metadata.discNumberText,
        metadata.discNumber
    );
    if (!discText && metadata.discNumber > 0) {
        discText = [NSString stringWithFormat:@"%ld", (long)metadata.discNumber];
    }
    SetPropertyMapNumberText(properties, "DISCNUMBER", discText);
    SetPropertyMapString(
        properties,
        "DISCTOTAL",
        metadata.totalDiscs > 0 ? [NSString stringWithFormat:@"%ld", (long)metadata.totalDiscs] : nil
    );
    ApplyCustomFieldsToPropertyMap(properties, metadata.customFields);

    return properties;
}

static NSString *InferredArtworkMimeType(NSData * _Nullable data)
{
    if (data.length >= 3) {
        const unsigned char *bytes = static_cast<const unsigned char *>(data.bytes);
        if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return @"image/jpeg";
    }
    if (data.length >= 8) {
        const unsigned char *bytes = static_cast<const unsigned char *>(data.bytes);
        static const unsigned char png[] = { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A };
        if (memcmp(bytes, png, sizeof(png)) == 0) return @"image/png";
    }
    if (data.length >= 6) {
        const char *bytes = static_cast<const char *>(data.bytes);
        if (memcmp(bytes, "GIF87a", 6) == 0 || memcmp(bytes, "GIF89a", 6) == 0) return @"image/gif";
    }
    if (data.length >= 2) {
        const unsigned char *bytes = static_cast<const unsigned char *>(data.bytes);
        if (bytes[0] == 'B' && bytes[1] == 'M') return @"image/bmp";
    }
    if (data.length >= 4) {
        const unsigned char *bytes = static_cast<const unsigned char *>(data.bytes);
        if ((bytes[0] == 'I' && bytes[1] == 'I' && bytes[2] == 0x2A && bytes[3] == 0x00) ||
            (bytes[0] == 'M' && bytes[1] == 'M' && bytes[2] == 0x00 && bytes[3] == 0x2A)) {
            return @"image/tiff";
        }
    }
    if (data.length >= 12) {
        const char *bytes = static_cast<const char *>(data.bytes);
        if (memcmp(bytes, "RIFF", 4) == 0 && memcmp(bytes + 8, "WEBP", 4) == 0) return @"image/webp";
    }
    return nil;
}

static NSString *NormalizedArtworkMimeType(NSString * _Nullable mimeType,
                                            NSData * _Nullable data)
{
    NSString *trimmed = TrimmedStringOrNil(mimeType);
    if (!trimmed) {
        return InferredArtworkMimeType(data) ?: @"application/octet-stream";
    }

    NSString *lower = trimmed.lowercaseString;
    if ([lower isEqualToString:@"image/jpg"]) {
        return @"image/jpeg";
    }

    return lower;
}

static TagLib::VariantMap BuildBasicPictureComplexProperty(TagLibAudioMetadata *metadata)
{
    TagLib::VariantMap picture;
    picture.insert("data", TagLib::ByteVector((const char *)metadata.artworkData.bytes,
                                               (unsigned int)metadata.artworkData.length));
    picture.insert("mimeType", NSStringToTagString(NormalizedArtworkMimeType(metadata.artworkMimeType,
                                                                              metadata.artworkData)));
    picture.insert("pictureType", NSStringToTagString(@"Front Cover"));
    return picture;
}

static TagLib::List<TagLib::VariantMap> MergingBasicPictureComplexProperties(
    const TagLib::List<TagLib::VariantMap> &existingPictures,
    TagLibAudioMetadata *metadata)
{
    TagLib::List<TagLib::VariantMap> pictures;
    if (!metadata || metadata.artworkData.length == 0) return pictures;

    const TagLib::ByteVector replacementData((const char *)metadata.artworkData.bytes,
                                              (unsigned int)metadata.artworkData.length);
    TagLib::VariantMap replacement = BuildBasicPictureComplexProperty(metadata);
    bool replacedPrimary = false;
    bool hasFrontCover = false;
    for (const auto &picture : existingPictures) {
        const auto type = picture.value("pictureType").value<TagLib::String>();
        if (type.isEmpty() || type.upper() == "FRONT COVER") {
            hasFrontCover = true;
            break;
        }
    }

    for (const auto &existing : existingPictures) {
        TagLib::String pictureType = existing.value("pictureType").value<TagLib::String>();
        TagLib::ByteVector existingData = existing.value("data").value<TagLib::ByteVector>();
        const bool isPrimary = !replacedPrimary &&
            (pictureType.isEmpty() || pictureType.upper() == "FRONT COVER" ||
             (!hasFrontCover && existingData == replacementData));
        if (!isPrimary) {
            pictures.append(existing);
            continue;
        }

        replacedPrimary = true;
        if (existingData == replacementData) {
            // Basic cannot express captions, dimensions, or native picture
            // attributes. A MIME-only correction must retain those values.
            TagLib::VariantMap corrected = existing;
            corrected.insert("mimeType", replacement.value("mimeType"));
            pictures.append(corrected);
        } else {
            pictures.append(replacement);
        }
    }

    if (!replacedPrimary) pictures.prepend(replacement);
    return pictures;
}

template <typename ComplexPropertyTarget>
static bool ApplyPictureComplexProperties(ComplexPropertyTarget *target,
                                          TagLibAudioMetadata *metadata,
                                          NSError **error,
                                          NSInteger clearErrorCode,
                                          NSString *clearErrorMessage,
                                          NSInteger writeErrorCode,
                                          NSString *writeErrorMessage,
                                          NSString *logContext)
{
    if (!target || !metadata) {
        return true;
    }

    if (metadata.removeArtwork) {
        if (!target->setComplexProperties("PICTURE", TagLib::List<TagLib::VariantMap>())) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:clearErrorCode
                                         userInfo:@{ NSLocalizedDescriptionKey : clearErrorMessage }];
            }
            TLog(@"Failed to clear artwork for %@ via complex properties", logContext);
            return false;
        }
    } else if (metadata.artworkData.length > 0) {
        TagLib::List<TagLib::VariantMap> existingPictures = target->complexProperties("PICTURE");
        TagLib::List<TagLib::VariantMap> mergedPictures =
            MergingBasicPictureComplexProperties(existingPictures, metadata);
        if (!target->setComplexProperties("PICTURE", mergedPictures)) {
            if (error) {
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:writeErrorCode
                                         userInfo:@{ NSLocalizedDescriptionKey : writeErrorMessage }];
            }
            TLog(@"Failed to write artwork for %@ via complex properties", logContext);
            return false;
        }
    }

    return true;
}

template <typename ComplexPropertyTarget>
static void ExtractArtworkFromComplexProperties(ComplexPropertyTarget *target,
                                                TagLibAudioMetadata *metadata)
{
    if (!target || !metadata || metadata.artworkData.length > 0) {
        return;
    }

    TagLib::List<TagLib::VariantMap> pictures = target->complexProperties("PICTURE");
    if (pictures.isEmpty()) {
        return;
    }

    TagLib::ByteVector fallbackData;
    NSString *fallbackMimeType = nil;

    for (const auto &picture : pictures) {
        TagLib::ByteVector imageData = picture.value("data").value<TagLib::ByteVector>();
        if (imageData.isEmpty()) {
            continue;
        }

        NSString *mimeType = TagStringToNSString(picture.value("mimeType").value<TagLib::String>());
        TagLib::String pictureType = picture.value("pictureType").value<TagLib::String>();

        if (fallbackData.isEmpty()) {
            fallbackData = imageData;
            fallbackMimeType = mimeType;
        }

        if (pictureType.isEmpty() || pictureType.upper() == "FRONT COVER") {
            metadata.artworkData = [NSData dataWithBytes:imageData.data() length:imageData.size()];
            metadata.artworkMimeType = mimeType;
            return;
        }
    }

    if (!fallbackData.isEmpty()) {
        metadata.artworkData = [NSData dataWithBytes:fallbackData.data() length:fallbackData.size()];
        metadata.artworkMimeType = fallbackMimeType;
    }
}

static void ExtractASFPicture(TagLib::ASF::Tag *tag, TagLibAudioMetadata *metadata)
{
    if (!tag || !metadata || metadata.artworkData.length > 0) return;
    TagLib::ASF::AttributeList pictures = tag->attribute("WM/Picture");
    for (const auto &attribute : pictures) {
        TagLib::ASF::Picture picture = attribute.toPicture();
        if (!picture.isValid() || picture.picture().isEmpty()) continue;
        metadata.artworkData = [NSData dataWithBytes:picture.picture().data() length:picture.picture().size()];
        metadata.artworkMimeType = TagStringToNSString(picture.mimeType());
        if (picture.type() == TagLib::ASF::Picture::FrontCover) {
            return;
        }
    }
}

static void ExtractASFCustomAttributes(TagLib::ASF::Tag *tag, TagLibAudioMetadata *metadata)
{
    if (!tag || !metadata) return;
    // Registered ASF text owners outside the WM namespace are already
    // projected through the native or PropertyMap reader.
    NSSet<NSString *> *modeledNonWMKeys = [NSSet setWithArray:@[
        @"DATE", @"MUSICBRAINZ/ALBUM TYPE", @"MUSICBRAINZ/ALBUM STATUS",
        @"MUSICBRAINZ/ALBUM RELEASE COUNTRY", @"MUSICBRAINZ/ARTIST ID",
        @"MUSICBRAINZ/ALBUM ID", @"MUSICBRAINZ/ALBUM ARTIST ID",
        @"MUSICBRAINZ/TRACK ID", @"MUSICBRAINZ/RELEASE GROUP ID",
        @"MUSICBRAINZ/RELEASE TRACK ID", @"MUSICBRAINZ/WORK ID",
        @"ACOUSTID/ID", @"ACOUSTID/FINGERPRINT", @"MUSICIP/PUID"
    ]];
    // Basic/low-level models are scalar. Keep all Unicode values for an
    // unknown custom key and project them in native order with "; ", matching
    // the generic PropertyMap custom-field display convention. Structured
    // reads retain the individual language/stream-bearing attributes.
    NSMutableDictionary<NSString *, NSMutableArray<NSString *> *> *customValues =
        [NSMutableDictionary dictionary];
    const TagLib::ASF::AttributeListMap &attributes = tag->attributeListMap();
    for (auto it = attributes.begin(); it != attributes.end(); ++it) {
        NSString *key = TagStringToNSString(it->first);
        if (!key) continue;
        NSString *normalized = key.uppercaseString;
        if ([modeledNonWMKeys containsObject:normalized]) continue;
        for (const auto &attribute : it->second) {
            if (attribute.type() != TagLib::ASF::Attribute::UnicodeType) continue;
            NSString *value = TagStringToNSString(attribute.toString());
            if (!value) continue;
            if ([normalized isEqualToString:@"ITUNESADVISORY"] ||
                [normalized isEqualToString:@"ADVISORY"] ||
                [normalized isEqualToString:@"EXPLICITCONTENT"] ||
                [normalized isEqualToString:@"EXPLICIT"]) {
                SetExplicitAdvisoryFromRawValue(metadata, attribute.toString());
                continue;
            }
            if ([normalized hasPrefix:@"WM/"]) {
                ApplyKnownCustomMetadataField(key, value, metadata);
                continue;
            }
            // FFmpeg and other writers may duplicate common fields as custom
            // attributes. They are semantic aliases, not editable custom keys.
            if ([normalized isEqualToString:@"TITLE"]) { if (!metadata.title.length) metadata.title = value; continue; }
            if ([normalized isEqualToString:@"ARTIST"]) { if (!metadata.artist.length) metadata.artist = value; continue; }
            if ([normalized isEqualToString:@"ALBUM"]) { if (!metadata.album.length) metadata.album = value; continue; }
            if ([normalized isEqualToString:@"COMMENT"]) { if (!metadata.comment.length) metadata.comment = value; continue; }
            if ([normalized isEqualToString:@"GENRE"]) { if (!metadata.genre.length) metadata.genre = value; continue; }
            // ReplayGain peaks are known scalar fields but are not WM/-prefixed
            // in common ASF writers. Keep other non-WM names as custom keys.
            if ([normalized isEqualToString:@"REPLAYGAIN_TRACK_PEAK"] ||
                [normalized isEqualToString:@"REPLAYGAIN_ALBUM_PEAK"]) {
                ApplyKnownCustomMetadataField(key, value, metadata);
                continue;
            }
            NSMutableArray<NSString *> *values = customValues[key];
            if (!values) {
                values = [NSMutableArray array];
                customValues[key] = values;
            }
            [values addObject:value];
        }
    }
    if (customValues.count > 0) {
        NSMutableDictionary<NSString *, NSString *> *custom = [NSMutableDictionary dictionary];
        for (NSString *key in customValues) {
            custom[key] = [customValues[key] componentsJoinedByString:@"; "];
        }
        metadata.customFields = [custom copy];
    }
}

// ASF exposes number/total pairs through WM/TrackNumber and WM/PartOfSet;
// TagLib does not persist separate TRACKTOTAL/DISCTOTAL PropertyMap keys.
static void CombineASFNumberTotals(TagLib::PropertyMap &properties)
{
    for (const auto &keys : { std::pair{"TRACKNUMBER", "TRACKTOTAL"},
                             std::pair{"DISCNUMBER", "DISCTOTAL"} }) {
        NSString *total = FirstStringFromProperty(properties, { keys.second });
        if (total) {
            NSString *number = FirstStringFromProperty(properties, { keys.first }) ?: @"0";
            NSString *first = [number componentsSeparatedByString:@"/"].firstObject;
            SetPropertyMapDynamicString(properties, [NSString stringWithUTF8String:keys.first],
                [NSString stringWithFormat:@"%@/%@", first, total]);
        }
        properties.erase(keys.second);
    }
}

static void RemoveASFCommonAttributeAlias(TagLib::ASF::Tag *tag, const char *propertyKey)
{
    const auto attributes = tag->attributeListMap();
    for (const auto &[key, values] : attributes) {
        if (key.upper() == propertyKey) tag->removeItem(key);
    }
}

// Restore exact native YEAR/DATE after PropertyMap operations. TagLib maps
// APE Year and Date to one engine key, so the projection cannot own either.
static void SetExactNativeDateKeys(TagLib::File *file, const TagLib::PropertyMap &dates,
                                   const char *onlyKey = nullptr)
{
    for (const char *key : { "YEAR", "DATE" }) {
        if (onlyKey && std::strcmp(key, onlyKey) != 0) continue;
        auto values = dates;
        const auto list = values[key];
        if (auto *xiph = NativeXiphComment(file)) {
            xiph->removeFields(key);
            for (const auto &value : list) xiph->addField(key, value, false);
        } else if (auto *ape = NativeAPETag(file)) {
            ape->removeItem(key);
            if (!list.isEmpty()) ape->setItem(key, TagLib::APE::Item(key, list));
        }
    }
}

// PropertyMap DATE is a projection of TDRC, not permission to rebuild an
// untouched frame. Detach originals so encoding, arrays, flags and malformed
// text survive engine replay without rendering/cloning through another codec.
static void SetID3PropertiesPreservingNativeDates(TagLib::ID3v2::Tag *tag,
                                                 const TagLib::PropertyMap &properties)
{
    auto before = tag->properties();
    auto requested = properties;
    auto changed = [&](std::initializer_list<const char *> keys) {
        for (const char *key : keys) if (before[key] != requested[key]) return true;
        return false;
    };
    const bool edited[] = {
        changed({ "YEAR", "DATE" }), changed({ "DATE" }),
        changed({ "RELEASEDATE" }), changed({ "ORIGINALDATE", "ORIGINALYEAR" })
    };
    auto dateOwner = [](TagLib::ID3v2::Frame *frame) -> int {
        const auto id = frame->frameID();
        if (id == "TDRC" || id == "TYER") return 0;
        if (id == "TDAT") return 1;
        if (id == "TDRL") return 2;
        if (id == "TDOR" || id == "TORY") return 3;
        auto *text = dynamic_cast<TagLib::ID3v2::UserTextIdentificationFrame *>(frame);
        if (!text) return -1;
        const auto description = text->description().upper();
        if (description == "YEAR") return 0;
        if (description == "DATE") return 1;
        if (description == "RELEASEDATE") return 2;
        if (description == "ORIGINALDATE" || description == "ORIGINALYEAR" || description == "ORIGINAL YEAR") return 3;
        return -1;
    };
    std::vector<std::unique_ptr<TagLib::ID3v2::Frame>> preserved;
    const std::vector<TagLib::ID3v2::Frame *> original(tag->frameList().begin(), tag->frameList().end());
    for (auto *frame : original) {
        const int owner = dateOwner(frame);
        if (owner >= 0 && !edited[owner]) {
            tag->removeFrame(frame, false);
            preserved.emplace_back(frame);
        }
    }
    tag->setProperties(properties);
    const std::vector<TagLib::ID3v2::Frame *> generated(tag->frameList().begin(), tag->frameList().end());
    for (auto *frame : generated) {
        const int owner = dateOwner(frame);
        if (owner >= 0 && !edited[owner]) tag->removeFrame(frame);
    }
    for (auto &frame : preserved) tag->addFrame(frame.release());
}

static void SetPropertiesPreservingNativeDates(TagLib::File *file, const TagLib::PropertyMap &properties,
                                               bool exactDateReplacement = false)
{
    if (HasTrackerCommentSlots(file)) {
        const auto requested = properties.value("COMMENT");
        if (requested != file->properties().value("COMMENT")) {
            if (requested.size() > 1) {
                throw TagLibUnsupportedWritePolicy("A tracker comment accepts one text value");
            }
            ProjectedTrackerComment(*file, requested.isEmpty() ? @"" : TagStringToNSString(requested.front()) ?: @"");
        }
        file->setProperties(properties);
        return;
    }
    if (auto *asf = dynamic_cast<TagLib::ASF::File *>(file)) {
        TagLib::PropertyMap changed;
        const auto current = asf->properties();
        for (const auto &[key, values] : properties) {
            if (current.value(key) != values) changed.replace(key, values);
        }
        ValidateASFTextWrite(*asf, changed, false);
        SetASFPropertiesPreservingUntouchedAttributes(*asf->tag(), properties);
        return;
    }
    if (auto *mp4 = dynamic_cast<TagLib::MP4::File *>(file)) {
        auto *tag = mp4->tag();
        const auto original = tag->itemMap();
        auto before = file->properties();
        auto requested = properties;
        auto changed = [&](std::initializer_list<const char *> keys) {
            for (const char *key : keys) if (before[key] != requested[key]) return true;
            return false;
        };
        const bool edited[] = {
            changed({ "YEAR", "DATE" }), changed({ "DATE" }),
            changed({ "RELEASEDATE" }), changed({ "ORIGINALDATE", "ORIGINAL YEAR", "ORIGINALYEAR" })
        };
        auto dateOwner = [&](const TagLib::String &key) -> int {
            if (key == TagLib::String("\xA9" "day", TagLib::String::Latin1)) return 0;
            NSString *name = MP4FreeformDescriptionForItemKey(key).uppercaseString;
            if ([name isEqualToString:@"DATE"]) return 1;
            if ([name isEqualToString:@"RELEASEDATE"]) return 2;
            if ([name isEqualToString:@"ORIGINALDATE"] || [name isEqualToString:@"ORIGINAL YEAR"]) return 3;
            return -1;
        };
        file->setProperties(properties);
        // Engine DATE conflates ©day and F(DATE). If that projection was not
        // edited, replaying it cannot authorize adding, deleting or rewriting
        // either native owner. Restore exact items, including native absence.
        const auto generated = tag->itemMap();
        for (const auto &[key, item] : generated) {
            const int owner = dateOwner(key);
            if (owner >= 0 && !edited[owner]) tag->removeItem(key);
        }
        for (const auto &[key, item] : original) {
            const int owner = dateOwner(key);
            if (owner >= 0 && !edited[owner]) tag->setItem(key, item);
        }
        return;
    }
    if (auto *mpeg = dynamic_cast<TagLib::MPEG::File *>(file); mpeg && MPEGUsesLegacyDates(*mpeg)) {
        SetMPEGLegacyProperties(*mpeg->ID3v2Tag(true), properties);
        return;
    }
    const auto flacLegacyDates = LegacyFLACID3Dates(file, true);
    auto *ape = NativeAPETag(file, true);
    auto *xiph = NativeXiphComment(file);
    if (!ape && !xiph) {
        if (auto *id3 = NativeID3v2TagForWrite(file)) SetID3PropertiesPreservingNativeDates(id3, properties);
        else file->setProperties(properties);
        return;
    }
    const auto legacyYear = exactDateReplacement ? TagLib::StringList() : AuthoritativeID3v1Year(file);
    const auto apeItems = ape ? ape->itemListMap() : TagLib::APE::ItemListMap();
    const auto xiphFields = xiph ? xiph->fieldListMap() : TagLib::Ogg::FieldListMap();
    auto engineValues = properties;
    engineValues.erase("YEAR");
    engineValues.erase("DATE");
    // The APE-family File setter also edits ID3v1. Address APEv2 directly.
    if (ape) ape->setProperties(engineValues);
    else xiph->setProperties(engineValues);
    if (exactDateReplacement) { SetExactNativeDateKeys(file, properties); return; }
    // Preserve exact spellings, value arrays and native item types, including
    // absence, when a different semantic field is being edited.
    if (ape) {
        ape->removeItem("YEAR"); ape->removeItem("DATE");
        for (const auto &[key, item] : apeItems) {
            if (key.upper() == "YEAR" || key.upper() == "DATE") ape->setItem(item.key(), item);
        }
    } else {
        xiph->removeFields("YEAR"); xiph->removeFields("DATE");
        for (const auto &[key, values] : xiphFields) {
            if (key.upper() == "YEAR" || key.upper() == "DATE") {
                for (const auto &value : values) xiph->addField(key, value, false);
            }
        }
    }
    if (!flacLegacyDates.isEmpty()) SetExactNativeDateKeys(file, flacLegacyDates);
    if (!legacyYear.isEmpty()) {
        TagLib::PropertyMap promoted;
        promoted.replace("YEAR", legacyYear);
        SetExactNativeDateKeys(file, promoted, "YEAR");
    }
}

// Structured properties are a delta. Apply the merged map while preserving
// native date owners that were not supplied, then override only the explicitly
// supplied YEAR/DATE keys so their set, removal or array value is authoritative.
static void SetStructuredPropertiesPreservingNativeDates(
    TagLib::File *file,
    const TagLib::PropertyMap &mergedProperties,
    NSDictionary<NSString *, NSArray<NSString *> *> *explicitProperties)
{
    SetPropertiesPreservingNativeDates(file, mergedProperties);
    if (!NativeXiphComment(file) && !NativeAPETag(file)) return;

    for (NSString *key in explicitProperties ?: @{}) {
        NSString *normalized = key.uppercaseString;
        const bool isYear = [normalized isEqualToString:@"YEAR"];
        const bool isDate = [normalized isEqualToString:@"DATE"];
        if (!isYear && !isDate) continue;
        const char *onlyKey = isYear ? "YEAR" : "DATE";
        TagLib::PropertyMap dates;
        TagLib::StringList values;
        for (NSString *value in explicitProperties[key] ?: @[]) {
            values.append(NSStringToTagString(value));
        }
        dates[NSStringToTagString(normalized)] = values;
        SetExactNativeDateKeys(file, dates, onlyKey);
    }
}

static void SetNativeID3NumberPair(TagLib::ID3v2::Tag *tag, const char *frameID,
                                  NSString *text, NSArray<NSString *> *aliases)
{
    tag->removeFrames(frameID);
    const auto frames = tag->frameList("TXXX");
    for (auto *frame : frames) {
        auto *userText = dynamic_cast<TagLib::ID3v2::UserTextIdentificationFrame *>(frame);
        if (userText && [aliases containsObject:TagStringToNSString(userText->description()).uppercaseString]) {
            tag->removeFrame(frame);
        }
    }
    if (text.length > 0) {
        auto *frame = new TagLib::ID3v2::TextIdentificationFrame(frameID, TagLib::String::UTF8);
        frame->setText(NSStringToTagString(text));
        tag->addFrame(frame);
    }
}

static void ApplyASFCanonicalAttributes(TagLib::ASF::Tag *tag, TagLibAudioMetadata *metadata,
                                         const TagLib::ASF::AttributeListMap &original,
                                         const TagLib::PropertyMap &previous,
                                         const TagLib::PropertyMap &requested)
{
    if (!tag || !metadata) return;
    auto setNative = [&](const char *key, const char *property, NSString * _Nullable value) {
        const auto existing = original.value(key);
        if (existing.size() > 1 && previous.value(property) == requested.value(property)) {
            tag->setAttribute(key, existing);
            return;
        }
        const TagLib::String tagKey(key, TagLib::String::Latin1);
        NSString *trimmed = TrimmedStringOrNil(value);
        if (!trimmed) {
            tag->removeItem(tagKey);
            return;
        }
        TagLib::ASF::AttributeList values = tag->attribute(tagKey);
        TagLib::ASF::Attribute attribute(NSStringToTagString(trimmed));
        if (values.isEmpty()) {
            values.append(attribute);
        } else {
            values.front() = attribute;
        }
        tag->setAttribute(tagKey, values);
    };
    setNative("WM/Year", "YEAR", metadata.year);
    setNative("DATE", "DATE", metadata.standaloneDate);
    setNative("WM/OriginalReleaseYear", "ORIGINALDATE", metadata.originalReleaseDate);
    setNative("WM/ContentGroupDescription", "CONTENTGROUP", metadata.contentGroup);
    setNative("WM/EncodedBy", "ENCODEDBY", metadata.encodedBy);
    setNative("WM/EncodingSettings", "ENCODING", metadata.encoderSettings);
    setNative("WM/ARTISTS", "ARTISTS", metadata.artists);
    setNative("REPLAYGAIN_TRACK_PEAK", "REPLAYGAIN_TRACK_PEAK", metadata.replayGainTrackPeak);
    setNative("REPLAYGAIN_ALBUM_PEAK", "REPLAYGAIN_ALBUM_PEAK", metadata.replayGainAlbumPeak);
    setNative("MusicBrainz/Album Type", "RELEASETYPE", metadata.releaseType);
    setNative("MusicBrainz/Album Status", "RELEASESTATUS", metadata.releaseStatus);
    setNative("MusicBrainz/Album Release Country", "RELEASECOUNTRY", metadata.releaseCountry);
    setNative("MusicBrainz/Artist Id", "MUSICBRAINZ_ARTISTID", metadata.musicBrainzArtistId);
    setNative("MusicBrainz/Album Id", "MUSICBRAINZ_ALBUMID", metadata.musicBrainzAlbumId);
    setNative("MusicBrainz/Album Artist Id", "MUSICBRAINZ_ALBUMARTISTID", metadata.musicBrainzAlbumArtistId);
    setNative("MusicBrainz/Track Id", "MUSICBRAINZ_TRACKID", metadata.musicBrainzTrackId);
    setNative("MusicBrainz/Release Group Id", "MUSICBRAINZ_RELEASEGROUPID", metadata.musicBrainzReleaseGroupId);
    setNative("MusicBrainz/Release Track Id", "MUSICBRAINZ_RELEASETRACKID", metadata.musicBrainzReleaseTrackId);
    setNative("MusicBrainz/Work Id", "MUSICBRAINZ_WORKID", metadata.musicBrainzWorkId);
    setNative("Acoustid/Id", "ACOUSTID_ID", metadata.acoustId);
    setNative("Acoustid/Fingerprint", "ACOUSTID_FINGERPRINT", metadata.acoustIdFingerprint);
    setNative("MusicIP/PUID", "MUSICIP_PUID", metadata.musicIpPuid);
    setNative("WM/Media", "MEDIA", metadata.mediaType);

    const auto attributes = tag->attributeListMap();
    for (const auto &entry : attributes) {
        const auto key = entry.first.upper();
        if (key == TagLib::String("ITUNESADVISORY") ||
            key == TagLib::String("ADVISORY") ||
            key == TagLib::String("EXPLICITCONTENT") ||
            key == TagLib::String("EXPLICIT")) {
            tag->removeItem(entry.first);
        }
    }
    NSString *advisory = SerializedExplicitAdvisory(metadata);
    if (advisory) {
        TagLib::ASF::AttributeList values;
        values.append(TagLib::ASF::Attribute(NSStringToTagString(advisory)));
        tag->setAttribute("ITUNESADVISORY", values);
    }
}

template <typename FileType>
static void ApplyGenericPropertyMapToFile(FileType &file, TagLibAudioMetadata *metadata,
                                          TagLibAudioMetadata *previousASF = nil)
{
    TagLib::PropertyMap existingProperties = file.properties();
    TagLib::PropertyMap properties = BuildGenericPropertyMap(metadata, &existingProperties);
    auto *nativeID3 = NativeID3v2TagForWrite(&file);
    if (nativeID3) {
        for (const char *key : { "YEAR", "DATE", "RELEASEDATE", "ORIGINALDATE" }) properties.erase(key);
    }
    const auto requestedASF = previousASF ? properties : TagLib::PropertyMap();
    const auto previousASFProperties = previousASF ? BuildGenericPropertyMap(previousASF, &existingProperties) : TagLib::PropertyMap();
    TagLib::ASF::AttributeListMap originalASF;
    if (auto *asf = dynamic_cast<TagLib::ASF::File *>(&file)) {
        originalASF = asf->tag()->attributeListMap();
        CombineASFNumberTotals(properties);
        if (previousASF) {
            auto previous = previousASFProperties;
            CombineASFNumberTotals(previous);
            for (const auto &[key, values] : existingProperties) {
                if (values.size() > 1 && previous.value(key) == properties.value(key)) {
                    properties.replace(key, values);
                }
            }
        }
        // ASF's generic PropertyMap replay does not reliably replace existing
        // native attributes whose names differ from the PropertyMap keys.
        // Those fields are written below with setAttribute on the ASF tag.
        for (const char *key : {
            "RELEASETYPE", "RELEASESTATUS", "RELEASECOUNTRY",
            "MUSICBRAINZ_ARTISTID", "MUSICBRAINZ_ALBUMID",
            "MUSICBRAINZ_ALBUMARTISTID", "MUSICBRAINZ_TRACKID",
            "MUSICBRAINZ_RELEASEGROUPID", "MUSICBRAINZ_RELEASETRACKID",
            "MUSICBRAINZ_WORKID", "ACOUSTID_ID", "ACOUSTID_FINGERPRINT",
            "MUSICIP_PUID"
        }) {
            properties.erase(key);
        }
    }
    if (auto *asf = dynamic_cast<TagLib::ASF::File *>(&file)) {
        struct Field { const char *key; TagLib::String current; NSString *desired; };
        const Field fields[] = {
            { "TITLE", asf->tag()->title(), metadata.title },
            { "ARTIST", asf->tag()->artist(), metadata.artist },
            { "ALBUM", asf->tag()->album(), metadata.album },
            { "COMMENT", asf->tag()->comment(), metadata.comment },
            { "GENRE", asf->tag()->genre(), metadata.genre },
        };
        for (const auto &field : fields) {
            if (field.current != NSStringToTagString(field.desired)) RemoveASFCommonAttributeAlias(asf->tag(), field.key);
        }
    }
    SetPropertiesPreservingNativeDates(&file, properties);
    if (auto *xiph = NativeXiphComment(&file)) {
        auto setNative = [&](const char *key, NSString * _Nullable value) {
            NSString *trimmed = TrimmedStringOrNil(value);
            xiph->removeFields(key);
            if (trimmed) xiph->addField(key, NSStringToTagString(trimmed), false);
        };
        setNative("YEAR", metadata.year);
        setNative("DATE", metadata.standaloneDate);
        setNative("RELEASEDATE", metadata.releaseDate);
        setNative("ORIGINALDATE", metadata.originalReleaseDate);
        setNative("CONTENTGROUP", metadata.contentGroup);
        setNative("ARTISTS", metadata.artists);
        setNative("REPLAYGAIN_TRACK_PEAK", metadata.replayGainTrackPeak);
        setNative("REPLAYGAIN_ALBUM_PEAK", metadata.replayGainAlbumPeak);
    } else if (auto *ape = NativeAPETag(&file)) {
        auto setNative = [&](const char *key, NSString * _Nullable value) {
            NSString *trimmed = TrimmedStringOrNil(value);
            ape->removeItem(key);
            if (trimmed) {
                TagLib::StringList values;
                values.append(NSStringToTagString(trimmed));
                ape->setItem(key, TagLib::APE::Item(key, values));
            }
        };
        setNative("YEAR", metadata.year);
        setNative("DATE", metadata.standaloneDate);
        setNative("RELEASEDATE", metadata.releaseDate);
        setNative("ORIGINALDATE", metadata.originalReleaseDate);
        setNative("CONTENTGROUP", metadata.contentGroup);
        setNative("ARTISTS", metadata.artists);
        setNative("REPLAYGAIN_TRACK_PEAK", metadata.replayGainTrackPeak);
        setNative("REPLAYGAIN_ALBUM_PEAK", metadata.replayGainAlbumPeak);
        auto setNumber = [&](const char *key, NSString * _Nullable text) {
            ape->removeItem(key);
            NSString *trimmed = TrimmedStringOrNil(text);
            if (trimmed) {
                TagLib::StringList values;
                values.append(NSStringToTagString(trimmed));
                ape->setItem(key, TagLib::APE::Item(key, values));
            }
        };
        ape->removeItem("TRACKNUMBER");
        ape->removeItem("DISCNUMBER");
        setNumber("TRACK", BuildNumberTextPreservingFormatting(
            metadata.trackNumberText, metadata.trackNumber, metadata.totalTracks));
        setNumber("TRACKTOTAL", metadata.totalTracks > 0
            ? [NSString stringWithFormat:@"%ld", (long)metadata.totalTracks] : nil);
        setNumber("DISC", BuildNumberTextPreservingFormatting(
            metadata.discNumberText, metadata.discNumber, metadata.totalDiscs));
        setNumber("DISCTOTAL", metadata.totalDiscs > 0
            ? [NSString stringWithFormat:@"%ld", (long)metadata.totalDiscs] : nil);
    }
    if (auto *asfFile = dynamic_cast<TagLib::ASF::File *>(&file)) {
        ApplyASFCanonicalAttributes(asfFile->tag(), metadata, originalASF, previousASFProperties, requestedASF);
    }
    if (auto *id3 = nativeID3) {
        SetVersionedID3v2TextFrames(id3, metadata.year, @"TYER", @"TDRC");
        SetVersionedID3v2TextFrames(id3, metadata.standaloneDate, @"TDAT", nil, @"DATE");
        SetVersionedID3v2TextFrames(id3, metadata.originalReleaseDate, @"TORY", @"TDOR");
        SetVersionedID3v2TextFrames(id3, metadata.releaseDate, @"TDRL", @"TDRL");
        SetNativeID3NumberPair(id3, "TRCK",
            BuildNumberTextPreservingFormatting(metadata.trackNumberText, metadata.trackNumber, metadata.totalTracks),
            @[ @"TRACKTOTAL", @"TOTALTRACKS" ]);
        SetNativeID3NumberPair(id3, "TPOS",
            BuildNumberTextPreservingFormatting(metadata.discNumberText, metadata.discNumber, metadata.totalDiscs),
            @[ @"DISCTOTAL", @"TOTALDISCS" ]);
        SetNativeID3NumberPair(id3, "MVIN",
            BuildTRCKString(metadata.movementNumber, metadata.movementCount, 0),
            @[ @"MOVEMENTNUMBER", @"MOVEMENTCOUNT" ]);
    }
}

static TagLib::PropertyMap BuildRawPropertyMap(NSDictionary<NSString *, NSString *> *properties)
{
    TagLib::PropertyMap propertyMap;

    if (!properties || properties.count == 0) {
        return propertyMap;
    }

    for (NSString *key in properties) {
        NSString *trimmedKey = TrimmedStringOrNil(key);
        NSString *trimmedValue = TrimmedStringOrNil(properties[key]);
        if (!trimmedKey || !trimmedValue) {
            continue;
        }

        SetPropertyMapDynamicString(propertyMap, trimmedKey, trimmedValue);
    }

    return propertyMap;
}

static TagLib::PropertyMap BuildRawPropertyMapValues(NSDictionary<NSString *, NSArray<NSString *> *> *properties,
                                                       const TagLib::PropertyMap *existing = nullptr)
{
    TagLib::PropertyMap propertyMap;

    if (!properties || properties.count == 0) {
        return propertyMap;
    }

    for (NSString *key in properties) {
        NSString *trimmedKey = TrimmedStringOrNil(key);
        if (!trimmedKey || IsHiddenInternalMetadataFieldKey(trimmedKey)) {
            continue;
        }

        TagLib::StringList exact;
        for (NSString *value in properties[key] ?: @[]) exact.append(NSStringToTagString(value));
        const auto nativeKey = NSStringToTagString(trimmedKey).upper();
        if (existing && existing->contains(nativeKey) && (*existing)[nativeKey] == exact) {
            // A whole-map read/modify/write must not normalize an unchanged
            // array merely because the scalar legacy encoder trims new input.
            propertyMap.replace(nativeKey, exact);
            continue;
        }
        TagLib::StringList values;
        for (NSString *value in properties[key] ?: @[]) {
            NSString *trimmedValue = TrimmedStringOrNil(value);
            if (trimmedValue) {
                values.append(NSStringToTagString(trimmedValue));
            }
        }

        if (!values.isEmpty()) {
            propertyMap.replace(NSStringToTagString(trimmedKey), values);
        }
    }

    return propertyMap;
}

// Merge only explicitly supplied PropertyMap keys into an existing map.
// Unlike BuildRawPropertyMapValues(), this preserves every omitted key,
// including keys that are not surfaced by the package's visible projections.
static TagLib::PropertyMap MergedRawPropertyMapValues(
    const TagLib::PropertyMap &existing,
    NSDictionary<NSString *, NSArray<NSString *> *> *properties)
{
    TagLib::PropertyMap propertyMap = existing;

    if (!properties || properties.count == 0) {
        return propertyMap;
    }

    for (NSString *key in properties) {
        NSString *trimmedKey = TrimmedStringOrNil(key);
        if (!trimmedKey || IsHiddenInternalMetadataFieldKey(trimmedKey)) {
            continue;
        }
        if ([trimmedKey rangeOfString:@"\0"].location != NSNotFound) {
            continue;
        }

        TagLib::StringList values;
        for (NSString *value in properties[key] ?: @[]) {
            NSString *trimmedValue = TrimmedStringOrNil(value);
            if (!trimmedValue || [trimmedValue rangeOfString:@"\0"].location != NSNotFound) {
                continue;
            }
            values.append(NSStringToTagString(trimmedValue));
        }

        TagLib::String tagKey = NSStringToTagString(trimmedKey);
        if (values.isEmpty()) {
            propertyMap.erase(tagKey);
        } else {
            propertyMap.replace(tagKey, values);
        }
    }

    return propertyMap;
}

static void AppendRawPropertyEntries(NSMutableArray<NSDictionary<NSString *, NSObject *> *> *propertiesOut,
                                     const TagLib::PropertyMap &propertyMap)
{
    if (!propertiesOut) {
        return;
    }

    for (auto pit = propertyMap.begin(); pit != propertyMap.end(); ++pit) {
        NSString *nsKey = TagStringToNSString(pit->first) ?: @"";
        if (IsHiddenInternalMetadataFieldKey(nsKey)) {
            continue;
        }

        NSMutableArray<NSString *> *values = [NSMutableArray array];
        for (auto vit = pit->second.begin(); vit != pit->second.end(); ++vit) {
            [values addObject:(TagStringToNSString(*vit) ?: @"")];
        }
        NSString *joined = values.count ? [values componentsJoinedByString:@"; "] : @"";
        [propertiesOut addObject:@{ @"key": nsKey, @"value": joined, @"values": values, @"count": @(values.count) }];
    }
}

static NSString * _Nullable BuildTRCKString(NSInteger trackNumber, NSInteger totalTracks, NSInteger padWidth);
static NSString * _Nullable BuildPropertyMapNumberTextPreservingFormatting(NSString * _Nullable existingText,
                                                                           NSInteger number);
