package main

import (
	"crypto/ed25519"
	"encoding/hex"
	"os"
	"path/filepath"
	"testing"
)

func TestVerifyEd25519Hex_AcceptAndRefuse(t *testing.T) {
	// RFC 8032 §7.1 TEST 2
	pkHex := "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c"
	sigHex := "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00"
	msg := []byte{0x72}

	if !VerifyEd25519Hex(msg, sigHex, pkHex) {
		t.Fatal("expected RFC 8032 vector to verify")
	}
	if VerifyEd25519Hex([]byte{0x73}, sigHex, pkHex) {
		t.Fatal("expected tampered message to be refused")
	}
	if VerifyEd25519Hex(msg, sigHex[:64], pkHex) {
		t.Fatal("expected truncated signature to be refused")
	}
	if VerifyEd25519Hex(msg, sigHex, "") {
		t.Fatal("expected empty public key to be refused")
	}
}

func TestIsSafeRelativePath_RefusesTraversalAndAbsolute(t *testing.T) {
	good := []string{"ProjectKeynes.exe", "addons/FmodGodot/bin/fmod.dll", "dots_ext.dll"}
	for _, p := range good {
		if !IsSafeRelativePath(p) {
			t.Fatalf("expected %q to be accepted", p)
		}
	}
	bad := []string{
		"",
		"../escape.dll",
		"a/../../escape.dll",
		"/etc/passwd",
		"\\Windows\\System32\\cmd.exe",
		"C:\\evil.exe",
		"dir//double.dll",
		"./dot.dll",
	}
	for _, p := range bad {
		if IsSafeRelativePath(p) {
			t.Fatalf("expected %q to be refused", p)
		}
	}
}

func TestValidateFileManifest_RefusesInvalidInputs(t *testing.T) {
	validSHA := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	base := func() *NativeFileManifest {
		return &NativeFileManifest{
			SchemaVersion: 1,
			NativeVersion: "0.5.0",
			VersionCode:   500,
			Platform:      "windows-x64",
			Entrypoint:    "ProjectKeynes.exe",
			Files: []NativeFileEntry{
				{Path: "ProjectKeynes.exe", SHA256: validSHA, Size: 100, URL: "https://cdn.example.com/a"},
			},
		}
	}
	if err := ValidateFileManifest(base(), false); err != nil {
		t.Fatalf("expected valid manifest to pass, got %v", err)
	}

	// Refuse non-HTTPS URL
	m := base()
	m.Files[0].URL = "http://evil.example.com/a"
	if err := ValidateFileManifest(m, false); err == nil {
		t.Fatal("expected non-HTTPS URL to be refused")
	}

	// Refuse path traversal
	m = base()
	m.Files[0].Path = "../evil.dll"
	if err := ValidateFileManifest(m, false); err == nil {
		t.Fatal("expected path traversal to be refused")
	}

	// Refuse bad SHA-256
	m = base()
	m.Files[0].SHA256 = "short"
	if err := ValidateFileManifest(m, false); err == nil {
		t.Fatal("expected invalid SHA-256 to be refused")
	}
}

func TestRollbackFromBackup_RestoresOriginalFile(t *testing.T) {
	tmp := t.TempDir()
	gameDir := filepath.Join(tmp, "game")
	bkpDir := filepath.Join(tmp, "backup")
	_ = os.MkdirAll(gameDir, 0o755)
	_ = os.MkdirAll(bkpDir, 0o755)

	_ = os.WriteFile(filepath.Join(gameDir, "dots_ext.dll"), []byte("broken"), 0o644)
	_ = os.WriteFile(filepath.Join(bkpDir, "dots_ext.dll"), []byte("good"), 0o644)

	if err := RollbackFromBackup(gameDir, bkpDir); err != nil {
		t.Fatalf("rollback failed: %v", err)
	}
	got, _ := os.ReadFile(filepath.Join(gameDir, "dots_ext.dll"))
	if string(got) != "good" {
		t.Fatalf("expected restored content 'good', got %q", string(got))
	}

	// Quick roundtrip sanity with generated Ed25519 keypair
	pub, priv, _ := ed25519.GenerateKey(nil)
	sig := ed25519.Sign(priv, []byte("hello"))
	if !VerifyEd25519Hex([]byte("hello"), hex.EncodeToString(sig), hex.EncodeToString(pub)) {
		t.Fatal("generated keypair verify failed")
	}
}
