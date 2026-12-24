#import "TagBridge.h"
#import "CheckedStream.h"

#include <memory>

#include "aifffile.h"
#include "apefile.h"
#include "apefooter.h"
#include "apeproperties.h"
#include "apetag.h"
#include "asffile.h"
#include "asfproperties.h"
#include "asftag.h"
#include "attachedpictureframe.h"
#include "dsdifffile.h"
#include "dsffile.h"
#include "dsfproperties.h"
#include "fileref.h"
#include "flacfile.h"
#include "flacproperties.h"
#include "id3v1tag.h"
#include "id3v2header.h"
#include "id3v2tag.h"
#include "itfile.h"
#include "matroskafile.h"
#include "modfile.h"
#include "mp4file.h"
#include "mp4properties.h"
#include "mpcfile.h"
#include "mpegfile.h"
#include "mpegproperties.h"
#include "oggflacfile.h"
#include "opusfile.h"
#include "popularimeterframe.h"
#include "s3mfile.h"
#include "shortenfile.h"
#include "speexfile.h"
#include "tagutils.h"
#include "tpicturetype.h"
#include "tpropertymap.h"
#include "trueaudiofile.h"
#include "tvariant.h"
#include "vorbisfile.h"
#include "wavfile.h"
#include "wavpackfile.h"
#include "wavpackproperties.h"
#include "wavproperties.h"
#include "aiffproperties.h"
#include "xiphcomment.h"
#include "xmfile.h"

using namespace TagLib;

@implementation TTPicture
@end
@implementation TTReadResult
@end
@implementation TTWriteOptions
@end

namespace {

NSString *ns(const String &s) {
    return [NSString stringWithUTF8String:s.toCString(true)] ?: @"";
}

String tl(NSString *s) { return String(s.UTF8String ?: "", String::UTF8); }

NSError *makeError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"TuneTag.TagBridge" code:code userInfo:@{NSLocalizedDescriptionKey: message}];
}

// MARK: TAK, OptimFROG and True Audio

/// TagLib has no classes for TAK and OptimFROG, and only knows ID3 tags in True Audio. All three can keep a plain
/// APEv2 tag at the end of the file, so TagLib's own APE tag does the work and this class only finds, replaces or
/// appends it.
class TrailingAPEFile : public TagLib::File {
public:
    class Properties : public AudioProperties {
    public:
        Properties() : AudioProperties(AudioProperties::Average) {}
        int lengthInMilliseconds() const override { return length; }
        int bitrate() const override { return rate; }
        int sampleRate() const override { return hertz; }
        int channels() const override { return channelCount; }
        int length = 0, rate = 0, hertz = 0, channelCount = 0, bits = 0;
    };

    enum class Format { TAK, OptimFROG, TrueAudio };

    TrailingAPEFile(IOStream *stream, Format format) : File(stream), format(format) {
        seek(0);
        const ByteVector magic = readBlock(4);
        if (magic != ByteVector(format == Format::TAK ? "tBaK" : format == Format::OptimFROG ? "OFR " : "TTA1", 4)) {
            setValid(false);
            return;
        }
        id3v1 = Utils::findID3v1(this);
        footer = Utils::findAPE(this, id3v1);
        if (footer >= 0) {
            ape = std::make_unique<APE::Tag>(this, footer);
            size = ape->footer()->completeTagSize();
            start = footer + APE::Footer::size() - size;
            // A size larger than the file isn't a tag. Left alone, like any other data.
            if (start < 4) {
                ape = std::make_unique<APE::Tag>();
                footer = -1;
                start = size = 0;
            }
        } else {
            ape = std::make_unique<APE::Tag>();
        }
        switch (format) {
        case Format::TAK: readTAK(); break;
        case Format::OptimFROG: readOptimFROG(); break;
        case Format::TrueAudio: readTrueAudio(); break;
        }
        const offset_t audioEnd = footer >= 0 ? start : (id3v1 >= 0 ? id3v1 : File::length());
        if (info.length > 0) info.rate = static_cast<int>(audioEnd * 8 / info.length);
    }

