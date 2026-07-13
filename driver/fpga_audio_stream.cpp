#include "vlfd_ffi.h"

#include <algorithm>
#include <array>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <sstream>
#include <string>
#include <unordered_map>
#include <vector>

// These are injected by CMake. Fall back to empty strings if not provided.
#ifndef DEFAULT_BITFILE_PATH
#define DEFAULT_BITFILE_PATH ""
#endif

#ifndef DEFAULT_CONSTRAINT_PATH
#define DEFAULT_CONSTRAINT_PATH ""
#endif

#ifndef DEFAULT_INPUT_WAV_PATH
#define DEFAULT_INPUT_WAV_PATH ""
#endif

namespace {

struct WavData {
    uint32_t sample_rate = 0;
    uint16_t channels = 0;
    std::vector<int16_t> samples;
};

#pragma pack(push, 1)
struct RiffHeader {
    char riff[4];
    uint32_t chunk_size;
    char wave[4];
};

struct ChunkHeader {
    char id[4];
    uint32_t size;
};

struct FmtChunk {
    uint16_t audio_format;
    uint16_t channels;
    uint32_t sample_rate;
    uint32_t byte_rate;
    uint16_t block_align;
    uint16_t bits_per_sample;
};
#pragma pack(pop)

struct IoBitLayout {
    int rst_bit = -1;
    int sample_en_bit = -1;
    std::array<int, 16> audio_in_bits{};
    std::array<int, 16> audio_out_bits{};
};

const std::unordered_map<std::string, int> kInputDeclIndexMap = {
    {"P151", 0},  {"P148", 1},  {"P150", 2},  {"P152", 3},  {"P160", 4},
    {"P161", 5},  {"P162", 6},  {"P163", 7},  {"P164", 8},  {"P165", 9},
    {"P166", 10}, {"P169", 11}, {"P173", 12}, {"P174", 13}, {"P175", 14},
    {"P191", 15}, {"P120", 16}, {"P116", 17}, {"P115", 18}, {"P114", 19},
    {"P113", 20}, {"P112", 21}, {"P111", 22}, {"P108", 23}, {"P102", 24},
    {"P101", 25}, {"P100", 26}, {"P97", 27},  {"P96", 28},  {"P95", 29},
    {"P89", 30},  {"P88", 31},  {"P87", 32},  {"P86", 33},  {"P81", 34},
    {"P75", 35},  {"P74", 36},  {"P70", 37},  {"P69", 38},  {"P68", 39},
    {"P64", 40},  {"P62", 41},  {"P61", 42},  {"P58", 43},  {"P57", 44},
    {"P49", 45},  {"P47", 46},  {"P48", 47},  {"P192", 48}, {"P193", 49},
    {"P199", 50}, {"P200", 51}, {"P201", 52}, {"P202", 53},
};

const std::unordered_map<std::string, int> kOutputDeclIndexMap = {
    {"P7", 0},    {"P6", 1},    {"P5", 2},    {"P4", 3},    {"P9", 4},
    {"P8", 5},    {"P16", 6},   {"P15", 7},   {"P11", 8},   {"P10", 9},
    {"P20", 10},  {"P18", 11},  {"P17", 12},  {"P22", 13},  {"P21", 14},
    {"P23", 15},  {"P44", 16},  {"P45", 17},  {"P46", 18},  {"P43", 19},
    {"P40", 20},  {"P41", 21},  {"P42", 22},  {"P33", 23},  {"P34", 24},
    {"P35", 25},  {"P36", 26},  {"P30", 27},  {"P31", 28},  {"P24", 29},
    {"P27", 30},  {"P29", 31},  {"P110", 32}, {"P109", 33}, {"P99", 34},
    {"P98", 35},  {"P94", 36},  {"P93", 37},  {"P84", 38},  {"P83", 39},
    {"P82", 40},  {"P73", 41},  {"P71", 42},  {"P63", 43},  {"P60", 44},
    {"P59", 45},  {"P56", 46},  {"P55", 47},  {"P167", 48}, {"P168", 49},
    {"P176", 50}, {"P187", 51}, {"P189", 52}, {"P194", 53},
};

bool read_exact(std::ifstream &ifs, void *dst, size_t n) {
    ifs.read(reinterpret_cast<char *>(dst), static_cast<std::streamsize>(n));
    return ifs.good();
}

bool load_wav_pcm16(const std::string &path, WavData &out) {
    std::ifstream ifs(path, std::ios::binary);
    if (!ifs) {
        std::cerr << "Cannot open input wav: " << path << '\n';
        return false;
    }

    RiffHeader riff{};
    if (!read_exact(ifs, &riff, sizeof(riff))) {
        std::cerr << "Failed to read RIFF header\n";
        return false;
    }
    if (std::memcmp(riff.riff, "RIFF", 4) != 0 || std::memcmp(riff.wave, "WAVE", 4) != 0) {
        std::cerr << "Input is not a RIFF/WAVE file\n";
        return false;
    }

    bool got_fmt = false;
    bool got_data = false;
    FmtChunk fmt{};
    std::vector<int16_t> interleaved;

    while (ifs && (!got_fmt || !got_data)) {
        ChunkHeader ch{};
        if (!read_exact(ifs, &ch, sizeof(ch))) {
            break;
        }

        if (std::memcmp(ch.id, "fmt ", 4) == 0) {
            if (ch.size < sizeof(FmtChunk)) {
                std::cerr << "fmt chunk too small\n";
                return false;
            }
            if (!read_exact(ifs, &fmt, sizeof(FmtChunk))) {
                std::cerr << "Failed to read fmt chunk\n";
                return false;
            }
            if (ch.size > sizeof(FmtChunk)) {
                ifs.seekg(static_cast<std::streamoff>(ch.size - sizeof(FmtChunk)), std::ios::cur);
            }
            got_fmt = true;
        } else if (std::memcmp(ch.id, "data", 4) == 0) {
            if (ch.size % 2 != 0) {
                std::cerr << "data chunk size is not aligned for 16-bit PCM\n";
                return false;
            }
            interleaved.resize(ch.size / 2);
            if (!read_exact(ifs, interleaved.data(), ch.size)) {
                std::cerr << "Failed to read data chunk\n";
                return false;
            }
            got_data = true;
        } else {
            ifs.seekg(static_cast<std::streamoff>(ch.size), std::ios::cur);
        }

        if (ch.size % 2 == 1) {
            ifs.seekg(1, std::ios::cur);
        }
    }

    if (!got_fmt || !got_data) {
        std::cerr << "Missing fmt or data chunk\n";
        return false;
    }
    if (fmt.audio_format != 1 || fmt.bits_per_sample != 16) {
        std::cerr << "Only PCM16 WAV is supported\n";
        return false;
    }
    if (fmt.channels == 0) {
        std::cerr << "Invalid channel count\n";
        return false;
    }

    out.sample_rate = fmt.sample_rate;
    out.channels = fmt.channels;

    const size_t frame_count = interleaved.size() / fmt.channels;
    out.samples.resize(frame_count);
    for (size_t i = 0; i < frame_count; ++i) {
        out.samples[i] = interleaved[i * fmt.channels];
    }
    return true;
}

bool save_wav_pcm16(const std::string &path,
                    const std::vector<int16_t> &samples,
                    uint32_t sample_rate,
                    uint16_t out_channels) {
    std::ofstream ofs(path, std::ios::binary);
    if (!ofs) {
        std::cerr << "Cannot open output wav: " << path << '\n';
        return false;
    }

    const uint16_t channels = (out_channels == 0) ? 1 : out_channels;
    const uint16_t bits_per_sample = 16;
    const uint16_t block_align = channels * (bits_per_sample / 8);
    const uint32_t byte_rate = sample_rate * block_align;

    std::vector<int16_t> interleaved;
    if (channels == 1) {
        interleaved = samples;
    } else {
        interleaved.resize(samples.size() * channels);
        for (size_t i = 0; i < samples.size(); ++i) {
            for (uint16_t ch = 0; ch < channels; ++ch) {
                interleaved[i * channels + ch] = samples[i];
            }
        }
    }

    const uint32_t data_size = static_cast<uint32_t>(interleaved.size() * sizeof(int16_t));

    RiffHeader riff{{'R', 'I', 'F', 'F'}, 36 + data_size, {'W', 'A', 'V', 'E'}};
    ChunkHeader fmt_h{{'f', 'm', 't', ' '}, 16};
    FmtChunk fmt{1, channels, sample_rate, byte_rate, block_align, bits_per_sample};
    ChunkHeader data_h{{'d', 'a', 't', 'a'}, data_size};

    ofs.write(reinterpret_cast<const char *>(&riff), sizeof(riff));
    ofs.write(reinterpret_cast<const char *>(&fmt_h), sizeof(fmt_h));
    ofs.write(reinterpret_cast<const char *>(&fmt), sizeof(fmt));
    ofs.write(reinterpret_cast<const char *>(&data_h), sizeof(data_h));
    ofs.write(reinterpret_cast<const char *>(interleaved.data()), static_cast<std::streamsize>(data_size));
    return ofs.good();
}

bool parse_port_position_map(const std::string &constraint_path,
                             std::unordered_map<std::string, std::string> &port_to_pin) {
    std::ifstream ifs(constraint_path);
    if (!ifs) {
        return false;
    }

    std::string line;
    while (std::getline(ifs, line)) {
        const std::string key_port = "name=\"";
        const std::string key_pos = "position=\"";
        const size_t p0 = line.find(key_port);
        const size_t q0 = line.find(key_pos);
        if (p0 == std::string::npos || q0 == std::string::npos) {
            continue;
        }

        const size_t p1 = line.find('"', p0 + key_port.size());
        const size_t q1 = line.find('"', q0 + key_pos.size());
        if (p1 == std::string::npos || q1 == std::string::npos) {
            continue;
        }

        const std::string port = line.substr(p0 + key_port.size(), p1 - (p0 + key_port.size()));
        const std::string pin = line.substr(q0 + key_pos.size(), q1 - (q0 + key_pos.size()));
        port_to_pin[port] = pin;
    }
    return true;
}

bool get_pin_bit(const std::unordered_map<std::string, int> &decl_map,
                 const std::unordered_map<std::string, std::string> &port_to_pin,
                 const std::string &port,
                 int &bit) {
    const auto it_port = port_to_pin.find(port);
    if (it_port == port_to_pin.end()) {
        return false;
    }
    const auto it_bit = decl_map.find(it_port->second);
    if (it_bit == decl_map.end()) {
        return false;
    }
    bit = it_bit->second;
    return true;
}

bool build_io_layout_from_constraints(const std::string &constraint_path, IoBitLayout &layout) {
    std::unordered_map<std::string, std::string> port_to_pin;
    if (!parse_port_position_map(constraint_path, port_to_pin)) {
        std::cerr << "Cannot open constraint file: " << constraint_path << '\n';
        return false;
    }

    if (!get_pin_bit(kInputDeclIndexMap, port_to_pin, "rst", layout.rst_bit)) {
        return false;
    }

    if (!get_pin_bit(kInputDeclIndexMap, port_to_pin, "sample_en", layout.sample_en_bit)) {
        std::cerr << "Missing required port sample_en in constraints\n";
        return false;
    }

    for (int i = 0; i < 16; ++i) {
        if (!get_pin_bit(kInputDeclIndexMap, port_to_pin, "audio_in[" + std::to_string(i) + "]", layout.audio_in_bits[i])) {
            return false;
        }
        if (!get_pin_bit(kOutputDeclIndexMap, port_to_pin, "audio_out[" + std::to_string(i) + "]", layout.audio_out_bits[i])) {
            return false;
        }
    }

    return true;
}

static inline void set_bit(uint64_t &w, int bit, bool val) {
    if (val) {
        w |= (1ULL << bit);
    } else {
        w &= ~(1ULL << bit);
    }
}

static inline bool get_bit(uint64_t w, int bit) {
    return ((w >> bit) & 1ULL) != 0;
}

static inline uint16_t pack_audio_sample(int16_t x) {
    return static_cast<uint16_t>(x);
}

static inline int16_t unpack_audio_sample_by_bits(uint64_t word, const std::array<int, 16> &bits) {
    uint16_t raw = 0;
    for (int i = 0; i < 16; ++i) {
        if (get_bit(word, bits[i])) {
            raw |= static_cast<uint16_t>(1U << i);
        }
    }
    return static_cast<int16_t>(raw);
}

static inline int16_t unpack_audio_sample_by_input_bits(uint64_t word, const IoBitLayout &layout) {
    return unpack_audio_sample_by_bits(word, layout.audio_in_bits);
}

static inline void put_audio_sample_by_bits(uint64_t &word, const std::array<int, 16> &bits, int16_t sample) {
    const uint16_t raw = pack_audio_sample(sample);
    for (int i = 0; i < 16; ++i) {
        set_bit(word, bits[i], ((raw >> i) & 1U) != 0);
    }
}

uint64_t build_tx_word(const IoBitLayout &layout, bool rst_high, int16_t audio_sample) {
    uint64_t tx64 = 0;
    set_bit(tx64, layout.rst_bit, rst_high);
    put_audio_sample_by_bits(tx64, layout.audio_in_bits, audio_sample);
    return tx64;
}

uint64_t build_tx_word_with_sample_en(
    const IoBitLayout &layout,
    bool rst_high,
    bool sample_en_high,
    int16_t audio_sample) {
    uint64_t tx64 = build_tx_word(layout, rst_high, audio_sample);
    set_bit(tx64, layout.sample_en_bit, sample_en_high);
    return tx64;
}

bool io64_write_read(VlfdDevice *dev, uint64_t tx64, uint64_t &rx64) {
    uint16_t tx[4] = {
        static_cast<uint16_t>(tx64 & 0xFFFFULL),
        static_cast<uint16_t>((tx64 >> 16) & 0xFFFFULL),
        static_cast<uint16_t>((tx64 >> 32) & 0xFFFFULL),
        static_cast<uint16_t>((tx64 >> 48) & 0xFFFFULL),
    };

    uint16_t rx[4] = {0, 0, 0, 0};
    if (vlfd_io_write_read(dev, tx, rx, 4) != 0) {
        return false;
    }

    rx64 = static_cast<uint64_t>(rx[0]) |
           (static_cast<uint64_t>(rx[1]) << 16) |
           (static_cast<uint64_t>(rx[2]) << 32) |
           (static_cast<uint64_t>(rx[3]) << 48);
    return true;
}

bool io64_write_read_batch(VlfdDevice *dev,
                           const std::vector<uint64_t> &tx64_batch,
                           std::vector<uint64_t> &rx64_batch) {
    const size_t cycles = tx64_batch.size();
    if (cycles == 0) {
        rx64_batch.clear();
        return true;
    }

    std::vector<uint16_t> tx(cycles * 4);
    std::vector<uint16_t> rx(cycles * 4, 0);
    for (size_t i = 0; i < cycles; ++i) {
        const uint64_t w = tx64_batch[i];
        tx[i * 4 + 0] = static_cast<uint16_t>(w & 0xFFFFULL);
        tx[i * 4 + 1] = static_cast<uint16_t>((w >> 16) & 0xFFFFULL);
        tx[i * 4 + 2] = static_cast<uint16_t>((w >> 32) & 0xFFFFULL);
        tx[i * 4 + 3] = static_cast<uint16_t>((w >> 48) & 0xFFFFULL);
    }

    if (vlfd_io_write_read(dev, tx.data(), rx.data(), static_cast<unsigned int>(tx.size())) != 0) {
        return false;
    }

    rx64_batch.resize(cycles);
    for (size_t i = 0; i < cycles; ++i) {
        rx64_batch[i] = static_cast<uint64_t>(rx[i * 4 + 0]) |
                        (static_cast<uint64_t>(rx[i * 4 + 1]) << 16) |
                        (static_cast<uint64_t>(rx[i * 4 + 2]) << 32) |
                        (static_cast<uint64_t>(rx[i * 4 + 3]) << 48);
    }
    return true;
}

int stream_audio(VlfdDevice *dev,
                 const std::vector<int16_t> &in,
                 std::vector<int16_t> &out,
                 const std::string &trace_path,
                 bool trace_enable,
                 bool trace_raw_enable,
                 size_t trace_decimation,
                 size_t reset_cycles,
                 size_t batch_cycles,
                 size_t sample_en_delay_cycles,
                 size_t rx_align_cycles,
                 const IoBitLayout &layout) {
    out.clear();
    out.reserve(in.size());

    std::ofstream trace;
    if (trace_enable) {
        trace.open(trace_path, std::ios::out | std::ios::trunc);
        if (!trace) {
            std::cerr << "Failed to open trace file: " << trace_path << '\n';
            return 20;
        }
        trace << "cycle,input_sample,output_sample";
        if (trace_raw_enable) {
            trace << ",tx64,rx64";
        }
        trace << '\n';
    }

    if (trace_decimation == 0) {
        trace_decimation = 1;
    }

    size_t cycle = 0;
    std::vector<uint64_t> rx_by_cycle;
    const size_t cycles_per_sample = std::max<size_t>(2, sample_en_delay_cycles + 1);
    rx_by_cycle.reserve(reset_cycles + in.size() * cycles_per_sample + 8);
    if (batch_cycles == 0) {
        batch_cycles = 1;
    }
    if (batch_cycles > 256) {
        batch_cycles = 256;
    }

    std::cout << "Applying reset for " << reset_cycles << " cycles..." << std::endl;
    {
        std::vector<uint64_t> tx_batch;
        std::vector<uint64_t> rx_batch;
        tx_batch.reserve(batch_cycles);
        rx_batch.reserve(batch_cycles);

        size_t r = 0;
        while (r < reset_cycles) {
            tx_batch.clear();
            const size_t n_this = std::min(batch_cycles, reset_cycles - r);
            for (size_t k = 0; k < n_this; ++k) {
                tx_batch.push_back(build_tx_word_with_sample_en(layout, false, false, 0));
            }

            if (!io64_write_read_batch(dev, tx_batch, rx_batch)) {
                std::cerr << "write_read failed during reset: " << vlfd_get_last_error_message() << '\n';
                return 21;
            }

            for (size_t k = 0; k < n_this; ++k, ++cycle) {
                const uint64_t tx64 = tx_batch[k];
                const uint64_t rx64 = rx_batch[k];
                rx_by_cycle.push_back(rx64);
                if (trace_enable && (cycle % trace_decimation == 0)) {
                    trace << cycle << ',' << 0 << ',' << 0;
                    if (trace_raw_enable) {
                        trace << ",0x" << std::hex << std::setw(16) << std::setfill('0') << tx64
                              << ",0x" << std::setw(16) << std::setfill('0') << rx64 << std::dec;
                    }
                    trace << '\n';
                }
            }
            r += n_this;
        }
    }

    const size_t progress_step = std::max<size_t>(1, in.size() / 20);
    size_t next_progress = progress_step;
    const auto t0 = std::chrono::steady_clock::now();

    {
        std::vector<uint64_t> tx_batch;
        std::vector<uint64_t> rx_batch;
        tx_batch.reserve(batch_cycles * cycles_per_sample);
        rx_batch.reserve(batch_cycles * cycles_per_sample);

        size_t i = 0;
        while (i < in.size()) {
            const size_t sample_count = std::min(batch_cycles, in.size() - i);
            tx_batch.clear();

            for (size_t k = 0; k < sample_count; ++k) {
                const int16_t s = in[i + k];

                // Keep input stable until the delayed sample_en edge detector in RTL consumes it.
                tx_batch.push_back(build_tx_word_with_sample_en(layout, true, true, s));
                for (size_t c = 1; c < cycles_per_sample; ++c) {
                    tx_batch.push_back(build_tx_word_with_sample_en(layout, true, false, s));
                }
            }

            if (!io64_write_read_batch(dev, tx_batch, rx_batch)) {
                std::cerr << "write_read failed: " << vlfd_get_last_error_message() << '\n';
                return 22;
            }

            const size_t cycle_base = cycle;
            for (size_t k = 0; k < sample_count * cycles_per_sample; ++k, ++cycle) {
                rx_by_cycle.push_back(rx_batch[k]);
            }

            for (size_t k = 0; k < sample_count; ++k) {
                const size_t sample_idx = i + k;
                const size_t sample_base_cycle = reset_cycles + sample_idx * cycles_per_sample;
                const size_t consume_cycle = sample_base_cycle + sample_en_delay_cycles;
                const size_t pick_cycle = consume_cycle + rx_align_cycles;
                const uint64_t fallback_rx64 = rx_batch[k * cycles_per_sample + (cycles_per_sample - 1)];
                const uint64_t picked_rx64 = (pick_cycle < rx_by_cycle.size()) ? rx_by_cycle[pick_cycle] : fallback_rx64;
                const int16_t out_sample = unpack_audio_sample_by_bits(picked_rx64, layout.audio_out_bits);
                out.push_back(out_sample);

                if (sample_idx + 1 >= next_progress || sample_idx + 1 == in.size()) {
                    const auto now = std::chrono::steady_clock::now();
                    const auto elapsed_ms = std::chrono::duration_cast<std::chrono::milliseconds>(now - t0).count();
                    const double percent = 100.0 * static_cast<double>(sample_idx + 1) / static_cast<double>(in.size());
                    std::cout << std::fixed << std::setprecision(1)
                              << "Progress: " << (sample_idx + 1) << "/" << in.size()
                              << " samples (" << percent << "%"
                              << "), elapsed=" << (elapsed_ms / 1000.0) << "s"
                              << std::endl;
                    next_progress += progress_step;
                }

                if (trace_enable) {
                    const size_t trace_cycle = cycle_base + k * cycles_per_sample + (cycles_per_sample - 1);
                    if (trace_cycle % trace_decimation == 0) {
                        const uint64_t tx_post_lo = tx_batch[k * cycles_per_sample + (cycles_per_sample - 1)];
                        trace << trace_cycle << ',' << in[sample_idx] << ',' << out_sample;
                        if (trace_raw_enable) {
                            trace << ",0x" << std::hex << std::setw(16) << std::setfill('0') << tx_post_lo
                                  << ",0x" << std::setw(16) << std::setfill('0') << picked_rx64 << std::dec;
                        }
                        trace << '\n';
                    }
                }
            }

            i += sample_count;
        }
    }

    if (trace_enable) {
        trace.flush();
    }

    return 0;
}

void print_usage() {
    std::cout
        << "Usage:\n"
        << "  fpga_audio_stream --bit <bitfile.bit> --in <input.wav> --out <output.wav> [--trace <trace.csv>]\n"
        << "\n"
        << "Notes:\n"
        << "  1) WAV must be PCM16; multi-channel input uses channel 0 only.\n"
        << "  2) This driver targets top with rst/sample_en/audio_in/audio_out.\n"
    << "  3) Pin mapping is read from the constraint XML.\n"
    << "  4) --batch-cycles controls transfer batch size in cycles (max 256, default 192).\n"
    << "  5) --sample-en-delay-cycles is RTL delay from sample_en high to sample consume (default 2).\n"
    << "  6) --rx-align-cycles is extra readback delay after consume cycle (default 0).\n";
}

}  // namespace

