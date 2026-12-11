static BOOL IsRegularFileAtURL(NSURL *fileURL)
{
    const auto path = TagLibFileSystemPath(fileURL);
    if (path.empty()) return NO;
    struct stat information = {};
    return lstat(path.c_str(), &information) == 0 &&
        S_ISREG(information.st_mode);
}

// Use the checked descriptor for parsing. Reopening the path under the
// TagLib mutex would allow a replacement FIFO or symlink to evade the check.
class TagLibPreflightStream final : public TagLib::FileStream {
    std::string path;

public:
    TagLibPreflightStream(int descriptor, std::string filePath)
        : TagLib::FileStream(descriptor, true), path(std::move(filePath)) {}

    TagLib::FileName name() const override { return path.c_str(); }
};

static std::unique_ptr<TagLibPreflightStream> OpenTagLibPreflightStream(NSURL *url, NSError **error)
{
    auto path = TagLibFileSystemPath(url);
    if (path.empty()) {
        if (error) *error = [NSError errorWithDomain:TagLibMetadataErrorDomain code:9100
            userInfo:@{NSLocalizedDescriptionKey: @"Metadata mutations require a file URL with a path"}];
        return nullptr;
    }
    const int descriptor = open(path.c_str(), O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    struct stat information = {};
    if (descriptor < 0 || fstat(descriptor, &information) != 0 || !S_ISREG(information.st_mode)) {
        if (descriptor >= 0) close(descriptor);
        if (error) *error = [NSError errorWithDomain:TagLibMetadataErrorDomain code:9101
            userInfo:@{NSLocalizedDescriptionKey: @"Metadata mutations require a readable regular file and do not follow symbolic links"}];
        return nullptr;
    }
    std::unique_ptr<TagLibPreflightStream> stream;
    try {
        stream = std::make_unique<TagLibPreflightStream>(descriptor, std::move(path));
    } catch (...) {
        close(descriptor);
        throw;
    }
    if (stream->isOpen()) return stream;
    close(descriptor);
    if (error) *error = [NSError errorWithDomain:TagLibMetadataErrorDomain code:9281
        userInfo:@{NSLocalizedDescriptionKey: @"Unable to open the metadata destination for preflight"}];
    return nullptr;
}

static TagLib::Ogg::XiphComment *NativeXiphComment(TagLib::File *file)
{
    if (auto *flac = dynamic_cast<TagLib::FLAC::File *>(file)) return flac->xiphComment(false);
    if (auto *vorbis = dynamic_cast<TagLib::Ogg::Vorbis::File *>(file)) return vorbis->tag();
    if (auto *opus = dynamic_cast<TagLib::Ogg::Opus::File *>(file)) return opus->tag();
    if (auto *oggFlac = dynamic_cast<TagLib::Ogg::FLAC::File *>(file)) return oggFlac->tag();
    if (auto *speex = dynamic_cast<TagLib::Ogg::Speex::File *>(file)) return speex->tag();
    return nullptr;
}

static TagLib::APE::Tag *NativeAPETag(TagLib::File *file, bool create = false)
{
    if (auto *ape = dynamic_cast<TagLib::APE::File *>(file)) return ape->APETag(create);
    if (auto *wavPack = dynamic_cast<TagLib::WavPack::File *>(file)) return wavPack->APETag(create);
    if (auto *mpc = dynamic_cast<TagLib::MPC::File *>(file)) return mpc->APETag(create);
    return nullptr;
}

static bool NonEmptyTag(const TagLib::Tag *tag)
{
    return tag && !tag->isEmpty();
}

static TagLib::ID3v1::Tag *APEFamilyID3v1Tag(TagLib::File *file)
{
    if (auto *ape = dynamic_cast<TagLib::APE::File *>(file)) return ape->ID3v1Tag(false);
    if (auto *wavPack = dynamic_cast<TagLib::WavPack::File *>(file)) return wavPack->ID3v1Tag(false);
    if (auto *mpc = dynamic_cast<TagLib::MPC::File *>(file)) return mpc->ID3v1Tag(false);
    return nullptr;
}

static TagLib::Tag *AuthoritativeReadTag(TagLib::File *file)
{
    if (auto *mpeg = dynamic_cast<TagLib::MPEG::File *>(file)) {
        if (NonEmptyTag(mpeg->ID3v2Tag(false))) return mpeg->ID3v2Tag(false);
        if (NonEmptyTag(mpeg->APETag(false))) return mpeg->APETag(false);
        return mpeg->ID3v1Tag(false);
    }
    if (auto *tta = dynamic_cast<TagLib::TrueAudio::File *>(file)) {
        if (NonEmptyTag(tta->ID3v2Tag(false))) return tta->ID3v2Tag(false);
        return tta->ID3v1Tag(false);
    }
    if (auto *flac = dynamic_cast<TagLib::FLAC::File *>(file)) {
        if (NonEmptyTag(flac->xiphComment(false))) return flac->xiphComment(false);
        if (NonEmptyTag(flac->ID3v2Tag(false))) return flac->ID3v2Tag(false);
        return flac->ID3v1Tag(false);
    }
    if (auto *ape = NativeAPETag(file); NonEmptyTag(ape)) return ape;
    if (auto *id3v1 = APEFamilyID3v1Tag(file)) return id3v1;
    return file->tag();
}

// TagLib spells the ID3v1 year DATE in its engine PropertyMap. Only
// reinterpret it when the tag that supplied the value is actually ID3v1.
static TagLib::StringList AuthoritativeID3v1Year(TagLib::File *file)
{
    auto *tag = dynamic_cast<TagLib::ID3v1::Tag *>(AuthoritativeReadTag(file));
    return tag ? tag->properties().value("DATE") : TagLib::StringList();
}

static bool HasNonEmptySecondaryXiphOrAPETag(TagLib::File *file)
{
    if (auto *flac = dynamic_cast<TagLib::FLAC::File *>(file)) {
        return NonEmptyTag(flac->ID3v2Tag(false)) || NonEmptyTag(flac->ID3v1Tag(false));
    }
    return NonEmptyTag(APEFamilyID3v1Tag(file));
}

// Add exact native Xiph/APE keys that the engine PropertyMap dialect does not
// project (notably YEAR alongside an independent DATE). This is a read-only
// projection; writes use the native key APIs.
static void AppendNativeTextKey(TagLib::PropertyMap &properties,
                                const TagLib::String &key,
                                const TagLib::StringList &values)
{
    if (values.isEmpty() || properties.contains(key)) return;
    properties.replace(key, values);
}

static constexpr const char *kUnsupportedID3v22Write =
    "Ordinary writes cannot preserve existing ID3v2.2 frames. Use explicit erase to remove the tag.";

static BOOL RejectID3v22Write(NSInteger version, NSError **error)
{
    if (version != 2) return YES;
    if (error) {
        *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                     code:9291
                                 userInfo:@{ NSLocalizedDescriptionKey : @(kUnsupportedID3v22Write) }];
    }
    return NO;
}

// Direct bridge writes bypass the facade's v2.3 date preservation layer.
// Reject direct (non-in-place) mutations of concrete v2.3 tags so a raw or
// structured low-level caller cannot silently lose date owners. The facade's
// in-place entry points are called under a TagLibAtomicMutationScope and
// perform their own preservation checks.
static BOOL ValidateDirectID3Write(NSURL * _Nullable fileURL,
                                   NSString *operation,
                                   NSError **error)
{
    if (!fileURL || !fileURL.isFileURL) return YES;
    NSDictionary *projections = [TagLibMetadataExtractor metadataProjectionsForURL:fileURL
                                                                           options:TagLibMetadataExtractionOptionStructured
                                                                             error:error];
    if (!projections) return NO;
    NSDictionary *structured = (NSDictionary *)projections[@"structured"];
    const NSInteger version = [(NSNumber *)structured[@"id3v2MajorVersion"] integerValue];
    if (!RejectID3v22Write(version, error)) return NO;
    if (version != 3) return YES;
    if (error) {
        *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                     code:9290
                                 userInfo:@{ NSLocalizedDescriptionKey :
            [NSString stringWithFormat:@"Direct %@ writes to ID3v2.3 are rejected; use the facade or a typed/raw merge path to preserve dates.", operation] }];
    }
    return NO;
}

static void OverlayExactAPEDates(TagLib::PropertyMap &properties, const TagLib::APE::Tag &tag)
{
    for (const char *key : { "YEAR", "DATE" }) {
        properties.erase(key);
        const auto item = tag.itemListMap().value(key);
        if (item.type() == TagLib::APE::Item::Text && !item.values().isEmpty()) {
            properties.replace(key, item.values());
        }
    }
}

static TagLib::ID3v2::Tag *LegacyFLACID3Tag(TagLib::File *file)
{
    return dynamic_cast<TagLib::FLAC::File *>(file)
        ? dynamic_cast<TagLib::ID3v2::Tag *>(AuthoritativeReadTag(file)) : nullptr;
}

static TagLib::PropertyMap LegacyFLACID3Dates(TagLib::File *file, bool forPromotion = false)
{
    TagLib::PropertyMap dates;
    auto *tag = LegacyFLACID3Tag(file);
    if (!tag) return dates;

    bool faithful = true;
    auto add = [&](const char *key, const TagLib::StringList &values) {
        if (dates.contains(key) || values.isEmpty()) faithful = false;
        for (const auto &value : values) {
            if (value.isEmpty() || value.data(TagLib::String::UTF8).find('\0') >= 0) faithful = false;
        }
        if (!dates.contains(key) && !values.isEmpty()) dates.replace(key, values);
    };
    const bool legacy = tag->header()->majorVersion() == 3;
    if (legacy) {
        NSURL *url = [NSURL fileURLWithFileSystemRepresentation:file->name() isDirectory:NO relativeToURL:nil];
        NSArray *frames = LiteralV23DateFrames(url, nullptr, true);
        if (!frames) faithful = false;
        for (NSDictionary *frame in frames) {
            NSString *id = frame[@"id"];
            const char *key = nullptr;
            if ([id isEqualToString:@"TYER"] || [id isEqualToString:@"TDRC"]) key = "YEAR";
            else if ([id isEqualToString:@"TDAT"]) key = "DATE";
            else if ([id isEqualToString:@"TORY"] || [id isEqualToString:@"TDOR"]) key = "ORIGINALDATE";
            else if ([id isEqualToString:@"TDRL"]) key = "RELEASEDATE";
            else { faithful = false; continue; }
            TagLib::StringList values;
            for (NSString *value in (NSArray *)frame[@"values"]) {
                if ([value containsString:@"\0"]) faithful = false;
                values.append(NSStringToTagString(value));
            }
            add(key, values);
        }
    } else {
        for (const auto &[id, key] : { std::pair("TDRC", "YEAR"), std::pair("TDOR", "ORIGINALDATE"),
                                      std::pair("TDRL", "RELEASEDATE") }) {
            for (auto *frame : tag->frameList(id)) {
                if (auto *text = dynamic_cast<TagLib::ID3v2::TextIdentificationFrame *>(frame)) add(key, text->fieldList());
                else faithful = false;
            }
        }
    }
    for (auto *frame : tag->frameList("TXXX")) {
        auto *text = dynamic_cast<TagLib::ID3v2::UserTextIdentificationFrame *>(frame);
        if (!text) continue;
        const auto key = text->description().upper();
        if (key != "DATE" && key != "YEAR" && key != "ORIGINALDATE" && key != "RELEASEDATE") continue;
        auto values = text->fieldList();
        if (!values.isEmpty() && values.front() == text->description()) values.erase(values.begin());
        add(key.toCString(), values);
    }
    if (forPromotion && (!faithful || tag->header()->majorVersion() < 3)) {
        throw TagLibUnsupportedWritePolicy("Cannot faithfully migrate the FLAC ID3 date owners to Xiph");
    }
    return dates;
}

