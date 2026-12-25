package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"time"
)

func loadConfig(path string) LauncherConfig {
	cfg := LauncherConfig{
		Channel:         "production",
		GameDir:         ".",
		Entrypoint:      "ProjectKeynes.exe",
		CheckTimeoutSec: 5,
	}
	raw, err := os.ReadFile(path)
	if err == nil {
		_ = json.Unmarshal(raw, &cfg)
	}
	if cfg.CheckTimeoutSec <= 0 {
		cfg.CheckTimeoutSec = 5
	}
	return cfg
}

func saveConfig(path string, cfg LauncherConfig) {
	if raw, err := json.MarshalIndent(cfg, "", "  "); err == nil {
		_ = os.WriteFile(path, raw, 0o644)
	}
}

func main() {
	exePath, err := os.Executable()
	if err != nil {
		fmt.Fprintf(os.Stderr, "[launcher] cannot resolve executable path: %v\n", err)
		os.Exit(1)
	}
	baseDir := filepath.Dir(exePath)
	cfgPath := filepath.Join(baseDir, "launcher_config.json")
	cfg := loadConfig(cfgPath)
	if !filepath.IsAbs(cfg.GameDir) {
		cfg.GameDir = filepath.Join(baseDir, cfg.GameDir)
	}

	updater := &Updater{
		Cfg:    cfg,
		Client: &http.Client{Timeout: time.Duration(cfg.CheckTimeoutSec) * time.Second},
	}

	updated, backupDir, entry, syncErr := updater.SyncNativeDelta()
	if syncErr != nil {
		fmt.Fprintf(os.Stderr, "[launcher] update skipped (offline or verification refused): %v\n", syncErr)
	}

	targetExe := filepath.Join(cfg.GameDir, filepath.FromSlash(entry))
	cmd := exec.Command(targetExe, os.Args[1:]...)
	cmd.Dir = cfg.GameDir
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr

	start := time.Now()
	if err := cmd.Start(); err != nil {
		fmt.Fprintf(os.Stderr, "[launcher] failed to launch %s: %v\n", targetExe, err)
		if updated && backupDir != "" {
			_ = RollbackFromBackup(cfg.GameDir, backupDir)
		}
		os.Exit(2)
	}

	if !updated {
		return
	}

	// Watch newly updated binary for 10s; auto-rollback if it immediately crashes.
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()

	select {
	case waitErr := <-done:
		if waitErr != nil && time.Since(start) < 10*time.Second {
			fmt.Fprintf(os.Stderr, "[launcher] newly updated build crashed in %v; rolling back\n", time.Since(start))
			_ = RollbackFromBackup(cfg.GameDir, backupDir)
			os.Exit(3)
		}
	case <-time.After(10 * time.Second):
		// Game survived startup window: clean up backup and persist config.
		_ = os.RemoveAll(backupDir)
		cfg.Entrypoint = entry
		saveConfig(cfgPath, cfg)
	}
}
