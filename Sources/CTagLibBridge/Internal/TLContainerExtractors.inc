static void ExtractID3v2Metadata(TagLib::ID3v2::Tag* tag, TagLibAudioMetadata* metadata) {
    if (!tag) return;

    // Prefer ID3v2's basic fields over any generic/ID3v1 fallback values that may
    // have been populated earlier through FileRef.tag() or the file property map.
    ApplyPreferredBasicTagMetadata(tag, metadata);
    // DATE in the engine map can be TDRC's YEAR projection. Read each
    // independent native slot, including absence, before exposing the model.
    metadata.year = nil;
    metadata.standaloneDate = nil;
    metadata.releaseDate = nil;
    metadata.originalReleaseDate = nil;

    const TagLib::ID3v2::FrameList& frames = tag->frameList();
    std::map<std::string, int> ranks;
    auto takeText = [&](const char *slot, int rank, NSString * _Nullable candidate, void (^assign)(NSString *)) {
        if (!candidate.length) return;
        auto it = ranks.find(slot);
        if (it != ranks.end() && it->second <= rank) return;
        ranks[slot] = rank;
        assign(candidate);
    };

    bool hasNativeTRCK = false;
    bool nativeTRCKHasSlash = false;
    bool hasNativeTPOS = false;
    bool nativeTPOSHasSlash = false;
    bool hasNativeMVIN = false;
    bool nativeMVINHasSlash = false;
    int trackNumberRank = INT_MAX;
    int trackTotalRank = INT_MAX;
    int discNumberRank = INT_MAX;
    int discTotalRank = INT_MAX;
    int movementNumberRank = INT_MAX;
    int movementCountRank = INT_MAX;
    int advisoryRank = INT_MAX;

    // Pass 1: Canonical native ID3v2 frames (rank 0) take precedence over any
    // synonymous TXXX alias regardless of physical frame order or TagLib's
    // merged PropertyMap projection.
    for (auto it = frames.begin(); it != frames.end(); ++it) {
        TagLib::ID3v2::Frame* frame = *it;
        if (!frame) continue;
        if (dynamic_cast<TagLib::ID3v2::UserTextIdentificationFrame*>(frame)) {
            continue;
        }
        TagLib::ByteVector frameID = frame->frameID();
        std::string frameIDStr(frameID.data(), frameID.size());

        if (auto ufidFrame = dynamic_cast<TagLib::ID3v2::UniqueFileIdentifierFrame*>(frame)) {
            if (ufidFrame->owner() == "http://musicbrainz.org" && !ufidFrame->identifier().isEmpty()) {
                TagLib::String idString(ufidFrame->identifier(), TagLib::String::UTF8);
                NSString *mbTrack = TrimmedStringOrNil(TagStringToNSString(idString));
                takeText("musicBrainzTrackId", 0, mbTrack, ^(NSString *v) { metadata.musicBrainzTrackId = v; });
            }
        }
        // Text identification frames
        else if (auto textFrame = dynamic_cast<TagLib::ID3v2::TextIdentificationFrame*>(frame)) {
            TagLib::StringList fieldList = textFrame->fieldList();
            if (fieldList.isEmpty()) continue;

            TagLib::String value = fieldList.toString(", ");
            NSString *nsValue = TagStringToNSString(value);

            if (frameIDStr == "TIT2") {
                takeText("title", 0, nsValue, ^(NSString *v) { metadata.title = v; });
            }
            else if (frameIDStr == "TPE1") {
                takeText("artist", 0, nsValue, ^(NSString *v) { metadata.artist = v; });
            }
            else if (frameIDStr == "TALB") {
                takeText("album", 0, nsValue, ^(NSString *v) { metadata.album = v; });
            }
            else if (frameIDStr == "TCOM") {
                takeText("composer", 0, nsValue, ^(NSString *v) { metadata.composer = v; });
            }
            else if (frameIDStr == "TCON") {
                takeText("genre", 0, nsValue, ^(NSString *v) { metadata.genre = v; });
            }
            // Track number
            else if (frameIDStr == "TRCK") {
                if (!hasNativeTRCK) {
                    hasNativeTRCK = true;
                    nativeTRCKHasSlash = value.find("/") != -1;
                    NSInteger trackNum = 0, trackTotal = 0;
                    ParseNumberPair(value, trackNum, trackTotal);
                    metadata.trackNumberText = nsValue;
                    metadata.trackNumber = trackNum;
                    metadata.totalTracks = trackTotal;
                    trackNumberRank = 0;
                    if (nativeTRCKHasSlash) trackTotalRank = 0;
                }
            }
            // Disc number
            else if (frameIDStr == "TPOS") {
                if (!hasNativeTPOS) {
                    hasNativeTPOS = true;
                    nativeTPOSHasSlash = value.find("/") != -1;
                    NSInteger discNum = 0, discTotal = 0;
                    ParseNumberPair(value, discNum, discTotal);
                    metadata.discNumberText = nsValue;
                    metadata.discNumber = discNum;
                    metadata.totalDiscs = discTotal;
                    discNumberRank = 0;
                    if (nativeTPOSHasSlash) discTotalRank = 0;
                }
            }
            // BPM
            else if (frameIDStr == "TBPM") {
                if (ranks.find("bpm") == ranks.end()) {
                    ranks["bpm"] = 0;
                    metadata.bpm = value.toInt();
                }
            }
            // Album Artist
            else if (frameIDStr == "TPE2") {
                takeText("albumArtist", 0, nsValue, ^(NSString *v) { metadata.albumArtist = v; });
            }
            // Sort fields
            else if (frameIDStr == "TSOT") {
                takeText("sortTitle", 0, nsValue, ^(NSString *v) { metadata.sortTitle = v; });
            }
            else if (frameIDStr == "TSOP") {
                takeText("sortArtist", 0, nsValue, ^(NSString *v) { metadata.sortArtist = v; });
            }
            else if (frameIDStr == "TSOA") {
                takeText("sortAlbum", 0, nsValue, ^(NSString *v) { metadata.sortAlbum = v; });
            }
            else if (frameIDStr == "TSO2") {
                takeText("sortAlbumArtist", 0, nsValue, ^(NSString *v) { metadata.sortAlbumArtist = v; });
            }
            else if (frameIDStr == "TSOC") {
                takeText("sortComposer", 0, nsValue, ^(NSString *v) { metadata.sortComposer = v; });
            }
            // Date fields
            else if (frameIDStr == "TDRL") {
                takeText("releaseDate", 0, nsValue, ^(NSString *v) { metadata.releaseDate = v; });
            }
            else if (frameIDStr == "TDRC") {
                // Preserve the complete stored text; Year is not a
                // four-character projection.
                takeText("year", 0, nsValue, ^(NSString *v) { metadata.year = v; });
            }
            else if (frameIDStr == "TYER") {
                takeText("year", 1, nsValue, ^(NSString *v) { metadata.year = v; });
            }
            else if (frameIDStr == "TDAT") {
                takeText("standaloneDate", 0, nsValue, ^(NSString *v) { metadata.standaloneDate = v; });
            }
            else if (frameIDStr == "TDOR") {
                takeText("originalReleaseDate", 0, nsValue, ^(NSString *v) { metadata.originalReleaseDate = v; });
            }
            else if (frameIDStr == "TORY") {
                takeText("originalReleaseDate", 1, nsValue, ^(NSString *v) { metadata.originalReleaseDate = v; });
            }
            // Personnel
            else if (frameIDStr == "TPE3") {
                takeText("conductor", 0, nsValue, ^(NSString *v) { metadata.conductor = v; });
            }
            else if (frameIDStr == "TPE4") {
                takeText("remixer", 0, nsValue, ^(NSString *v) { metadata.remixer = v; });
            }
            else if (frameIDStr == "TEXT") {
                takeText("lyricist", 0, nsValue, ^(NSString *v) { metadata.lyricist = v; });
            }
            else if (frameIDStr == "TPUB") {
                takeText("label", 0, nsValue, ^(NSString *v) { metadata.label = v; });
            }
            else if (frameIDStr == "TENC") {
                takeText("encodedBy", 0, nsValue, ^(NSString *v) { metadata.encodedBy = v; });
            }
            else if (frameIDStr == "TSSE") {
                takeText("encoderSettings", 0, nsValue, ^(NSString *v) { metadata.encoderSettings = v; });
            }
            else if (frameIDStr == "TSRC") {
                takeText("isrc", 0, nsValue, ^(NSString *v) { metadata.isrc = v; });
            }
            else if (frameIDStr == "TCOP") {
                takeText("copyright", 0, nsValue, ^(NSString *v) { metadata.copyright = v; });
            }
            else if (frameIDStr == "TIT3") {
                takeText("subtitle", 0, nsValue, ^(NSString *v) { metadata.subtitle = v; });
            }
            else if (frameIDStr == "TIT1") {
                takeText("contentGroup", 0, nsValue, ^(NSString *v) { metadata.contentGroup = v; });
            }
            else if (frameIDStr == "GRP1") {
                takeText("grouping", 0, nsValue, ^(NSString *v) { metadata.grouping = v; });
            }
            else if (frameIDStr == "TLAN") {
                takeText("language", 0, nsValue, ^(NSString *v) { metadata.language = v; });
            }
            else if (frameIDStr == "TKEY") {
                takeText("musicalKey", 0, nsValue, ^(NSString *v) { metadata.musicalKey = v; });
            }
            else if (frameIDStr == "TMOO") {
                takeText("mood", 0, nsValue, ^(NSString *v) { metadata.mood = v; });
            }
            else if (frameIDStr == "TMED") {
                takeText("mediaType", 0, nsValue, ^(NSString *v) { metadata.mediaType = v; });
            }
            else if (frameIDStr == "MVNM") {
                takeText("movement", 0, nsValue, ^(NSString *v) { metadata.movement = v; });
            }
            else if (frameIDStr == "MVIN") {
                if (!hasNativeMVIN) {
                    hasNativeMVIN = true;
                    nativeMVINHasSlash = value.find("/") != -1;
                    NSInteger movementNumber = 0, movementCount = 0;
                    ParseNumberPair(value, movementNumber, movementCount);
                    metadata.movementNumber = movementNumber;
                    metadata.movementCount = movementCount;
                    movementNumberRank = 0;
                    if (nativeMVINHasSlash) movementCountRank = 0;
                }
            }
            else if (frameIDStr == "TSST") {
                takeText("discSubtitle", 0, nsValue, ^(NSString *v) { metadata.discSubtitle = v; });
            }
            else if (frameIDStr == "TOAL") {
                takeText("originalAlbum", 0, nsValue, ^(NSString *v) { metadata.originalAlbum = v; });
            }
            else if (frameIDStr == "TOPE") {
                takeText("originalArtist", 0, nsValue, ^(NSString *v) { metadata.originalArtist = v; });
            }
            // Compilation flag
            else if (frameIDStr == "TCMP") {
                if (ranks.find("compilation") == ranks.end()) {
                    ranks["compilation"] = 0;
                    metadata.compilation = (value == "1");
                }
            }
        }
        // Comments
        else if (auto commFrame = dynamic_cast<TagLib::ID3v2::CommentsFrame*>(frame)) {
            takeText("comment", 0, TagStringToNSString(commFrame->text()), ^(NSString *v) { metadata.comment = v; });
        }
        // Lyrics
        else if (auto lyricsFrame = dynamic_cast<TagLib::ID3v2::UnsynchronizedLyricsFrame*>(frame)) {
            takeText("lyrics", 0, TagStringToNSString(lyricsFrame->text()), ^(NSString *v) { metadata.lyrics = v; });
        }
        // Attached picture (album art)
        else if (auto picFrame = dynamic_cast<TagLib::ID3v2::AttachedPictureFrame*>(frame)) {
            if (metadata.artworkData == nil &&
                picFrame->type() == TagLib::ID3v2::AttachedPictureFrame::FrontCover) {
                TagLib::ByteVector picData = picFrame->picture();
                metadata.artworkData = [NSData dataWithBytes:picData.data() length:picData.size()];
                metadata.artworkMimeType = TagStringToNSString(picFrame->mimeType());
            }
        }
    }

    // Pass 2: User-defined text frames (TXXX) supply canonical TXXX-owned
    // fields and act as ranked fallbacks only when the corresponding native
    // frame (or explicit total) is absent.
    for (auto it = frames.begin(); it != frames.end(); ++it) {
        auto userFrame = dynamic_cast<TagLib::ID3v2::UserTextIdentificationFrame*>(*it);
        if (!userFrame) continue;

        TagLib::String description = userFrame->description();
        const auto userFields = ID3v2UserTextValues(*userFrame);
        if (userFields.isEmpty()) continue;

        TagLib::String userValue = userFields.toString(", ");
        NSString *descriptionString = TagStringToNSString(description);
        NSString *userValueString = TagStringToNSString(userValue);
        NSString *normalizedKey = UppercaseTrimmedString(descriptionString);
        NSString *trimmedValue = TrimmedStringOrNil(userValueString);
        if (!normalizedKey) continue;

        if ([normalizedKey isEqualToString:@"DATE"]) {
            takeText("standaloneDate", 1, userValueString, ^(NSString *v) { metadata.standaloneDate = v; });
        } else if ([normalizedKey isEqualToString:@"YEAR"]) {
            // Canonical ID3v2 YEAR lives in TDRC/TYER, not TXXX:YEAR.
            continue;
        } else if ([normalizedKey isEqualToString:@"ORIGINALDATE"] || [normalizedKey isEqualToString:@"ORIGINAL YEAR"]) {
            int rank = [normalizedKey isEqualToString:@"ORIGINALDATE"] ? 1 : 2;
            takeText("originalReleaseDate", rank, trimmedValue, ^(NSString *v) { metadata.originalReleaseDate = v; });
        } else if ([normalizedKey isEqualToString:@"LABEL"] || [normalizedKey isEqualToString:@"PUBLISHER"]) {
            int rank = [normalizedKey isEqualToString:@"LABEL"] ? 1 : 2;
            takeText("label", rank, trimmedValue, ^(NSString *v) { metadata.label = v; });
        } else if ([normalizedKey isEqualToString:@"CONDUCTOR"]) {
            takeText("conductor", 1, trimmedValue, ^(NSString *v) { metadata.conductor = v; });
        } else if ([normalizedKey isEqualToString:@"REMIXER"]) {
            takeText("remixer", 1, trimmedValue, ^(NSString *v) { metadata.remixer = v; });
        } else if ([normalizedKey isEqualToString:@"LYRICIST"]) {
            takeText("lyricist", 1, trimmedValue, ^(NSString *v) { metadata.lyricist = v; });
        } else if ([normalizedKey isEqualToString:@"ISRC"]) {
            takeText("isrc", 1, trimmedValue, ^(NSString *v) { metadata.isrc = v; });
        } else if ([normalizedKey isEqualToString:@"ENCODEDBY"]) {
            takeText("encodedBy", 1, trimmedValue, ^(NSString *v) { metadata.encodedBy = v; });
        } else if ([normalizedKey isEqualToString:@"ENCODING"] || [normalizedKey isEqualToString:@"ENCODERSETTINGS"]) {
            int rank = [normalizedKey isEqualToString:@"ENCODING"] ? 1 : 2;
            takeText("encoderSettings", rank, trimmedValue, ^(NSString *v) { metadata.encoderSettings = v; });
        } else if ([normalizedKey isEqualToString:@"SUBTITLE"]) {
            takeText("subtitle", 1, trimmedValue, ^(NSString *v) { metadata.subtitle = v; });
        } else if ([normalizedKey isEqualToString:@"DISCSUBTITLE"]) {
            takeText("discSubtitle", 1, trimmedValue, ^(NSString *v) { metadata.discSubtitle = v; });
        } else if ([normalizedKey isEqualToString:@"GROUPING"]) {
            takeText("grouping", 1, trimmedValue, ^(NSString *v) { metadata.grouping = v; });
        } else if ([normalizedKey isEqualToString:@"CONTENTGROUP"] || [normalizedKey isEqualToString:@"WM/CONTENTGROUPDESCRIPTION"]) {
            int rank = [normalizedKey isEqualToString:@"CONTENTGROUP"] ? 1 : 2;
            takeText("contentGroup", rank, trimmedValue, ^(NSString *v) { metadata.contentGroup = v; });
        } else if ([normalizedKey isEqualToString:@"LANGUAGE"]) {
            takeText("language", 1, trimmedValue, ^(NSString *v) { metadata.language = v; });
        } else if ([normalizedKey isEqualToString:@"INITIALKEY"] || [normalizedKey isEqualToString:@"KEY"]) {
            int rank = [normalizedKey isEqualToString:@"INITIALKEY"] ? 1 : 2;
            takeText("musicalKey", rank, trimmedValue, ^(NSString *v) { metadata.musicalKey = v; });
        } else if ([normalizedKey isEqualToString:@"MOOD"]) {
            takeText("mood", 1, trimmedValue, ^(NSString *v) { metadata.mood = v; });
        } else if ([normalizedKey isEqualToString:@"MEDIA"] || [normalizedKey isEqualToString:@"MEDIATYPE"] || [normalizedKey isEqualToString:@"MEDIA TYPE"]) {
            int rank = [normalizedKey isEqualToString:@"MEDIA"] ? 1 : ([normalizedKey isEqualToString:@"MEDIATYPE"] ? 2 : 3);
            takeText("mediaType", rank, trimmedValue, ^(NSString *v) { metadata.mediaType = v; });
        } else if ([normalizedKey isEqualToString:@"MOVEMENT"] || [normalizedKey isEqualToString:@"MOVEMENTNAME"]) {
            int rank = [normalizedKey isEqualToString:@"MOVEMENT"] ? 1 : 2;
            takeText("movement", rank, trimmedValue, ^(NSString *v) { metadata.movement = v; });
        } else if ([normalizedKey isEqualToString:@"ORIGINALALBUM"]) {
            takeText("originalAlbum", 1, trimmedValue, ^(NSString *v) { metadata.originalAlbum = v; });
        } else if ([normalizedKey isEqualToString:@"ORIGINALARTIST"]) {
            takeText("originalArtist", 1, trimmedValue, ^(NSString *v) { metadata.originalArtist = v; });
        } else if ([normalizedKey isEqualToString:@"MUSICBRAINZ TRACK ID"] || [normalizedKey isEqualToString:@"MUSICBRAINZ TRACKID"] || [normalizedKey isEqualToString:@"MUSICBRAINZ_TRACKID"]) {
            int rank = [normalizedKey isEqualToString:@"MUSICBRAINZ TRACK ID"] ? 1 : ([normalizedKey isEqualToString:@"MUSICBRAINZ_TRACKID"] ? 2 : 3);
            takeText("musicBrainzTrackId", rank, trimmedValue, ^(NSString *v) { metadata.musicBrainzTrackId = v; });
        } else if ([normalizedKey isEqualToString:@"TRACKNUMBER"] || [normalizedKey isEqualToString:@"TRACK"]) {
            int rank = [normalizedKey isEqualToString:@"TRACKNUMBER"] ? 1 : 2;
            if (!hasNativeTRCK && trimmedValue.length > 0 && rank < trackNumberRank) {
                trackNumberRank = rank;
                NSInteger trackNum = 0, trackTotal = 0;
                ParseNumberPair(NSStringToTagString(trimmedValue), trackNum, trackTotal);
                metadata.trackNumberText = trimmedValue;
                metadata.trackNumber = trackNum;
                if ([trimmedValue containsString:@"/"] && rank < trackTotalRank) {
                    trackTotalRank = rank;
                    metadata.totalTracks = trackTotal;
                }
            }
        } else if ([normalizedKey isEqualToString:@"TRACKTOTAL"] || [normalizedKey isEqualToString:@"TOTALTRACKS"]) {
            int rank = [normalizedKey isEqualToString:@"TRACKTOTAL"] ? 3 : 4;
            if ((!hasNativeTRCK || !nativeTRCKHasSlash) && trimmedValue.length > 0 && rank < trackTotalRank) {
                trackTotalRank = rank;
                metadata.totalTracks = trimmedValue.integerValue;
            }
        } else if ([normalizedKey isEqualToString:@"DISCNUMBER"] || [normalizedKey isEqualToString:@"DISC"]) {
            int rank = [normalizedKey isEqualToString:@"DISCNUMBER"] ? 1 : 2;
            if (!hasNativeTPOS && trimmedValue.length > 0 && rank < discNumberRank) {
                discNumberRank = rank;
                NSInteger discNum = 0, discTotal = 0;
                ParseNumberPair(NSStringToTagString(trimmedValue), discNum, discTotal);
                metadata.discNumberText = trimmedValue;
                metadata.discNumber = discNum;
                if ([trimmedValue containsString:@"/"] && rank < discTotalRank) {
                    discTotalRank = rank;
                    metadata.totalDiscs = discTotal;
                }
            }
        } else if ([normalizedKey isEqualToString:@"DISCTOTAL"] || [normalizedKey isEqualToString:@"TOTALDISCS"]) {
            int rank = [normalizedKey isEqualToString:@"DISCTOTAL"] ? 3 : 4;
            if ((!hasNativeTPOS || !nativeTPOSHasSlash) && trimmedValue.length > 0 && rank < discTotalRank) {
                discTotalRank = rank;
                metadata.totalDiscs = trimmedValue.integerValue;
            }
        } else if ([normalizedKey isEqualToString:@"MOVEMENTNUMBER"]) {
            if (!hasNativeMVIN && trimmedValue.length > 0 && 1 < movementNumberRank) {
                movementNumberRank = 1;
                metadata.movementNumber = trimmedValue.integerValue;
            }
        } else if ([normalizedKey isEqualToString:@"MOVEMENTCOUNT"]) {
            if ((!hasNativeMVIN || !nativeMVINHasSlash) && trimmedValue.length > 0 && 1 < movementCountRank) {
                movementCountRank = 1;
                metadata.movementCount = trimmedValue.integerValue;
            }
        } else if ([normalizedKey isEqualToString:@"RELEASETYPE"] || [normalizedKey isEqualToString:@"MUSICBRAINZ ALBUM TYPE"] || [normalizedKey isEqualToString:@"MUSICBRAINZ_ALBUMTYPE"]) {
            int rank = [normalizedKey isEqualToString:@"MUSICBRAINZ ALBUM TYPE"] ? 1 : ([normalizedKey isEqualToString:@"RELEASETYPE"] ? 2 : 3);
            takeText("releaseType", rank, trimmedValue, ^(NSString *v) { metadata.releaseType = v; });
        } else if ([normalizedKey isEqualToString:@"RELEASESTATUS"] || [normalizedKey isEqualToString:@"MUSICBRAINZ ALBUM STATUS"] || [normalizedKey isEqualToString:@"MUSICBRAINZ_ALBUMSTATUS"]) {
            int rank = [normalizedKey isEqualToString:@"MUSICBRAINZ ALBUM STATUS"] ? 1 : ([normalizedKey isEqualToString:@"RELEASESTATUS"] ? 2 : 3);
            takeText("releaseStatus", rank, trimmedValue, ^(NSString *v) { metadata.releaseStatus = v; });
        } else if ([normalizedKey isEqualToString:@"BARCODE"] || [normalizedKey isEqualToString:@"UPC"] || [normalizedKey isEqualToString:@"EAN"]) {
            int rank = [normalizedKey isEqualToString:@"BARCODE"] ? 1 : ([normalizedKey isEqualToString:@"UPC"] ? 2 : 3);
            takeText("barcode", rank, trimmedValue, ^(NSString *v) { metadata.barcode = v; });
        } else if ([normalizedKey isEqualToString:@"CATALOGNUMBER"] || [normalizedKey isEqualToString:@"CATALOG NUMBER"] || [normalizedKey isEqualToString:@"CATALOG"]) {
            int rank = [normalizedKey isEqualToString:@"CATALOGNUMBER"] ? 1 : ([normalizedKey isEqualToString:@"CATALOG NUMBER"] ? 2 : 3);
            takeText("catalogNumber", rank, trimmedValue, ^(NSString *v) { metadata.catalogNumber = v; });
        } else if ([normalizedKey isEqualToString:@"RELEASECOUNTRY"] || [normalizedKey isEqualToString:@"MUSICBRAINZ ALBUM RELEASE COUNTRY"] || [normalizedKey isEqualToString:@"MUSICBRAINZ_ALBUMRELEASECOUNTRY"]) {
            int rank = [normalizedKey isEqualToString:@"MUSICBRAINZ ALBUM RELEASE COUNTRY"] ? 1 : ([normalizedKey isEqualToString:@"RELEASECOUNTRY"] ? 2 : 3);
            takeText("releaseCountry", rank, trimmedValue, ^(NSString *v) { metadata.releaseCountry = v; });
        } else if ([normalizedKey isEqualToString:@"ARTISTTYPE"] || [normalizedKey isEqualToString:@"MUSICBRAINZ ARTIST TYPE"] || [normalizedKey isEqualToString:@"MUSICBRAINZ_ARTISTTYPE"]) {
            int rank = [normalizedKey isEqualToString:@"MUSICBRAINZ ARTIST TYPE"] ? 1 : ([normalizedKey isEqualToString:@"MUSICBRAINZ_ARTISTTYPE"] ? 2 : 3);
            takeText("artistType", rank, trimmedValue, ^(NSString *v) { metadata.artistType = v; });
        } else if ([normalizedKey isEqualToString:@"MUSICBRAINZ ARTIST ID"] || [normalizedKey isEqualToString:@"MUSICBRAINZ ARTISTID"] || [normalizedKey isEqualToString:@"MUSICBRAINZ_ARTISTID"]) {
            int rank = [normalizedKey isEqualToString:@"MUSICBRAINZ ARTIST ID"] ? 1 : ([normalizedKey isEqualToString:@"MUSICBRAINZ_ARTISTID"] ? 2 : 3);
            takeText("musicBrainzArtistId", rank, trimmedValue, ^(NSString *v) { metadata.musicBrainzArtistId = v; });
        } else if ([normalizedKey isEqualToString:@"MUSICBRAINZ ALBUM ID"] || [normalizedKey isEqualToString:@"MUSICBRAINZ ALBUMID"] || [normalizedKey isEqualToString:@"MUSICBRAINZ_ALBUMID"]) {
            int rank = [normalizedKey isEqualToString:@"MUSICBRAINZ ALBUM ID"] ? 1 : ([normalizedKey isEqualToString:@"MUSICBRAINZ_ALBUMID"] ? 2 : 3);
            takeText("musicBrainzAlbumId", rank, trimmedValue, ^(NSString *v) { metadata.musicBrainzAlbumId = v; });
        } else if ([normalizedKey isEqualToString:@"MUSICBRAINZ ALBUM ARTIST ID"] || [normalizedKey isEqualToString:@"MUSICBRAINZ ALBUMARTISTID"] || [normalizedKey isEqualToString:@"MUSICBRAINZ_ALBUMARTISTID"]) {
            int rank = [normalizedKey isEqualToString:@"MUSICBRAINZ ALBUM ARTIST ID"] ? 1 : ([normalizedKey isEqualToString:@"MUSICBRAINZ_ALBUMARTISTID"] ? 2 : 3);
            takeText("musicBrainzAlbumArtistId", rank, trimmedValue, ^(NSString *v) { metadata.musicBrainzAlbumArtistId = v; });
        } else if ([normalizedKey isEqualToString:@"MUSICBRAINZ RELEASE GROUP ID"] || [normalizedKey isEqualToString:@"MUSICBRAINZ RELEASEGROUPID"] || [normalizedKey isEqualToString:@"MUSICBRAINZ_RELEASEGROUPID"]) {
            int rank = [normalizedKey isEqualToString:@"MUSICBRAINZ RELEASE GROUP ID"] ? 1 : ([normalizedKey isEqualToString:@"MUSICBRAINZ_RELEASEGROUPID"] ? 2 : 3);
            takeText("musicBrainzReleaseGroupId", rank, trimmedValue, ^(NSString *v) { metadata.musicBrainzReleaseGroupId = v; });
        } else if ([normalizedKey isEqualToString:@"MUSICBRAINZ RELEASE TRACK ID"] || [normalizedKey isEqualToString:@"MUSICBRAINZ RELEASETRACKID"] || [normalizedKey isEqualToString:@"MUSICBRAINZ_RELEASETRACKID"]) {
            int rank = [normalizedKey isEqualToString:@"MUSICBRAINZ RELEASE TRACK ID"] ? 1 : ([normalizedKey isEqualToString:@"MUSICBRAINZ_RELEASETRACKID"] ? 2 : 3);
            takeText("musicBrainzReleaseTrackId", rank, trimmedValue, ^(NSString *v) { metadata.musicBrainzReleaseTrackId = v; });
        } else if ([normalizedKey isEqualToString:@"MUSICBRAINZ WORK ID"] || [normalizedKey isEqualToString:@"MUSICBRAINZ WORKID"] || [normalizedKey isEqualToString:@"MUSICBRAINZ_WORKID"]) {
            int rank = [normalizedKey isEqualToString:@"MUSICBRAINZ WORK ID"] ? 1 : ([normalizedKey isEqualToString:@"MUSICBRAINZ_WORKID"] ? 2 : 3);
            takeText("musicBrainzWorkId", rank, trimmedValue, ^(NSString *v) { metadata.musicBrainzWorkId = v; });
        } else if ([normalizedKey isEqualToString:@"ACOUSTID ID"] || [normalizedKey isEqualToString:@"ACOUSTID_ID"]) {
            int rank = [normalizedKey isEqualToString:@"ACOUSTID ID"] ? 1 : 2;
            takeText("acoustId", rank, trimmedValue, ^(NSString *v) { metadata.acoustId = v; });
        } else if ([normalizedKey isEqualToString:@"ACOUSTID FINGERPRINT"] || [normalizedKey isEqualToString:@"ACOUSTID_FINGERPRINT"]) {
            int rank = [normalizedKey isEqualToString:@"ACOUSTID FINGERPRINT"] ? 1 : 2;
            takeText("acoustIdFingerprint", rank, trimmedValue, ^(NSString *v) { metadata.acoustIdFingerprint = v; });
        } else if ([normalizedKey isEqualToString:@"MUSICIP PUID"] || [normalizedKey isEqualToString:@"MUSICIP_PUID"]) {
            int rank = [normalizedKey isEqualToString:@"MUSICIP PUID"] ? 1 : 2;
            takeText("musicIpPuid", rank, trimmedValue, ^(NSString *v) { metadata.musicIpPuid = v; });
        } else if ([normalizedKey isEqualToString:@"ITUNESADVISORY"] || [normalizedKey isEqualToString:@"ADVISORY"] || [normalizedKey isEqualToString:@"EXPLICITCONTENT"] || [normalizedKey isEqualToString:@"EXPLICIT"]) {
            int rank = [normalizedKey isEqualToString:@"ITUNESADVISORY"] ? 1
                : ([normalizedKey isEqualToString:@"ADVISORY"] ? 2
                   : ([normalizedKey isEqualToString:@"EXPLICITCONTENT"] ? 3 : 4));
            if (trimmedValue.length > 0 && rank < advisoryRank) {
                advisoryRank = rank;
                SetExplicitAdvisoryFromRawValue(metadata, NSStringToTagString(trimmedValue));
            }
        } else if (!ApplyKnownCustomMetadataField(descriptionString, userValueString, metadata)) {
            SetCustomMetadataField(metadata, descriptionString, userValueString);
        }
    }
}