static BOOL ValidateLegacyFLACDatePromotion(NSURL *url, NSError **error)
{
    if (![url.pathExtension.lowercaseString isEqualToString:@"flac"]) return YES;
    auto stream = OpenTagLibPreflightStream(url, error);
    if (!stream) return NO;
    TAGLIB_BRIDGE_SERIAL_GUARD();
    TagLib::FLAC::File file(stream.get(), false);
    LegacyFLACID3Dates(&file, true);
    return YES;
}

// WAV has independent RIFF INFO and ID3v2 surfaces. TagLib's File::properties()
// switches wholesale to ID3v2 once a tag exists, hiding unrelated INFO fields.
// Present their union, with explicit ID3v2 values taking precedence per key.
static TagLib::PropertyMap VisibleMetadataProperties(TagLib::File *file)
{
    if (auto *wav = dynamic_cast<TagLib::RIFF::WAV::File *>(file)) {
        TagLib::PropertyMap properties;
        if (wav->hasInfoTag()) properties = wav->InfoTag()->properties();
        if (wav->hasID3v2Tag()) {
            const TagLib::PropertyMap id3 = wav->ID3v2Tag()->properties();
            for (auto iterator = id3.begin(); iterator != id3.end(); ++iterator) {
                properties.replace(iterator->first, iterator->second);
            }
        }
        return properties;
    }
    auto *authority = AuthoritativeReadTag(file);
    const bool mpeg = dynamic_cast<TagLib::MPEG::File *>(file) != nullptr;
    TagLib::PropertyMap properties = mpeg && authority ? authority->properties() : file->properties();
    // The engine projection omits a small set of independent target keys.
    // Expose only those exact native keys; mapping TRACK/DISC or other aliases
    // twice would make a raw delta look changed on every unrelated save.
    static const char *kNativeOnlyKeys[] = {
        "YEAR", "DATE", "RELEASESTATUS", "CONTENTGROUP", "ARTISTS",
        "REPLAYGAIN_TRACK_PEAK", "REPLAYGAIN_ALBUM_PEAK"
    };
    auto appendIfWanted = [&](const TagLib::String &key, const TagLib::StringList &values) {
        for (const char *wanted : kNativeOnlyKeys) {
            if (key.upper() == TagLib::String(wanted, TagLib::String::Latin1)) {
                AppendNativeTextKey(properties, TagLib::String(wanted, TagLib::String::Latin1), values);
                return;
            }
        }
    };
    if (auto *xiph = NativeXiphComment(file); NonEmptyTag(xiph)) {
        properties.erase("YEAR");
        properties.erase("DATE");
        for (const auto &[key, values] : xiph->fieldListMap()) {
            appendIfWanted(key, values);
        }
    } else if (auto *ape = NativeAPETag(file); NonEmptyTag(ape)) {
        // TagLib projects native Year as DATE. Replace that collision with
        // exact native owners, including absence, rather than synthesize DATE.
        properties.erase("YEAR");
        properties.erase("DATE");
        for (const auto &[key, item] : ape->itemListMap()) {
            if (item.type() == TagLib::APE::Item::Text) {
                appendIfWanted(item.key(), item.values());
            }
        }
    } else if (mpeg && dynamic_cast<TagLib::APE::Tag *>(authority)) {
        OverlayExactAPEDates(properties, *static_cast<TagLib::APE::Tag *>(authority));
    } else if (LegacyFLACID3Tag(file)) {
        for (const char *key : { "YEAR", "DATE", "RELEASEDATE", "ORIGINALDATE" }) properties.erase(key);
        const auto dates = LegacyFLACID3Dates(file);
        for (const auto &[key, values] : dates) properties.replace(key, values);
    } else if (dynamic_cast<TagLib::FLAC::File *>(file) || APEFamilyID3v1Tag(file)) {
        const auto year = AuthoritativeID3v1Year(file);
        if (!year.isEmpty()) {
            properties.erase("DATE");
            properties.replace("YEAR", year);
        }
    }
    return properties;
}

static bool MPEGHasAuthoritativeID3v1(TagLib::File *file)
{
    return dynamic_cast<TagLib::MPEG::File *>(file) &&
        dynamic_cast<TagLib::ID3v1::Tag *>(AuthoritativeReadTag(file));
}

// A delta on a legacy-only file merges against the real date owners. The
// public ID3v1 Raw projection keeps DATE, but that inherited value is a year.
static TagLib::PropertyMap EditableMetadataProperties(TagLib::File *file)
{
    if (LegacyFLACID3Tag(file)) return VisibleMetadataProperties(file);
    if (auto *mpeg = dynamic_cast<TagLib::MPEG::File *>(file);
        mpeg && !NonEmptyTag(mpeg->ID3v2Tag(false))) {
        auto properties = VisibleMetadataProperties(file);
        if (MPEGHasAuthoritativeID3v1(file) && properties.contains("DATE")) {
            properties.replace("YEAR", properties.value("DATE"));
            properties.erase("DATE");
        }
        return properties;
    }
    return file->properties();
}

static bool MPEGUsesLegacyDates(TagLib::MPEG::File &file)
{
    const auto *authority = AuthoritativeReadTag(&file);
    return NonEmptyTag(authority) && !dynamic_cast<const TagLib::ID3v2::Tag *>(authority);
}

static void SetMPEGLegacyProperties(TagLib::MPEG::File &file, TagLib::PropertyMap properties)
{
    const auto year = properties.value("YEAR");
    const auto date = properties.value("DATE");
    const auto work = properties.value("WORK");
    const auto contentGroup = properties.value("CONTENTGROUP");
    for (const char *key : {"YEAR", "DATE", "WORK", "CONTENTGROUP"}) properties.erase(key);

    auto *tag = file.ID3v2Tag(true);
    if (!tag->setProperties(properties).isEmpty()) {
        throw TagLibUnsupportedWritePolicy("Cannot faithfully promote legacy MPEG metadata to ID3v2");
    }
    auto addText = [&](const char *id, const TagLib::StringList &values) {
        if (values.isEmpty()) return;
        auto *frame = new TagLib::ID3v2::TextIdentificationFrame(id, TagLib::String::UTF8);
        frame->setText(values);
        tag->addFrame(frame);
    };
    addText("TDRC", year);
    addText("TIT1", contentGroup);
    if (!date.isEmpty()) tag->addFrame(new TagLib::ID3v2::UserTextIdentificationFrame("DATE", date, TagLib::String::UTF8));
    // The engine maps WORK to TIT1, whose semantic owner is Content Group.
    if (!work.isEmpty()) tag->addFrame(new TagLib::ID3v2::UserTextIdentificationFrame("WORK", work, TagLib::String::UTF8));
}

// Promote the authoritative tag only once. The secondary bytes stay intact.
static TagLib::ID3v2::Tag *PrepareMPEGID3v2Tag(TagLib::MPEG::File &file)
{
    auto *existing = file.ID3v2Tag(false);
    if (NonEmptyTag(existing) || !MPEGUsesLegacyDates(file)) return file.ID3v2Tag(true);
    SetMPEGLegacyProperties(file, EditableMetadataProperties(&file));
    return file.ID3v2Tag(false);
}

// FLAC's optional ID3 tag is secondary: Xiph owns its writes.
static TagLib::ID3v2::Tag *PrimaryID3v2Tag(TagLib::File *file)
{
    if (auto *mpeg = dynamic_cast<TagLib::MPEG::File *>(file)) {
        return mpeg->hasID3v2Tag() ? mpeg->ID3v2Tag(false) : nullptr;
    }
    if (auto *wav = dynamic_cast<TagLib::RIFF::WAV::File *>(file)) {
        return wav->hasID3v2Tag() ? wav->ID3v2Tag() : nullptr;
    }
    if (auto *aiff = dynamic_cast<TagLib::RIFF::AIFF::File *>(file)) {
        return aiff->hasID3v2Tag() ? aiff->tag() : nullptr;
    }
    if (auto *tta = dynamic_cast<TagLib::TrueAudio::File *>(file)) {
        return tta->hasID3v2Tag() ? tta->ID3v2Tag(false) : nullptr;
    }
    if (auto *dsf = dynamic_cast<TagLib::DSF::File *>(file)) {
        // DSF allocates an empty ID3 tag even without a native metadata block.
        // The DSD header's little-endian metadata offset records its presence.
        const auto position = dsf->tell();
        dsf->seek(20);
        const auto offset = dsf->readBlock(8).toULongLong(false);
        dsf->seek(position);
        return offset != 0 ? dsf->tag() : nullptr;
    }
    if (auto *dff = dynamic_cast<TagLib::DSDIFF::File *>(file)) {
        return dff->hasID3v2Tag() ? dff->ID3v2Tag(false) : nullptr;
    }
    return nullptr;
}

static void ValidateWritablePrimaryTagSurface(TagLib::File *file, bool erasing = false)
{
    if (auto *tag = PrimaryID3v2Tag(file); !erasing && tag && tag->header()->majorVersion() == 2) {
        throw TagLibUnsupportedWritePolicy(kUnsupportedID3v22Write);
    }
    if (!dynamic_cast<TagLib::TrueAudio::File *>(file)) return;
    if (auto *tag = PrimaryID3v2Tag(file); !erasing && tag && tag->header()->majorVersion() == 3) {
        throw std::runtime_error("TrueAudio does not support saving existing ID3v2.3 tags without upgrading them");
    }
    const auto position = file->tell();
    auto end = file->length();
    if (end >= 128) {
        file->seek(end - 128);
        if (file->readBlock(3) == TagLib::ByteVector("TAG", 3)) end -= 128;
    }
    bool hasAPE = false;
    if (end >= 32) {
        file->seek(end - 32);
        hasAPE = file->readBlock(8) == TagLib::ByteVector("APETAGEX", 8);
    }
    bool hasUnmodeledFields = false;
    if (hasAPE) {
        TagLib::APE::Tag ape(file, end - 32);
        for (const auto &[key, item] : ape.itemListMap()) {
            // A muxer provenance marker is opaque and cannot shadow editable
            // fields. Keep this common encoder-only footer byte-for-byte.
            if (key.upper() != "ENCODER") hasUnmodeledFields = true;
        }
    }
    file->seek(position);
    if (hasUnmodeledFields) {
        throw std::runtime_error("TrueAudio with APEv2 metadata is not writable: the pinned handler cannot reconcile APEv2 and ID3 surfaces");
    }
}

static TagLib::ID3v2::Tag *NativeID3v2TagForWrite(TagLib::File *file)
{
    ValidateWritablePrimaryTagSurface(file);
    if (auto *mpeg = dynamic_cast<TagLib::MPEG::File *>(file)) return PrepareMPEGID3v2Tag(*mpeg);
    if (auto *wav = dynamic_cast<TagLib::RIFF::WAV::File *>(file)) return wav->ID3v2Tag();
    if (auto *aiff = dynamic_cast<TagLib::RIFF::AIFF::File *>(file)) return aiff->tag();
    if (auto *tta = dynamic_cast<TagLib::TrueAudio::File *>(file)) {
        if (tta->hasID3v2Tag()) return tta->ID3v2Tag();
        const TagLib::PropertyMap legacy = tta->properties();
        auto *tag = tta->ID3v2Tag(true);
        if (!tag->setProperties(legacy).isEmpty()) {
            throw std::runtime_error("Cannot faithfully promote legacy TrueAudio metadata to ID3v2");
        }
        return tag;
    }
    if (auto *dsf = dynamic_cast<TagLib::DSF::File *>(file)) return dsf->tag();
    if (auto *dff = dynamic_cast<TagLib::DSDIFF::File *>(file)) return dff->ID3v2Tag(true);
    return nullptr;
}

// Preserve the existing ID3v2 major version during an ordinary edit. A brand
// new tag defaults to v2.4; conversion is a separately previewed operation.
static TagLib::ID3v2::Version ID3v2SaveVersion(TagLib::ID3v2::Tag * _Nullable tag)
{
    if (tag && tag->header() && tag->header()->majorVersion() == 3) {
        return TagLib::ID3v2::v3;
    }
    return TagLib::ID3v2::v4;
}

