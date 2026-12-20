// dupes.cpp - the duplicate-file finder of apps/dupes, report mode (-p),
// in idiomatic C++20: std::filesystem to walk, std::sort, std::string,
// OpenSSL for SHA-256, a standard XXH64. Same algorithm as the assembly
// version: size, then a hash of the first 4 KiB, then of the whole file,
// then a byte-by-byte comparison. Same output: "GROUP SIZE PATH" lines.
//
//   dupes [--hash xxh64|sha256] [-j N] -p DIR
// -j N: hash and compare with N threads (std::thread and an atomic
// counter, as idiomatic C++ would; 0 = std::thread::hardware_concurrency)
#include <algorithm>
#include <atomic>
#include <thread>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <string>
#include <vector>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include <openssl/evp.h>

namespace fs = std::filesystem;
static constexpr size_t HEAD = 4096, BUF = 65536;

// ---- XXH64 (Yann Collet's algorithm) -----------------------------------------
namespace xxh {
constexpr uint64_t P1 = 0x9E3779B185EBCA87ULL, P2 = 0xC2B2AE3D27D4EB4FULL,
                   P3 = 0x165667B19E3779F9ULL, P4 = 0x85EBCA77C2B2AE63ULL,
                   P5 = 0x27D4EB2F165667C5ULL;
inline uint64_t rotl(uint64_t x, int r) { return (x << r) | (x >> (64 - r)); }
inline uint64_t rd64(const unsigned char* p) { uint64_t v; std::memcpy(&v, p, 8); return v; }
inline uint32_t rd32(const unsigned char* p) { uint32_t v; std::memcpy(&v, p, 4); return v; }
inline uint64_t round(uint64_t acc, uint64_t in) { acc += in * P2; acc = rotl(acc, 31); return acc * P1; }
inline uint64_t merge(uint64_t acc, uint64_t v) { v = round(0, v); acc ^= v; return acc * P1 + P4; }

struct State {
    uint64_t v1 = P1 + P2, v2 = P2, v3 = 0, v4 = 0 - P1, total = 0;
    unsigned char mem[32]; size_t memsize = 0;
    void update(const unsigned char* p, size_t len) {
        total += len;
        if (memsize + len < 32) { std::memcpy(mem + memsize, p, len); memsize += len; return; }
        if (memsize) {
            size_t fill = 32 - memsize;
            std::memcpy(mem + memsize, p, fill);
            v1 = round(v1, rd64(mem)); v2 = round(v2, rd64(mem + 8));
            v3 = round(v3, rd64(mem + 16)); v4 = round(v4, rd64(mem + 24));
            p += fill; len -= fill; memsize = 0;
        }
        while (len >= 32) {
            v1 = round(v1, rd64(p)); v2 = round(v2, rd64(p + 8));
            v3 = round(v3, rd64(p + 16)); v4 = round(v4, rd64(p + 24));
            p += 32; len -= 32;
        }
        std::memcpy(mem, p, len); memsize = len;
    }
    uint64_t digest() const {
        uint64_t h;
        if (total >= 32) {
            h = rotl(v1, 1) + rotl(v2, 7) + rotl(v3, 12) + rotl(v4, 18);
            h = merge(h, v1); h = merge(h, v2); h = merge(h, v3); h = merge(h, v4);
        } else h = v3 + P5;
        h += total;
        const unsigned char* p = mem; size_t len = memsize;
        while (len >= 8) { h ^= round(0, rd64(p)); h = rotl(h, 27) * P1 + P4; p += 8; len -= 8; }
        if (len >= 4) { h ^= uint64_t(rd32(p)) * P1; h = rotl(h, 23) * P2 + P3; p += 4; len -= 4; }
        while (len--) { h ^= (*p++) * P5; h = rotl(h, 11) * P1; }
        h ^= h >> 33; h *= P2; h ^= h >> 29; h *= P3; h ^= h >> 32;
        return h;
    }
};
}

// ---- files ------------------------------------------------------------------------
struct File {
    std::string path;
    uint64_t size, dev, ino;
    bool link = false, out = false;     // another name of a file / ruled out
    uint64_t h1 = 0, h2 = 0;
    int group = 0;
};

