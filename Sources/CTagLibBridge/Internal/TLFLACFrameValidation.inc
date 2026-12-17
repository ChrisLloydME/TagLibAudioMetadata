#pragma once

namespace {

struct TLFLACStreamInfo {
    uint16_t minBlockSize = 0;
    uint16_t maxBlockSize = 0;
    uint32_t sampleRate = 0;
    uint8_t channels = 0;
    uint8_t bitsPerSample = 0;
};

static constexpr std::array<uint8_t, 256> MakeTLFLACCRC8Table()
{
    std::array<uint8_t, 256> table{};
    for (unsigned i = 0; i < 256; ++i) {
        uint8_t crc = static_cast<uint8_t>(i);
        for (unsigned bit = 0; bit < 8; ++bit) {
            crc = static_cast<uint8_t>((crc << 1) ^ ((crc & 0x80u) ? 0x07u : 0x00u));
        }
        table[i] = crc;
    }
    return table;
}

static constexpr std::array<uint16_t, 256> MakeTLFLACCRC16Table()
{
    std::array<uint16_t, 256> table{};
    for (unsigned i = 0; i < 256; ++i) {
        uint16_t crc = static_cast<uint16_t>(i << 8);
        for (unsigned bit = 0; bit < 8; ++bit) {
            crc = static_cast<uint16_t>((crc << 1) ^ ((crc & 0x8000u) ? 0x8005u : 0x0000u));
        }
        table[i] = crc;
    }
    return table;
}

static constexpr auto kTLFLACCRC8Table = MakeTLFLACCRC8Table();
static constexpr auto kTLFLACCRC16Table = MakeTLFLACCRC16Table();

static inline uint8_t UpdateTLFLACCRC8(uint8_t crc, uint8_t byte)
{
    return kTLFLACCRC8Table[static_cast<uint8_t>(crc ^ byte)];
}

static inline uint16_t UpdateTLFLACCRC16(uint16_t crc, uint8_t byte)
{
    return static_cast<uint16_t>((crc << 8) ^ kTLFLACCRC16Table[static_cast<uint8_t>((crc >> 8) ^ byte)]);
}

static inline unsigned CountLeadingZeros8(uint8_t value)
{
    return static_cast<unsigned>(__builtin_clz(static_cast<unsigned>(value))) -
        (static_cast<unsigned>(sizeof(unsigned) * 8) - 8u);
}

static bool ParseTLFLACStreamInfo(const TagLib::ByteVector &info,
                                  const TagLib::FLAC::Properties *properties,
                                  TLFLACStreamInfo &out)
{
    if (!properties || info.size() != 34) return false;
    const uint16_t minBlockSize = static_cast<uint16_t>(
        (static_cast<uint16_t>(static_cast<uint8_t>(info[0])) << 8) | static_cast<uint8_t>(info[1]));
    const uint16_t maxBlockSize = static_cast<uint16_t>(
        (static_cast<uint16_t>(static_cast<uint8_t>(info[2])) << 8) | static_cast<uint8_t>(info[3]));
    uint64_t parameters = 0;
    for (unsigned i = 10; i < 18; ++i) {
        parameters = (parameters << 8) | static_cast<uint8_t>(info[i]);
    }
    const uint32_t sampleRate = static_cast<uint32_t>(parameters >> 44);
    const uint8_t channels = static_cast<uint8_t>(((parameters >> 41) & 7u) + 1u);
    const uint8_t bitsPerSample = static_cast<uint8_t>(((parameters >> 36) & 31u) + 1u);
    const uint64_t totalSamples = parameters & 0xfffffffffull;

    if (minBlockSize < 16 || maxBlockSize < minBlockSize ||
        sampleRate == 0 || channels == 0 || channels > 8 ||
        bitsPerSample < 4 || bitsPerSample > 32 || totalSamples != 0) {
        return false;
    }
    if (properties->sampleFrames() != 0 ||
        properties->sampleRate() != static_cast<int>(sampleRate) ||
        properties->channels() != static_cast<int>(channels) ||
        properties->bitsPerSample() != static_cast<int>(bitsPerSample)) {
        return false;
    }

    out.minBlockSize = minBlockSize;
    out.maxBlockSize = maxBlockSize;
    out.sampleRate = sampleRate;
    out.channels = channels;
    out.bitsPerSample = bitsPerSample;
    return true;
}

struct TLFLACBitReader {
    static constexpr size_t kBufferCapacity = 65536;