    Tag *tag() const override { return ape.get(); }
    PropertyMap properties() const override { return ape->properties(); }
    PropertyMap setProperties(const PropertyMap &p) override { return ape->setProperties(p); }
    AudioProperties *audioProperties() const override { return const_cast<Properties *>(&info); }
    const Properties &details() const { return info; }
    bool hasTag() const { return footer >= 0; }

    bool save() override {
        if (readOnly()) return false;
        const offset_t at = footer >= 0 ? start : (id3v1 >= 0 ? id3v1 : File::length());
        const size_t replacing = footer >= 0 ? static_cast<size_t>(size) : 0;
        if (ape->isEmpty()) {
            if (replacing > 0) removeBlock(at, replacing);
        } else {
            insert(ape->render(), at, replacing);
        }
        return true;
    }

private:
    void readTAK() {
        offset_t position = 4;
        while (position + 4 < File::length()) {
            seek(position);
            const ByteVector head = readBlock(4);
            if (head.size() < 4) return;
            const int type = head[0] & 0x7f;
            const unsigned int blockSize = (static_cast<unsigned char>(head[1]) | static_cast<unsigned char>(head[2]) << 8 | static_cast<unsigned char>(head[3]) << 16);
            if (type == 0) return;
            if (type == 1) {
                const ByteVector block = readBlock(blockSize);
                if (block.size() < 10) return;
                auto bits = [&block](unsigned int from, unsigned int count) {
                    unsigned long long value = 0;
                    for (unsigned int i = 0; i < count; ++i) {
                        const unsigned int bit = from + i;
                        if (bit / 8 >= block.size()) break;
                        if ((static_cast<unsigned char>(block[bit / 8]) >> (bit % 8)) & 1) value |= 1ULL << i;
                    }
                    return value;
                };
                // codec 6, profile 4, frame duration 4, samples 35, data type 3, sample rate 18, bits 5, channels 4
                const unsigned long long samples = bits(14, 35);
                info.hertz = static_cast<int>(bits(52, 18)) + 6000;
                info.bits = static_cast<int>(bits(70, 5)) + 8;
                info.channelCount = static_cast<int>(bits(75, 4)) + 1;
                info.length = static_cast<int>(samples * 1000 / info.hertz);
                return;
            }
            position += 4 + blockSize;
        }
    }

    void readOptimFROG() {
        seek(8);
        const ByteVector block = readBlock(12);
        if (block.size() < 12) return;
        const unsigned long long low = block.toUInt(0U, false);
        const unsigned long long high = block.toUShort(4U, false);
        info.channelCount = static_cast<unsigned char>(block[7]) + 1;
        info.hertz = static_cast<int>(block.toUInt(8U, false));
        const unsigned long long samples = low | (high << 32);
        if (info.channelCount > 0 && info.hertz > 0)
            info.length = static_cast<int>(samples / info.channelCount * 1000 / info.hertz);
    }

    void readTrueAudio() {
        seek(6);
        const ByteVector block = readBlock(12);
        if (block.size() < 12) return;
        info.channelCount = block.toUShort(0U, false);
        info.bits = block.toUShort(2U, false);
        info.hertz = static_cast<int>(block.toUInt(4U, false));
        if (info.hertz > 0) info.length = static_cast<int>(1000ULL * block.toUInt(8U, false) / info.hertz);
    }

public:
    const Format format;

private:
    std::unique_ptr<APE::Tag> ape;
    offset_t footer = -1, start = 0, size = 0, id3v1 = -1;
    Properties info;
};

}  // namespace

namespace {

/// Opens a file with TagLib, picking the class from the extension and then the content.
struct OpenFile {
    std::unique_ptr<CheckedStream> stream;
    std::unique_ptr<FileRef> ref;
    std::unique_ptr<TrailingAPEFile> trailing;

    File *file() const { return trailing ? trailing.get() : (ref ? ref->file() : nullptr); }