// Ask the pinned engine for its native encoder instead of maintaining a
// second incomplete list of reserved atoms. No engine source is vendored.
namespace {
class NativeMP4Codec final : public TagLib::MP4::ItemFactory {
public:
    using Kind = ItemHandlerType;
    static Kind forKey(NSString *key) {
        if ([key hasPrefix:@"----:"]) return Kind::FreeForm;
        static const NativeMP4Codec factory;
        return factory.handlerTypeForName(TagLib::String(key.UTF8String ?: "", TagLib::String::UTF8).data(TagLib::String::Latin1));
    }
    static NSDictionary<NSString *, NSString *> *nativeAtomPropertyKeys() {
        static NSDictionary<NSString *, NSString *> *cached = nil;
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            static const NativeMP4Codec factory;
            NSMutableDictionary<NSString *, NSString *> *map = [NSMutableDictionary dictionary];
            for (const auto &[name, prop] : factory.namePropertyMap()) {
                if (name.isEmpty() || name.startsWith("----:")) continue;
                std::string atomUtf8 = TagLib::String(name, TagLib::String::Latin1).to8Bit(true);
                std::string propUtf8 = prop.upper().to8Bit(true);
                NSString *atomKey = [NSString stringWithUTF8String:atomUtf8.c_str()];
                NSString *propKey = [NSString stringWithUTF8String:propUtf8.c_str()];
                if (atomKey.length && propKey.length) map[atomKey] = propKey;
            }
            cached = [map copy];
        });
        return cached;
    }
    static NSString * _Nullable propertyKeyForAtomKey(NSString * _Nullable atomKey) {
        if (!atomKey.length) return nil;
        NSString *trimmed = [atomKey stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!trimmed.length) return nil;
        auto *factory = TagLib::MP4::ItemFactory::instance();
        if ([trimmed hasPrefix:@"----:"]) {
            const TagLib::String utf8(trimmed.UTF8String ?: "", TagLib::String::UTF8);
            const TagLib::String mapped = factory->propertyKeyForName(utf8.data(TagLib::String::UTF8)).upper();
            if (!mapped.isEmpty()) {
                std::string mappedUtf8 = mapped.to8Bit(true);
                return [NSString stringWithUTF8String:mappedUtf8.c_str()];
            }
            NSString *prefix = @"----:com.apple.iTunes:";
            if (trimmed.length > prefix.length &&
                [[trimmed substringToIndex:prefix.length] caseInsensitiveCompare:prefix] == NSOrderedSame) {
                NSString *desc = [[trimmed substringFromIndex:prefix.length]
                    stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                return desc.length ? desc.uppercaseString : nil;
            }
            return nil;
        }
        const TagLib::ByteVector latin1 =
            TagLib::String(trimmed.UTF8String ?: "", TagLib::String::UTF8).data(TagLib::String::Latin1);
        const TagLib::String mapped = factory->propertyKeyForName(latin1).upper();
        if (mapped.isEmpty()) return nil;
        std::string mappedUtf8 = mapped.to8Bit(true);
        return [NSString stringWithUTF8String:mappedUtf8.c_str()];
    }
};

// TagLib renders these six MP4 integer owners as four-byte QuickTime signed
// type 21 data. The package's readback masks the upper half by casting back to
// unsigned, but external readers observe negative values above Int32.max.
static bool IsMP4Signed32BitIdentifierKey(NSString * _Nullable key)
{
    if (!key) return false;
    return [key isEqualToString:@"atID"] || [key isEqualToString:@"geID"] ||
        [key isEqualToString:@"cmID"] || [key isEqualToString:@"sfID"] ||
        [key isEqualToString:@"tves"] || [key isEqualToString:@"tvsn"];
}

static unsigned long long MP4Signed32BitIdentifierMaximum()
{
    return static_cast<unsigned long long>(std::numeric_limits<int32_t>::max());
}

static unsigned long long MP4UnsignedDecimalItemMaximumForKey(NSString *key)
{
    if (IsMP4Signed32BitIdentifierKey(key)) return MP4Signed32BitIdentifierMaximum();
    return NativeMP4Codec::forKey(key) == NativeMP4Codec::Kind::LongLong
        ? std::numeric_limits<long long>::max()
        : std::numeric_limits<unsigned int>::max();
}

// TagLib's ItemFactory splits a freeform name on every colon and only accepts
// exactly three components. Parse only the structural `----:<mean>:` prefix so
// a valid name may itself contain colons while the mean and name stay exact.
static bool ParseMP4FreeformKey(const TagLib::String &key,
                                TagLib::String &mean,
                                TagLib::String &description)
{
    static const std::string prefix = "----:";
    const std::string raw = key.to8Bit(true);
    if (raw.rfind(prefix, 0) != 0) return false;
    const std::string::size_type separator = raw.find(':', prefix.size());
    if (separator == std::string::npos || separator == prefix.size()) return false;
    if (separator + 1 >= raw.size()) return false;

    const std::string meanText = raw.substr(prefix.size(), separator - prefix.size());
    const std::string descriptionText = raw.substr(separator + 1);
    if (meanText.empty() || descriptionText.empty()) return false;

    mean = TagLib::String(meanText.c_str(), TagLib::String::UTF8);
    description = TagLib::String(descriptionText.c_str(), TagLib::String::UTF8);
    return !mean.isEmpty() && !description.isEmpty();
}

static TagLib::ByteVector RenderMP4Atom(const TagLib::ByteVector &name,
                                        const TagLib::ByteVector &data)
{
    return TagLib::ByteVector::fromUInt(data.size() + 8) + name + data;
}

// TagLib's MP4::Item does not model per-`data` atom locale bytes (such as
// 0x43411A41 for Canadian French), duplicate same-key `ilst` occurrences, or
// non-UTF-8 text encodings (such as UTF-16BE `data` type 2 on `©cmt`/`©pub`).
// Capture every `ilst` atom's exact on-disk bytes in original relative order
// (keyed by the first valid parsed occurrence that TagLib::MP4::Tag retains in
// itemMap()) so untouched atoms—including mixed parsed/unparsed duplicates—
// survive byte-for-byte in their exact on-disk order.
// Refuse to save if preservation or an explicit edit/deletion is impossible
// (malformed freeform, oversized atom, empty final itemMap with unparsed atoms,
// or any explicit write/deletion targeting an unparsed atom key).
class PreservingMP4ItemFactory final : public TagLib::MP4::ItemFactory {
public:
    struct PreservedRecord {
        TagLib::MP4::Item item;
        bool hasParsed = false;
    };

    struct OriginalEntry {
        TagLib::String key;
        bool isParsed = false;
        TagLib::ByteVector renderedAtom;
    };

    static bool hasValidILSTDataSubAtom(const TagLib::ByteVector &payload)
    {
        unsigned int offset = 0;
        bool sawData = false;
        while (offset + 8 <= payload.size()) {
            const uint32_t size = payload.toUInt(offset, true);
            if (size < 8 || size > payload.size() - offset) return false;
            if (payload.mid(offset + 4, 4) == "data") {
                if (size < 16) return false;
                sawData = true;
            }
            offset += size;
        }
        return offset == payload.size() && sawData;
    }

    static bool itemsMatchForRawPreservation(const TagLib::MP4::Item &lhs,
                                             const TagLib::MP4::Item &rhs)
    {
        if (lhs.type() != rhs.type()) return false;
        const auto lhsADT = lhs.atomDataType();
        const auto rhsADT = rhs.atomDataType();
        const bool adtCompatible = (lhsADT == rhsADT) ||
            (lhs.type() == TagLib::MP4::Item::Type::StringList &&
             ((lhsADT == TagLib::MP4::TypeUTF8 && rhsADT == TagLib::MP4::TypeUndefined) ||
              (lhsADT == TagLib::MP4::TypeUndefined && rhsADT == TagLib::MP4::TypeUTF8)));
        if (!adtCompatible) return false;
        if (lhs.type() == TagLib::MP4::Item::Type::CoverArtList) {
            const auto a = lhs.toCoverArtList();
            const auto b = rhs.toCoverArtList();
            if (a.size() != b.size()) return false;
            for (unsigned int i = 0; i < a.size(); ++i) {
                if (a[i].format() != b[i].format() || a[i].data() != b[i].data()) return false;
            }
            return true;
        }
        return lhs == rhs;
    }

    TagLib::ByteVector renderItemPreservingFreeformName(
        const TagLib::String &itemName,
        const TagLib::MP4::Item &item) const
    {
        TagLib::String mean;
        TagLib::String description;
        if (!ParseMP4FreeformKey(itemName, mean, description)) {
            return TagLib::MP4::ItemFactory::renderItem(itemName, item);
        }

        TagLib::ByteVector data;
        data.append(RenderMP4Atom(
            "mean",
            TagLib::ByteVector::fromUInt(0) + mean.data(TagLib::String::UTF8)
        ));
        data.append(RenderMP4Atom(
            "name",
            TagLib::ByteVector::fromUInt(0) + description.data(TagLib::String::UTF8)
        ));

        TagLib::MP4::AtomDataType type = item.atomDataType();
        if (type == TagLib::MP4::TypeUndefined) {
            type = item.toStringList().isEmpty()
                ? TagLib::MP4::TypeImplicit
                : TagLib::MP4::TypeUTF8;
        }
        if (type == TagLib::MP4::TypeUTF8) {
            for (const auto &value : item.toStringList()) {
                data.append(RenderMP4Atom(
                    "data",
                    TagLib::ByteVector::fromUInt(type) +
                        TagLib::ByteVector(4, '\0') +
                        value.data(TagLib::String::UTF8)
                ));
            }
        } else {
            for (const auto &value : item.toByteVectorList()) {
                data.append(RenderMP4Atom(
                    "data",
                    TagLib::ByteVector::fromUInt(type) +
                        TagLib::ByteVector(4, '\0') +
                        value
                ));
            }
        }
        return RenderMP4Atom("----", data);
    }

    std::pair<TagLib::String, TagLib::MP4::Item> parseItem(
        const TagLib::MP4::Atom *atom,
        const TagLib::ByteVector &data) const override
    {
        auto parsed = TagLib::MP4::ItemFactory::parseItem(atom, data);
        if (!atom || atom->name() == "free" || atom->name() == "skip" ||
            (atom->name() == "covr" && data.isEmpty())) {
            return parsed;
        }
        if (data.size() > std::numeric_limits<uint32_t>::max() - 8) {
            unpreservable_ = true;
            return parsed;
        }
        const TagLib::ByteVector rendered = renderAtom(atom->name(), data);
        if (parsed.second.isValid() && !parsed.first.isEmpty()) {
            auto &record = records_[parsed.first];
            if (!record.hasParsed) {
                // TagLib::MP4::Tag keeps the first valid occurrence in itemMap().
                record.item = parsed.second;
                record.hasParsed = true;
            }
            originalEntries_.push_back(OriginalEntry{parsed.first, true, rendered});
        } else if (atom->name() != "----" && atom->name().size() == 4 && hasValidILSTDataSubAtom(data)) {
            const TagLib::String key(atom->name(), TagLib::String::Latin1);
            unparsedKeys_.insert(key);
            originalEntries_.push_back(OriginalEntry{key, false, rendered});
        } else {
            unpreservable_ = true;
            unpreservableName_ = atom->name();
        }
        return parsed;
    }

    TagLib::ByteVector renderItem(
        const TagLib::String &itemName,
        const TagLib::MP4::Item &item) const override
    {
        if (hasPlan_) {
            if (!emittedPlan_) {
                emittedPlan_ = true;
                return plannedILSTPayload_;
            }
            return TagLib::ByteVector();
        }
        return renderItemPreservingFreeformName(itemName, item);
    }