static bool use_sha = false;
static std::atomic<int> errors{0};
static unsigned jobs = 1;

// f(i) for every i in [0, n), on `jobs` threads (this one included)
template <class F> static void parallel_for(size_t n, F f) {
    unsigned t = std::min<size_t>(jobs, n);
    if (t <= 1) { for (size_t i = 0; i < n; i++) f(i); return; }
    std::atomic<size_t> next{0};
    auto work = [&] { for (size_t i; (i = next.fetch_add(1)) < n;) f(i); };
    std::vector<std::thread> pool;
    for (unsigned k = 1; k < t; k++) pool.emplace_back(work);
    work();
    for (auto& th : pool) th.join();
}

static ssize_t read_full(int fd, unsigned char* buf, size_t n) {
    size_t got = 0;
    while (got < n) {
        ssize_t r = ::read(fd, buf + got, n - got);
        if (r < 0) { if (errno == EINTR) continue; return -1; }
        if (r == 0) break;
        got += size_t(r);
    }
    return ssize_t(got);
}

// hash of the first `limit` bytes (or all): the first 8 bytes of SHA-256, or XXH64
static bool hash_file(const std::string& path, uint64_t limit, uint64_t& out) {
    int fd = ::open(path.c_str(), O_RDONLY | O_CLOEXEC);
    if (fd < 0) return false;
    std::vector<unsigned char> buf(BUF);    // per call: threads
    xxh::State x;
    EVP_MD_CTX* ctx = nullptr;
    if (use_sha) { ctx = EVP_MD_CTX_new(); EVP_DigestInit_ex(ctx, EVP_sha256(), nullptr); }
    uint64_t left = limit;
    bool ok = true;
    while (left) {
        ssize_t r = read_full(fd, buf.data(), std::min<uint64_t>(BUF, left));
        if (r < 0) { ok = false; break; }
        if (r == 0) break;
        if (use_sha) EVP_DigestUpdate(ctx, buf.data(), size_t(r)); else x.update(buf.data(), size_t(r));
        left -= uint64_t(r);
    }
    ::close(fd);
    if (use_sha) {
        unsigned char md[32]; unsigned int n;
        EVP_DigestFinal_ex(ctx, md, &n); EVP_MD_CTX_free(ctx);
        std::memcpy(&out, md, 8);
    } else out = x.digest();
    return ok;
}

static bool same_content(const std::string& a, const std::string& b) {
    std::vector<unsigned char> va(BUF), vb(BUF);
    unsigned char *ba = va.data(), *bb = vb.data();
    int fa = ::open(a.c_str(), O_RDONLY | O_CLOEXEC), fb = ::open(b.c_str(), O_RDONLY | O_CLOEXEC);
    bool same = fa >= 0 && fb >= 0;
    while (same) {
        ssize_t na = read_full(fa, ba, BUF), nb = read_full(fb, bb, BUF);
        if (na < 0 || nb < 0 || na != nb) { same = false; break; }
        if (na == 0) break;
        if (std::memcmp(ba, bb, size_t(na)) != 0) same = false;
    }
    if (fa >= 0) ::close(fa);
    if (fb >= 0) ::close(fb);
    return same;
}

