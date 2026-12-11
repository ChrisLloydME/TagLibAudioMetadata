// The pinned ASF writer places the first eligible attribute for a name in
// Extended Content Description or Metadata, with the rest in Metadata Library.
// The reader concatenates those objects in file order, including objects
// inside Header Extension. New objects are appended to their parent.
class ASFAttributeOrder {
    enum Slot { Extended, Metadata, Library };
    std::vector<Slot> slots;

    static TagLib::ByteVector read(TagLib::ASF::File &file, unsigned long offset, unsigned long size)
    {
        file.seek(offset);
        auto bytes = file.readBlock(size);
        if (bytes.size() != size) {
            throw TagLibUnsupportedWritePolicy("Cannot determine ASF attribute object order");
        }
        return bytes;
    }

    static unsigned long objectSize(const TagLib::ByteVector &header, unsigned long remaining)
    {
        const auto size = header.toULongLong(16, false);
        if (size < 24 || size > remaining) {
            throw TagLibUnsupportedWritePolicy("Cannot determine ASF attribute object order");
        }
        return static_cast<unsigned long>(size);
    }

    static void appendLast(std::vector<Slot> &order, Slot slot)
    {
        // TagLib reads every occurrence but writes attributes into the last
        // object of each kind, rendering the earlier objects empty.
        order.erase(std::remove(order.begin(), order.end(), slot), order.end());
        order.push_back(slot);
    }

public:
    explicit ASFAttributeOrder(TagLib::ASF::File &file)
    {
        const TagLib::ByteVector extended("\x40\xA4\xD0\xD2\x07\xE3\xD2\x11\x97\xF0\x00\xA0\xC9\x5E\xA8\x50", 16);
        const TagLib::ByteVector extension("\xb5\x03\xbf\x5f\x2e\xa9\xcf\x11\x8e\xe3\x00\xc0\x0c\x20\x53\x65", 16);
        const TagLib::ByteVector metadata("\xea\xcb\xf8\xc5\xaf\x5b\x77\x48\x84\x67\xaa\x8c\x44\xfa\x4c\xca", 16);
        const TagLib::ByteVector library("\x94\x1c\x23\x44\x98\x94\xd1\x49\xa1\x41\x1d\x13\x4e\x45\x70\x54", 16);

        const auto header = read(file, 0, 30);
        const auto end = header.toULongLong(16, false);
        if (end < 30 || end > file.length()) {
            throw TagLibUnsupportedWritePolicy("Cannot determine ASF attribute object order");
        }
        unsigned long offset = 30;
        bool hasExtension = false;
        for (unsigned int index = 0; index < header.toUInt(24, false); ++index) {
            if (end - offset < 24) throw TagLibUnsupportedWritePolicy("Invalid ASF header object size");
            const auto object = read(file, offset, 24);
            const auto size = objectSize(object, end - offset);
            if (object.startsWith(extended)) {
                appendLast(slots, Extended);
            } else if (object.startsWith(extension)) {
                if (hasExtension || size < 46) {
                    throw TagLibUnsupportedWritePolicy("Cannot determine ASF header extension order");
                }
                hasExtension = true;
                std::vector<Slot> nested;
                const auto length = read(file, offset + 42, 4).toUInt(false);
                if (length > size - 46) throw TagLibUnsupportedWritePolicy("Invalid ASF header extension size");
                auto position = offset + 46;
                const auto limit = position + length;
                while (position < limit) {
                    if (limit - position < 24) throw TagLibUnsupportedWritePolicy("Invalid ASF attribute object size");
                    const auto child = read(file, position, 24);
                    if (child.startsWith(metadata)) appendLast(nested, Metadata);
                    if (child.startsWith(library)) appendLast(nested, Library);
                    position += objectSize(child, limit - position);
                }
                for (auto slot : { Metadata, Library }) {
                    if (std::find(nested.begin(), nested.end(), slot) == nested.end()) nested.push_back(slot);
                }
                slots.insert(slots.end(), nested.begin(), nested.end());
            }
            offset += size;
        }
        if (std::find(slots.begin(), slots.end(), Extended) == slots.end()) slots.push_back(Extended);
        if (!hasExtension) {
            slots.push_back(Metadata);
            slots.push_back(Library);
        }
    }

