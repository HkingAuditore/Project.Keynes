package main

import (
	"crypto/ed25519"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"io"
	"os"
	"path/filepath"
	"strings"
)

const SupportedSchemaVersion = 1

type UpdatesManifest struct {
	SchemaVersion int          `json:"schemaVersion"`
	Channel       string       `json:"channel"`
	Native        NativeBlock  `json:"native"`
}

type NativeBlock struct {
	Version                 string                      `json:"version"`
	VersionCode             int                         `json:"versionCode"`
	MinSupportedVersionCode int                         `json:"minSupportedVersionCode"`
	ReleaseNotes            string                      `json:"releaseNotes"`
	Platforms               map[string]PlatformNative   `json:"platforms"`
}

type PlatformNative struct {
	ManifestURL        string `json:"manifestUrl"`
	ManifestSHA256     string `json:"manifestSha256"`
	LauncherMinVersion string `json:"launcherMinVersion"`
	LauncherURL        string `json:"launcherUrl"`
	LauncherSHA256     string `json:"launcherSha256"`
}

type NativeFileManifest struct {
	SchemaVersion int               `json:"schemaVersion"`
	NativeVersion string            `json:"nativeVersion"`
	VersionCode   int               `json:"versionCode"`
	Platform      string            `json:"platform"`
	Entrypoint    string            `json:"entrypoint"`
	Files         []NativeFileEntry `json:"files"`
}

type NativeFileEntry struct {
	Path   string `json:"path"`
	SHA256 string `json:"sha256"`
	Size   int64  `json:"size"`
	URL    string `json:"url"`
}

// VerifyEd25519Hex verifies an RFC 8032 Ed25519 signature encoded in lowercase/uppercase hex.
func VerifyEd25519Hex(message []byte, sigHex string, pubKeyHex string) bool {
	if len(message) == 0 {
		return false
	}
	sig, err := hex.DecodeString(strings.TrimSpace(sigHex))
	if err != nil || len(sig) != ed25519.SignatureSize {
		return false
	}
	pub, err := hex.DecodeString(strings.TrimSpace(pubKeyHex))
	if err != nil || len(pub) != ed25519.PublicKeySize {
		return false
	}
	return ed25519.Verify(ed25519.PublicKey(pub), message, sig)
}

// IsValidSHA256Hex enforces a strict 64-character hexadecimal SHA-256 digest.
func IsValidSHA256Hex(s string) bool {
	s = strings.TrimSpace(strings.ToLower(s))
	if len(s) != 64 {
		return false
	}
	_, err := hex.DecodeString(s)
	return err == nil
}

// IsAllowedDownloadURL refuses non-HTTPS URLs unless loopback HTTP is explicitly allowed for tests.
func IsAllowedDownloadURL(raw string, allowLoopbackHTTP bool) bool {
	u := strings.TrimSpace(raw)
	if strings.HasPrefix(u, "https://") && len(u) > len("https://") {
		return true
	}
	if allowLoopbackHTTP && (strings.HasPrefix(u, "http://127.0.0.1") || strings.HasPrefix(u, "http://localhost")) {
		return true
	}
	return false
}

// IsSafeRelativePath blocks path traversal, absolute paths, drive prefixes, and control chars.
func IsSafeRelativePath(rel string) bool {
	if rel == "" || len(rel) > 260 {
		return false
	}
	if strings.HasPrefix(rel, "/") || strings.HasPrefix(rel, "\\") {
		return false
	}
	if strings.Contains(rel, ":") || strings.ContainsRune(rel, 0) {
		return false
	}
	normalized := strings.ReplaceAll(rel, "\\", "/")
	for _, seg := range strings.Split(normalized, "/") {
		if seg == "" || seg == "." || seg == ".." {
			return false
		}
	}
	cleaned := filepath.Clean(filepath.FromSlash(normalized))
	if filepath.IsAbs(cleaned) || strings.HasPrefix(cleaned, "..") {
		return false
	}
	return true
}

// ValidateFileManifest checks every entry before any download or file replacement occurs.
func ValidateFileManifest(m *NativeFileManifest, allowLoopbackHTTP bool) error {
	if m == nil || m.SchemaVersion != SupportedSchemaVersion {
		return errors.New("unsupported_file_manifest_schema")
	}
	if m.VersionCode <= 0 || strings.TrimSpace(m.NativeVersion) == "" {
		return errors.New("invalid_native_version")
	}
	if !IsSafeRelativePath(m.Entrypoint) {
		return errors.New("unsafe_entrypoint_path")
	}
	if len(m.Files) == 0 {
		return errors.New("empty_file_manifest")
	}
	seen := make(map[string]bool, len(m.Files))
	hasEntry := false
	for _, f := range m.Files {
		if !IsSafeRelativePath(f.Path) {
			return errors.New("unsafe_file_path:" + f.Path)
		}
		if seen[f.Path] {
			return errors.New("duplicate_file_path:" + f.Path)
		}
		seen[f.Path] = true
		if f.Path == m.Entrypoint {
			hasEntry = true
		}
		if !IsValidSHA256Hex(f.SHA256) {
			return errors.New("invalid_file_sha256:" + f.Path)
		}
		if f.Size <= 0 {
			return errors.New("invalid_file_size:" + f.Path)
		}
		if !IsAllowedDownloadURL(f.URL, allowLoopbackHTTP) {
			return errors.New("invalid_file_url:" + f.Path)
		}
	}
	if !hasEntry {
		return errors.New("entrypoint_missing_from_files")
	}
	return nil
}

// FileSHA256 returns the lowercase hex SHA-256 of a local file.
func FileSHA256(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}
