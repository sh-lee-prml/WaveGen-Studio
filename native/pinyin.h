#pragma once

#include <algorithm>
#include <cctype>
#include <charconv>
#include <cmath>
#include <cstring>
#include <iterator>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

// WaveGen's text input consists of individual English characters and complete
// TONE3 syllables. Keep the vocabulary-independent path shared by the duration
// planner, the saved voice validator, and inference.
namespace studio_pinyin {
#include "pinyin_data.inc"

inline const char* row(unsigned c) {
    return c - firstHan < std::size(lexicon) ? lexicon[c - firstHan] : "";
}

// Only BMP characters in the supported alphabet can pass normalization.
inline unsigned read_utf8(std::string_view text, size_t& offset) {
    constexpr auto invalid = "Use English or Mandarin Chinese text and punctuation";
    const unsigned lead = static_cast<unsigned char>(text[offset++]);
    if (lead < 128) return lead;
    if (lead < 0xc2 || lead > 0xef) throw std::runtime_error(invalid);
    const unsigned count = lead < 0xe0 ? 1 : 2;
    unsigned value = lead & (count == 1 ? 31u : 15u);
    for (unsigned i = 0; i < count; ++i) {
        if (offset == text.size()) throw std::runtime_error(invalid);
        const unsigned byte = static_cast<unsigned char>(text[offset++]);
        if ((byte & 192u) != 128u) throw std::runtime_error(invalid);
        value = (value << 6u) | (byte & 63u);
    }
    if (count == 2 && value < 0x800) throw std::runtime_error(invalid);
    return value;
}

inline std::string normalize(std::string_view text) {
    std::string output;
    output.reserve(text.size());
    constexpr std::u32string_view punctuation = U"。，！？、：；「」《》【】（）…—·〈〉『』～￥";
    for (size_t p = 0; p < text.size();) {
        const size_t start = p;
        const unsigned c = read_utf8(text, p);
        if (c < 128) output += c == ';' ? ',' : static_cast<char>(c);
        else if (c == 0x2018 || c == 0x2019) output += '\'';
        else if (c == 0x201c || c == 0x201d) output += '"';
        else if (c == 0x3000) output += ' ';
        else if (*row(c) || punctuation.find(c) != punctuation.npos) output.append(text.substr(start,p-start));
        else if (c >= 0xff01 && c <= 0xff5e) output += char(c - 0xfee0);
        else throw std::runtime_error("Use English or Mandarin Chinese text and punctuation");
    }
    return output;
}

struct Word {
    double score = 0;
    size_t next = 0;
    std::string_view readings;
};

// A row starts with the base reading and frequency. Suffixes are ordered by
// UTF-8 bytes so a mismatching initial can terminate the scan. Non-default
// pronunciations (polyphones and sandhi) follow the frequency in the row.
inline Word best_word(std::string_view text, size_t pos, const char* data,
                      const std::vector<Word>& route) {
    static const double log_total = std::log(totalFrequency);
    const char* split = std::strchr(data, ' ');
    const char* end = data + std::strlen(data);
    unsigned frequency = 1;
    const char* ptr = std::from_chars(split+1, end, frequency).ptr;
    Word best{std::log(frequency)-log_total+route[pos+1].score, pos+1,
              std::string_view(data, static_cast<size_t>(split-data))};
    const std::string_view rest = text.substr(3*(pos+1));
    if (rest.empty()) return best;
    while (ptr < end) {
        const char* tail = ptr+1;
        const int order = std::memcmp(tail, rest.data(), 3);
        if (order > 0) break;
        ptr = std::strchr(tail, '|');
        if (!ptr) ptr = end;
        if (order < 0) continue;
        const char* number = tail + 3;
        while (static_cast<unsigned char>(*number) >= 128) number += 3;
        const size_t bytes = number-tail;
        if (bytes > rest.size() || std::memcmp(tail,rest.data(),bytes)) continue;
        const size_t next = pos + 1 + bytes/3;
        const char* sounds = std::from_chars(number,ptr,frequency).ptr;
        const double score = std::log(frequency)-log_total+route[next].score;
        if (score > best.score || (score == best.score && next > best.next)) {
            const std::string_view overrides = sounds < ptr ?
                std::string_view(sounds+1, static_cast<size_t>(ptr-sounds-1)) : std::string_view{};
            best = {score, next, overrides};
        }
    }
    return best;
}

// Maximum-likelihood dictionary segmentation. The embedded data has Jieba
// word frequencies and pypinyin readings, so no runtime model or I/O is needed.
inline void append_han(std::string_view run, std::vector<std::string>& output) {
    const size_t n = run.size()/3;
    std::vector<Word> route(n+1);
    for (size_t i=n; i-- > 0;) {
        size_t byte = i*3;
        route[i] = best_word(run,i,row(read_utf8(run,byte)),route);
    }
    for (size_t i=0; i<n;) {
        size_t next = route[i].next;
        auto overrides = route[i].readings;
        if (next == i+1 && next < n && route[next].next == next+1) {
            // Only reconsider a complete run of unmatched single characters.
            // Never cross a dictionary word boundary to apply a phrase reading.
            while (next < n && route[next].next == next+1) ++next;
            const auto unjoined = run.substr(3*i,3*(next-i));
            const auto entry = std::lower_bound(std::begin(extraReadings),std::end(extraReadings),unjoined,
                [](const ExtraReading& a, std::string_view b){ return a.word < b; });
            overrides = entry != std::end(extraReadings) && entry->word == unjoined ? entry->reading : "";
        }
        for (; i<next; ++i) {
            output.emplace_back(" ");
            if (overrides.empty()) {
                size_t byte = i*3;
                const char* base = row(read_utf8(run,byte));
                output.emplace_back(base, std::strchr(base,' ')-base);
            } else {
                const size_t end = overrides.find(' ');
                output.emplace_back(overrides.substr(0,end));
                overrides.remove_prefix(end == overrides.npos ? overrides.size() : end+1);
            }
        }
    }
}

inline std::vector<std::string> tokens(const std::string& input) {
    const std::string text = normalize(input);
    std::vector<std::string> result;
    result.reserve(text.size());
    for (size_t p=0; p<text.size();) {
        const size_t start = p;
        const auto code = read_utf8(text,p);
        if (*row(code)) {
            while (p<text.size()) {
                size_t next = p;
                if (!*row(read_utf8(text,next))) break;
                p = next;
            }
            append_han(std::string_view(text).substr(start,p-start),result);
            continue;
        }
        if (code >= 128) {
            result.emplace_back(text,start,p-start);
            continue;
        }
        if (std::isalnum(code)) {
            while (p < text.size()) {
                if (std::isalnum(static_cast<unsigned char>(text[p]))) { ++p; continue; }
                if (std::string_view("._-").find(text[p]) != std::string_view::npos &&
                    p+1 < text.size() && std::isalnum(static_cast<unsigned char>(text[p+1]))) {
                    p+=2;
                    continue;
                }
                break;
            }
        }
        if (!result.empty() && p-start > 1 && std::string_view(" :'\"").find(result.back()) == std::string_view::npos)
            result.emplace_back(" ");
        for (size_t i=start; i<p; ++i) result.emplace_back(1,text[i]);
    }
    return result;
}
} // namespace studio_pinyin

static std::string normalize_text(const std::string& text) {
    return studio_pinyin::normalize(text);
}
static std::vector<std::string> tokenize_characters(const std::string& text) {
    return studio_pinyin::tokens(text);
}
