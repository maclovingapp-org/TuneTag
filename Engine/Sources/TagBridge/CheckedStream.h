#pragma once

#include <algorithm>
#include <cerrno>
#include <climits>
#include <fcntl.h>
#include <string>
#include <sys/stat.h>
#include <unistd.h>
#include <vector>

#include "tiostream.h"

/// A file for TagLib that notices when the disk fails. TagLib's own FileStream ignores failed writes, so a full
/// disk or a pulled drive in the middle of a save would leave a file with missing audio that looks fine.
/// It also moves the audio in large blocks, where FileStream uses 1 KB.
class CheckedStream : public TagLib::IOStream {
    using ByteVector = TagLib::ByteVector;
    using offset_t = TagLib::offset_t;

public:
    CheckedStream(const char *path, bool openReadOnly) : path(path), isReadOnly(openReadOnly) {
        fd = open(path, (openReadOnly ? O_RDONLY : O_RDWR) | O_CLOEXEC);
        struct stat info;
        if (fd >= 0 && (fstat(fd, &info) != 0 || !S_ISREG(info.st_mode))) closeFile();
        if (fd >= 0) size = info.st_size;
    }
    ~CheckedStream() override { closeFile(); }
    CheckedStream(const CheckedStream &) = delete;
    CheckedStream &operator=(const CheckedStream &) = delete;

    /// 0 when everything was read and written, otherwise the first error number.
    int error() const { return failure; }

    /// Sends the file to the disk before it replaces the original. Returns the first error, or 0.
    int finish() {
        if (fd >= 0 && !failure && fcntl(fd, F_BARRIERFSYNC) != 0 && fsync(fd) != 0) fail(errno);
        closeFile();
        return failure;
    }

    TagLib::FileName name() const override { return path.c_str(); }
    bool readOnly() const override { return isReadOnly; }
    bool isOpen() const override { return fd >= 0; }
    offset_t tell() const override { return position; }
    offset_t length() override { return size; }

    void seek(offset_t offset, Position from) override {
        const offset_t base = from == Beginning ? 0 : from == Current ? position : size;
        // Like fseek, a position before the start is refused.
        if (offset >= -base) position = base + offset;
    }

    ByteVector readBlock(size_t wanted) override {
        if (fd < 0 || position >= size) return ByteVector();
        const size_t count = std::min({wanted, static_cast<size_t>(size - position), static_cast<size_t>(UINT_MAX)});
        if (count == 0) return ByteVector();
        ByteVector block(static_cast<unsigned int>(count));
        size_t got = 0;
        if (count >= window.size()) {
            got = readAt(block.data(), count, position);
        } else {
            // Headers are read a few bytes at a time.
            if (position < windowStart || position + static_cast<offset_t>(count) > windowStart + static_cast<offset_t>(windowCount)) {
                windowStart = position;
                windowCount = readAt(window.data(), std::min(window.size(), static_cast<size_t>(size - position)), position);
            }
            got = std::min(count, windowCount - static_cast<size_t>(position - windowStart));
            std::copy_n(window.data() + (position - windowStart), got, block.data());
        }
        block.resize(static_cast<unsigned int>(got));
        position += got;
        return block;
    }

    void writeBlock(const ByteVector &data) override {
        if (!canWrite()) return;
        writeAt(data.data(), data.size(), position);
        position += data.size();
    }

    void insert(const ByteVector &data, offset_t start, size_t replace) override {
        if (!canWrite()) return;
        // A damaged file can state positions outside itself. Writing there would hit the audio.
        if (start < 0 || start > size) return fail(EINVAL);
        const offset_t end = start + static_cast<offset_t>(std::min(replace, static_cast<size_t>(size - start)));
        moveTail(end, start + data.size());
        writeAt(data.data(), data.size(), start);
        position = start + data.size();
    }

    void removeBlock(offset_t start, size_t length) override {
        if (!canWrite()) return;
        if (start < 0 || start > size) return fail(EINVAL);
        moveTail(start + static_cast<offset_t>(std::min(length, static_cast<size_t>(size - start))), start);
        position = start;
    }

    void truncate(offset_t length) override {
        if (!canWrite()) return;
        windowCount = 0;
        if (length < 0 || ftruncate(fd, length) != 0) return fail(length < 0 ? EINVAL : errno);
        size = length;
    }

private:
    static constexpr size_t moveSize = 4 << 20;

    void closeFile() {
        if (fd >= 0 && close(fd) != 0) fail(errno);
        fd = -1;
    }

    void fail(int code) { if (!failure) failure = code ? code : EIO; }

    /// After a failure nothing more is written: the copy is thrown away.
    bool canWrite() {
        if (fd < 0 || isReadOnly) fail(EBADF);
        return !failure;
    }

    size_t readAt(char *to, size_t count, offset_t from) {
        size_t done = 0;
        while (done < count) {
            const ssize_t n = pread(fd, to + done, count - done, from + done);
            if (n < 0 && errno == EINTR) continue;
            if (n < 0) fail(errno);
            if (n <= 0) break;
            done += n;
        }
        return done;
    }

    void writeAt(const char *from, size_t count, offset_t to) {
        windowCount = 0;
        size_t done = 0;
        while (done < count && !failure) {
            const ssize_t n = pwrite(fd, from + done, count - done, to + done);
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) return fail(n < 0 ? errno : EIO);
            done += n;
        }
        size = std::max(size, to + static_cast<offset_t>(done));
    }

    /// Moves everything from `from` to the end of the file so that it starts at `to`.
    void moveTail(offset_t from, offset_t to) {
        const offset_t count = size - from, newSize = to + count;
        if (from == to) return;
        std::vector<char> buffer(static_cast<size_t>(std::min(count, static_cast<offset_t>(moveSize))));
        for (offset_t done = 0; done < count && !failure;) {
            const size_t part = static_cast<size_t>(std::min(count - done, static_cast<offset_t>(buffer.size())));
            // Moving towards the end starts with the last block, so nothing is overwritten before it was read.
            const offset_t at = to > from ? count - done - static_cast<offset_t>(part) : done;
            if (readAt(buffer.data(), part, from + at) != part) return fail(EIO);
            writeAt(buffer.data(), part, to + at);
            done += part;
        }
        if (newSize < size && !failure) truncate(newSize);
    }

    const std::string path;
    int fd = -1;
    const bool isReadOnly;
    int failure = 0;
    offset_t position = 0, size = 0;
    std::vector<char> window = std::vector<char>(16 << 10);
    offset_t windowStart = 0;
    size_t windowCount = 0;
};
