package com.projectkeynes.updater

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.UsedByGodot
import java.io.File

/**
 * Minimal Godot 4.6 v2 Android plugin for in-app APK updates (direct/beta channel).
 * Only permits installing APKs located inside app-private filesDir/ota_apk/.
 */
class PkAndroidUpdaterPlugin(godot: Godot) : GodotPlugin(godot) {

    override fun getPluginName(): String = "PkAndroidUpdater"

    @UsedByGodot
    fun getInstalledVersionCode(): Long {
        val ctx = activity ?: return 0L
        val info = ctx.packageManager.getPackageInfo(ctx.packageName, 0)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }
    }

    @UsedByGodot
    fun canRequestPackageInstalls(): Boolean {
        val ctx = activity ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            ctx.packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    }

    @UsedByGodot
    fun openInstallPermissionSettings(): Boolean {
        val ctx = activity ?: return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        val intent = Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:${ctx.packageName}")
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        ctx.startActivity(intent)
        return true
    }

    @UsedByGodot
    fun installApk(localPath: String): Boolean {
        val ctx = activity ?: return false
        if (localPath.isBlank() || !localPath.endsWith(".apk")) return false

        val allowedDir = File(ctx.filesDir, "ota_apk").canonicalFile
        val apkFile = File(localPath).canonicalFile
        // Strict containment check: refuse path traversal outside app-private ota_apk/.
        if (!apkFile.path.startsWith(allowedDir.path + File.separator)) return false
        if (!apkFile.isFile) return false

        val authority = "${ctx.packageName}.pk_ota_fileprovider"
        val contentUri = FileProvider.getUriForFile(ctx, authority, apkFile)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(contentUri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        ctx.startActivity(intent)
        return true
    }
}
