package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"time"
)

type LauncherConfig struct {
	UpdateBaseURL      string `json:"update_base_url"`
	Channel            string `json:"channel"`
	Ed25519PublicKey   string `json:"ed25519_public_key_hex"`
	GameDir            string `json:"game_dir"`
	Entrypoint         string `json:"entrypoint"`
	LocalVersionCode   int    `json:"local_version_code"`
	CheckTimeoutSec    int    `json:"check_timeout_sec"`
	AllowLoopbackHTTP  bool   `json:"allow_loopback_http"`
}

type Updater struct {
	Cfg    LauncherConfig
	Client *http.Client
}

func CurrentPlatformKey() string {
	switch runtime.GOOS {
	case "windows":
		return "windows-x64"
	case "darwin":
		return "macos-universal"
	default:
		return "linux-x64"
	}
}

func (u *Updater) fetchBytes(rawURL string) ([]byte, error) {
	if !IsAllowedDownloadURL(rawURL, u.Cfg.AllowLoopbackHTTP) {
		return nil, errors.New("refused_url:" + rawURL)
	}
	resp, err := u.Client.Get(rawURL)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("http_%d", resp.StatusCode)
	}
	return io.ReadAll(io.LimitReader(resp.Body, 16*1024*1024))
}

func (u *Updater) downloadToFile(rawURL string, dest string, expectedSHA string) error {
	if !IsAllowedDownloadURL(rawURL, u.Cfg.AllowLoopbackHTTP) {
		return errors.New("refused_url:" + rawURL)
	}
	if err := os.MkdirAll(filepath.Dir(dest), 0o755); err != nil {
		return err
	}
	resp, err := u.Client.Get(rawURL)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("http_%d", resp.StatusCode)
	}
	tmp := dest + ".tmp"
	f, err := os.Create(tmp)
	if err != nil {
		return err
	}
	_, copyErr := io.Copy(f, resp.Body)
	closeErr := f.Close()
	if copyErr != nil {
		_ = os.Remove(tmp)
		return copyErr
	}
	if closeErr != nil {
		_ = os.Remove(tmp)
		return closeErr
	}
	actual, err := FileSHA256(tmp)
	if err != nil || !strings.EqualFold(actual, expectedSHA) {
		_ = os.Remove(tmp)
		return fmt.Errorf("sha256_mismatch: expected=%s actual=%s", expectedSHA, actual)
	}
	return os.Rename(tmp, dest)
}

