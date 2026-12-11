struct TrackerCommentLayout {
    std::vector<unsigned int> writableWidths;
    size_t slotCount = 0;
    bool hasMessageStorage = false;
    unsigned int messageCapacity = 0;
};

static bool HasTrackerCommentSlots(TagLib::File *file)
{
    return dynamic_cast<TagLib::S3M::File *>(file) || dynamic_cast<TagLib::IT::File *>(file)
        || dynamic_cast<TagLib::XM::File *>(file);
}

static TrackerCommentLayout ReadTrackerCommentLayout(TagLib::File &file)
{
    const auto invalidLayout = TagLibUnsupportedWritePolicy("Cannot determine safe tracker comment slots");
    const auto end = static_cast<uint64_t>(file.length());
    auto read = [&](uint64_t offset, unsigned int width) {
        if (offset > end || width > end - offset) throw invalidLayout;
        file.seek(offset);
        auto bytes = file.readBlock(width);
        if (bytes.size() != width) throw invalidLayout;
        return bytes;
    };

    TrackerCommentLayout layout;
    if (dynamic_cast<TagLib::XM::File *>(&file)) {
        const auto header = read(0, 74);
        uint64_t position = 60ULL + header.toUInt(60, false);
        if (position > end) throw invalidLayout;
        for (unsigned int i = 0; i < header.toUShort(70, false); ++i) {
            const auto pattern = read(position, 9);
            const auto width = pattern.toUInt(0, false);
            if (width < 9) throw invalidLayout;
            position += static_cast<uint64_t>(width) + pattern.toUShort(7, false);
            if (position > end) throw invalidLayout;
        }

        std::vector<unsigned int> samples;
        for (unsigned int i = 0; i < header.toUShort(72, false); ++i) {
            const auto width = read(position, 4).toUInt(false);
            if (width < 4 || width > end - position) throw invalidLayout;
            layout.writableWidths.push_back(std::min(22U, width - 4));
            const auto instrument = read(position, std::min(width, 33U));
            const unsigned int count = width >= 29 ? instrument.toUShort(27, false) : 0;
            position += width;
            if (!count) continue;
            if (width < 33) throw invalidLayout;
            const auto sampleWidth = instrument.toUInt(29, false);
            uint64_t audioBytes = 0;
            for (unsigned int j = 0; j < count; ++j) {
                if (sampleWidth > end - position) throw invalidLayout;
                if (sampleWidth >= 4) {
                    const auto length = read(position, 4).toUInt(false);
                    if (sampleWidth == 4 && length != 0) throw invalidLayout;
                    audioBytes += length;
                }
                samples.push_back(sampleWidth > 18 ? std::min(22U, sampleWidth - 18) : 0);
                position += sampleWidth;
            }
            if (audioBytes > end - position) throw invalidLayout;
            position += audioBytes;
        }
        layout.slotCount = layout.writableWidths.size() + samples.size();
        // The pinned XM writer does not consume an input line for a sample
        // whose header has no name. Its reader still contributes a blank line.
        for (auto width : samples) {
            if (!width) break;
            layout.writableWidths.push_back(width);
        }
        return layout;
    }

    const bool it = dynamic_cast<TagLib::IT::File *>(&file) != nullptr;
    const auto header = read(0, it ? 192 : 96);
    const unsigned int orders = header.toUShort(32, false);
    const unsigned int instruments = it ? header.toUShort(34, false) : 0;
    const unsigned int samples = header.toUShort(it ? 36 : 34, false);
    const unsigned int patterns = header.toUShort(it ? 38 : 36, false);
    const unsigned int pointerWidth = it ? 4 : 2;
    const uint64_t table = (it ? 192 : 96) + orders;
    const uint64_t tableEnd = table + (instruments + samples + patterns) * pointerWidth;
    if (tableEnd > end) throw invalidLayout;

    uint64_t messageOffset = end;
    unsigned int messageLength = 0;
    if (it && (header.toUShort(46, false) & 1)) {
        messageLength = header.toUShort(54, false);
        if (messageLength) {
            messageOffset = header.toUInt(56, false);
            if (messageOffset < tableEnd || messageOffset > end || messageLength > end - messageOffset) {
                throw invalidLayout;
            }
        }
    }
    const unsigned int width = it ? 25 : 27;
    std::vector<uint64_t> names;
    for (unsigned int i = 0; i < instruments + samples; ++i) {
        const auto pointer = read(table + i * pointerWidth, pointerWidth);
        const uint64_t offset = it ? pointer.toUInt(false) : pointer.toUShort(false) * 16ULL;
        const uint64_t name = offset + (it ? (i < instruments ? 32 : 20) : 48);
        if (offset < tableEnd || name > end || width + 1 > end - name) throw invalidLayout;
        if (messageLength && name < messageOffset + messageLength && messageOffset < name + width + 1) {
            throw invalidLayout;
        }
        if (it && read(offset, 4) != (i < instruments ? "IMPI" : "IMPS")) throw invalidLayout;
        names.push_back(name);
        layout.writableWidths.push_back(width);
    }
    std::sort(names.begin(), names.end());
    for (size_t i = 1; i < names.size(); ++i) {
        if (names[i] < names[i - 1] + width + 1) throw invalidLayout;
    }
    layout.slotCount = layout.writableWidths.size();
    layout.hasMessageStorage = it;
    if (it) {
        layout.messageCapacity = messageOffset + messageLength == end
            ? 7999 : std::min(7999U, messageLength - 1);
    }
    return layout;
}

