# Project.Keynes Desktop Launcher (Phase 2)

Zero-dependency Go launcher that verifies Ed25519-signed `updates.json` and `manifest.json`, performs file-level SHA-256 delta updates (downloading only changed `dots_ext` DLLs / `.pck` / `.exe`), and automatically rolls back if a newly updated build crashes within 10 seconds of launch.

## Build (Windows / macOS / Linux)

```bash
cd tools/launcher

# Run unit tests (including refusal cases)
go test -v ./...

# Windows x64
GOOS=windows GOARCH=amd64 go build -ldflags="-s -w" -o ../../Build/ProjectKeynesLauncher.exe .

# macOS arm64 / x64
GOOS=darwin GOARCH=arm64 go build -ldflags="-s -w" -o ../../Build/ProjectKeynesLauncher-macos-arm64 .

# Linux x64
GOOS=linux GOARCH=amd64 go build -ldflags="-s -w" -o ../../Build/ProjectKeynesLauncher-linux-x64 .
```

Place `launcher_config.json` next to the launcher binary:

```json
{
  "update_base_url": "https://cdn.example.com",
  "channel": "production",
  "ed25519_public_key_hex": "<64-hex-public-key>",
  "game_dir": ".",
  "entrypoint": "ProjectKeynes.exe",
  "local_version_code": 500,
  "check_timeout_sec": 5
}
```