    TLOggFLACPackets *ogg = nullptr;

    // Streaming file-backed source (bounded memory for native FLAC files).
    TagLib::FLAC::File *file = nullptr;
    uint64_t filePos = 0;
    uint64_t fileEnd = 0;
    TagLib::ByteVector buffer;
    const uint8_t *bufferData = nullptr;
    size_t bufferSize = 0;
    size_t bufPos = 0;

    uint8_t currentByte = 0;
    uint8_t bitsLeft = 0;
    uint16_t frameCRC16 = 0;

    explicit TLFLACBitReader(TLOggFLACPackets &packets) : ogg(&packets) {}

    TLFLACBitReader(TagLib::FLAC::File *inputFile, uint64_t startOffset, uint64_t endOffset)
        : file(inputFile), filePos(startOffset), fileEnd(endOffset) {}

    void resetFrameCRC()
    {
        frameCRC16 = 0;
    }

    bool atNativeEnd() const
    {
        return bitsLeft == 0 && bufPos == bufferSize && filePos == fileEnd;
    }

    bool refillBuffer()
    {
        if (filePos >= fileEnd) return false;
        const uint64_t remaining = fileEnd - filePos;
        const size_t toRead = static_cast<size_t>(std::min<uint64_t>(kBufferCapacity, remaining));
        file->seek(static_cast<TagLib::offset_t>(filePos));
        buffer = file->readBlock(toRead);
        if (buffer.size() != toRead) return false;
        bufferData = reinterpret_cast<const uint8_t *>(std::as_const(buffer).data());
        bufferSize = toRead;
        bufPos = 0;
        filePos += toRead;
        return true;
    }

    bool takeBytes(size_t requested, const uint8_t *&bytes, size_t &count)
    {
        if (ogg) return ogg->takeBytes(requested, bytes, count);
        if (bufPos == bufferSize && !refillBuffer()) return false;
        count = std::min(requested, bufferSize - bufPos);
        bytes = bufferData + bufPos;
        bufPos += count;
        return true;
    }

    bool nextRawByte(uint8_t &out)
    {
        const uint8_t *byte = nullptr;
        size_t count = 0;
        if (!takeBytes(1, byte, count)) return false;
        out = *byte;
        frameCRC16 = UpdateTLFLACCRC16(frameCRC16, out);
        return true;
    }

    bool readAlignedByte(uint8_t &out)
    {
        if (bitsLeft != 0) return false;
        return nextRawByte(out);
    }

    bool readBits(unsigned count, uint32_t &out)
    {
        if (count == 0 || count > 32) return false;
        uint32_t value = 0;
        while (count > 0) {
            if (bitsLeft == 0) {
                if (!nextRawByte(currentByte)) return false;
                bitsLeft = 8;
            }
            const unsigned take = std::min<unsigned>(bitsLeft, count);
            const unsigned shift = bitsLeft - take;
            const uint32_t mask = (1u << take) - 1u;
            value = (value << take) | ((static_cast<uint32_t>(currentByte) >> shift) & mask);
            bitsLeft = static_cast<uint8_t>(bitsLeft - take);
            count -= take;
        }
        out = value;
        return true;
    }

    bool skipBits(uint64_t count)
    {
        if (count == 0) return true;
        if (bitsLeft > 0) {
            if (count <= bitsLeft) {
                bitsLeft = static_cast<uint8_t>(bitsLeft - count);
                return true;
            }
            count -= bitsLeft;
            bitsLeft = 0;
        }

        uint64_t wholeBytes = count / 8;
        const uint8_t remBits = static_cast<uint8_t>(count % 8);
        while (wholeBytes > 0) {
            const uint8_t *bytes = nullptr;
            size_t taken = 0;
            if (!takeBytes(static_cast<size_t>(wholeBytes), bytes, taken)) return false;
            for (size_t i = 0; i < taken; ++i) frameCRC16 = UpdateTLFLACCRC16(frameCRC16, bytes[i]);
            wholeBytes -= taken;
        }

        if (remBits > 0) {
            if (!nextRawByte(currentByte)) return false;
            bitsLeft = static_cast<uint8_t>(8 - remBits);
        }
        return true;
    }