    bool hasUnparsedKey(const TagLib::String &key) const {
        return unparsedKeys_.count(key) > 0;
    }

    BOOL prepareForSave(const TagLib::MP4::Tag *tag,
                        const std::vector<TagLib::String> &targetedKeys,
                        NSError **error) const {
        hasPlan_ = false;
        emittedPlan_ = false;
        plannedILSTPayload_.clear();

        if (unpreservable_) {
            if (error) {
                const TagLib::ByteVector hex = unpreservableName_.toHex();
                NSString *atomHex = hex.isEmpty() ? @"" : [[NSString alloc] initWithBytes:hex.data()
                                                                                   length:hex.size()
                                                                                 encoding:NSASCIIStringEncoding];
                *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                             code:9286
                                         userInfo:@{
                                             NSLocalizedDescriptionKey : [NSString stringWithFormat:
                                                 @"MP4 file contains an unpreservable atom (%@) whose on-disk data cannot be preserved; refusing to save.",
                                                 atomHex]
                                         }];
            }
            return NO;
        }
        for (const auto &targetKey : targetedKeys) {
            if (!targetKey.isEmpty() && unparsedKeys_.count(targetKey) > 0) {
                if (error) {
                    *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                                 code:9286
                                             userInfo:@{
                                                 NSLocalizedDescriptionKey :
                                                     @"MP4 write targets an atom key that has an unparsed on-disk representation; refusing to save."
                                             }];
                }
                return NO;
            }
        }
        if (!unparsedKeys_.empty()) {
            if (!tag || tag->itemMap().isEmpty()) {
                if (error) {
                    *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                                 code:9286
                                             userInfo:@{
                                                 NSLocalizedDescriptionKey :
                                                     @"MP4 save would strip unparsed ilst atoms because no parsed items remain; refusing to save."
                                             }];
                }
                return NO;
            }
            for (const auto &unparsedKey : unparsedKeys_) {
                auto recIt = records_.find(unparsedKey);
                if (recIt == records_.end() || !recIt->second.hasParsed) {
                    if (tag->contains(unparsedKey)) {
                        if (error) {
                            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                                         code:9286
                                                     userInfo:@{
                                                         NSLocalizedDescriptionKey :
                                                             @"MP4 write targets an atom key that already has an unparsed on-disk representation; refusing to save."
                                                     }];
                        }
                        return NO;
                    }
                } else {
                    if (!tag->contains(unparsedKey) ||
                        !itemsMatchForRawPreservation(recIt->second.item, tag->item(unparsedKey))) {
                        if (error) {
                            *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                                         code:9286
                                                     userInfo:@{
                                                         NSLocalizedDescriptionKey :
                                                             @"MP4 write modifies an atom key that also has an unparsed on-disk representation; refusing to save."
                                                     }];
                        }
                        return NO;
                    }
                }
            }
        }
        if (tag) {
            for (const auto &[name, item] : tag->itemMap()) {
                if (item.type() == TagLib::MP4::Item::Type::StringList && item.toStringList().isEmpty()) {
                    if (error) {
                        *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                                     code:9286
                                                 userInfo:@{
                                                     NSLocalizedDescriptionKey :
                                                         @"MP4 save would emit an empty stringList atom with no data sub-atoms; refusing to save."
                                                 }];
                    }
                    return NO;
                }
            }
        }
        if (tag && !tag->itemMap().isEmpty()) {
            std::set<TagLib::String> handledKeys;
            for (const auto &entry : originalEntries_) {
                if (!entry.isParsed) {
                    plannedILSTPayload_.append(entry.renderedAtom);
                    continue;
                }
                if (!tag->contains(entry.key)) {
                    continue;
                }
                auto recIt = records_.find(entry.key);
                const TagLib::MP4::Item currentItem = tag->item(entry.key);
                if (recIt != records_.end() && recIt->second.hasParsed &&
                    itemsMatchForRawPreservation(recIt->second.item, currentItem)) {
                    plannedILSTPayload_.append(entry.renderedAtom);
                    handledKeys.insert(entry.key);
                } else if (handledKeys.insert(entry.key).second) {
                    plannedILSTPayload_.append(renderItemPreservingFreeformName(entry.key, currentItem));
                }
            }
            for (const auto &[name, item] : tag->itemMap()) {
                if (handledKeys.count(name) == 0) {
                    plannedILSTPayload_.append(renderItemPreservingFreeformName(name, item));
                }
            }
            hasPlan_ = true;
        }
        return YES;
    }

private:
    mutable std::map<TagLib::String, PreservedRecord> records_;
    mutable std::vector<OriginalEntry> originalEntries_;
    mutable std::set<TagLib::String> unparsedKeys_;
    mutable bool unpreservable_ = false;
    mutable TagLib::ByteVector unpreservableName_;
    mutable bool hasPlan_ = false;
    mutable bool emittedPlan_ = false;
    mutable TagLib::ByteVector plannedILSTPayload_;
};
} // namespace

// One documented maximum for API-generated zero padding on track/disc text.
// Reject wider requests instead of formatting or clamping them.
static constexpr NSInteger kMaximumGeneratedNumberPaddingWidth = 64;

// WAV and AIFF store an ID3v2 tag, but their save overloads default to
// ID3v2.4. Always pass the observed major version so an unrelated edit cannot
// silently rewrite a v2.3 chunk. TagLib's WAV overload takes the ID3 version
// as its third argument; AIFF has a dedicated version overload.
static bool SaveWAVPreservingID3Version(
    TagLib::RIFF::WAV::File *file,
    TagLib::RIFF::WAV::File::TagTypes tags,
    TagLib::File::StripTags strip)
{
    if (!file) return false;
    return file->save(tags, strip, ID3v2SaveVersion(file->ID3v2Tag()));
}

static bool SaveAIFFPreservingID3Version(TagLib::RIFF::AIFF::File *file)
{
    if (!file) return false;
    return file->save(ID3v2SaveVersion(file->tag()));
}

static bool HasNonEmptySecondaryMPEGTag(TagLib::MPEG::File *mpeg)
{
    if (!mpeg) return false;
    const bool hasAPE = mpeg->hasAPETag() && mpeg->APETag(false) && !mpeg->APETag(false)->isEmpty();
    const bool hasID3v1 = mpeg->hasID3v1Tag() && mpeg->ID3v1Tag(false) && !mpeg->ID3v1Tag(false)->isEmpty();
    return hasAPE || hasID3v1;
}

static bool HasNonEmptySecondaryTrueAudioTag(TagLib::TrueAudio::File *tta)
{
    if (!tta) return false;
    return tta->hasID3v1Tag() && tta->ID3v1Tag(false) && !tta->ID3v1Tag(false)->isEmpty();
}

static TagLib::ByteVector ReadID3v1Footer(TagLib::File &file)
{
    file.seek(-128, TagLib::File::End);
    auto bytes = file.readBlock(128);
    if (bytes.size() != 128 || !bytes.startsWith("TAG")) {
        throw std::runtime_error("Could not capture the secondary ID3v1 footer");
    }
    return bytes;
}

static bool AppendID3v1Footer(TagLib::File &file, const TagLib::ByteVector &original)
{
    const auto end = file.length();
    file.seek(end);
    file.writeBlock(original);
    file.seek(end);
    return file.readBlock(128) == original;
}

static bool SaveFLACPreservingSecondaryTags(TagLib::FLAC::File &file)
{
    if (!file.hasID3v2Tag() && !file.hasID3v1Tag()) return file.save();

    TagLib::ByteVector prefix;
    TagLib::ByteVector footer;
    if (file.hasID3v2Tag()) {
        // TagLib re-renders a leading FLAC ID3v2 tag on save. Let it remove
        // the prefix and restore the exact bytes after saving Xiph.
        const auto size = file.ID3v2Tag(false)->header()->completeTagSize();
        file.seek(0);
        prefix = file.readBlock(size);
        if (prefix.size() != size || !prefix.startsWith("ID3")) return false;
    }
    if (file.hasID3v1Tag()) footer = ReadID3v1Footer(file);
    file.strip(TagLib::FLAC::File::ID3v2 | TagLib::FLAC::File::ID3v1);
    if (!file.save()) return false;

    if (!prefix.isEmpty()) {
        const auto length = file.length();
        file.insert(prefix, 0, 0);
        file.seek(0);
        if (file.length() != length + prefix.size() || file.readBlock(prefix.size()) != prefix) return false;
    }
    return footer.isEmpty() || AppendID3v1Footer(file, footer);
}

template <typename FileType>
static bool SaveAPEPreservingSecondaryID3v1(FileType &file)
{
    if (!file.hasID3v1Tag()) return file.save();
    const auto footer = ReadID3v1Footer(file);
    file.strip(FileType::ID3v1);
    return file.save() && AppendID3v1Footer(file, footer);
}

#include "TLASFTextWrites.inc"
#include "TLTrackerCommentWrites.inc"

static bool SaveMetadataPreservingOtherTagSurfaces(TagLib::File *file)
{
    ValidateWritablePrimaryTagSurface(file);
    if (HasNonEmptySecondaryXiphOrAPETag(file) &&
        !NonEmptyTag(NativeXiphComment(file)) && !NonEmptyTag(NativeAPETag(file))) {
        throw TagLibUnsupportedWritePolicy(
            "Cannot leave the primary Xiph or APEv2 tag empty while preserving non-empty secondary ID3 metadata"
        );
    }
    if (auto *flac = dynamic_cast<TagLib::FLAC::File *>(file)) {
        return SaveFLACPreservingSecondaryTags(*flac);
    }
    if (auto *ape = dynamic_cast<TagLib::APE::File *>(file)) return SaveAPEPreservingSecondaryID3v1(*ape);
    if (auto *wavPack = dynamic_cast<TagLib::WavPack::File *>(file)) return SaveAPEPreservingSecondaryID3v1(*wavPack);
    if (auto *mpc = dynamic_cast<TagLib::MPC::File *>(file)) return SaveAPEPreservingSecondaryID3v1(*mpc);
    if (auto *wav = dynamic_cast<TagLib::RIFF::WAV::File *>(file)) {
        // WAV's default save may strip INFO while writing ID3v2, and its
        // default ID3 version is v2.4.
        return SaveWAVPreservingID3Version(
            wav, TagLib::RIFF::WAV::File::ID3v2, TagLib::File::StripNone);
    }
    if (auto *aiff = dynamic_cast<TagLib::RIFF::AIFF::File *>(file)) {
        return SaveAIFFPreservingID3Version(aiff);
    }
    if (auto *mpeg = dynamic_cast<TagLib::MPEG::File *>(file)) {
        auto *id3v2 = mpeg->ID3v2Tag(false);
        if ((!id3v2 || id3v2->isEmpty()) && HasNonEmptySecondaryMPEGTag(mpeg)) {
            throw TagLibUnsupportedWritePolicy(
                "Cannot leave the primary ID3v2 tag empty while preserving non-empty secondary APEv2 or ID3v1 metadata; keep at least one ID3v2 field or erase all tags explicitly"
            );
        }
        // A delta must not duplicate the ID3v2 projection into ID3v1.
        return mpeg->save(TagLib::MPEG::File::ID3v2, TagLib::File::StripNone,
                          ID3v2SaveVersion(id3v2), TagLib::File::DoNotDuplicate);
    }
    if (auto *tta = dynamic_cast<TagLib::TrueAudio::File *>(file)) {
        auto *id3v2 = tta->ID3v2Tag(false);
        if ((!id3v2 || id3v2->isEmpty()) && HasNonEmptySecondaryTrueAudioTag(tta)) {
            throw TagLibUnsupportedWritePolicy(
                "Cannot leave the primary ID3v2 tag empty while preserving non-empty secondary ID3v1 metadata; keep at least one ID3v2 field or erase all tags explicitly"
            );
        }
        return tta->save();
    }
    if (auto *dsf = dynamic_cast<TagLib::DSF::File *>(file)) {
        return dsf->save(ID3v2SaveVersion(dsf->tag()));
    }
    if (auto *dff = dynamic_cast<TagLib::DSDIFF::File *>(file)) {
        return dff->save(TagLib::DSDIFF::File::ID3v2, TagLib::File::StripNone,
                         ID3v2SaveVersion(dff->ID3v2Tag(false)));
    }
    if (auto *asf = dynamic_cast<TagLib::ASF::File *>(file)) return SaveASFWithOrderedAttributes(*asf);
    if (auto *it = dynamic_cast<TagLib::IT::File *>(file)) return SaveITPreservingMessageLayout(*it);
    return file->save();
}

