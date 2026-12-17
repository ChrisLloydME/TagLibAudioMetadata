#pragma once

namespace {

static constexpr std::array<uint32_t, 256> MakeTLOggCRC32Table()
{
    std::array<uint32_t, 256> table{};
    for (unsigned i = 0; i < 256; ++i) {
        uint32_t crc = i << 24;
        for (unsigned bit = 0; bit < 8; ++bit) {
            crc = (crc << 1) ^ ((crc & 0x80000000u) ? 0x04c11db7u : 0u);
        }
        table[i] = crc;
    }
    return table;
}

static uint32_t UpdateTLOggCRC32(uint32_t crc, const TagLib::ByteVector &bytes)
{
    static constexpr auto table = MakeTLOggCRC32Table();
    for (const auto byte : bytes) {
        crc = (crc << 8) ^ table[static_cast<uint8_t>((crc >> 24) ^ static_cast<uint8_t>(byte))];
    }
    return crc;
}

// TagLib caches pages when fetching packets. Stream the audio through lacing
// instead, keeping just one page even when an audio packet spans many pages.
class TLOggFLACPackets {
public:
    explicit TLOggFLACPackets(TagLib::Ogg::FLAC::File &file)
        : file(file), fileLength(file.length()) {}

    bool startPacket() { return readSpan(false); }

    bool skipHeaderPacket()
    {
        if (!startPacket()) return false;
        while (continues) {
            if (!readSpan(true)) return false;
        }
        cursor = spanEnd;
        return true;
    }

    bool startAudio()
    {
        if (!atPageEnd()) return false;
        readingAudio = true;
        return true;
    }

    bool takeBytes(size_t requested, const uint8_t *&bytes, size_t &count)
    {
        if (cursor == spanEnd && (!continues || !readSpan(true) || cursor == spanEnd)) return false;
        count = std::min(requested, spanEnd - cursor);
        bytes = reinterpret_cast<const uint8_t *>(std::as_const(payload).data()) + cursor;
        cursor += count;
        return true;
    }

    bool finishPacket()
    {
        if (cursor != spanEnd) return false;
        // A packet whose size is a multiple of 255 can end on a zero lace
        // on the next page, after its last payload byte has been read.
        return !continues || (readSpan(true) && cursor == spanEnd && !continues);
    }

    bool atPageEnd() const { return lace == lacing.size(); }
    bool atLastCompletedPacketOnPage() const { return lace == lastTerminatingLace; }
    uint64_t granulePosition() const { return granule; }
    bool atStreamEnd() const { return eos && atPageEnd() && !continues && offset == fileLength; }

private:
    bool readSpan(bool continuation)
    {
        if (atPageEnd() && !readPage(continuation)) return false;
        cursor = spanEnd;
        uint8_t length = 0;
        do {
            length = static_cast<uint8_t>(lacing[lace++]);
            spanEnd += length;
        } while (length == 255 && !atPageEnd());
        continues = length == 255;
        return true;
    }

    bool readPage(bool continuation)
    {
        if (eos || fileLength - offset < 27) return false;
        file.seek(offset);
        auto header = file.readBlock(27);
        if (header.size() != 27 || !header.startsWith("OggS") || header[4] != 0) return false;
        const unsigned flags = static_cast<uint8_t>(header[5]);
        const unsigned segments = static_cast<uint8_t>(header[26]);
        const auto pageSerial = header.toUInt(14, 4, false);
        if ((flags & 0xf8u) || bool(flags & 1u) != continuation || bool(flags & 2u) != (offset == 0) ||
            (offset != 0 && pageSerial != serial) || header.toUInt(18, 4, false) != sequence || segments == 0) {
            return false;
        }

        lacing = file.readBlock(segments);
        if (lacing.size() != segments) return false;
        unsigned payloadSize = 0;
        lastTerminatingLace = 0;
        for (unsigned i = 0; i < segments; ++i) {
            const auto length = static_cast<uint8_t>(lacing[i]);
            payloadSize += length;
            if (length < 255) lastTerminatingLace = i + 1;
        }
        const auto pageSize = static_cast<TagLib::offset_t>(27u + segments + payloadSize);
        if (pageSize > fileLength - offset) return false;
        payload = file.readBlock(payloadSize);
        if (payload.size() != payloadSize) return false;

        const uint32_t checksum = header.toUInt(22, 4, false);
        std::fill_n(header.begin() + 22, 4, 0);
        uint32_t crc = UpdateTLOggCRC32(0, header);
        crc = UpdateTLOggCRC32(crc, lacing);
        crc = UpdateTLOggCRC32(crc, payload);
        if (crc != checksum) return false;

        granule = header.toULongLong(6, false);
        const bool noPacketEnd = lastTerminatingLace == 0;
        const bool unsetGranule = granule == std::numeric_limits<uint64_t>::max();
        if (readingAudio ? (noPacketEnd && !unsetGranule) : (granule != 0 && !(noPacketEnd && unsetGranule))) {
            return false;
        }
        serial = pageSerial;
        eos = (flags & 4u) != 0;
        ++sequence;
        offset += pageSize;
        lace = 0;
        spanEnd = 0;
        return true;
    }

    TagLib::Ogg::FLAC::File &file;
    const TagLib::offset_t fileLength;
    TagLib::offset_t offset = 0;
    uint32_t serial = 0;
    uint32_t sequence = 0;
    uint64_t granule = 0;
    TagLib::ByteVector lacing;
    TagLib::ByteVector payload;
    unsigned lace = 0;
    unsigned lastTerminatingLace = 0;
    size_t cursor = 0;
    size_t spanEnd = 0;
    bool continues = false;
    bool eos = false;
    bool readingAudio = false;
};

} // namespace