    bool readUnary(uint64_t maxZeros, uint64_t &zerosOut)
    {
        uint64_t zeros = 0;
        if (bitsLeft > 0) {
            const uint8_t aligned = static_cast<uint8_t>(currentByte << (8 - bitsLeft));
            if (aligned != 0) {
                const unsigned lead = CountLeadingZeros8(aligned);
                if (lead > maxZeros) return false;
                bitsLeft = static_cast<uint8_t>(bitsLeft - (lead + 1));
                zerosOut = lead;
                return true;
            }
            if (bitsLeft > maxZeros) return false;
            zeros = bitsLeft;
            bitsLeft = 0;
        }

        while (true) {
            uint8_t b = 0;
            if (!nextRawByte(b)) return false;
            if (b == 0) {
                if (8u > maxZeros - zeros) return false;
                zeros += 8u;
                continue;
            }
            const unsigned lead = CountLeadingZeros8(b);
            if (lead > maxZeros - zeros) return false;
            zeros += lead;
            currentByte = b;
            bitsLeft = static_cast<uint8_t>(7u - lead);
            zerosOut = zeros;
            return true;
        }
    }

    bool verifyZeroPaddingToByteBoundary()
    {
        if (bitsLeft == 0) return true;
        const uint8_t mask = static_cast<uint8_t>((1u << bitsLeft) - 1u);
        if ((currentByte & mask) != 0) return false;
        bitsLeft = 0;
        return true;
    }
};

static bool ParseTLFLACResidual(TLFLACBitReader &reader, uint32_t blockSize, uint32_t order)
{
    uint32_t method = 0;
    uint32_t partitionOrder = 0;
    if (!reader.readBits(2, method) || method > 1) return false;
    if (!reader.readBits(4, partitionOrder)) return false;

    const uint32_t partitions = 1u << partitionOrder;
    if (blockSize % partitions != 0) return false;
    const uint32_t perPartition = blockSize / partitions;
    if (perPartition <= order) return false;

    const unsigned paramBits = 4u + method;
    const uint32_t escape = (1u << paramBits) - 1u;
    for (uint32_t p = 0; p < partitions; ++p) {
        const uint32_t sampleCount = perPartition - (p == 0 ? order : 0u);
        uint32_t param = 0;
        if (!reader.readBits(paramBits, param)) return false;
        if (param == escape) {
            uint32_t rawBits = 0;
            if (!reader.readBits(5, rawBits)) return false;
            if (!reader.skipBits(static_cast<uint64_t>(sampleCount) * rawBits)) return false;
        } else {
            // The folded form of INT32_MIN is forbidden by RFC 9639.
            static constexpr uint64_t maxResidual = std::numeric_limits<uint32_t>::max() - 1u;
            const uint64_t maxQuotient = maxResidual >> param;
            for (uint32_t s = 0; s < sampleCount; ++s) {
                uint64_t quotient = 0;
                if (!reader.readUnary(maxQuotient, quotient)) return false;
                if (param == 0) continue;
                if (quotient == maxQuotient) {
                    uint32_t remainder = 0;
                    if (!reader.readBits(param, remainder) || ((quotient << param) | remainder) > maxResidual) {
                        return false;
                    }
                } else if (!reader.skipBits(param)) {
                    return false;
                }
            }
        }
    }
    return true;
}

static bool ParseTLFLACSubframe(TLFLACBitReader &reader, uint32_t blockSize, uint32_t subframeDepth)
{
    uint32_t header = 0;
    if (!reader.readBits(8, header) || (header & 0x80u) != 0) return false;

    uint32_t wasted = 0;
    if ((header & 0x01u) != 0) {
        if (subframeDepth < 2) return false;
        uint64_t zeros = 0;
        if (!reader.readUnary(subframeDepth - 2u, zeros)) return false;
        wasted = static_cast<uint32_t>(zeros + 1u);
    }
    if (wasted >= subframeDepth) return false;
    const uint32_t sampleWidth = subframeDepth - wasted;

    const uint32_t type = (header >> 1) & 0x3fu;
    if (type == 0) {
        // CONSTANT
        return reader.skipBits(sampleWidth);
    }
    if (type == 1) {
        // VERBATIM
        return reader.skipBits(static_cast<uint64_t>(blockSize) * sampleWidth);
    }
    if (type >= 8 && type <= 12) {
        // FIXED
        const uint32_t order = type - 8u;
        if (order > blockSize) return false;
        if (!reader.skipBits(static_cast<uint64_t>(order) * sampleWidth)) return false;
        return ParseTLFLACResidual(reader, blockSize, order);
    }
    if (type >= 32) {
        // LPC
        const uint32_t order = type - 31u;
        if (order > blockSize) return false;
        if (!reader.skipBits(static_cast<uint64_t>(order) * sampleWidth)) return false;
        uint32_t precisionCode = 0;
        if (!reader.readBits(4, precisionCode) || precisionCode == 15) return false;
        const uint32_t precision = precisionCode + 1u;
        uint32_t shift = 0;
        if (!reader.readBits(5, shift) || shift >= 16) return false;
        if (!reader.skipBits(static_cast<uint64_t>(precision) * order)) return false;
        return ParseTLFLACResidual(reader, blockSize, order);
    }
    return false;
}

struct TLFLACFrame {
    bool variableBlock;
    uint64_t number;
    uint32_t blockSize;
};

static bool ParseCompleteTLFLACFrame(TLFLACBitReader &reader,
                                     const TLFLACStreamInfo &streamInfo,
                                     TLFLACFrame &frame)
{
    static constexpr uint32_t kSampleRates[12] = {
        0, 88200, 176400, 192000, 8000, 16000, 22050, 24000, 32000, 44100, 48000, 96000,
    };
    static constexpr uint8_t kBitDepths[8] = { 0, 8, 12, 0, 16, 20, 24, 32 };
    static constexpr uint64_t kMinCodedNumber[8] = {
        0, 0, 1ull << 7, 1ull << 11, 1ull << 16, 1ull << 21, 1ull << 26, 1ull << 31,
    };

    reader.resetFrameCRC();
    uint8_t headerCRC8 = 0;
    auto readHeaderByte = [&](uint8_t &out) -> bool {
        if (!reader.readAlignedByte(out)) return false;
        headerCRC8 = UpdateTLFLACCRC8(headerCRC8, out);
        return true;
    };

    uint8_t b0 = 0, b1 = 0, b2 = 0, b3 = 0;
    if (!readHeaderByte(b0) || !readHeaderByte(b1) || !readHeaderByte(b2) || !readHeaderByte(b3)) {
        return false;
    }
    if (b0 != 0xff || (b1 & 0xfe) != 0xf8) return false;

    const bool variableBlock = (b1 & 0x01) != 0;

    const unsigned blockCode = b2 >> 4;
    const unsigned rateCode = b2 & 0x0f;
    const unsigned channelAssignment = b3 >> 4;
    const unsigned depthCode = (b3 >> 1) & 0x07;
    if (blockCode == 0 || rateCode == 15 || channelAssignment > 10 ||
        (b3 & 0x01) != 0 || depthCode == 3) {
        return false;
    }

    const unsigned frameChannels = channelAssignment <= 7 ? (channelAssignment + 1u) : 2u;
    if (frameChannels != streamInfo.channels) return false;
    if (depthCode != 0 && kBitDepths[depthCode] != streamInfo.bitsPerSample) return false;

    // UTF-8-like coded frame or sample number (RFC 9639 Section 9.1.5).
    uint8_t first = 0;
    if (!readHeaderByte(first)) return false;
    uint64_t sequence = 0;
    if ((first & 0x80u) == 0) {
        sequence = first;
    } else {
        unsigned length = 0;
        for (unsigned bit = 0x80u; (first & bit) != 0; bit >>= 1) {
            ++length;
        }
        const unsigned maxLength = variableBlock ? 7u : 6u;
        if (length < 2 || length > maxLength) return false;
        sequence = first & (0x7fu >> length);
        for (unsigned i = 1; i < length; ++i) {
            uint8_t next = 0;
            if (!readHeaderByte(next) || (next & 0xc0u) != 0x80u) return false;
            sequence = (sequence << 6) | (next & 0x3fu);
        }
        if (sequence < kMinCodedNumber[length]) return false;
    }

    uint32_t blockSize = 0;
    if (blockCode == 1) {
        blockSize = 192;
    } else if (blockCode >= 2 && blockCode <= 5) {
        blockSize = 576u << (blockCode - 2u);
    } else if (blockCode == 6) {
        uint8_t extra = 0;
        if (!readHeaderByte(extra)) return false;
        blockSize = static_cast<uint32_t>(extra) + 1u;
    } else if (blockCode == 7) {
        uint8_t hi = 0, lo = 0;
        if (!readHeaderByte(hi) || !readHeaderByte(lo)) return false;
        blockSize = ((static_cast<uint32_t>(hi) << 8) | lo) + 1u;
    } else {
        blockSize = 256u << (blockCode - 8u);
    }
    if (blockSize == 0 || blockSize > streamInfo.maxBlockSize) return false;

    uint32_t frameRate = 0;
    if (rateCode == 0) {
        frameRate = streamInfo.sampleRate;
    } else if (rateCode < 12) {
        frameRate = kSampleRates[rateCode];
    } else if (rateCode == 12) {
        uint8_t extra = 0;
        if (!readHeaderByte(extra)) return false;
        frameRate = static_cast<uint32_t>(extra) * 1000u;
    } else if (rateCode == 13) {
        uint8_t hi = 0, lo = 0;
        if (!readHeaderByte(hi) || !readHeaderByte(lo)) return false;
        frameRate = (static_cast<uint32_t>(hi) << 8) | lo;
    } else {
        uint8_t hi = 0, lo = 0;
        if (!readHeaderByte(hi) || !readHeaderByte(lo)) return false;
        frameRate = ((static_cast<uint32_t>(hi) << 8) | lo) * 10u;
    }
    if (frameRate != streamInfo.sampleRate) return false;

    uint8_t crcByte = 0;
    if (!readHeaderByte(crcByte) || headerCRC8 != 0) return false;

    for (unsigned ch = 0; ch < streamInfo.channels; ++ch) {
        const bool isSide = (channelAssignment == 9) ? (ch == 0) : (channelAssignment >= 8 && ch == 1);
        const uint32_t subframeDepth = static_cast<uint32_t>(streamInfo.bitsPerSample) + (isSide ? 1u : 0u);
        if (!ParseTLFLACSubframe(reader, blockSize, subframeDepth)) return false;
    }

    if (!reader.verifyZeroPaddingToByteBoundary()) return false;

    uint8_t footerHi = 0, footerLo = 0;
    if (!reader.readAlignedByte(footerHi) || !reader.readAlignedByte(footerLo)) return false;
    if (reader.frameCRC16 != 0) return false;

    frame = {variableBlock, sequence, blockSize};
    return true;
}

class TLFLACFrameSequence {
public:
    bool append(TLFLACBitReader &reader, const TLFLACStreamInfo &streamInfo, bool allowOffset = false)
    {
        TLFLACFrame frame{};
        if (!ParseCompleteTLFLACFrame(reader, streamInfo, frame)) return false;
        if (frameCount == 0) {
            if (!allowOffset && frame.number != 0) return false;
            first = frame;
        } else {
            if (frame.variableBlock != first.variableBlock || previousBlock < streamInfo.minBlockSize) return false;
            const uint64_t advance = frame.variableBlock ? samples : frameCount;
            if (frame.number < first.number || frame.number - first.number != advance) return false;
            if (!frame.variableBlock && (previousBlock != first.blockSize || frame.blockSize > first.blockSize)) return false;
        }
        if (samples > std::numeric_limits<uint64_t>::max() - frame.blockSize) return false;
        samples += frame.blockSize;
        previousBlock = frame.blockSize;
        ++frameCount;
        return true;
    }

    uint64_t sampleCount() const { return samples; }

private:
    TLFLACFrame first{};
    uint32_t previousBlock = 0;
    uint64_t samples = 0;
    uint64_t frameCount = 0;
};

} // namespace
