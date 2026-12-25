#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/string.hpp>

namespace pk {

// Stateless cryptographic helper exposed to GDScript for OTA manifest
// signature verification (RFC 8032 Ed25519).
class NativeOtaCrypto : public godot::RefCounted {
    GDCLASS(NativeOtaCrypto, godot::RefCounted);

protected:
    static void _bind_methods();

public:
    static bool verify_ed25519(const godot::PackedByteArray &message,
                               const godot::PackedByteArray &signature,
                               const godot::PackedByteArray &public_key);

    static bool verify_ed25519_hex(const godot::PackedByteArray &message,
                                   const godot::String &signature_hex,
                                   const godot::String &public_key_hex);
};

} // namespace pk
