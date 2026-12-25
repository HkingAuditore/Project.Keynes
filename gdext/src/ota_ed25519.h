#pragma once

#include <cstddef>
#include <cstdint>

namespace pk::ota {

// Verifies an RFC 8032 Ed25519 signature.
// - signature must be 64 bytes
// - public_key must be 32 bytes
// Rejects non-canonical S (>= L) and invalid point encodings.
bool verify_ed25519(const uint8_t *message,
                    size_t message_len,
                    const uint8_t *signature,
                    size_t signature_len,
                    const uint8_t *public_key,
                    size_t public_key_len);

} // namespace pk::ota
