package com.lumen.lumen_app

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import java.io.FileInputStream
import java.security.MessageDigest

object AppUpdater {
    @Volatile
    private var cachedApkSha256: String? = null

    fun readBuildInfoAsync(activity: Activity, onDone: (Map<String, Any>) -> Unit) {
        val appContext = activity.applicationContext
        val pkgName = appContext.packageName
        val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            appContext.packageManager.getPackageInfo(
                pkgName,
                PackageManager.PackageInfoFlags.of(0),
            )
        } else {
            @Suppress("DEPRECATION")
            appContext.packageManager.getPackageInfo(pkgName, 0)
        }
        val versionName = pkgInfo.versionName ?: "0.1.0"
        val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            pkgInfo.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            pkgInfo.versionCode.toLong()
        }
        val abi = Build.SUPPORTED_ABIS.firstOrNull {
            it == "arm64-v8a" || it == "x86_64" || it == "armeabi-v7a"
        } ?: "arm64-v8a"
        val sourceApk = appContext.applicationInfo.sourceDir

        val cached = cachedApkSha256
        if (cached != null) {
            onDone(buildMap(versionName, versionCode, abi, cached))
            return
        }

        Thread {
            val sha = computeFileSha256(File(sourceApk))
            if (sha.isNotEmpty()) {
                cachedApkSha256 = sha
            }
            activity.runOnUiThread {
                onDone(buildMap(versionName, versionCode, abi, sha))
            }
        }.start()
    }

    fun installApk(activity: Activity, filePath: String): String {
        val updatesRoot = File(activity.filesDir, "cache/updates").canonicalFile
        val target = File(filePath).canonicalFile
        if (!target.isFile || !target.path.startsWith(updatesRoot.path + File.separator)) {
            throw IllegalArgumentException("Berkas pembaruan APK tidak ditemukan")
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !activity.packageManager.canRequestPackageInstalls()
        ) {
            val settingsIntent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${activity.packageName}"),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(settingsIntent)
            return "permission_required"
        }

        val uri = FileProvider.getUriForFile(
            activity,
            "${activity.applicationContext.packageName}.fileprovider",
            target,
        )
        val installIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        activity.startActivity(installIntent)
        return "started"
    }

    private fun buildMap(
        versionName: String,
        versionCode: Long,
        abi: String,
        apkSha256: String,
    ): Map<String, Any> = mapOf(
        "versionName" to versionName,
        "versionCode" to versionCode.toInt(),
        "abi" to abi,
        "apkSha256" to apkSha256,
    )

    private fun computeFileSha256(file: File): String {
        if (!file.isFile) return ""
        return try {
            val md = MessageDigest.getInstance("SHA-256")
            val buf = ByteArray(65_536)
            FileInputStream(file).use { input ->
                while (true) {
                    val read = input.read(buf)
                    if (read <= 0) break
                    md.update(buf, 0, read)
                }
            }
            md.digest().joinToString("") { "%02x".format(it) }
        } catch (_: Exception) {
            ""
        }
    }
}