// Extract MP4 metadata
static void ExtractMP4Metadata(TagLib::MP4::Tag* tag, TagLibAudioMetadata* metadata) {
    if (!tag) return;

    ApplyGenericPropertyMapMetadata(tag->properties(), metadata);

    const TagLib::MP4::ItemMap& items = tag->itemMap();

    // Track number
    if (items.contains("trkn")) {
        TagLib::MP4::Item::IntPair trackPair = MP4UnsignedPair(items["trkn"]);
        metadata.trackNumber = trackPair.first;
        metadata.totalTracks = trackPair.second;
        metadata.trackNumberText = trackPair.second > 0
            ? [NSString stringWithFormat:@"%d/%d", trackPair.first, trackPair.second]
            : (trackPair.first > 0 ? [NSString stringWithFormat:@"%d", trackPair.first] : nil);
    }

    // Disc number
    if (items.contains("disk")) {
        TagLib::MP4::Item::IntPair discPair = MP4UnsignedPair(items["disk"]);
        metadata.discNumber = discPair.first;
        metadata.totalDiscs = discPair.second;
        metadata.discNumberText = discPair.second > 0
            ? [NSString stringWithFormat:@"%d/%d", discPair.first, discPair.second]
            : (discPair.first > 0 ? [NSString stringWithFormat:@"%d", discPair.first] : nil);
    }

    // Legacy private text is a display projection only when it is numerically
    // identical to every native component. It never overrides the native pair
    // and is never renamed or canonicalized during an unrelated save.
    NSString *storedTrackNumberText = MP4TextItemValue(
        items,
        items.contains(kTagLibAudioMetadataMP4TrackNumberTextKey)
            ? kTagLibAudioMetadataMP4TrackNumberTextKey
            : kLegacyAudioMatorMP4TrackNumberTextKey
    );
    NSString *storedDiscNumberText = MP4TextItemValue(
        items,
        items.contains(kTagLibAudioMetadataMP4DiscNumberTextKey)
            ? kTagLibAudioMetadataMP4DiscNumberTextKey
            : kLegacyAudioMatorMP4DiscNumberTextKey
    );
    if (storedTrackNumberText) {
        NSInteger textNumber = 0, textTotal = 0, ignoredPad = 0;
        ParseNumberPairFromNSString(storedTrackNumberText, textNumber, textTotal, ignoredPad);
        if (textTotal == metadata.totalTracks && textNumber == metadata.trackNumber &&
            (textTotal > 0 || textNumber > 0)) {
            metadata.trackNumberText = PreferredNumberText(metadata.trackNumberText, storedTrackNumberText);
        }
    }
    if (storedDiscNumberText) {
        NSInteger textNumber = 0, textTotal = 0, ignoredPad = 0;
        ParseNumberPairFromNSString(storedDiscNumberText, textNumber, textTotal, ignoredPad);
        if (textTotal == metadata.totalDiscs && textNumber == metadata.discNumber &&
            (textTotal > 0 || textNumber > 0)) {
            metadata.discNumberText = PreferredNumberText(metadata.discNumberText, storedDiscNumberText);
        }
    }

    // BPM
    if (items.contains("tmpo")) {
        metadata.bpm = items["tmpo"].toInt();
    }

    // Album Artist
    if (items.contains("aART")) {
        metadata.albumArtist = TagStringToNSString(items["aART"].toStringList().toString(", "));
    }

    // Composer
    if (items.contains("\xA9" "wrt")) {
        metadata.composer = TagStringToNSString(items["\xA9" "wrt"].toStringList().toString(", "));
    }

    // Compilation
    if (items.contains("cpil")) {
        metadata.compilation = items["cpil"].toBool();
    }

    // Sort fields
    if (items.contains("sonm")) {
        metadata.sortTitle = TagStringToNSString(items["sonm"].toStringList().toString());
    }
    if (items.contains("soar")) {
        metadata.sortArtist = TagStringToNSString(items["soar"].toStringList().toString());
    }
    if (items.contains("soal")) {
        metadata.sortAlbum = TagStringToNSString(items["soal"].toStringList().toString());
    }
    if (items.contains("soaa")) {
        metadata.sortAlbumArtist = TagStringToNSString(items["soaa"].toStringList().toString());
    }
    if (items.contains("soco")) {
        metadata.sortComposer = TagStringToNSString(items["soco"].toStringList().toString());
    }

    if (items.contains("----:com.apple.iTunes:GROUPING")) {
        metadata.grouping = TagStringToNSString(
            items["----:com.apple.iTunes:GROUPING"].toStringList().toString()
        );
    }

    // Copyright
    if (items.contains("cprt")) {
        metadata.copyright = TagStringToNSString(items["cprt"].toStringList().toString());
    }

    // Lyrics
    if (items.contains("\xA9" "lyr")) {
        metadata.lyrics = TagStringToNSString(items["\xA9" "lyr"].toStringList().toString());
    }

    // Cover art
    if (items.contains("covr")) {
        TagLib::MP4::CoverArtList coverArtList = items["covr"].toCoverArtList();
        if (!coverArtList.isEmpty()) {
            TagLib::MP4::CoverArt coverArt = coverArtList.front();
            TagLib::ByteVector imageData = coverArt.data();
            metadata.artworkData = [NSData dataWithBytes:imageData.data() length:imageData.size()];

            // Determine MIME type
            switch (coverArt.format()) {
                case TagLib::MP4::CoverArt::JPEG:
                    metadata.artworkMimeType = @"image/jpeg";
                    break;
                case TagLib::MP4::CoverArt::PNG:
                    metadata.artworkMimeType = @"image/png";
                    break;
                case TagLib::MP4::CoverArt::BMP:
                    metadata.artworkMimeType = @"image/bmp";
                    break;
                case TagLib::MP4::CoverArt::GIF:
                    metadata.artworkMimeType = @"image/gif";
                    break;
                default:
                    metadata.artworkMimeType = @"image/jpeg";
                    break;
            }
        }
    }

    // Independent date fields use their own freeform owners.
    if (items.contains("----:com.apple.iTunes:RELEASEDATE")) {
        metadata.releaseDate = TagStringToNSString(
            items["----:com.apple.iTunes:RELEASEDATE"].toStringList().toString()
        );
    } else {
        metadata.releaseDate = nil;
    }
    if (items.contains("----:com.apple.iTunes:DATE")) {
        metadata.standaloneDate = TagStringToNSString(
            items["----:com.apple.iTunes:DATE"].toStringList().toString()
        );
    } else {
        metadata.standaloneDate = nil;
    }

    // Target ORIGINALDATE; the older ORIGINAL YEAR freeform remains readable.
    if (items.contains("----:com.apple.iTunes:ORIGINALDATE")) {
        metadata.originalReleaseDate = TagStringToNSString(items["----:com.apple.iTunes:ORIGINALDATE"].toStringList().toString());
    } else if (items.contains("----:com.apple.iTunes:ORIGINAL YEAR")) {
        metadata.originalReleaseDate = TagStringToNSString(items["----:com.apple.iTunes:ORIGINAL YEAR"].toStringList().toString());
    } else {
        metadata.originalReleaseDate = nil;
    }

    // Professional music player fields - freeform atoms
    // MP4 uses freeform identifiers like ----:com.apple.iTunes:FIELDNAME
    if (items.contains("----:com.apple.iTunes:RELEASETYPE")) {
        metadata.releaseType = TagStringToNSString(items["----:com.apple.iTunes:RELEASETYPE"].toStringList().toString());
    } else if (items.contains("----:com.apple.iTunes:MusicBrainz Album Type")) {
        metadata.releaseType = TagStringToNSString(items["----:com.apple.iTunes:MusicBrainz Album Type"].toStringList().toString());
    }

    if (items.contains("----:com.apple.iTunes:BARCODE")) {
        metadata.barcode = TagStringToNSString(items["----:com.apple.iTunes:BARCODE"].toStringList().toString());
    }

    if (items.contains("----:com.apple.iTunes:LABEL")) {
        metadata.label = TagStringToNSString(items["----:com.apple.iTunes:LABEL"].toStringList().toString());
    }

    if (items.contains("----:com.apple.iTunes:CATALOGNUMBER")) {
        metadata.catalogNumber = TagStringToNSString(items["----:com.apple.iTunes:CATALOGNUMBER"].toStringList().toString());
    }

    if (items.contains("----:com.apple.iTunes:MusicBrainz Album Release Country")) {
        metadata.releaseCountry = TagStringToNSString(items["----:com.apple.iTunes:MusicBrainz Album Release Country"].toStringList().toString());
    }

    for (const auto &[itemKey, itemValue] : items) {
        NSString *description = MP4FreeformDescriptionForItemKey(itemKey);
        if (!description) {
            continue;
        }

        if ((items.contains("trkn") && IsMP4TrackNumberPairAlias(description)) ||
            (items.contains("disk") && IsMP4DiscNumberPairAlias(description))) {
            continue;
        }

        NSString *itemValueString = TrimmedStringOrNil(
            TagStringToNSString(itemValue.toStringList().toString(", "))
        );
        if (!itemValueString) {
            continue;
        }

        if (!ApplyKnownCustomMetadataField(description, itemValueString, metadata)) {
            NSMutableDictionary *custom = [metadata.customFields mutableCopy] ?: [NSMutableDictionary dictionary];
            for (NSString *key in [custom allKeys]) {
                if ([key caseInsensitiveCompare:description] == NSOrderedSame) [custom removeObjectForKey:key];
            }
            metadata.customFields = custom;
            SetCustomMetadataField(metadata, description.uppercaseString, itemValueString);
        }
    }
    // Canonical native owners take precedence over old freeform projections.
    metadata.year = items.contains("\xA9" "day")
        ? TagStringToNSString(items["\xA9" "day"].toStringList().toString()) : nil;
    metadata.conductor = MP4TextItemValue(items, "\xA9" "con") ?: metadata.conductor;
    metadata.itunesPurchaseDate = MP4TextItemValue(items, "purd") ?: metadata.itunesPurchaseDate;
    if (items.contains("atID")) metadata.itunesArtistId = [NSString stringWithFormat:@"%u", items["atID"].toUInt()];
    if (items.contains("cnID")) metadata.itunesCatalogId = [NSString stringWithFormat:@"%lld", items["cnID"].toLongLong()];
    if (items.contains("geID")) metadata.itunesGenreId = [NSString stringWithFormat:@"%u", items["geID"].toUInt()];
    if (items.contains("stik")) metadata.itunesMediaType = [NSString stringWithFormat:@"%u", unsigned(items["stik"].toByte())];
    if (items.contains("\xA9" "mvn")) metadata.movement = MP4TextItemValue(items, "\xA9" "mvn") ?: @"";
    if (items.contains("\xA9" "mvi")) metadata.movementNumber = items["\xA9" "mvi"].toInt();
    if (items.contains("\xA9" "mvc")) metadata.movementCount = items["\xA9" "mvc"].toInt();

    // Present native rtng always owns the advisory projection, including
    // unknown historic codes. Registered freeform aliases are read only when
    // the native atom is absent.
    if (items.contains("rtng")) {
        std::string ratingRaw = std::to_string(items["rtng"].toInt());
        TagLib::String ratingString(ratingRaw.c_str(), TagLib::String::UTF8);
        SetExplicitAdvisoryFromRawValue(metadata, ratingString);
    } else {
        NSString *aliasAdvisory = MP4PreferredAliasValue(
            items,
            @[@"ITUNESADVISORY", @"ADVISORY", @"EXPLICITCONTENT", @"EXPLICIT"]
        );
        if (aliasAdvisory.length > 0) {
            SetExplicitAdvisoryFromRawValue(metadata, NSStringToTagString(aliasAdvisory));
        }
    }

    NSString *nativePublisher = MP4TextItemValue(items, "\xA9" "pub");
    metadata.label = nativePublisher
        ?: MP4PreferredAliasValue(items, @[@"LABEL", @"PUBLISHER"])
        ?: metadata.label;

    // Content Group owns ©grp. Grouping is the independent iTunes freeform.
    NSString *nativeContentGroup = MP4TextItemValue(items, "\xA9" "grp");
    metadata.contentGroup = nativeContentGroup
        ?: MP4PreferredAliasValue(items, @[@"CONTENTGROUP"])
        ?: metadata.contentGroup;

    NSString *nativeWork = MP4TextItemValue(items, "\xA9" "wrk");
    metadata.work = nativeWork
        ?: MP4PreferredAliasValue(items, @[@"WORK"])
        ?: metadata.work;

    metadata.encodedBy = MP4TextItemValue(items, "\xA9" "enc")
        ?: MP4PreferredAliasValue(items, @[@"ENCODEDBY"])
        ?: metadata.encodedBy;
    metadata.encoderSettings = MP4TextItemValue(items, "\xA9" "too")
        ?: MP4PreferredAliasValue(items, @[@"ENCODERSETTINGS", @"ENCODING"])
        ?: metadata.encoderSettings;

    if (items.contains("plID")) {
        metadata.itunesAlbumId = [NSString stringWithFormat:@"%lld", items["plID"].toLongLong()];
    } else {
        NSString *aliasAlbumID = MP4PreferredAliasValue(items, @[@"ITUNESALBUMID"]);
        if (aliasAlbumID.length > 0) metadata.itunesAlbumId = aliasAlbumID;
    }
}

