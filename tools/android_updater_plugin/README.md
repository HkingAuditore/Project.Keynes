# PkAndroidUpdaterPlugin (Phase 3)

Godot 4.6 v2 Android plugin for direct-distribution in-app APK installation.

## Build AAR

```bash
cd tools/android_updater_plugin
gradle assembleRelease
```

Copy `build/outputs/aar/android_updater_plugin-release.aar` into your Godot Android export plugin directory and enable `PkAndroidUpdater` in the Android export preset (when shipping to Google Play, disable this plugin and switch to Play In-App Updates).
