#include "ota_ed25519.h"

#include <cassert>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

namespace {

std::vector<uint8_t> from_hex(const char *hex) {
    size_t len = std::strlen(hex);
    assert(len % 2 == 0);
    std::vector<uint8_t> out;
    out.reserve(len / 2);
    auto nib = [](char c) -> uint8_t {
        if (c >= '0' && c <= '9') return uint8_t(c - '0');
        if (c >= 'a' && c <= 'f') return uint8_t(10 + c - 'a');
        if (c >= 'A' && c <= 'F') return uint8_t(10 + c - 'A');
        assert(false);
        return 0;
    };
    for (size_t i = 0; i < len; i += 2) {
        out.push_back(uint8_t((nib(hex[i]) << 4) | nib(hex[i + 1])));
    }
    return out;
}

} // namespace

int main() {
    // RFC 8032 §7.1 TEST 1 (empty message)
    {
        auto pk = from_hex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a");
        auto sig = from_hex(
            "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155"
            "5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b");
        assert(pk::ota::verify_ed25519(nullptr, 0, sig.data(), sig.size(), pk.data(), pk.size()));

        // Refuse: non-empty message with empty-message signature
        const uint8_t msg[1] = {0x00};
        assert(!pk::ota::verify_ed25519(msg, 1, sig.data(), sig.size(), pk.data(), pk.size()));

        // Refuse: flipped bit in signature
        auto bad_sig = sig;
        bad_sig[0] ^= 0x01;
        assert(!pk::ota::verify_ed25519(nullptr, 0, bad_sig.data(), bad_sig.size(), pk.data(), pk.size()));

        // Refuse: flipped bit in public key
        auto bad_pk = pk;
        bad_pk[31] ^= 0x01;
        assert(!pk::ota::verify_ed25519(nullptr, 0, sig.data(), sig.size(), bad_pk.data(), bad_pk.size()));

        // Refuse: truncated signature / public key
        assert(!pk::ota::verify_ed25519(nullptr, 0, sig.data(), 63, pk.data(), pk.size()));
        assert(!pk::ota::verify_ed25519(nullptr, 0, sig.data(), sig.size(), pk.data(), 31));
    }

    // RFC 8032 §7.1 TEST 2 (1-byte message 0x72)
    {
        auto pk = from_hex("3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c");
        auto msg = from_hex("72");
        auto sig = from_hex(
            "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da"
            "085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00");
        assert(pk::ota::verify_ed25519(msg.data(), msg.size(), sig.data(), sig.size(), pk.data(), pk.size()));

        // Refuse: altered message byte
        auto bad_msg = from_hex("73");
        assert(!pk::ota::verify_ed25519(bad_msg.data(), bad_msg.size(), sig.data(), sig.size(), pk.data(), pk.size()));
    }

    // RFC 8032 §7.1 TEST 3 (2-byte message 0xaf82)
    {
        auto pk = from_hex("fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025");
        auto msg = from_hex("af82");
        auto sig = from_hex(
            "6291d657deec24024827e69c3abe01a30ce548a284743a445e3680d7db5ac3ac"
            "18ff9b538d16f290ae67f760984dc6594a7c15e9716ed28dc027beceea1ec40a");
        assert(pk::ota::verify_ed25519(msg.data(), msg.size(), sig.data(), sig.size(), pk.data(), pk.size()));

        // Refuse: non-canonical S (S + L, malleability attack)
        static constexpr uint8_t L[32] = {
            0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58,
            0xd6, 0x9c, 0xf7, 0xa2, 0xde, 0xf9, 0xde, 0x14,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10
        };
        auto malleable = sig;
        uint16_t carry = 0;
        for (int i = 0; i < 32; ++i) {
            uint16_t sum = uint16_t(malleable[32 + i]) + uint16_t(L[i]) + carry;
            malleable[32 + i] = uint8_t(sum & 0xff);
            carry = sum >> 8;
        }
        assert(!pk::ota::verify_ed25519(msg.data(), msg.size(), malleable.data(), malleable.size(), pk.data(), pk.size()));
    }

    std::printf("ota_ed25519_test: all RFC 8032 & refusal checks PASSED\n");
    return 0;
}