// Extract Xiph Comment metadata (FLAC, OGG Vorbis, Opus, etc.)
static void ExtractXiphCommentMetadata(TagLib::Ogg::XiphComment* tag, TagLibAudioMetadata* metadata) {
    if (!tag) return;

    ApplyBasicTagMetadata(tag, metadata);
    ApplyGenericPropertyMapMetadata(tag->properties(), metadata);
}

// Extract FLAC picture
static void ExtractFLACPicture(TagLib::FLAC::File* file, TagLibAudioMetadata* metadata) {
    if (!file) return;

    const TagLib::List<TagLib::FLAC::Picture*>& pictures = file->pictureList();
    for (auto pic : pictures) {
        if (pic->type() == TagLib::FLAC::Picture::FrontCover) {
            TagLib::ByteVector imageData = pic->data();
            metadata.artworkData = [NSData dataWithBytes:imageData.data() length:imageData.size()];
            metadata.artworkMimeType = TagStringToNSString(pic->mimeType());
            break;
        }
    }
}

static bool FirstTextAPEItemValue(const TagLib::APE::ItemListMap& items,
                                  std::initializer_list<const char *> keys,
                                  TagLib::String& value)
{
    for (const char *key : keys) {
        if (!items.contains(key)) {
            continue;
        }

        const TagLib::APE::Item& item = items[key];
        if (item.type() != TagLib::APE::Item::Text) {
            continue;
        }

        const TagLib::StringList values = item.values();
        if (values.isEmpty()) {
            continue;
        }

        value = values.front();
        return true;
    }

    return false;
}