    OpenFile(NSString *path, bool readOnly) {
        NSString *ext = path.pathExtension.lowercaseString;
        stream = std::make_unique<CheckedStream>(path.fileSystemRepresentation, readOnly);
        if (!stream->isOpen()) return;
        if ([@[@"tak", @"ofr", @"ofs"] containsObject:ext]) {
            trailing = std::make_unique<TrailingAPEFile>(
                stream.get(), [ext isEqualToString:@"tak"] ? TrailingAPEFile::Format::TAK : TrailingAPEFile::Format::OptimFROG);
            if (!trailing->isValid()) trailing.reset();
            return;
        }
        if ([ext isEqualToString:@"tta"]) {
            trailing = std::make_unique<TrailingAPEFile>(stream.get(), TrailingAPEFile::Format::TrueAudio);
            if (trailing->isValid() && trailing->hasTag()) return;
            trailing.reset();
        }
        ref = std::make_unique<FileRef>(stream.get(), true, AudioProperties::Average);
        if (ref->isNull() || !ref->file()->isValid()) ref.reset();
    }

    ~OpenFile() {
        trailing.reset();
        ref.reset();
    }
};

ID3v2::Tag *id3v2(File *file, bool create = false) {
    if (auto f = dynamic_cast<MPEG::File *>(file)) return f->ID3v2Tag(create);
    if (auto f = dynamic_cast<RIFF::WAV::File *>(file)) return f->ID3v2Tag();
    if (auto f = dynamic_cast<RIFF::AIFF::File *>(file)) return f->tag();
    if (auto f = dynamic_cast<DSF::File *>(file)) return f->tag();
    if (auto f = dynamic_cast<DSDIFF::File *>(file)) return f->ID3v2Tag(create);
    if (auto f = dynamic_cast<TrueAudio::File *>(file)) return f->ID3v2Tag(create);
    return nullptr;
}

bool isModule(File *file) {
    return dynamic_cast<Mod::File *>(file) || dynamic_cast<S3M::File *>(file) || dynamic_cast<IT::File *>(file) ||
           dynamic_cast<XM::File *>(file) || dynamic_cast<Shorten::File *>(file);
}

bool hasSeparateTotals(File *file) {
    return dynamic_cast<FLAC::File *>(file) || dynamic_cast<Ogg::File *>(file) || dynamic_cast<Matroska::File *>(file);
}

NSString *id3Name(ID3v2::Tag *tag) {
    return [NSString stringWithFormat:@"ID3v2.%u", tag->header()->majorVersion()];
}

NSArray<NSString *> *tagKinds(File *file, const OpenFile &open) {
    NSMutableArray<NSString *> *kinds = [NSMutableArray array];
    if (open.trailing) {
        if (open.trailing->hasTag()) [kinds addObject:@"APEv2"];
    } else if (auto f = dynamic_cast<MPEG::File *>(file)) {
        if (f->hasID3v2Tag()) [kinds addObject:id3Name(f->ID3v2Tag())];
        if (f->hasAPETag()) [kinds addObject:@"APE"];
        if (f->hasID3v1Tag()) [kinds addObject:@"ID3v1"];
    } else if (auto f = dynamic_cast<FLAC::File *>(file)) {
        if (f->hasXiphComment()) [kinds addObject:@"Vorbis Comment"];
        if (f->hasID3v2Tag()) [kinds addObject:id3Name(f->ID3v2Tag())];
        if (f->hasID3v1Tag()) [kinds addObject:@"ID3v1"];
    } else if (dynamic_cast<Ogg::File *>(file)) {
        [kinds addObject:@"Vorbis Comment"];
    } else if (auto f = dynamic_cast<MP4::File *>(file)) {
        if (f->hasMP4Tag()) [kinds addObject:@"MP4"];
    } else if (auto f = dynamic_cast<RIFF::WAV::File *>(file)) {
        if (f->hasID3v2Tag()) [kinds addObject:id3Name(f->ID3v2Tag())];
        if (f->hasInfoTag()) [kinds addObject:@"RIFF INFO"];
    } else if (auto f = dynamic_cast<RIFF::AIFF::File *>(file)) {
        if (f->hasID3v2Tag()) [kinds addObject:id3Name(f->tag())];
    } else if (auto f = dynamic_cast<DSF::File *>(file)) {
        if (f->tag() && !f->tag()->isEmpty()) [kinds addObject:id3Name(f->tag())];
    } else if (auto f = dynamic_cast<DSDIFF::File *>(file)) {
        if (f->hasID3v2Tag()) [kinds addObject:id3Name(f->ID3v2Tag())];
        if (f->hasDIINTag()) [kinds addObject:@"DIIN"];
    } else if (auto f = dynamic_cast<TrueAudio::File *>(file)) {
        if (f->hasID3v2Tag()) [kinds addObject:id3Name(f->ID3v2Tag())];
        if (f->hasID3v1Tag()) [kinds addObject:@"ID3v1"];
    } else if (auto f = dynamic_cast<APE::File *>(file)) {
        if (f->hasAPETag()) [kinds addObject:@"APEv2"];
        if (f->hasID3v1Tag()) [kinds addObject:@"ID3v1"];
    } else if (auto f = dynamic_cast<WavPack::File *>(file)) {
        if (f->hasAPETag()) [kinds addObject:@"APEv2"];
        if (f->hasID3v1Tag()) [kinds addObject:@"ID3v1"];
    } else if (auto f = dynamic_cast<MPC::File *>(file)) {
        if (f->hasAPETag()) [kinds addObject:@"APEv2"];
        if (f->hasID3v1Tag()) [kinds addObject:@"ID3v1"];
    } else if (dynamic_cast<ASF::File *>(file)) {
        [kinds addObject:@"ASF"];
    } else if (dynamic_cast<Matroska::File *>(file)) {
        [kinds addObject:@"Matroska"];
    } else if (isModule(file)) {
        [kinds addObject:@"Module"];
    }
    return kinds;
}

void describeCodec(File *file, const OpenFile &open, TTReadResult *result) {
    NSString *codec = @"";
    BOOL lossless = NO;
    NSInteger bits = 0;
    if (open.trailing) {
        switch (open.trailing->format) {
        case TrailingAPEFile::Format::TAK: codec = @"TAK"; break;
        case TrailingAPEFile::Format::OptimFROG: codec = @"OptimFROG"; break;
        case TrailingAPEFile::Format::TrueAudio: codec = @"True Audio"; break;
        }
        lossless = YES;
        bits = open.trailing->details().bits;
    } else if (auto f = dynamic_cast<MPEG::File *>(file)) {
        auto p = f->audioProperties();
        if (p && p->isADTS()) codec = @"AAC";
        else codec = p ? [NSString stringWithFormat:@"MP%d", p->layer() > 0 ? p->layer() : 3] : @"MP3";
    } else if (auto f = dynamic_cast<FLAC::File *>(file)) {
        codec = @"FLAC"; lossless = YES;
        if (f->audioProperties()) bits = f->audioProperties()->bitsPerSample();
    } else if (dynamic_cast<Ogg::Opus::File *>(file)) {
        codec = @"Opus";
    } else if (dynamic_cast<Ogg::Speex::File *>(file)) {
        codec = @"Speex";
    } else if (auto f = dynamic_cast<Ogg::FLAC::File *>(file)) {
        codec = @"Ogg FLAC"; lossless = YES;
        if (f->audioProperties()) bits = f->audioProperties()->bitsPerSample();
    } else if (dynamic_cast<Ogg::Vorbis::File *>(file)) {
        codec = @"Vorbis";
    } else if (auto f = dynamic_cast<MP4::File *>(file)) {
        codec = @"AAC";
        if (auto p = f->audioProperties()) {
            bits = p->bitsPerSample();
            switch (p->codec()) {
            case MP4::Properties::ALAC: codec = @"ALAC"; lossless = YES; break;
            case MP4::Properties::AC3: codec = @"AC-3"; break;
            case MP4::Properties::EAC3: codec = @"E-AC-3"; break;
            case MP4::Properties::DTS: codec = @"DTS"; break;
            case MP4::Properties::FLAC: codec = @"FLAC"; lossless = YES; break;
            case MP4::Properties::Opus: codec = @"Opus"; break;
            case MP4::Properties::AAC: break;
            default: codec = @"MPEG-4"; break;
            }
            if (!lossless) bits = 0;
        }
    } else if (auto f = dynamic_cast<RIFF::WAV::File *>(file)) {
        codec = @"WAV"; lossless = YES;
        if (f->audioProperties()) bits = f->audioProperties()->bitsPerSample();
    } else if (auto f = dynamic_cast<RIFF::AIFF::File *>(file)) {
        codec = @"AIFF"; lossless = YES;
        if (f->audioProperties()) bits = f->audioProperties()->bitsPerSample();
    } else if (dynamic_cast<DSF::File *>(file) || dynamic_cast<DSDIFF::File *>(file)) {
        codec = @"DSD"; lossless = YES; bits = 1;
    } else if (auto f = dynamic_cast<TrueAudio::File *>(file)) {
        codec = @"True Audio"; lossless = YES;
        if (f->audioProperties()) bits = f->audioProperties()->bitsPerSample();
    } else if (auto f = dynamic_cast<APE::File *>(file)) {
        codec = @"Monkey’s Audio"; lossless = YES;
        if (f->audioProperties()) bits = f->audioProperties()->bitsPerSample();
    } else if (auto f = dynamic_cast<WavPack::File *>(file)) {
        codec = @"WavPack";
        if (auto p = f->audioProperties()) { bits = p->bitsPerSample(); lossless = p->isLossless(); }
    } else if (dynamic_cast<MPC::File *>(file)) {
        codec = @"Musepack";
    } else if (auto f = dynamic_cast<ASF::File *>(file)) {
        codec = @"WMA";
        if (auto p = f->audioProperties()) {
            if (p->codec() == ASF::Properties::WMA9Lossless) { codec = @"WMA Lossless"; lossless = YES; bits = p->bitsPerSample(); }
        }
    } else if (auto f = dynamic_cast<Matroska::File *>(file)) {
        codec = @"Matroska";
        if (auto p = f->audioProperties()) {
            NSString *name = ns(p->codecName());
            if ([name hasPrefix:@"A_"]) name = [name substringFromIndex:2];
            if (name.length) codec = name;
            lossless = [name hasPrefix:@"FLAC"] || [name hasPrefix:@"PCM"] || [name hasPrefix:@"ALAC"];
            bits = lossless ? p->bitsPerSample() : 0;
        }
    } else if (dynamic_cast<Shorten::File *>(file)) {
        codec = @"Shorten"; lossless = YES;
    } else if (dynamic_cast<Mod::File *>(file)) {
        codec = @"MOD";
    } else if (dynamic_cast<S3M::File *>(file)) {
        codec = @"S3M";
    } else if (dynamic_cast<IT::File *>(file)) {
        codec = @"IT";
    } else if (dynamic_cast<XM::File *>(file)) {
        codec = @"XM";
    }
    result.codec = codec;
    result.lossless = lossless;
    result.bitsPerSample = bits;
}

// MARK: Ratings

// ID3 keeps ratings in a POPM frame, which TagLib's property interface skips. TuneTag shows every rating as
// RATING, 0 to 100 (20 per star), and uses the byte values Windows and most players agree on for POPM.
constexpr int popmBytes[] = {0, 1, 64, 128, 196, 255};

int starsFromPOPM(int value) {
    if (value <= 0) return 0;
    if (value < 32) return 1;
    if (value < 96) return 2;
    if (value < 160) return 3;
    if (value < 224) return 4;
    return 5;
}

ID3v2::PopularimeterFrame *popm(ID3v2::Tag *tag) {
    if (!tag) return nullptr;
    const auto &frames = tag->frameList("POPM");
    return frames.isEmpty() ? nullptr : dynamic_cast<ID3v2::PopularimeterFrame *>(frames.front());
}

void setRating(ID3v2::Tag *tag, int percent) {
    const int stars = percent <= 0 ? 0 : std::max(1, std::min(5, (percent + 10) / 20));
    if (stars == 0) {
        tag->removeFrames("POPM");
        return;
    }
    auto frame = popm(tag);
    if (!frame) {
        frame = new ID3v2::PopularimeterFrame();
        tag->addFrame(frame);
    }
    frame->setRating(popmBytes[stars]);
}

// MARK: Windows Media

// TagLib maps a fixed list of WMA attributes to fields. The rest, including people's own fields, is handled here.
// Names follow Windows Media Player and MusicBrainz Picard.
constexpr std::pair<const char *, const char *> asfNames[] = {
    {"COMPILATION", "WM/IsCompilation"}, {"ENGINEER", "WM/Engineer"}, {"ARRANGER", "WM/Arranger"},
    {"MIXER", "WM/Mixer"}, {"DJMIXER", "WM/DJMixer"}, {"COMPOSERSORT", "WM/ComposerSortOrder"},
    {"RATING", "WM/SharedUserRating"},
};
constexpr int asfRatings[] = {0, 1, 25, 50, 75, 99};

String asfAttributeName(ASF::Tag *tag, const String &key) {
    for (const auto &[field, name] : asfNames) if (key == field) return name;
    for (const auto &[name, _] : std::as_const(tag->attributeListMap())) if (name.upper() == key) return name;
    return key;
}

/// Attributes TagLib's property map leaves out, by field name.
PropertyMap asfExtras(ASF::Tag *tag) {
    PropertyMap extras;
    const PropertyMap known = tag->properties();
    for (const auto &name : known.unsupportedData()) {
        if (name == "WM/Picture") continue;
        String key = name.upper();
        for (const auto &[field, attribute] : asfNames) if (name == attribute) key = field;
        for (const auto &attribute : tag->attribute(name)) {
            switch (attribute.type()) {
            case ASF::Attribute::UnicodeType: extras.insert(key, attribute.toString()); break;
            case ASF::Attribute::BoolType: extras.insert(key, String(attribute.toBool() ? "1" : "0")); break;
            case ASF::Attribute::WordType: extras.insert(key, String::number(attribute.toUShort())); break;
            case ASF::Attribute::DWordType: {
                int value = static_cast<int>(attribute.toUInt());
                // Windows counts 1, 25, 50, 75 and 99 as one to five stars.
                if (key == "RATING") value = value <= 0 ? 0 : value < 13 ? 20 : value < 38 ? 40 : value < 63 ? 60 : value < 87 ? 80 : 100;
                if (key != "RATING" || value > 0) extras.insert(key, String::number(value));
                break;
            }
            default: break;
            }
        }
    }
    return extras;
}

void setAsfExtra(ASF::Tag *tag, const String &key, const StringList &values) {
    const String name = asfAttributeName(tag, key);
    tag->removeItem(name);
    if (key == "RATING") {
        const int percent = values.isEmpty() ? 0 : values.front().toInt();
        const int stars = percent <= 0 ? 0 : std::max(1, std::min(5, (percent + 10) / 20));
        if (stars) tag->setAttribute(name, static_cast<unsigned int>(asfRatings[stars]));
        return;
    }
    for (const auto &value : values) tag->addAttribute(name, value);
}

// MARK: Pictures

VariantMap variantFrom(TTPicture *picture) {
    VariantMap map;
    map.insert("data", ByteVector(static_cast<const char *>(picture.data.bytes), static_cast<unsigned int>(picture.data.length)));
    map.insert("mimeType", tl(picture.mimeType));
    map.insert("pictureType", tl(picture.kind));
    map.insert("description", tl(picture.caption));
    return map;
}

}  // namespace