int main(int argc, char** argv) {
    std::string root;
    for (int i = 1; i < argc; i++) {
        std::string a = argv[i];
        if (a == "--hash" && i + 1 < argc) use_sha = std::string(argv[++i]) == "sha256";
        else if (a == "-j" && i + 1 < argc) {
            jobs = unsigned(std::stoul(argv[++i]));
            if (jobs == 0) jobs = std::max(1u, std::thread::hardware_concurrency());
        }
        else if (a == "-p") {}
        else root = a;
    }
    if (root.empty()) { std::fputs("usage: dupes [--hash xxh64|sha256] -p DIR\n", stderr); return 2; }

    // 1. walk: regular files of at least 1 byte; symbolic links not followed
    std::vector<File> files;
    std::error_code ec;
    for (auto it = fs::recursive_directory_iterator(root, fs::directory_options::skip_permission_denied, ec);
         it != fs::recursive_directory_iterator(); it.increment(ec)) {
        if (ec) { errors++; continue; }
        struct stat st;
        if (::lstat(it->path().c_str(), &st) != 0) { errors++; continue; }
        if (!S_ISREG(st.st_mode) || st.st_size < 1) continue;
        files.push_back({it->path().string(), uint64_t(st.st_size), uint64_t(st.st_dev), uint64_t(st.st_ino)});
    }

    // 2. hard links: one file, the first name by path
    std::sort(files.begin(), files.end(), [](const File& a, const File& b) {
        return std::tie(a.dev, a.ino, a.path) < std::tie(b.dev, b.ino, b.path); });
    for (size_t i = 1; i < files.size(); i++)
        if (files[i].dev == files[i - 1].dev && files[i].ino == files[i - 1].ino) files[i].link = files[i].out = true;

    // 3-5. narrow by (size), (size, h1), (size, h1, h2): runs of equal keys
    auto key = [](const File& f, int level) {
        return std::make_tuple(f.out, f.size, level > 0 ? f.h1 : 0, level > 1 ? f.h2 : 0); };
    std::atomic<int> groups{0};
    for (int level = 0; level < 3; level++) {
        std::sort(files.begin(), files.end(), [&](const File& a, const File& b) { return key(a, 2) < key(b, 2); });
        std::vector<size_t> todo;                          // files to hash
        std::vector<std::pair<size_t, size_t>> runs;       // runs to compare
        for (size_t i = 0; i < files.size() && !files[i].out;) {
            size_t j = i + 1;
            while (j < files.size() && !files[j].out && key(files[j], level) == key(files[i], level)) j++;
            if (j - i == 1) files[i].out = true;
            else if (level == 2) runs.push_back({i, j});
            else for (size_t k = i; k < j; k++) {
                if (level == 1 && files[k].size <= HEAD) files[k].h2 = files[k].h1;
                else todo.push_back(k);
            }
            i = j;
        }
        if (level < 2) {
            parallel_for(todo.size(), [&](size_t t) {
                File& f = files[todo[t]];
                uint64_t& h = level == 0 ? f.h1 : f.h2;
                if (!hash_file(f.path, level == 0 ? HEAD : UINT64_MAX, h)) { f.out = true; errors++; }
            });
        } else {
            parallel_for(runs.size(), [&](size_t r) {
                auto [i, j] = runs[r];
                for (size_t a = i; a < j; a++) {
                    if (files[a].group || files[a].out) continue;
                    int g = ++groups; bool any = false;
                    for (size_t b = a + 1; b < j; b++)
                        if (!files[b].group && !files[b].out && same_content(files[a].path, files[b].path)) {
                            files[b].group = g; any = true; }
                    if (any) files[a].group = g; else files[a].out = true;
                }
            });
        }
    }

    // groups: most space wasted first, then by the first path; files by path
    std::vector<File*> in;
    for (auto& f : files) if (f.group) in.push_back(&f);
    std::sort(in.begin(), in.end(), [](File* a, File* b) {
        return std::tie(a->group, a->path) < std::tie(b->group, b->path); });
    struct G { uint64_t size, count; size_t first; };
    std::vector<G> gs;
    for (size_t i = 0; i < in.size();) {
        size_t j = i; while (j < in.size() && in[j]->group == in[i]->group) j++;
        gs.push_back({in[i]->size, j - i, i});
        i = j;
    }
    std::sort(gs.begin(), gs.end(), [&](const G& a, const G& b) {
        uint64_t wa = a.size * (a.count - 1), wb = b.size * (b.count - 1);
        if (wa != wb) return wa > wb;
        return in[a.first]->path < in[b.first]->path; });
    std::string out;
    for (size_t g = 0; g < gs.size(); g++)
        for (size_t k = 0; k < gs[g].count; k++)
            out += std::to_string(g + 1) + ' ' + std::to_string(gs[g].size) + ' ' + in[gs[g].first + k]->path + '\n';
    std::fwrite(out.data(), 1, out.size(), stdout);
    return errors ? 1 : 0;
}