// Extract APE metadata
static void ExtractAPEMetadata(TagLib::APE::Tag* tag, TagLibAudioMetadata* metadata) {
    if (!tag) return;

    ApplyBasicTagMetadata(tag, metadata);

    const TagLib::APE::ItemListMap& items = tag->itemListMap();

    // Track/Disc numbers
    TagLib::String trackStr;
    if (FirstTextAPEItemValue(items, { "TRACK" }, trackStr)) {
        NSInteger trackNum = 0, trackTotal = 0;
        ParseNumberPair(trackStr, trackNum, trackTotal);
        metadata.trackNumberText = TagStringToNSString(trackStr);
        metadata.trackNumber = trackNum;
        if (trackTotal > 0) metadata.totalTracks = trackTotal;
    }
    TagLib::String discStr;
    if (FirstTextAPEItemValue(items, { "DISC" }, discStr)) {
        NSInteger discNum = 0, discTotal = 0;
        ParseNumberPair(discStr, discNum, discTotal);
        metadata.discNumberText = TagStringToNSString(discStr);
        metadata.discNumber = discNum;
        if (discTotal > 0) metadata.totalDiscs = discTotal;
    }

    // Album Artist
    TagLib::String textValue;
    if (FirstTextAPEItemValue(items, { "ALBUM ARTIST", "ALBUMARTIST" }, textValue)) {
        metadata.albumArtist = TagStringToNSString(textValue);
    }

    // BPM
    if (FirstTextAPEItemValue(items, { "BPM" }, textValue)) {
        metadata.bpm = textValue.toInt();
    }

    // Other metadata
    if (FirstTextAPEItemValue(items, { "COPYRIGHT" }, textValue)) {
        metadata.copyright = TagStringToNSString(textValue);
    }
    if (FirstTextAPEItemValue(items, { "LYRICS" }, textValue)) {
        metadata.lyrics = TagStringToNSString(textValue);
    }
    if (FirstTextAPEItemValue(items, { "ISRC" }, textValue)) {
        metadata.isrc = TagStringToNSString(textValue);
    }
    if (FirstTextAPEItemValue(items, { "LABEL", "PUBLISHER" }, textValue)) {
        metadata.label = TagStringToNSString(textValue);
    }

    // Professional music player fields
    if (FirstTextAPEItemValue(items, { "RELEASETYPE" }, textValue)) {
        metadata.releaseType = TagStringToNSString(textValue);
    }
    if (FirstTextAPEItemValue(items, { "BARCODE", "UPC" }, textValue)) {
        metadata.barcode = TagStringToNSString(textValue);
    }
    if (FirstTextAPEItemValue(items, { "CATALOGNUMBER" }, textValue)) {
        metadata.catalogNumber = TagStringToNSString(textValue);
    }
    if (FirstTextAPEItemValue(items, { "RELEASECOUNTRY" }, textValue)) {
        metadata.releaseCountry = TagStringToNSString(textValue);
    }

    // Cover art
    if (items.contains("COVER ART (FRONT)")) {
        TagLib::ByteVector coverData = items["COVER ART (FRONT)"].binaryData();
        // APE cover art typically has description followed by null byte, then image data
        if (coverData.size() > 0) {
            // Find first null byte to skip description
            unsigned int startPos = 0;
            for (unsigned int i = 0; i < coverData.size(); ++i) {
                if (coverData[i] == 0) {
                    startPos = i + 1;
                    break;
                }
            }
            if (startPos < coverData.size()) {
                metadata.artworkData = [NSData dataWithBytes:coverData.data() + startPos
                                                      length:coverData.size() - startPos];
            }
        }
    }
}

#pragma mark - Main Extraction Method