// The callers own the autorelease pool: a pool in here would free *error before they see it.
@implementation TTTagFile

+ (nullable TTReadResult *)readPath:(NSString *)path withPictures:(BOOL)withPictures error:(NSError **)error {
    try {
        OpenFile open(path, true);
        File *file = open.file();
        if (!file) {
            if (error) *error = makeError(1, open.stream && open.stream->isOpen()
                ? @"The file isn’t a supported audio file, or it’s damaged." : @"The file couldn’t be opened.");
            return nil;
        }
        TTReadResult *result = [TTReadResult new];
        NSMutableDictionary<NSString *, NSArray<NSString *> *> *fields = [NSMutableDictionary dictionary];
        const PropertyMap properties = file->properties();
        for (const auto &[key, values] : properties) {
            NSMutableArray<NSString *> *list = [NSMutableArray array];
            for (const auto &value : values) [list addObject:ns(value)];
            if (list.count) fields[ns(key).uppercaseString] = list;
        }
        if (auto frame = popm(id3v2(file)); frame && frame->rating() > 0) {
            fields[@"RATING"] = @[[NSString stringWithFormat:@"%d", starsFromPOPM(frame->rating()) * 20]];
        }
        if (auto asf = dynamic_cast<ASF::File *>(file); asf && asf->tag()) {
            for (const auto &[key, values] : asfExtras(asf->tag())) {
                NSMutableArray<NSString *> *list = [NSMutableArray array];
                for (const auto &value : values) [list addObject:ns(value)];
                if (list.count) fields[ns(key)] = list;
            }
        }
        result.fields = fields;

        NSMutableArray<TTPicture *> *pictures = [NSMutableArray array];
        if (withPictures) {
            for (const auto &map : file->complexProperties("PICTURE")) {
                const ByteVector data = map.value("data").toByteVector();
                if (data.isEmpty()) continue;
                TTPicture *picture = [TTPicture new];
                picture.data = [NSData dataWithBytes:data.data() length:data.size()];
                picture.mimeType = ns(map.value("mimeType").toString());
                picture.kind = ns(map.value("pictureType").toString());
                picture.caption = ns(map.value("description").toString());
                [pictures addObject:picture];
            }
        }
        result.pictures = pictures;

        if (auto audio = file->audioProperties()) {
            result.durationMilliseconds = audio->lengthInMilliseconds();
            result.bitrate = open.trailing ? open.trailing->details().rate : audio->bitrate();
            result.sampleRate = audio->sampleRate();
            result.channels = audio->channels();
        }
        describeCodec(file, open, result);
        result.tagKinds = tagKinds(file, open);
        result.separateTotals = hasSeparateTotals(file);
        result.supportsAllFields = !isModule(file);
        result.supportsPictures = !isModule(file);
        return result;
    } catch (const std::exception &e) {
        if (error) *error = makeError(2, @"The file’s tags couldn’t be read.");
        return nil;
    }
}