// SyncNativeDelta checks updates.json + manifest.json with Ed25519 verification,
// downloads only files whose local SHA-256 differs, backs up replaced files,
// and installs atomically. Returns (updated, backupDir, newEntrypoint, err).
func (u *Updater) SyncNativeDelta() (bool, string, string, error) {
	base := strings.TrimRight(strings.TrimSpace(u.Cfg.UpdateBaseURL), "/")
	if base == "" || strings.TrimSpace(u.Cfg.Ed25519PublicKey) == "" {
		return false, "", u.Cfg.Entrypoint, nil
	}
	channel := u.Cfg.Channel
	if channel == "" {
		channel = "production"
	}

	updatesURL := fmt.Sprintf("%s/ota/%s/updates.json", base, channel)
	sigURL := updatesURL + ".sig"
	rawUpdates, err := u.fetchBytes(updatesURL)
	if err != nil {
		return false, "", u.Cfg.Entrypoint, fmt.Errorf("fetch updates.json: %w", err)
	}
	rawSig, err := u.fetchBytes(sigURL)
	if err != nil {
		return false, "", u.Cfg.Entrypoint, fmt.Errorf("fetch updates.json.sig: %w", err)
	}
	if !VerifyEd25519Hex(rawUpdates, string(rawSig), u.Cfg.Ed25519PublicKey) {
		return false, "", u.Cfg.Entrypoint, errors.New("updates_manifest_signature_invalid")
	}

	var updates UpdatesManifest
	if err := json.Unmarshal(rawUpdates, &updates); err != nil {
		return false, "", u.Cfg.Entrypoint, fmt.Errorf("parse updates.json: %w", err)
	}
	if updates.SchemaVersion != SupportedSchemaVersion {
		return false, "", u.Cfg.Entrypoint, errors.New("unsupported_updates_schema")
	}
	if updates.Native.VersionCode <= u.Cfg.LocalVersionCode {
		return false, "", u.Cfg.Entrypoint, nil
	}

	plat, ok := updates.Native.Platforms[CurrentPlatformKey()]
	if !ok || plat.ManifestURL == "" {
		return false, "", u.Cfg.Entrypoint, nil
	}
	rawFileManifest, err := u.fetchBytes(plat.ManifestURL)
	if err != nil {
		return false, "", u.Cfg.Entrypoint, fmt.Errorf("fetch file manifest: %w", err)
	}
	rawFileSig, err := u.fetchBytes(plat.ManifestURL + ".sig")
	if err != nil {
		return false, "", u.Cfg.Entrypoint, fmt.Errorf("fetch file manifest sig: %w", err)
	}
	if !VerifyEd25519Hex(rawFileManifest, string(rawFileSig), u.Cfg.Ed25519PublicKey) {
		return false, "", u.Cfg.Entrypoint, errors.New("file_manifest_signature_invalid")
	}

	var fm NativeFileManifest
	if err := json.Unmarshal(rawFileManifest, &fm); err != nil {
		return false, "", u.Cfg.Entrypoint, fmt.Errorf("parse file manifest: %w", err)
	}
	if err := ValidateFileManifest(&fm, u.Cfg.AllowLoopbackHTTP); err != nil {
		return false, "", u.Cfg.Entrypoint, err
	}

	// Stage only changed files (delta by SHA-256).
	stagingDir := filepath.Join(u.Cfg.GameDir, "_ota_staging")
	backupDir := filepath.Join(u.Cfg.GameDir, fmt.Sprintf("_ota_backup_%d", time.Now().Unix()))
	_ = os.RemoveAll(stagingDir)

	var changed []NativeFileEntry
	for _, entry := range fm.Files {
		localPath := filepath.Join(u.Cfg.GameDir, filepath.FromSlash(entry.Path))
		if actual, err := FileSHA256(localPath); err == nil && strings.EqualFold(actual, entry.SHA256) {
			continue
		}
		stagedPath := filepath.Join(stagingDir, filepath.FromSlash(entry.Path))
		if err := u.downloadToFile(entry.URL, stagedPath, entry.SHA256); err != nil {
			_ = os.RemoveAll(stagingDir)
			return false, "", u.Cfg.Entrypoint, fmt.Errorf("download %s: %w", entry.Path, err)
		}
		changed = append(changed, entry)
	}

	if len(changed) == 0 {
		return false, "", fm.Entrypoint, nil
	}

	// Backup and swap atomically.
	for _, entry := range changed {
		localPath := filepath.Join(u.Cfg.GameDir, filepath.FromSlash(entry.Path))
		stagedPath := filepath.Join(stagingDir, filepath.FromSlash(entry.Path))
		if _, err := os.Stat(localPath); err == nil {
			bkpPath := filepath.Join(backupDir, filepath.FromSlash(entry.Path))
			if err := os.MkdirAll(filepath.Dir(bkpPath), 0o755); err != nil {
				_ = RollbackFromBackup(u.Cfg.GameDir, backupDir)
				return false, "", u.Cfg.Entrypoint, err
			}
			if err := os.Rename(localPath, bkpPath); err != nil {
				_ = RollbackFromBackup(u.Cfg.GameDir, backupDir)
				return false, "", u.Cfg.Entrypoint, err
			}
		}
		if err := os.MkdirAll(filepath.Dir(localPath), 0o755); err != nil {
			_ = RollbackFromBackup(u.Cfg.GameDir, backupDir)
			return false, "", u.Cfg.Entrypoint, err
		}
		if err := os.Rename(stagedPath, localPath); err != nil {
			_ = RollbackFromBackup(u.Cfg.GameDir, backupDir)
			return false, "", u.Cfg.Entrypoint, err
		}
	}
	_ = os.RemoveAll(stagingDir)
	return true, backupDir, fm.Entrypoint, nil
}

// RollbackFromBackup restores all backed-up files into gameDir.
func RollbackFromBackup(gameDir string, backupDir string) error {
	if backupDir == "" {
		return nil
	}
	return filepath.Walk(backupDir, func(path string, info os.FileInfo, err error) error {
		if err != nil || info.IsDir() {
			return nil
		}
		rel, err := filepath.Rel(backupDir, path)
		if err != nil || !IsSafeRelativePath(filepath.ToSlash(rel)) {
			return nil
		}
		dst := filepath.Join(gameDir, rel)
		_ = os.MkdirAll(filepath.Dir(dst), 0o755)
		_ = os.Remove(dst)
		return os.Rename(path, dst)
	})
}
