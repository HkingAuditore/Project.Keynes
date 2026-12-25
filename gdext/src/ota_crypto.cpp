#include "ota_crypto.h"

#include "ota_ed25519.h"

#include <godot_cpp/core/class_db.hpp>

#include <vector>

namespace pk {
namespace {

bool decode_hex(const godot::String &hex, std::vector<uint8_t> &out) {
    godot::CharString utf8 = hex.strip_edges().utf8();
    const char *s = utf8.get_data();
    size_t len = static_cast<size_t>(utf8.length());
    if (len == 0 || (len % 2) != 0) {
        return false;
    }
    out.clear();
    out.reserve(len / 2);
    auto nibble = [](char c) -> int {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return 10 + (c - 'a');
        if (c >= 'A' && c <= 'F') return 10 + (c - 'A');
        return -1;
    };
    for (size_t i = 0; i < len; i += 2) {
        int hi = nibble(s[i]);
        int lo = nibble(s[i + 1]);
        if (hi < 0 || lo < 0) {
            out.clear();
            return false;
        }
        out.push_back(static_cast<uint8_t>((hi << 4) | lo));
    }
    return true;
}

} // namespace

void NativeOtaCrypto::_bind_methods() {
    godot::ClassDB::bind_static_method(
        "NativeOtaCrypto",
        godot::D_METHOD("verify_ed25519", "message", "signature", "public_key"),
        &NativeOtaCrypto::verify_ed25519);
    godot::ClassDB::bind_static_method(
        "NativeOtaCrypto",
        godot::D_METHOD("verify_ed25519_hex", "message", "signature_hex", "public_key_hex"),
        &NativeOtaCrypto::verify_ed25519_hex);
}

bool NativeOtaCrypto::verify_ed25519(const godot::PackedByteArray &message,
                                     const godot::PackedByteArray &signature,
                                     const godot::PackedByteArray &public_key) {
    return ota::verify_ed25519(
        message.size() > 0 ? message.ptr() : nullptr,
        static_cast<size_t>(message.size()),
        signature.size() > 0 ? signature.ptr() : nullptr,
        static_cast<size_t>(signature.size()),
        public_key.size() > 0 ? public_key.ptr() : nullptr,
        static_cast<size_t>(public_key.size()));
}

bool NativeOtaCrypto::verify_ed25519_hex(const godot::PackedByteArray &message,
                                         const godot::String &signature_hex,
                                         const godot::String &public_key_hex) {
    std::vector<uint8_t> sig_bytes;
    std::vector<uint8_t> pub_bytes;
    if (!decode_hex(signature_hex, sig_bytes) || !decode_hex(public_key_hex, pub_bytes)) {
        return false;
    }
    return ota::verify_ed25519(
        message.size() > 0 ? message.ptr() : nullptr,
        static_cast<size_t>(message.size()),
        sig_bytes.data(),
        sig_bytes.size(),
        pub_bytes.data(),
        pub_bytes.size());
}

} // namespace pk