static NSString* _Nullable TagStringToNSString(const TagLib::String& str) {
    if (str.isEmpty()) {
        return nil;
    }
    std::string utf8 = str.to8Bit(true);
    return [NSString stringWithUTF8String:utf8.c_str()];
}

// Extract number from string (e.g., "3/12" -> 3)
static NSInteger ExtractNumber(const TagLib::String& str) {
    if (str.isEmpty()) {
        return 0;
    }
    return str.toInt();
}

// Parse track/disc number string (e.g., "3/12" -> (3, 12))
static void ParseNumberPair(const TagLib::String& str, NSInteger& number, NSInteger& total) {
    if (str.isEmpty()) {
        return;
    }

    std::string s = str.to8Bit(true);
    size_t slashPos = s.find('/');

    if (slashPos != std::string::npos) {
        number = atoi(s.substr(0, slashPos).c_str());
        total = atoi(s.substr(slashPos + 1).c_str());
    } else {
        number = str.toInt();
    }
}

static bool MetadataObjectContainsNull(id value, NSUInteger depth = 0)
{
    // Bound recursion so a malformed/cyclic low-level payload cannot exhaust
    // the stack. Binary buffers are intentionally not treated as text.
    if (depth > 64) return true;
    if ([value isKindOfClass:[NSString class]]) {
        return [(NSString *)value rangeOfString:@"\0"].location != NSNotFound;
    }
    if ([value isKindOfClass:[NSArray class]]) {
        for (id entry in (NSArray *)value) {
            if (MetadataObjectContainsNull(entry, depth + 1)) return true;
        }
    } else if ([value isKindOfClass:[NSDictionary class]]) {
        for (id key in (NSDictionary *)value) {
            if (MetadataObjectContainsNull(key, depth + 1) ||
                MetadataObjectContainsNull(((NSDictionary *)value)[key], depth + 1)) return true;
        }
    }
    return false;
}

static BOOL ValidateMetadataObjectStrings(id value, NSError **error)
{
    if (!MetadataObjectContainsNull(value)) return YES;
    if (error) {
        *error = [NSError errorWithDomain:@"TagLibMetadataExtractor" code:245
                                 userInfo:@{ NSLocalizedDescriptionKey : @"Metadata text contains an unsupported null character or excessive payload nesting" }];
    }
    return NO;
}

// Convert NSString to TagLib::String (UTF-8)
static TagLib::String NSStringToTagString(NSString * _Nullable string) {
    if (!string || string.length == 0) {
        return TagLib::String();
    }
    return TagLib::String(string.UTF8String, TagLib::String::UTF8);
}

static void ApplyBasicTagMetadata(TagLib::Tag * _Nullable tag,
                                  TagLibAudioMetadata *metadata)
{
    if (!tag || !metadata) {
        return;
    }

    if (!metadata.title) {
        metadata.title = TagStringToNSString(tag->title());
    }
    if (!metadata.artist) {
        metadata.artist = TagStringToNSString(tag->artist());
    }
    if (!metadata.album) {
        metadata.album = TagStringToNSString(tag->album());
    }
    if (!metadata.genre) {
        metadata.genre = TagStringToNSString(tag->genre());
    }
    if (!metadata.comment) {
        metadata.comment = TagStringToNSString(tag->comment());
    }

    if (metadata.year.length == 0 && tag->year() > 0) {
        metadata.year = [NSString stringWithFormat:@"%u", tag->year()];
    }

    if (metadata.trackNumber <= 0 && tag->track() > 0) {
        metadata.trackNumber = tag->track();
    }

    if (metadata.trackNumberText.length == 0 && tag->track() > 0) {
        metadata.trackNumberText = PreferredNumberText(
            metadata.trackNumberText,
            [NSString stringWithFormat:@"%u", tag->track()]
        );
    }
}

static void ApplyPreferredBasicTagMetadata(TagLib::Tag * _Nullable tag,
                                           TagLibAudioMetadata *metadata)
{
    if (!tag || !metadata) {
        return;
    }

    NSString *title = TagStringToNSString(tag->title());
    if (title.length > 0) {
        metadata.title = title;
    }

    NSString *artist = TagStringToNSString(tag->artist());
    if (artist.length > 0) {
        metadata.artist = artist;
    }

    NSString *album = TagStringToNSString(tag->album());
    if (album.length > 0) {
        metadata.album = album;
    }

    NSString *genre = TagStringToNSString(tag->genre());
    if (genre.length > 0) {
        metadata.genre = genre;
    }

    NSString *comment = TagStringToNSString(tag->comment());
    if (comment.length > 0) {
        metadata.comment = comment;
    }

    if (tag->year() > 0) {
        metadata.year = [NSString stringWithFormat:@"%u", tag->year()];
    }

    if (tag->track() > 0) {
        metadata.trackNumber = tag->track();
        metadata.trackNumberText = PreferredNumberText(
            metadata.trackNumberText,
            [NSString stringWithFormat:@"%u", tag->track()]
        );
    }
}

static void ApplyAudioPropertiesMetadata(TagLib::AudioProperties * _Nullable properties,
                                         TagLibAudioMetadata *metadata)
{
    if (!properties || !metadata) {
        return;
    }

    if (metadata.duration <= 0.0) {
        metadata.duration = (NSTimeInterval)properties->lengthInMilliseconds() / 1000.0;
    }
    if (metadata.bitrate <= 0) {
        metadata.bitrate = properties->bitrate();
    }
    if (metadata.sampleRate <= 0) {
        metadata.sampleRate = properties->sampleRate();
    }
    if (metadata.channels <= 0) {
        metadata.channels = properties->channels();
    }
}

static bool HasCredibleAudioProperties(TagLibAudioMetadata *metadata)
{
    return metadata && metadata.duration > 0.0 && metadata.sampleRate > 0 && metadata.channels > 0;
}