    TagLib::ASF::AttributeList forWrite(const TagLib::ASF::AttributeList &desired, bool strictOrder) const
    {
        using Attribute = TagLib::ASF::Attribute;
        auto slotFor = [](const TagLib::ASF::Attribute &attribute) {
            if (attribute.language() != 0 || attribute.type() == TagLib::ASF::Attribute::GuidType ||
                attribute.dataSize() > 65535) return Library;
            return attribute.stream() == 0 ? Extended : Metadata;
        };
        auto identity = [](const Attribute &attribute) {
            return std::make_tuple(attribute.language(), attribute.stream(), attribute.type());
        };
        std::vector<const Attribute *> remaining;
        for (const auto &attribute : desired) remaining.push_back(&attribute);
        TagLib::ASF::AttributeList result;
        const auto library = std::find(slots.begin(), slots.end(), Library);
        auto take = [&](Slot slot, bool fromFront) {
            auto eligible = [&](const Attribute *attribute) { return slotFor(*attribute) == slot; };
            if (std::none_of(remaining.begin(), remaining.end(), eligible)) return;
            auto selected = fromFront ? remaining.begin() : std::prev(remaining.end());
            if (!eligible(*selected) && !strictOrder) {
                // Distinct Structured identities have independent ordering.
                // Reserve only a boundary occurrence of its own identity for
                // this slot so moving it never reorders same-identity values.
                std::set<decltype(identity(**selected))> seen;
                auto boundary = [&](const Attribute *attribute) {
                    return seen.insert(identity(*attribute)).second && eligible(attribute);
                };
                if (fromFront) {
                    selected = std::find_if(remaining.begin(), remaining.end(), boundary);
                } else {
                    const auto found = std::find_if(remaining.rbegin(), remaining.rend(), boundary);
                    selected = found == remaining.rend() ? remaining.end() : std::prev(found.base());
                }
            }
            if (selected == remaining.end() || !eligible(*selected)) {
                throw TagLibUnsupportedWritePolicy("Cannot encode the requested ASF attribute order without changing language or stream");
            }
            result.append(**selected);
            remaining.erase(selected);
        };
        for (auto slot = slots.begin(); slot != library; ++slot) take(*slot, true);
        for (auto slot = slots.end(); --slot != library;) take(*slot, false);
        for (const auto *attribute : remaining) result.append(*attribute);
        return result;
    }
};

static bool IsASFContentDescriptionKey(const TagLib::String &key)
{
    return key == "TITLE" || key == "ARTIST" || key == "COMMENT" || key == "COPYRIGHT" ||
        key == "AUTHOR" || key == "DESCRIPTION";
}

static TagLib::ASF::AttributeList ASFUnicodeAttributes(const TagLib::StringList &values)
{
    TagLib::ASF::AttributeList result;
    for (const auto &value : values) result.append(TagLib::ASF::Attribute(value));
    return result;
}

static void ValidateASFTextWrite(TagLib::ASF::File &file, const TagLib::PropertyMap &properties, bool native)
{
    std::unique_ptr<ASFAttributeOrder> order;
    for (const auto &[key, values] : properties) {
        if (!native && IsASFContentDescriptionKey(key)) {
            if (values.size() > 1) {
                throw TagLibUnsupportedWritePolicy("ASF Content Description fields accept a single text value");
            }
            if (!values.isEmpty() && TagLib::ASF::Attribute(values.front()).dataSize() > 65535) {
                throw TagLibUnsupportedWritePolicy("ASF Content Description text exceeds its UTF-16 slot");
            }
            continue;
        }
        if (values.size() <= 1) continue;
        if (!native) {
            TagLib::ASF::Tag mapped;
            TagLib::PropertyMap requested;
            requested.replace(key, values);
            if (!mapped.setProperties(requested).isEmpty()) {
                throw TagLibUnsupportedWritePolicy("ASF PropertyMap cannot store this array; use native asfAttributes");
            }
        }
        if (!order) order = std::make_unique<ASFAttributeOrder>(file);
        order->forWrite(ASFUnicodeAttributes(values), true);
    }
}

static void PrepareASFAttributeOrder(TagLib::ASF::File &file, bool reorder)
{
    std::unique_ptr<ASFAttributeOrder> order;
    auto &attributes = file.tag()->attributeListMap();
    for (auto &[key, values] : attributes) {
        if (values.size() <= 1) continue;
        if (!order) order = std::make_unique<ASFAttributeOrder>(file);
        auto ordered = order->forWrite(values, key == "WM/Picture");
        if (reorder) values = std::move(ordered);
    }
}

static bool SaveASFWithOrderedAttributes(TagLib::ASF::File &file)
{
    PrepareASFAttributeOrder(file, true);
    return file.save();
}

static void SetASFPropertiesPreservingUntouchedAttributes(TagLib::ASF::Tag &tag,
                                                          const TagLib::PropertyMap &properties)
{
    const auto before = tag.properties();
    const auto original = tag.attributeListMap();
    TagLib::PropertyMap changed;
    for (const auto &[key, values] : properties) {
        if (before.value(key) != values) changed.replace(key, values);
    }
    for (const auto &[key, values] : before) {
        if (properties.value(key).isEmpty()) changed.replace(key, TagLib::StringList(TagLib::String("")));
    }
    // Ask the pinned tag codec for the native identities of changed keys.
    // A sentinel supplies the identity of a removed property.
    TagLib::ASF::Tag mapped;
    mapped.setProperties(changed);
    tag.setProperties(properties);
    for (const auto &[key, values] : original) {
        if (!mapped.contains(key)) tag.setAttribute(key, values);
    }
}
