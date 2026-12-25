// SDOFBatch.metal's integrator run on the CPU in float: the kernel's own source, compiled as C++,
// for checking it on a machine with no Metal (Linux). Reads the jobs, bins and tables that
// `SDOFBatch.Packed` lays out (raw little-endian files, as Swift writes them), writes the answers
// as `SDOFBatch.Raw`s.
//
//     c++ -O2 -std=c++17 -ffp-contract=off -pthread host.cpp -o sdof-host
//     sdof-host <jobs> <bins> <tables> <results>
//
// Built with -ffp-contract=off so that no multiply-add is fused: the GPU may fuse some, so its
// answers can differ from these in the last bits of float as well. This is a check of the
// kernel's logic in float against the double reference, not of the GPU's arithmetic.
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <thread>
#include <vector>

#define SDOF_BATCH_HOST 1
#define device
#define thread
#define constant
typedef uint32_t uint;
struct float2 {
    float x, y;
};
using std::fabs;
using std::pow;
#include "../../Sources/BlastCore/Shaders/SDOFBatch.metal"
#undef device
#undef thread
#undef constant

static_assert(sizeof(SDOFJob) == 112, "SDOFJob is 28 four-byte fields");
static_assert(sizeof(SDOFResult) == 80, "SDOFResult is 20 four-byte fields");

template <typename T> static std::vector<T> load(const char *path) {
    std::vector<T> values;
    FILE *file = std::fopen(path, "rb");
    if (!file) {
        std::perror(path);
        std::exit(1);
    }
    std::fseek(file, 0, SEEK_END);
    long size = std::ftell(file);
    std::fseek(file, 0, SEEK_SET);
    values.resize(size / sizeof(T));
    if (!values.empty() && std::fread(values.data(), sizeof(T), values.size(), file) != values.size()) {
        std::perror(path);
        std::exit(1);
    }
    std::fclose(file);
    return values;
}

int main(int argc, char **argv) {
    if (argc != 5) {
        std::fprintf(stderr, "usage: %s jobs bins tables results\n", argv[0]);
        return 2;
    }
    auto jobs = load<SDOFJob>(argv[1]);
    auto bins = load<float>(argv[2]);
    auto tables = load<float2>(argv[3]);
    if (bins.empty()) bins.push_back(0);
    std::vector<SDOFResult> results(jobs.size());
    unsigned workers = std::max(1u, std::thread::hardware_concurrency());
    std::vector<std::thread> pool;
    for (unsigned w = 0; w < workers; ++w) {
        pool.emplace_back([&, w] {
            for (size_t n = w; n < jobs.size(); n += workers)
                results[n] = sdofIntegrate(jobs[n], bins.data(), tables.data());
        });
    }
    for (auto &t : pool) t.join();
    FILE *out = std::fopen(argv[4], "wb");
    if (!out || std::fwrite(results.data(), sizeof(SDOFResult), results.size(), out) != results.size()) {
        std::perror(argv[4]);
        return 1;
    }
    std::fclose(out);
    return 0;
}
