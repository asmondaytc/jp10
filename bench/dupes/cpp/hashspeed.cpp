// hashspeed.cpp - hash 1 GiB in memory with XXH64 and SHA-256 (OpenSSL);
// the same bytes and output as bench/asm/hashspeed.asm
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>
#include <openssl/evp.h>

namespace xxh {
constexpr uint64_t P1 = 0x9E3779B185EBCA87ULL, P2 = 0xC2B2AE3D27D4EB4FULL,
                   P3 = 0x165667B19E3779F9ULL, P4 = 0x85EBCA77C2B2AE63ULL,
                   P5 = 0x27D4EB2F165667C5ULL;
inline uint64_t rotl(uint64_t x, int r) { return (x << r) | (x >> (64 - r)); }
inline uint64_t rd64(const unsigned char* p) { uint64_t v; std::memcpy(&v, p, 8); return v; }
inline uint32_t rd32(const unsigned char* p) { uint32_t v; std::memcpy(&v, p, 4); return v; }
inline uint64_t round(uint64_t acc, uint64_t in) { acc += in * P2; acc = rotl(acc, 31); return acc * P1; }
inline uint64_t merge(uint64_t acc, uint64_t v) { v = round(0, v); acc ^= v; return acc * P1 + P4; }
uint64_t hash(const unsigned char* p, size_t len) {
    const unsigned char* end = p + len;
    uint64_t h;
    if (len >= 32) {
        uint64_t v1 = P1 + P2, v2 = P2, v3 = 0, v4 = 0 - P1;
        const unsigned char* limit = end - 32;
        do {
            v1 = round(v1, rd64(p)); v2 = round(v2, rd64(p + 8));
            v3 = round(v3, rd64(p + 16)); v4 = round(v4, rd64(p + 24)); p += 32;
        } while (p <= limit);
        h = rotl(v1, 1) + rotl(v2, 7) + rotl(v3, 12) + rotl(v4, 18);
        h = merge(h, v1); h = merge(h, v2); h = merge(h, v3); h = merge(h, v4);
    } else h = P5;
    h += len;
    while (p + 8 <= end) { h ^= round(0, rd64(p)); h = rotl(h, 27) * P1 + P4; p += 8; }
    if (p + 4 <= end) { h ^= uint64_t(rd32(p)) * P1; h = rotl(h, 23) * P2 + P3; p += 4; }
    while (p < end) { h ^= (*p++) * P5; h = rotl(h, 11) * P1; }
    h ^= h >> 33; h *= P2; h ^= h >> 29; h *= P3; h ^= h >> 32;
    return h;
}
}

int main() {
    const size_t MIB = 1 << 20, TOTAL = 1024 * MIB;
    std::vector<unsigned char> buf(TOTAL);
    uint64_t x = 1;
    for (size_t i = 0; i < MIB; i++) { x = x * 6364136223846793005ULL + 1442695040888963407ULL; buf[i] = x >> 56; }
    for (size_t k = 1; k < 1024; k++) std::memcpy(&buf[k * MIB], &buf[0], MIB);
    std::printf("xxh64_16M %016llx\n", (unsigned long long)xxh::hash(buf.data(), 16 * MIB));
    using clk = std::chrono::steady_clock;
    auto t0 = clk::now();
    uint64_t h = xxh::hash(buf.data(), TOTAL);
    double ns = std::chrono::duration<double, std::nano>(clk::now() - t0).count();
    std::printf("xxh64 %016llx %.0f\n", (unsigned long long)h, TOTAL * 1000.0 / ns);
    unsigned char md[32]; unsigned int n;
    t0 = clk::now();
    EVP_Digest(buf.data(), TOTAL, md, &n, EVP_sha256(), nullptr);
    ns = std::chrono::duration<double, std::nano>(clk::now() - t0).count();
    std::printf("sha256 ");
    for (int i = 0; i < 8; i++) std::printf("%02x", md[i]);
    std::printf(" %.0f\n", TOTAL * 1000.0 / ns);
}