int main(int argc, char **argv) {
    std::string bit_path;
    std::string in_path;
    std::string out_path;
    std::string trace_path = "driver_trace.csv";
    std::string constraint_path;
    bool enable_trace = true;
    bool trace_raw_enable = false;
    size_t trace_decimation = 64;
    size_t reset_cycles = 32;
    size_t batch_cycles = 192;
    size_t sample_en_delay_cycles = 2;
    size_t rx_align_cycles = 0;
    bool program_only = false;

    for (int i = 1; i < argc; ++i) {
        const std::string a = argv[i];
        if (a == "--bit" && i + 1 < argc) {
            bit_path = argv[++i];
        } else if (a == "--in" && i + 1 < argc) {
            in_path = argv[++i];
        } else if (a == "--out" && i + 1 < argc) {
            out_path = argv[++i];
        } else if (a == "--trace" && i + 1 < argc) {
            trace_path = argv[++i];
            enable_trace = true;
        } else if (a == "--trace-decimation" && i + 1 < argc) {
            trace_decimation = static_cast<size_t>(std::stoull(argv[++i]));
        } else if (a == "--reset-cycles" && i + 1 < argc) {
            reset_cycles = static_cast<size_t>(std::stoull(argv[++i]));
        } else if (a == "--batch-cycles" && i + 1 < argc) {
            batch_cycles = static_cast<size_t>(std::stoull(argv[++i]));
        } else if (a == "--sample-en-delay-cycles" && i + 1 < argc) {
            sample_en_delay_cycles = static_cast<size_t>(std::stoull(argv[++i]));
        } else if (a == "--rx-align-cycles" && i + 1 < argc) {
            rx_align_cycles = static_cast<size_t>(std::stoull(argv[++i]));
        } else if (a == "--cons" && i + 1 < argc) {
            constraint_path = argv[++i];
        } else if (a == "--trace-raw") {
            trace_raw_enable = true;
        } else if (a == "--no-trace") {
            enable_trace = false;
        } else if (a == "--program-only") {
            program_only = true;
        } else {
            print_usage();
            return 1;
        }
    }

    if (bit_path.empty()) {
        bit_path = DEFAULT_BITFILE_PATH;
    }
    if (constraint_path.empty()) {
        constraint_path = DEFAULT_CONSTRAINT_PATH;
    }
    if (in_path.empty()) {
        in_path = DEFAULT_INPUT_WAV_PATH;
    }
    if (out_path.empty()) {
        out_path = "fpga_filtered.wav";
    }

    std::cout << "Programming FPGA: " << bit_path << '\n';
    if (vlfd_program_fpga(bit_path.c_str()) != 0) {
        std::cerr << "program failed: " << vlfd_get_last_error_message() << '\n';
        return 10;
    }
    std::cout << "FPGA programming finished\n";

    if (program_only) {
        return 0;
    }

    std::cout << "Opening VLFD device...\n";
    VlfdDevice *dev = vlfd_io_open();
    if (!dev) {
        std::cerr << "open failed: " << vlfd_get_last_error_message() << '\n';
        return 12;
    }

    IoBitLayout layout;
    if (!build_io_layout_from_constraints(constraint_path, layout)) {
        std::cerr << "Failed to build pin-bit layout from constraints: " << constraint_path << '\n';
        vlfd_io_close(dev);
        return 15;
    }

    std::cout << "Mapping loaded from " << constraint_path << '\n';
    std::cout << "rst=" << layout.rst_bit << '\n';
    std::cout << "sample_en=" << layout.sample_en_bit << '\n';
    std::cout << "batch_cycles=" << batch_cycles << '\n';
    std::cout << "sample_en_delay_cycles=" << sample_en_delay_cycles << '\n';
    std::cout << "rx_align_cycles=" << rx_align_cycles << '\n';

    WavData wav{};
    if (!load_wav_pcm16(in_path, wav)) {
        vlfd_io_close(dev);
        return 11;
    }
    std::cout << "Input wav loaded. sample_rate=" << wav.sample_rate
              << " samples=" << wav.samples.size() << '\n';

    std::vector<int16_t> out_samples;
    std::cout << "Starting audio stream...\n";
    const int rc = stream_audio(dev,
                                wav.samples,
                                out_samples,
                                trace_path,
                                enable_trace,
                                trace_raw_enable,
                                trace_decimation,
                                reset_cycles,
                                batch_cycles,
                                sample_en_delay_cycles,
                                rx_align_cycles,
                                layout);

    if (vlfd_io_close(dev) != 0) {
        std::cerr << "close failed: " << vlfd_get_last_error_message() << '\n';
        return 13;
    }

    if (rc != 0) {
        return rc;
    }

    if (!save_wav_pcm16(out_path, out_samples, wav.sample_rate, wav.channels)) {
        return 14;
    }

    std::cout << "Done. output samples=" << out_samples.size() << '\n';
    if (enable_trace) {
        std::cout << "Trace CSV: " << trace_path << '\n';
    }
    std::cout << "Output WAV: " << out_path << '\n';
    return 0;
}