static NSString *ProjectedTrackerComment(TagLib::File &file, NSString *text)
{
    const auto layout = ReadTrackerCommentLayout(file);
    NSArray<NSString *> *lines = text.length ? [text componentsSeparatedByString:@"\n"] : @[];
    const size_t count = lines.count;
    const size_t nameCount = std::min(count, layout.writableWidths.size());
    for (size_t i = 0; i < nameCount; ++i) {
        NSString *line = lines[i];
        if (line.length > layout.writableWidths[i]) {
            throw TagLibUnsupportedWritePolicy("A tracker comment line exceeds its name slot");
        }
        for (NSUInteger j = 0; j < line.length; ++j) {
            const auto byte = [line characterAtIndex:j];
            if (byte == 0 || byte > 254) {
                throw TagLibUnsupportedWritePolicy("A tracker comment name cannot round-trip as Latin-1");
            }
        }
    }
    if (count > nameCount) {
        if (!layout.hasMessageStorage) {
            throw TagLibUnsupportedWritePolicy("The tracker comment has more lines than its writable name slots");
        }
        NSString *message = [[lines subarrayWithRange:NSMakeRange(nameCount, count - nameCount)]
            componentsJoinedByString:@"\n"];
        if (!message.length || message.length > layout.messageCapacity) {
            throw TagLibUnsupportedWritePolicy("The tracker comment exceeds its IT song message storage");
        }
        for (NSUInteger i = 0; i < message.length; ++i) {
            const auto byte = [message characterAtIndex:i];
            if (byte == 0 || byte > 255 || byte == '\r') {
                throw TagLibUnsupportedWritePolicy("The IT song message cannot round-trip as Latin-1 lines");
            }
        }
    }

    NSMutableString *projection = [text mutableCopy];
    for (size_t i = std::max<size_t>(1, count); i < layout.slotCount; ++i) {
        [projection appendString:@"\n"];
    }
    return projection;
}

static bool SaveITPreservingMessageLayout(TagLib::IT::File &file)
{
    const auto length = file.length();
    file.seek(46);
    const auto header = file.readBlock(14);
    if (header.size() != 14) return false;
    if (!file.save()) return false;
    if ((header.toUShort(false) & 1) || file.length() != length + 1) return true;

    // The writer attaches a one-byte empty message even for a name-only edit.
    // Retain the no-message layout when that is the only appended byte.
    file.seek(54);
    const auto message = file.readBlock(6);
    if (message.size() != 6) return false;
    if (message.toUShort(false) != 1 || message.toUInt(2, false) != length) return true;
    file.seek(length);
    if (file.readBlock(1) != TagLib::ByteVector(1, 0)) return true;
    file.seek(46);
    file.writeBlock(header);
    file.removeBlock(length, 1);
    return file.length() == length;
}