static NSString * _Nullable TrimmedStringOrNil(NSString * _Nullable value) {
    if (!value) {
        return nil;
    }
    NSString *trimmed = [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return trimmed.length > 0 ? trimmed : nil;
}

static bool ParseUnsignedDecimalString(NSString * _Nullable value,
                                       unsigned long long maximum,
                                       unsigned long long &result)
{
    NSString *trimmed = TrimmedStringOrNil(value);
    if (!trimmed) {
        result = 0;
        return true;
    }

    const char *utf8 = trimmed.UTF8String;
    if (!utf8 || utf8[0] == '-' || utf8[0] == '+') {
        return false;
    }

    errno = 0;
    char *end = nullptr;
    unsigned long long parsed = std::strtoull(utf8, &end, 10);
    if (errno == ERANGE || !end || end == utf8 || *end != '\0' || parsed > maximum) {
        return false;
    }

    result = parsed;
    return true;
}

static BOOL SetNumericValidationError(NSError **error, NSString *description)
{
    if (error) {
        *error = [NSError errorWithDomain:@"TagLibMetadataExtractor"
                                     code:245
                                 userInfo:@{ NSLocalizedDescriptionKey : description }];
    }
    return NO;
}

static BOOL ValidateNonnegativeIntValue(NSInteger value, NSString *name, NSError **error)
{
    if (value < 0 || value > std::numeric_limits<int>::max()) {
        return SetNumericValidationError(
            error,
            [NSString stringWithFormat:@"%@ must be between 0 and %d", name, std::numeric_limits<int>::max()]
        );
    }
    return YES;
}

static BOOL ValidateNativeNumberPair(NSInteger number, NSInteger total,
                                      TLTagFileFormat format, NSError **error)
{
    if (format == TLTagFileFormatMP4 && (number > 65535 || total > 65535))
        return SetNumericValidationError(error, @"MP4 pair components must be between 0 and 65535");
    if (format == TLTagFileFormatASF && number == 0 && total > 0)
        return SetNumericValidationError(error, @"ASF has no verified total-only number representation");
    return YES;
}

static bool IsTrackerModuleFormat(TLTagFileFormat format)
{
    return format == TLTagFileFormatMOD || format == TLTagFileFormatS3M ||
        format == TLTagFileFormatIT || format == TLTagFileFormatXM;
}

// Raw numeric fields are encoded by native binary handlers too. Validate only
// submitted values, never an untouched projection being retained for a delta.
static BOOL ValidateMP4RequestedProperties(const TagLib::PropertyMap &properties, NSError **error)
{
    using Kind = NativeMP4Codec::Kind;
    for (const auto &[key, values] : properties) {
        if (values.isEmpty()) continue;
        const auto name = TagLib::MP4::ItemFactory::instance()->nameForPropertyKey(key);
        if (name.startsWith("----")) continue;
        NSString *nativeKey = TagStringToNSString(TagLib::String(name, TagLib::String::Latin1));
        const auto kind = NativeMP4Codec::forKey(nativeKey);
        const bool pair = kind == Kind::IntPair || kind == Kind::IntPairNoTrailing;
        unsigned long long maximum;
        switch (kind) {
            case Kind::IntPair: case Kind::IntPairNoTrailing: maximum = 65535; break;
            case Kind::Int: maximum = 32767; break;
            case Kind::Gnre: case Kind::Byte: maximum = 255; break;
            case Kind::UInt: maximum = MP4UnsignedDecimalItemMaximumForKey(nativeKey); break;
            case Kind::LongLong: maximum = std::numeric_limits<long long>::max(); break;
            case Kind::Bool: maximum = 1; break;
            default: continue;
        }
        if (values.size() != 1)
            return SetNumericValidationError(error, @"A native MP4 numeric owner accepts one value");
        NSString *text = TagStringToNSString(values.front());
        NSArray<NSString *> *parts = pair ? [text componentsSeparatedByString:@"/"] : @[text];
        if (parts.count > (pair ? 2u : 1u))
            return SetNumericValidationError(error, @"Malformed MP4 numeric value");
        for (NSString *part in parts) {
            // An omitted first component is the native total-only sentinel.
            NSString *trimmed = TrimmedStringOrNil(part);
            if (!trimmed && pair) continue;
            unsigned long long parsed = 0;
            if (!trimmed || !ParseUnsignedDecimalString(trimmed, maximum, parsed))
                return SetNumericValidationError(error, @"MP4 numeric property exceeds its native representation");
        }
    }
    return YES;
}

static BOOL ValidateBasicMetadataNumbers(TagLibAudioMetadata *metadata, NSError **error)
{
    if (!metadata) {
        return SetNumericValidationError(error, @"Metadata is required");
    }

    struct IntegerField {
        NSInteger value;
        __unsafe_unretained NSString *name;
    } fields[] = {
        { metadata.trackNumber, @"track number" },
        { metadata.totalTracks, @"total tracks" },
        { metadata.discNumber, @"disc number" },
        { metadata.totalDiscs, @"total discs" },
        { metadata.movementNumber, @"movement number" },
        { metadata.movementCount, @"movement count" },
        { metadata.bpm, @"BPM" },
    };

    for (const auto &field : fields) {
        if (!ValidateNonnegativeIntValue(field.value, field.name, error)) {
            return NO;
        }
    }

    for (NSString *text in @[ metadata.trackNumberText ?: @"", metadata.discNumberText ?: @"" ]) {
        NSString *number = [[text componentsSeparatedByString:@"/"] firstObject];
        number = [number stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        // A requested formatting width comes from the first component. Reject
        // oversized padding before any writer can interpret a nil format as deletion.
        if (number.length > kMaximumGeneratedNumberPaddingWidth) {
            return SetNumericValidationError(error, @"Generated number padding exceeds 64 characters");
        }
    }

    // YEAR is stored as text and may legitimately contain a complete date.
    // Explicit writes must still be representable: an all-digit value is an
    // unsigned 32-bit year, while a date form starts with a four-digit year and
    // a separator. Existing arbitrary text is preserved on read and unrelated
    // saves; this check applies to writes.
    NSString *yearText = TrimmedStringOrNil(metadata.year);
    if (yearText.length > 0) {
        bool allDigits = true;
        for (NSUInteger index = 0; index < yearText.length; ++index) {
            unichar character = [yearText characterAtIndex:index];
            if (character < '0' || character > '9') { allDigits = false; break; }
        }
        if (allDigits) {
            unsigned long long parsedYear = 0;
            if (!ParseUnsignedDecimalString(yearText,
                                            std::numeric_limits<unsigned int>::max(),
                                            parsedYear)) {
                return SetNumericValidationError(
                    error,
                    [NSString stringWithFormat:@"Year must be an unsigned decimal value no greater than %u",
                                               std::numeric_limits<unsigned int>::max()]
                );
            }
        } else {
            bool datePrefix = yearText.length >= 5;
            for (NSUInteger index = 0; datePrefix && index < 4; ++index) {
                unichar character = [yearText characterAtIndex:index];
                if (character < '0' || character > '9') datePrefix = false;
            }
            if (datePrefix) {
                unichar separator = [yearText characterAtIndex:4];
                datePrefix = separator == '-' || separator == '/' || separator == '.';
            }
            if (!datePrefix) {
                return SetNumericValidationError(
                    error,
                    @"Year must be an unsigned year or complete date text"
                );
            }
        }
    }

    switch (metadata.explicitAdvisory) {
        case TagLibExplicitAdvisoryUnspecified:
        case TagLibExplicitAdvisoryNotExplicit:
        case TagLibExplicitAdvisoryClean:
        case TagLibExplicitAdvisoryExplicit:
            break;
        default:
            return SetNumericValidationError(error, @"Explicit advisory has an unsupported rating value");
    }

    return YES;
}

static NSString * _Nullable UppercaseTrimmedString(NSString * _Nullable value) {
    NSString *trimmed = TrimmedStringOrNil(value);
    return trimmed ? trimmed.uppercaseString : nil;
}

static NSSet<NSString *> *KnownMetadataFieldKeys()
{
    static NSSet<NSString *> *keys = [] {
        NSMutableSet<NSString *> *mappedKeys = [NSMutableSet set];
        for (const auto &mapping : kMetadataFieldMappings) {
            if (mapping.canonicalPropertyKey) {
                [mappedKeys addObject:@(mapping.canonicalPropertyKey)];
            }
            for (const char *alias : mapping.propertyAliases) {
                if (alias) {
                    [mappedKeys addObject:@(alias)];
                }
            }
        }
        [mappedKeys addObjectsFromArray:@[
        @"TITLE", @"ARTIST", @"ARTISTS", @"ALBUM", @"COMMENT", @"GENRE", @"COMPOSER", @"ALBUMARTIST",
        @"DATE", @"YEAR", @"RELEASEDATE", @"ORIGINALDATE", @"ORIGINAL YEAR",
        @"TRACKNUMBER", @"TRACK", @"TRACKTOTAL", @"TOTALTRACKS", @"DISCNUMBER", @"DISC", @"DISCTOTAL", @"TOTALDISCS",
        @"TAGLIBAUDIOMETADATA_TRACKNUMBER_TEXT", @"TAGLIBAUDIOMETADATA_DISCNUMBER_TEXT",
        @"AUDIOMATOR_TRACKNUMBER_TEXT", @"AUDIOMATOR_DISCNUMBER_TEXT",
        @"COPYRIGHT", @"LYRICS", @"LABEL", @"ISRC", @"ENCODEDBY", @"ENCODING", @"ENCODERSETTINGS",
        @"TITLESORT", @"ARTISTSORT", @"ALBUMSORT", @"ALBUMARTISTSORT", @"COMPOSERSORT",
        @"GROUPING", @"SUBTITLE", @"DISCSUBTITLE", @"LYRICIST", @"CONDUCTOR", @"REMIXER", @"PRODUCER", @"ENGINEER",
        @"MOVEMENT", @"MOVEMENTNAME", @"MOVEMENTNUMBER", @"MOVEMENTCOUNT", @"WORK", @"MOOD", @"LANGUAGE", @"INITIALKEY", @"KEY", @"MEDIATYPE", @"MEDIA", @"MEDIA TYPE",
        @"ITUNESALBUMID", @"ITUNESARTISTID", @"ITUNESCATALOGID", @"ITUNESGENREID",
        @"ITUNESMEDIATYPE", @"ITUNESPURCHASEDATE", @"ITUNNORM", @"ITUNSMPB",
        @"RELEASETYPE", @"RELEASESTATUS", @"BARCODE", @"UPC", @"EAN", @"CATALOGNUMBER", @"CATALOG", @"RELEASECOUNTRY",
        @"ASIN", @"ORIGINALALBUM", @"ORIGINALARTIST",
        @"ARTISTTYPE", @"MUSICBRAINZ ARTIST TYPE", @"MUSICBRAINZ_ARTISTTYPE",
        @"BPM", @"COMPILATION", @"ITUNESADVISORY", @"ADVISORY", @"EXPLICITCONTENT", @"EXPLICIT",
        @"MUSICBRAINZ_ARTISTID", @"MUSICBRAINZ ARTISTID", @"MUSICBRAINZ ARTIST ID",
        @"MUSICBRAINZ_ALBUMID", @"MUSICBRAINZ ALBUMID", @"MUSICBRAINZ ALBUM ID",
        @"MUSICBRAINZ_ALBUMARTISTID", @"MUSICBRAINZ ALBUMARTISTID", @"MUSICBRAINZ ALBUM ARTIST ID",
        @"MUSICBRAINZ_TRACKID", @"MUSICBRAINZ TRACKID", @"MUSICBRAINZ TRACK ID",
        @"MUSICBRAINZ_RELEASEGROUPID", @"MUSICBRAINZ RELEASEGROUPID", @"MUSICBRAINZ RELEASE GROUP ID",
        @"MUSICBRAINZ_RELEASETRACKID", @"MUSICBRAINZ RELEASETRACKID", @"MUSICBRAINZ RELEASE TRACK ID",
        @"MUSICBRAINZ_WORKID", @"MUSICBRAINZ WORKID", @"MUSICBRAINZ WORK ID",
        @"MUSICBRAINZ_ALBUMTYPE", @"MUSICBRAINZ ALBUM TYPE",
        @"MUSICBRAINZ_ALBUMSTATUS", @"MUSICBRAINZ ALBUM STATUS",
        @"MUSICBRAINZ_ALBUMRELEASECOUNTRY", @"MUSICBRAINZ ALBUM RELEASE COUNTRY",
        @"ACOUSTID_ID", @"ACOUSTID ID", @"ACOUSTID_FINGERPRINT", @"ACOUSTID FINGERPRINT", @"MUSICIP_PUID",
        @"REPLAYGAIN_TRACK_GAIN", @"REPLAYGAIN_ALBUM_GAIN", @"TRACKERNAME"
        ]];
        return [mappedKeys copy];
    }();
    return keys;
}

static bool IsKnownMetadataFieldKey(NSString * _Nullable key)
{
    NSString *normalizedKey = UppercaseTrimmedString(key);
    if (!normalizedKey) {
        return false;
    }
    for (NSString *prefix in @[ @"PERFORMER:", @"INVOLVEDPEOPLE:", @"MUSICIANCREDITS:", @"COMMENT:", @"LYRICS:" ]) {
        if ([normalizedKey hasPrefix:prefix]) {
            return true;
        }
    }
    return [KnownMetadataFieldKeys() containsObject:normalizedKey];
}

static NSInteger NumberTextPreferenceScore(NSString * _Nullable value) {
    NSString *trimmed = TrimmedStringOrNil(value);
    if (!trimmed) {
        return NSIntegerMin;
    }

    NSArray<NSString *> *parts = [trimmed componentsSeparatedByString:@"/"];
    NSString *leftPart = parts.count > 0 ? parts[0] : trimmed;
    NSString *leftTrimmed = [leftPart stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    BOOL hasLeadingZeros = leftTrimmed.length > 1 && [leftTrimmed hasPrefix:@"0"];
    BOOL hasExplicitTotal = [trimmed containsString:@"/"];

    return (hasLeadingZeros ? 1000 : 0)
        + (hasExplicitTotal ? 100 : 0)
        + (NSInteger)trimmed.length;
}

static NSString * _Nullable PreferredNumberText(NSString * _Nullable currentValue,
                                                NSString * _Nullable candidateValue) {
    NSString *trimmedCurrent = TrimmedStringOrNil(currentValue);
    NSString *trimmedCandidate = TrimmedStringOrNil(candidateValue);

    if (!trimmedCandidate) {
        return trimmedCurrent;
    }

    if (!trimmedCurrent) {
        return trimmedCandidate;
    }

    return NumberTextPreferenceScore(trimmedCandidate) > NumberTextPreferenceScore(trimmedCurrent)
        ? trimmedCandidate
        : trimmedCurrent;
}

// Internal-only MP4 freeform atoms used to preserve the user's exact track/disc text
// (for example "01/10") across formats that otherwise normalize numeric pairs.
// Legacy AudioMator keys remain readable and are migrated only when the relevant
// number pair is modified.
static constexpr const char *kTagLibAudioMetadataMP4TrackNumberTextKey = "----:com.apple.iTunes:TAGLIBAUDIOMETADATA_TRACKNUMBER_TEXT";
static constexpr const char *kTagLibAudioMetadataMP4DiscNumberTextKey = "----:com.apple.iTunes:TAGLIBAUDIOMETADATA_DISCNUMBER_TEXT";
static constexpr const char *kLegacyAudioMatorMP4TrackNumberTextKey = "----:com.apple.iTunes:AUDIOMATOR_TRACKNUMBER_TEXT";
static constexpr const char *kLegacyAudioMatorMP4DiscNumberTextKey = "----:com.apple.iTunes:AUDIOMATOR_DISCNUMBER_TEXT";

typedef struct {
    const char *canonicalPropertyKey;
    const char *propertyAliases[6];
    const char *id3v2TextFrame;
    const char *id3v2UserTextDescription;
    const char *mp4Atom;
    const char *mp4FreeformDescription;
    bool multiValue;
    bool peopleField;
    bool roleQualified;
} TLMetadataFieldMapping;

static const TLMetadataFieldMapping kMetadataFieldMappings[] = {
    { "TITLE", { nullptr }, "TIT2", nullptr, "\xA9" "nam", nullptr, false, false, false },
    { "ARTIST", { nullptr }, "TPE1", nullptr, "\xA9" "ART", nullptr, true, true, false },
    { "ALBUM", { nullptr }, "TALB", nullptr, "\xA9" "alb", nullptr, false, false, false },
    { "ALBUMARTIST", { "ALBUM ARTIST", nullptr }, "TPE2", nullptr, "aART", nullptr, true, true, false },
    { "YEAR", { "DATE", nullptr }, "TDRC", nullptr, "\xA9" "day", nullptr, false, false, false },
    { "STANDALONEDATE", { nullptr }, nullptr, "DATE", nullptr, "DATE", false, false, false },
    { "RELEASEDATE", { nullptr }, "TDRL", nullptr, nullptr, "RELEASEDATE", false, false, false },
    { "ORIGINALDATE", { "ORIGINAL YEAR", nullptr }, "TDOR", nullptr, nullptr, "ORIGINALDATE", false, false, false },
    { "TRACKNUMBER", { "TRACK", nullptr }, "TRCK", nullptr, "trkn", nullptr, false, false, false },
    { "TRACKTOTAL", { "TOTALTRACKS", nullptr }, "TRCK", nullptr, "trkn", nullptr, false, false, false },
    { "DISCNUMBER", { "DISC", nullptr }, "TPOS", nullptr, "disk", nullptr, false, false, false },
    { "DISCTOTAL", { "TOTALDISCS", nullptr }, "TPOS", nullptr, "disk", nullptr, false, false, false },
    { "PICTURE", { nullptr }, "APIC", nullptr, "covr", nullptr, false, false, false },
    { "LYRICS", { nullptr }, "USLT", nullptr, "\xA9" "lyr", nullptr, false, false, false },
    { "COMMENT", { nullptr }, "COMM", nullptr, "\xA9" "cmt", nullptr, false, false, false },
    { "GENRE", { nullptr }, "TCON", nullptr, "\xA9" "gen", nullptr, true, false, false },
    { "COMPOSER", { nullptr }, "TCOM", nullptr, "\xA9" "wrt", nullptr, true, true, false },
    { "TITLESORT", { nullptr }, "TSOT", nullptr, "sonm", nullptr, false, false, false },
    { "ARTISTSORT", { nullptr }, "TSOP", nullptr, "soar", nullptr, false, false, false },
    { "ALBUMSORT", { nullptr }, "TSOA", nullptr, "soal", nullptr, false, false, false },
    { "ALBUMARTISTSORT", { nullptr }, "TSO2", nullptr, "soaa", nullptr, false, false, false },
    { "COMPOSERSORT", { nullptr }, "TSOC", nullptr, "soco", nullptr, false, false, false },
    { "CONDUCTOR", { nullptr }, "TPE3", nullptr, "\xA9" "con", nullptr, true, true, false },
    { "REMIXER", { nullptr }, "TPE4", nullptr, nullptr, "REMIXER", true, true, false },
    { "PRODUCER", { nullptr }, nullptr, "PRODUCER", nullptr, "PRODUCER", true, true, false },
    { "ENGINEER", { nullptr }, nullptr, "ENGINEER", nullptr, "ENGINEER", true, true, false },
    { "LYRICIST", { nullptr }, "TEXT", nullptr, nullptr, "LYRICIST", true, true, false },
    { "PERFORMER", { nullptr }, "TMCL", nullptr, nullptr, "PERFORMER", true, true, true },
    { "INVOLVEDPEOPLE", { nullptr }, "TIPL", nullptr, nullptr, "INVOLVEDPEOPLE", true, true, true },
    { "MUSICIANCREDITS", { nullptr }, "TMCL", nullptr, nullptr, "MUSICIANCREDITS", true, true, true },
    { "COPYRIGHT", { nullptr }, "TCOP", nullptr, "cprt", nullptr, false, false, false },
    { "LABEL", { "PUBLISHER", nullptr }, "TPUB", nullptr, "\xA9" "pub", nullptr, false, false, false },
    { "ENCODEDBY", { nullptr }, "TENC", nullptr, "\xA9" "enc", nullptr, false, false, false },
    { "ENCODING", { "ENCODERSETTINGS", nullptr }, "TSSE", nullptr, "\xA9" "too", nullptr, false, false, false },
    { "ISRC", { nullptr }, "TSRC", nullptr, nullptr, "ISRC", false, false, false },
    { "BARCODE", { "UPC", "EAN", nullptr }, nullptr, "BARCODE", nullptr, "BARCODE", false, false, false },
    { "CATALOGNUMBER", { "CATALOG NUMBER", "CATALOG", nullptr }, nullptr, "CATALOGNUMBER", nullptr, "CATALOGNUMBER", false, false, false },
    { "RELEASETYPE", { "MUSICBRAINZ_ALBUMTYPE", "MUSICBRAINZ ALBUM TYPE", nullptr }, nullptr, "MusicBrainz Album Type", nullptr, "MusicBrainz Album Type", false, false, false },
    { "RELEASESTATUS", { "MUSICBRAINZ_ALBUMSTATUS", "MUSICBRAINZ ALBUM STATUS", nullptr }, nullptr, "MusicBrainz Album Status", nullptr, "MusicBrainz Album Status", false, false, false },
    { "RELEASECOUNTRY", { "MUSICBRAINZ_ALBUMRELEASECOUNTRY", "MUSICBRAINZ ALBUM RELEASE COUNTRY", nullptr }, nullptr, "MusicBrainz Album Release Country", nullptr, "MusicBrainz Album Release Country", false, false, false },
    { "ASIN", { nullptr }, nullptr, "ASIN", nullptr, "ASIN", false, false, false },
    { "MEDIATYPE", { "MEDIA", "MEDIA TYPE", nullptr }, "TMED", nullptr, nullptr, "MEDIA", false, false, false },
    { "SUBTITLE", { nullptr }, "TIT3", nullptr, nullptr, "SUBTITLE", false, false, false },
    { "GROUPING", { nullptr }, "GRP1", nullptr, nullptr, "GROUPING", true, false, false },
    { "CONTENTGROUP", { nullptr }, "TIT1", nullptr, "\xA9" "grp", nullptr, false, false, false },
    { "DISCSUBTITLE", { nullptr }, "TSST", nullptr, nullptr, "DISCSUBTITLE", false, false, false },
    { "MOVEMENT", { "MOVEMENTNAME", nullptr }, "MVNM", nullptr, "\xA9" "mvn", nullptr, false, false, false },
    { "MOVEMENTNUMBER", { nullptr }, "MVIN", nullptr, "\xA9" "mvi", nullptr, false, false, false },
    { "MOVEMENTCOUNT", { nullptr }, "MVIN", nullptr, "\xA9" "mvc", nullptr, false, false, false },
    { "WORK", { nullptr }, nullptr, "WORK", "\xA9" "wrk", nullptr, false, false, false },
    { "MOOD", { nullptr }, "TMOO", nullptr, nullptr, "MOOD", true, false, false },
    { "LANGUAGE", { nullptr }, "TLAN", nullptr, nullptr, "LANGUAGE", true, false, false },
    { "INITIALKEY", { "KEY", nullptr }, "TKEY", nullptr, nullptr, "INITIALKEY", false, false, false },
    { "MUSICBRAINZ_ARTISTID", { "MUSICBRAINZ ARTISTID", "MUSICBRAINZ ARTIST ID", nullptr }, nullptr, "MusicBrainz Artist Id", nullptr, "MusicBrainz Artist Id", false, false, false },
    { "MUSICBRAINZ_ALBUMID", { "MUSICBRAINZ ALBUMID", "MUSICBRAINZ ALBUM ID", nullptr }, nullptr, "MusicBrainz Album Id", nullptr, "MusicBrainz Album Id", false, false, false },
    { "MUSICBRAINZ_ALBUMARTISTID", { "MUSICBRAINZ ALBUMARTISTID", "MUSICBRAINZ ALBUM ARTIST ID", nullptr }, nullptr, "MusicBrainz Album Artist Id", nullptr, "MusicBrainz Album Artist Id", false, false, false },
    { "MUSICBRAINZ_TRACKID", { "MUSICBRAINZ TRACKID", "MUSICBRAINZ TRACK ID", nullptr }, "UFID", nullptr, nullptr, "MusicBrainz Track Id", false, false, false },
    { "MUSICBRAINZ_RELEASEGROUPID", { "MUSICBRAINZ RELEASEGROUPID", "MUSICBRAINZ RELEASE GROUP ID", nullptr }, nullptr, "MusicBrainz Release Group Id", nullptr, "MusicBrainz Release Group Id", false, false, false },
    { "MUSICBRAINZ_RELEASETRACKID", { "MUSICBRAINZ RELEASETRACKID", "MUSICBRAINZ RELEASE TRACK ID", nullptr }, nullptr, "MusicBrainz Release Track Id", nullptr, "MusicBrainz Release Track Id", false, false, false },
    { "MUSICBRAINZ_WORKID", { "MUSICBRAINZ WORKID", "MUSICBRAINZ WORK ID", nullptr }, nullptr, "MusicBrainz Work Id", nullptr, "MusicBrainz Work Id", false, false, false },
    { "MUSICBRAINZ_ARTISTTYPE", { "ARTISTTYPE", "MUSICBRAINZ ARTIST TYPE", nullptr }, nullptr, "MusicBrainz Artist Type", nullptr, "MusicBrainz Artist Type", false, false, false },
    { "ACOUSTID_ID", { "ACOUSTID ID", nullptr }, nullptr, "Acoustid Id", nullptr, "Acoustid Id", false, false, false },
    { "ACOUSTID_FINGERPRINT", { "ACOUSTID FINGERPRINT", nullptr }, nullptr, "Acoustid Fingerprint", nullptr, "Acoustid Fingerprint", false, false, false },
    { "MUSICIP_PUID", { "MUSICIP PUID", nullptr }, nullptr, "MusicIP PUID", nullptr, "MusicIP PUID", false, false, false },
    { "REPLAYGAIN_TRACK_GAIN", { nullptr }, nullptr, "REPLAYGAIN_TRACK_GAIN", nullptr, "REPLAYGAIN_TRACK_GAIN", false, false, false },
    { "REPLAYGAIN_ALBUM_GAIN", { nullptr }, nullptr, "REPLAYGAIN_ALBUM_GAIN", nullptr, "REPLAYGAIN_ALBUM_GAIN", false, false, false },
    { "ITUNESALBUMID", { nullptr }, nullptr, "ITUNESALBUMID", "plID", nullptr, false, false, false },
    { "ITUNESARTISTID", { nullptr }, nullptr, "ITUNESARTISTID", "atID", nullptr, false, false, false },
    { "ITUNESCATALOGID", { nullptr }, nullptr, "ITUNESCATALOGID", "cnID", nullptr, false, false, false },
    { "ITUNESGENREID", { nullptr }, nullptr, "ITUNESGENREID", "geID", nullptr, false, false, false },
    { "ITUNESMEDIATYPE", { nullptr }, nullptr, "ITUNESMEDIATYPE", "stik", nullptr, false, false, false },
    { "ITUNESPURCHASEDATE", { nullptr }, nullptr, "ITUNESPURCHASEDATE", "purd", nullptr, false, false, false },
    { "ITUNNORM", { nullptr }, nullptr, "iTunNORM", nullptr, "iTunNORM", false, false, false },
    { "ITUNSMPB", { nullptr }, nullptr, "iTunSMPB", nullptr, "iTunSMPB", false, false, false },
    { "ITUNESADVISORY", { "ADVISORY", "EXPLICITCONTENT", "EXPLICIT", nullptr }, nullptr, "ITUNESADVISORY", "rtng", nullptr, false, false, false },
    { "BPM", { nullptr }, "TBPM", nullptr, "tmpo", nullptr, false, false, false },
    { "COMPILATION", { nullptr }, "TCMP", nullptr, "cpil", nullptr, false, false, false },
    { "REPLAYGAIN_TRACK_PEAK", { nullptr }, nullptr, "REPLAYGAIN_TRACK_PEAK", nullptr, "REPLAYGAIN_TRACK_PEAK", false, false, false },
    { "REPLAYGAIN_ALBUM_PEAK", { nullptr }, nullptr, "REPLAYGAIN_ALBUM_PEAK", nullptr, "REPLAYGAIN_ALBUM_PEAK", false, false, false },
    { "ARTISTS", { nullptr }, nullptr, "ARTISTS", nullptr, "ARTISTS", true, true, false },
    { "DIRECTOR", { nullptr }, nullptr, nullptr, "\xA9" "dir", nullptr, true, true, false },
    { "ITUNESACCOUNT", { nullptr }, nullptr, nullptr, "apID", nullptr, false, false, false },
    { "ITUNESCOMPOSERID", { nullptr }, nullptr, nullptr, "cmID", nullptr, false, false, false },
    { "ITUNESCOUNTRYID", { nullptr }, nullptr, nullptr, "sfID", nullptr, false, false, false },
    { "ITUNESGAPLESS", { "GAPLESSPLAYBACK", nullptr }, nullptr, nullptr, "pgap", nullptr, false, false, false },
    { "ITUNESHDVIDEO", { "HDVIDEO", nullptr }, nullptr, nullptr, "hdvd", nullptr, false, false, false },
    { "ITUNESOWNER", { "OWNER", nullptr }, nullptr, nullptr, "ownr", nullptr, false, false, false },
    { "RATE", { nullptr }, nullptr, nullptr, "rate", nullptr, false, false, false },
    { "SHOWMOVEMENT", { "SHOWWORKMOVEMENT", nullptr }, nullptr, nullptr, "shwm", nullptr, false, false, false },
    { "STOREDESCRIPTION", { nullptr }, nullptr, nullptr, "sdes", nullptr, false, false, false },
    { "TVEPISODE", { nullptr }, nullptr, nullptr, "tves", nullptr, false, false, false },
    { "TVEPISODEID", { nullptr }, nullptr, nullptr, "tven", nullptr, false, false, false },
    { "TVNETWORK", { nullptr }, nullptr, nullptr, "tvnn", nullptr, false, false, false },
    { "TVSEASON", { nullptr }, nullptr, nullptr, "tvsn", nullptr, false, false, false },
    { "TVSHOW", { nullptr }, nullptr, nullptr, "tvsh", nullptr, false, false, false },
    { "TVSHOWSORT", { "SHOWSORT", nullptr }, nullptr, nullptr, "sosn", nullptr, false, false, false },
    { "ORIGINALALBUM", { nullptr }, "TOAL", nullptr, nullptr, "ORIGINALALBUM", false, false, false },
    { "ORIGINALARTIST", { nullptr }, "TOPE", nullptr, nullptr, "ORIGINALARTIST", true, true, false },
};

static TLTagFileFormat DetectTagFileFormat(NSString * _Nullable ext)
{
    const TLFormatCapabilityDescriptor *descriptor = DescriptorForExtension(ext);
    return descriptor ? descriptor->format : TLTagFileFormatUnknown;
}

static bool OggPacketStartsWith(const unsigned char *packet,
                                size_t packetLength,
                                const unsigned char *signature,
                                size_t signatureLength)
{
    return packetLength >= signatureLength &&
        std::memcmp(packet, signature, signatureLength) == 0;
}

static TLTagFileFormat DetectOggCodecAtURL(NSURL * _Nullable fileURL, bool &isOgg)
{
    isOgg = false;
    const auto path = TagLibFileSystemPath(fileURL);
    if (path.empty()) {
        return TLTagFileFormatUnknown;
    }

    int descriptor = open(path.c_str(), O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
    if (descriptor < 0) {
        return TLTagFileFormatUnknown;
    }
    struct stat information = {};
    if (fstat(descriptor, &information) != 0 || !S_ISREG(information.st_mode)) {
        close(descriptor);
        return TLTagFileFormatUnknown;
    }

    // The page header and lacing table occupy at most 282 bytes. Codec
    // signatures fit in the next eight; do not read 64 KiB for every parser.
    unsigned char bytes[290] = {};
    ssize_t byteCount;
    do {
        byteCount = read(descriptor, bytes, sizeof(bytes));
    } while (byteCount < 0 && errno == EINTR);
    close(descriptor);
    if (byteCount < 4 || std::memcmp(bytes, "OggS", 4) != 0) {
        return TLTagFileFormatUnknown;
    }
    isOgg = true;
    // Accept only a version-zero beginning-of-stream identification page,
    // not a continued data packet that happens to contain a codec signature.
    if (byteCount < 27 || bytes[4] != 0 || (bytes[5] & 0x03) != 0x02) {
        return TLTagFileFormatUnknown;
    }

    size_t segmentCount = bytes[26];
    size_t packetOffset = 27 + segmentCount;
    if (packetOffset > static_cast<size_t>(byteCount)) {
        return TLTagFileFormatUnknown;
    }

    size_t packetLength = 0;
    bool packetComplete = false;
    for (size_t index = 0; index < segmentCount; ++index) {
        unsigned char lace = bytes[27 + index];
        packetLength += lace;
        if (lace < 255) {
            packetComplete = true;
            break;
        }
    }
    if (!packetComplete || packetLength == 0 || packetOffset >= static_cast<size_t>(byteCount)) {
        return TLTagFileFormatUnknown;
    }
    packetLength = std::min(packetLength, static_cast<size_t>(byteCount) - packetOffset);

    const unsigned char *packet = bytes + packetOffset;
    static const unsigned char vorbisSignature[] = { 0x01, 'v', 'o', 'r', 'b', 'i', 's' };
    static const unsigned char opusSignature[] = { 'O', 'p', 'u', 's', 'H', 'e', 'a', 'd' };
    static const unsigned char speexSignature[] = { 'S', 'p', 'e', 'e', 'x', ' ', ' ', ' ' };
    static const unsigned char oggFlacSignature[] = { 0x7f, 'F', 'L', 'A', 'C' };
    static const unsigned char nativeFlacSignature[] = { 'f', 'L', 'a', 'C' };

    if (OggPacketStartsWith(packet, packetLength, vorbisSignature, sizeof(vorbisSignature))) {
        return TLTagFileFormatOggVorbis;
    }
    if (OggPacketStartsWith(packet, packetLength, opusSignature, sizeof(opusSignature))) {
        return TLTagFileFormatOggOpus;
    }
    if (OggPacketStartsWith(packet, packetLength, speexSignature, sizeof(speexSignature))) {
        return TLTagFileFormatOggSpeex;
    }
    if (OggPacketStartsWith(packet, packetLength, oggFlacSignature, sizeof(oggFlacSignature)) ||
        OggPacketStartsWith(packet, packetLength, nativeFlacSignature, sizeof(nativeFlacSignature))) {
        return TLTagFileFormatOggFlac;
    }
    return TLTagFileFormatUnknown;
}

static TLTagFileFormat DetectTagFileFormat(NSURL * _Nullable fileURL)
{
    bool isOgg = false;
    TLTagFileFormat oggFormat = DetectOggCodecAtURL(fileURL, isOgg);
    if (isOgg) {
        return oggFormat;
    }
    return DetectTagFileFormat(fileURL.pathExtension.lowercaseString);
}

static TLMetadataContainerMask ContainerMaskForFormat(TLTagFileFormat format)
{
    switch (format) {
        case TLTagFileFormatMPEGID3:
            return TLMetadataContainerTag
                 | TLMetadataContainerPropertyMap
                 | TLMetadataContainerID3v1
                 | TLMetadataContainerID3v2
                 | TLMetadataContainerAPE;
        case TLTagFileFormatMPEGAAC:
            return TLMetadataContainerTag
                 | TLMetadataContainerPropertyMap
                 | TLMetadataContainerID3v2;
        case TLTagFileFormatMP4:
            return TLMetadataContainerTag
                 | TLMetadataContainerPropertyMap
                 | TLMetadataContainerMP4ItemMap;
        case TLTagFileFormatFLAC:
            return TLMetadataContainerTag
                 | TLMetadataContainerPropertyMap
                 | TLMetadataContainerXiph
                 | TLMetadataContainerID3v1
                 | TLMetadataContainerID3v2;
        case TLTagFileFormatOggVorbis:
        case TLTagFileFormatOggOpus:
        case TLTagFileFormatOggFlac:
        case TLTagFileFormatOggSpeex:
            return TLMetadataContainerPropertyMap
                 | TLMetadataContainerXiph;
        case TLTagFileFormatAPE:
        case TLTagFileFormatWavPack:
        case TLTagFileFormatMPC:
            return TLMetadataContainerTag
                 | TLMetadataContainerPropertyMap
                 | TLMetadataContainerAPE;
        case TLTagFileFormatWAV:
            return TLMetadataContainerTag
                 | TLMetadataContainerPropertyMap
                 | TLMetadataContainerID3v2
                 | TLMetadataContainerRIFFInfo;
        case TLTagFileFormatAIFF:
            return TLMetadataContainerTag
                 | TLMetadataContainerPropertyMap
                 | TLMetadataContainerID3v2;
        case TLTagFileFormatTTA:
            return TLMetadataContainerTag
                 | TLMetadataContainerPropertyMap
                 | TLMetadataContainerID3v1
                 | TLMetadataContainerID3v2;
        case TLTagFileFormatASF:
            return TLMetadataContainerTag
                 | TLMetadataContainerPropertyMap
                 | TLMetadataContainerASF;
        case TLTagFileFormatDSF:
        case TLTagFileFormatDSDIFF:
            return TLMetadataContainerTag
                 | TLMetadataContainerPropertyMap
                 | TLMetadataContainerID3v2;
        case TLTagFileFormatShorten:
            return TLMetadataContainerTag
                 | TLMetadataContainerPropertyMap;
        case TLTagFileFormatMOD:
        case TLTagFileFormatS3M:
        case TLTagFileFormatIT:
        case TLTagFileFormatXM:
            return TLMetadataContainerTag
                 | TLMetadataContainerPropertyMap;
        case TLTagFileFormatUnknown:
            return TLMetadataContainerNone;
    }
}

static bool IsWritableTagFileFormat(TLTagFileFormat format)
{
    switch (format) {
        case TLTagFileFormatUnknown:
        case TLTagFileFormatShorten:
        case TLTagFileFormatMOD:
            return false;
        default:
            return true;
    }
}

static NSSet<NSString *> *HiddenInternalMetadataFieldKeys()
{
    static NSSet<NSString *> *keys = [NSSet setWithArray:@[
        @"TAGLIBAUDIOMETADATA_TRACKNUMBER_TEXT",
        @"TAGLIBAUDIOMETADATA_DISCNUMBER_TEXT",
        @"----:COM.APPLE.ITUNES:TAGLIBAUDIOMETADATA_TRACKNUMBER_TEXT",
        @"----:COM.APPLE.ITUNES:TAGLIBAUDIOMETADATA_DISCNUMBER_TEXT",
        @"AUDIOMATOR_TRACKNUMBER_TEXT",
        @"AUDIOMATOR_DISCNUMBER_TEXT",
        @"----:COM.APPLE.ITUNES:AUDIOMATOR_TRACKNUMBER_TEXT",
        @"----:COM.APPLE.ITUNES:AUDIOMATOR_DISCNUMBER_TEXT",
    ]];
    return keys;
}

static bool IsHiddenInternalMetadataFieldKey(NSString * _Nullable key)
{
    NSString *normalizedKey = UppercaseTrimmedString(key);
    return normalizedKey && [HiddenInternalMetadataFieldKeys() containsObject:normalizedKey];
}

static NSDictionary<NSString *, NSString *> *NormalizedRawPropertiesForWrite(NSDictionary<NSString *, NSString *> *properties,
                                                                             NSString *ext)
{
    (void)ext;
    NSMutableDictionary<NSString *, NSString *> *normalizedProperties = [NSMutableDictionary dictionary];

    for (NSString *rawKey in properties ?: @{}) {
        NSString *trimmedKey = TrimmedStringOrNil(rawKey);
        NSString *trimmedValue = TrimmedStringOrNil(properties[rawKey]);
        if (!trimmedKey || !trimmedValue) {
            continue;
        }

        if (IsHiddenInternalMetadataFieldKey(trimmedKey)) {
            continue;
        }

        normalizedProperties[trimmedKey] = trimmedValue;
    }

    return [normalizedProperties copy];
}

// Declared before the generic codec template; implemented with other native
// ID3 writers. Generic ID3 containers must use the same date owners as MPEG.
static void SetVersionedID3v2TextFrames(TagLib::ID3v2::Tag *tag,
    NSString * _Nullable value, NSString *v23Identifier,
    NSString * _Nullable v24Identifier, NSString * _Nullable v24UserTextDescription = nil);