+ (BOOL)writePath:(NSString *)path
          changes:(NSDictionary<NSString *, NSArray<NSString *> *> *)changes
         pictures:(nullable NSArray<TTPicture *> *)pictures
          options:(TTWriteOptions *)options
            error:(NSError **)error {
    try {
        OpenFile open(path, false);
        File *file = open.file();
        if (!file || file->readOnly()) {
            if (error) *error = makeError(3, @"The file couldn’t be opened for writing.");
            return NO;
        }
        if (dynamic_cast<Shorten::File *>(file)) {
            if (error) *error = makeError(3, @"Tags can’t be saved in Shorten files. You can still rename them.");
            return NO;
        }
        PropertyMap properties = file->properties();
        const bool usesPOPM = id3v2(file) || dynamic_cast<MPEG::File *>(file) || dynamic_cast<TrueAudio::File *>(file) ||
                              dynamic_cast<DSDIFF::File *>(file);
        NSArray<NSString *> *rating = nil;
        for (NSString *key in changes) {
            if (usesPOPM && [key isEqualToString:@"RATING"]) {
                rating = changes[key];
                properties.erase("RATING");
                continue;
            }
            StringList list;
            for (NSString *value in changes[key]) list.append(tl(value));
            if (list.isEmpty()) properties.erase(tl(key));
            else properties.replace(tl(key), list);
        }
        if (changes.count) {
            const PropertyMap ignored = file->setProperties(properties);
            if (auto asf = dynamic_cast<ASF::File *>(file); asf && asf->tag()) {
                for (NSString *key in changes) {
                    const String name = tl(key);
                    if (changes[key].count == 0 || ignored.contains(name)) setAsfExtra(asf->tag(), name, ignored.value(name));
                }
            }
        }
        if (rating) {
            if (auto tag = id3v2(file, true)) setRating(tag, rating.firstObject.intValue);
        }
        if (pictures) {
            List<VariantMap> list;
            for (TTPicture *picture in pictures) list.append(variantFrom(picture));
            file->setComplexProperties("PICTURE", list);
        }

        auto versionFor = [&](ID3v2::Tag *tag, bool existed) {
            switch (options.id3Version) {
            case TTID3VersionV23: return ID3v2::v3;
            case TTID3VersionV24: return ID3v2::v4;
            default: return existed && tag && tag->header()->majorVersion() == 3 ? ID3v2::v3 : ID3v2::v4;
            }
        };

        bool saved = false;
        if (auto f = dynamic_cast<MPEG::File *>(file)) {
            int tags = MPEG::File::ID3v2;
            if (f->hasID3v1Tag() ? options.id3v1 != TTLegacyTagPolicyRemove : options.id3v1 == TTLegacyTagPolicyWrite)
                tags |= MPEG::File::ID3v1;
            if (f->hasAPETag() && !options.removeAPEFromMP3) tags |= MPEG::File::APE;
            const auto version = versionFor(f->ID3v2Tag(), f->hasID3v2Tag());
            saved = f->save(tags, File::StripOthers, version,
                            (tags & MPEG::File::ID3v1) ? File::Duplicate : File::DoNotDuplicate);
        } else if (auto f = dynamic_cast<RIFF::WAV::File *>(file)) {
            saved = f->save(RIFF::WAV::File::AllTags, File::StripNone, versionFor(f->ID3v2Tag(), f->hasID3v2Tag()));
        } else if (auto f = dynamic_cast<RIFF::AIFF::File *>(file)) {
            saved = f->save(versionFor(f->tag(), f->hasID3v2Tag()));
        } else if (auto f = dynamic_cast<DSF::File *>(file)) {
            saved = f->save(versionFor(f->tag(), f->tag() && !f->tag()->isEmpty()));
        } else {
            saved = file->save();
        }
        if (const int code = open.stream->error() ? open.stream->error() : saved ? open.stream->finish() : 0) {
            if (error) *error = makeError(4, code == ENOSPC || code == EDQUOT
                ? @"There isn’t enough free space on the disk." : @"The tags couldn’t be written to this file.");
            return NO;
        }
        if (!saved) {
            if (error) *error = makeError(4, @"The tags couldn’t be written to this file.");
            return NO;
        }
        return YES;
    } catch (const std::exception &e) {
        if (error) *error = makeError(5, @"The tags couldn’t be written to this file.");
        return NO;
    }
}

+ (NSArray<NSString *> *)pictureKinds {
    return @[
        @"Other", @"File Icon", @"Other File Icon", @"Front Cover", @"Back Cover", @"Leaflet Page", @"Media",
        @"Lead Artist", @"Artist", @"Conductor", @"Band", @"Composer", @"Lyricist", @"Recording Location",
        @"During Recording", @"During Performance", @"Movie Screen Capture", @"Coloured Fish", @"Illustration",
        @"Band Logo", @"Publisher Logo",
    ];
}

@end
