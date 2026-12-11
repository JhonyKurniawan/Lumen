package com.lumen.lumen_app

import android.Manifest
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.drawable.Icon
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.Settings
import android.util.Rational
import android.view.WindowManager
import androidx.core.view.WindowCompat
import kotlin.math.roundToInt
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private lateinit var secureStore: KeystoreSecureStore
    private var pipAutoEnterEnabled = false
    private var pipIsPlaying = true
    private var pipAspectW = 16
    private var pipAspectH = 9
    private var pipReceiverRegistered = false
    private val pipActionReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == ACTION_PIP_TOGGLE_PLAY) {
                channel?.invokeMethod("onPipTogglePlay", null)
            }
        }
    }
    private var pendingNotifResult: MethodChannel.Result? = null
    private var pendingLoginResult: MethodChannel.Result? = null
    private var pendingQrResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        @Suppress("DEPRECATION")
        window.statusBarColor = Color.TRANSPARENT
        @Suppress("DEPRECATION")
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        secureStore = KeystoreSecureStore(applicationContext)

        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME).also { ch ->
            ch.setMethodCallHandler(::handleMethodCall)
            activeChannel = ch
        }
        if (!pipReceiverRegistered) {
            val filter = IntentFilter(ACTION_PIP_TOGGLE_PLAY)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(pipActionReceiver, filter, RECEIVER_NOT_EXPORTED)
            } else {
                @Suppress("DEPRECATION")
                registerReceiver(pipActionReceiver, filter)
            }
            pipReceiverRegistered = true
        }
    }

    override fun onDestroy() {
        if (pipReceiverRegistered) {
            try {
                unregisterReceiver(pipActionReceiver)
            } catch (_: Exception) {}
            pipReceiverRegistered = false
        }
        if (activeChannel === channel) activeChannel = null
        super.onDestroy()
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getStoragePaths" -> {
                val appDir = filesDir.absolutePath
                val moviesBase = getExternalFilesDir(Environment.DIRECTORY_MOVIES) ?: filesDir
                val dlDir = File(moviesBase, "Lumen").apply { mkdirs() }.absolutePath
                result.success(mapOf("appDir" to appDir, "downloadDir" to dlDir))
            }
            "setPipAutoEnter" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                pipAutoEnterEnabled = enabled
                call.argument<Boolean>("isPlaying")?.let { pipIsPlaying = it }
                val aw = call.argument<Int>("aspectWidth") ?: 0
                val ah = call.argument<Int>("aspectHeight") ?: 0
                if (aw > 0 && ah > 0) {
                    pipAspectW = aw
                    pipAspectH = ah
                }
                applyPipParams(enabled)
                result.success(true)
            }
            "enterPip" -> {
                val aw = call.argument<Int>("aspectWidth") ?: 0
                val ah = call.argument<Int>("aspectHeight") ?: 0
                if (aw > 0 && ah > 0) {
                    pipAspectW = aw
                    pipAspectH = ah
                }
                result.success(enterPipIfSupported())
            }
            "requestNotificationPermission" -> {
                requestNotificationPermission(result)
            }
            "updateDownloadService" -> {
                val activeCount = call.argument<Int>("activeCount") ?: 0
                val title = call.argument<String>("title") ?: ""
                val progress = call.argument<Int>("progress") ?: -1
                updateDownloadService(activeCount, title, progress)
                result.success(true)
            }
            "showEpisodeNotification" -> {
                val id = call.argument<Int>("id") ?: 7001
                val title = call.argument<String>("title") ?: "Lumen"
                val body = call.argument<String>("body") ?: ""
                EpisodeNotifications.show(applicationContext, id, title, body)
                result.success(true)
            }
            "setScheduleJob" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                val minutes = (call.argument<Int>("intervalMinutes") ?: 30).toLong()
                EpisodeNotifications.schedulePeriodicCheck(applicationContext, enabled, minutes)
                result.success(true)
            }
            "openLoginWebView" -> {
                val url = call.argument<String>("url")
                if (url.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "url login wajib diisi", null)
                } else {
                    pendingLoginResult?.success(null)
                    pendingLoginResult = result
                    val intent = Intent(this, LoginWebViewActivity::class.java).apply {
                        putExtra(LoginWebViewActivity.EXTRA_URL, url)
                        putExtra(
                            LoginWebViewActivity.EXTRA_TITLE,
                            call.argument<String>("title") ?: "Login website",
                        )
                        putExtra(
                            LoginWebViewActivity.EXTRA_SUCCESS_URL,
                            call.argument<String>("successUrlContains"),
                        )
                        putExtra(
                            LoginWebViewActivity.EXTRA_COOKIE_NAME,
                            call.argument<String>("sessionCookieName"),
                        )
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, REQ_LOGIN_WEBVIEW)
                }
            }
            "secureWrite" -> {
                val key = call.argument<String>("key")
                val value = call.argument<String>("value")
                if (key == null || value == null) {
                    result.error("INVALID_ARGS", "key dan value wajib diisi", null)
                } else {
                    try {
                        secureStore.write(key, value)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("KEYSTORE_WRITE", e.message, null)
                    }
                }
            }
            "secureRead" -> {
                val key = call.argument<String>("key")
                if (key == null) {
                    result.error("INVALID_ARGS", "key wajib diisi", null)
                } else {
                    try {
                        result.success(secureStore.read(key))
                    } catch (e: Exception) {
                        result.error("KEYSTORE_READ", e.message, null)
                    }
                }
            }
            "secureDelete" -> {
                val key = call.argument<String>("key")
                if (key == null) {
                    result.error("INVALID_ARGS", "key wajib diisi", null)
                } else {
                    secureStore.delete(key)
                    result.success(true)
                }
            }
            "getAppBuildInfo" -> {
                AppUpdater.readBuildInfoAsync(this) { info ->
                    result.success(info)
                }
            }
            "installApk" -> {
                val filePath = call.argument<String>("filePath")
                if (filePath.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "filePath wajib diisi", null)
                } else {
                    try {
                        result.success(AppUpdater.installApk(this, filePath))
                    } catch (e: Exception) {
                        result.error("INSTALL_APK", e.message ?: "Gagal membuka installer APK", null)
                    }
                }
            }
            "getDeviceName" -> {
                result.success(QrScanActivity.readDeviceName(applicationContext))
            }
            "scanPairingQr" -> {
                pendingQrResult?.success(mapOf("status" to "cancelled"))
                pendingQrResult = result
                val intent = Intent(this, QrScanActivity::class.java)
                @Suppress("DEPRECATION")
                startActivityForResult(intent, REQ_QR_SCAN)
            }
            "initWebViewFetcher" -> {
                val (port, token) = AndroidWebViewFetcher.ensureStarted(applicationContext)
                result.success(mapOf("port" to port, "token" to token))
            }
            "setWebViewProxy" -> {
                val proxyUrl = call.argument<String>("proxyUrl")
                AndroidWebViewFetcher.applyDohProxy(proxyUrl)
                result.success(true)
            }
            "setOrientationMode" -> {
                val mode = call.argument<String>("mode") ?: "unspecified"
                requestedOrientation = when (mode) {
                    "landscape" -> ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
                    "sensorLandscape" -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                    "sensorPortrait" -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT
                    "sensor" -> ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR
                    else -> ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                }
                result.success(true)
            }
            "getSystemVolume" -> {
                val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                val cur = am.getStreamVolume(AudioManager.STREAM_MUSIC).coerceIn(0, max)
                result.success(cur.toDouble() / max.toDouble())
            }
            "setSystemVolume" -> {
                val level = (call.argument<Double>("level") ?: 0.5).coerceIn(0.0, 1.0)
                val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                val target = (level * max).roundToInt().coerceIn(0, max)
                am.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
                result.success(true)
            }
            "getSystemBrightness" -> {
                val winBright = window.attributes.screenBrightness
                if (winBright >= 0f) {
                    result.success(winBright.toDouble().coerceIn(0.01, 1.0))
                } else {
                    result.success(readSystemBrightnessFraction())
                }
            }
            "setWindowBrightness" -> {
                val level = (call.argument<Double>("level") ?: 0.5).toFloat().coerceIn(0.01f, 1.0f)
                val lp = window.attributes
                lp.screenBrightness = level
                window.attributes = lp
                result.success(true)
            }
            "restoreWindowBrightness" -> {
                val lp = window.attributes
                lp.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                window.attributes = lp
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (pipAutoEnterEnabled && !isInPictureInPictureMode) {
            enterPipIfSupported()
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        channel?.invokeMethod("onPipChanged", isInPictureInPictureMode)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_LOGIN_WEBVIEW) {
            val cb = pendingLoginResult
            pendingLoginResult = null
            if (resultCode == RESULT_OK && data != null) {
                val cookies = data.getStringExtra(LoginWebViewActivity.RESULT_COOKIES) ?: ""
                val domainUrl = data.getStringExtra(LoginWebViewActivity.RESULT_DOMAIN_URL) ?: ""
                val userAgent = data.getStringExtra(LoginWebViewActivity.RESULT_USER_AGENT) ?: ""
                val verified = data.getBooleanExtra(LoginWebViewActivity.RESULT_VERIFIED, false)
                cb?.success(
                    mapOf(
                        "cookies" to cookies,
                        "domainUrl" to domainUrl,
                        "userAgent" to userAgent,
                        "verified" to if (verified) "true" else "false",
                    ),
                )
            } else {
                cb?.success(null)
            }
        } else if (requestCode == REQ_QR_SCAN) {
            val cb = pendingQrResult
            pendingQrResult = null
            val deviceName = data?.getStringExtra(QrScanActivity.RESULT_DEVICE_NAME)
                ?: QrScanActivity.readDeviceName(applicationContext)
            when (resultCode) {
                RESULT_OK -> {
                    val qrJson = data?.getStringExtra(QrScanActivity.RESULT_QR_JSON) ?: ""
                    cb?.success(
                        mapOf(
                            "status" to "scanned",
                            "qrJson" to qrJson,
                            "deviceName" to deviceName,
                        ),
                    )
                }
                QrScanActivity.RESULT_MANUAL -> {
                    cb?.success(
                        mapOf(
                            "status" to "manual",
                            "deviceName" to deviceName,
                        ),
                    )
                }
                else -> cb?.success(mapOf("status" to "cancelled"))
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_POST_NOTIFICATIONS) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingNotifResult?.success(granted)
            pendingNotifResult = null
        }
    }

    private fun readSystemBrightnessFraction(): Double {
        return try {
            val raw = Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128)
            val maxId = resources.getIdentifier("config_screenBrightnessSettingMaximum", "integer", "android")
            val maxVal = if (maxId != 0) resources.getInteger(maxId).coerceAtLeast(255) else 255
            val effectiveMax = if (raw > maxVal) {
                when {
                    raw <= 1023 -> 1023
                    raw <= 2047 -> 2047
                    raw <= 4095 -> 4095
                    else -> raw
                }
            } else {
                maxVal
            }
            (raw.toDouble() / effectiveMax.toDouble()).coerceIn(0.01, 1.0)
        } catch (_: Exception) {
            0.5
        }
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        val already = checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        if (already) {
            result.success(true)
            return
        }
        pendingNotifResult?.success(false)
        pendingNotifResult = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_POST_NOTIFICATIONS)
    }

    private fun safePipRatio(): Rational {
        val w = pipAspectW.coerceAtLeast(1)
        val h = pipAspectH.coerceAtLeast(1)
        val ratio = w.toDouble() / h.toDouble()
        // Android requires PictureInPicture aspect ratio to be within [0.4184, 2.39].
        return when {
            ratio < 0.45 -> Rational(9, 20)
            ratio > 2.35 -> Rational(21, 9)
            else -> Rational(w, h)
        }
    }

    private fun buildPipParams(autoEnter: Boolean): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val toggleIntent = Intent(ACTION_PIP_TOGGLE_PLAY).setPackage(packageName)
        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val pending = PendingIntent.getBroadcast(this, 6101, toggleIntent, piFlags)
        val iconRes = if (pipIsPlaying) {
            android.R.drawable.ic_media_pause
        } else {
            android.R.drawable.ic_media_play
        }
        val label = if (pipIsPlaying) "Jeda" else "Putar"
        val action = RemoteAction(Icon.createWithResource(this, iconRes), label, label, pending)

        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(safePipRatio())
            .setActions(listOf(action))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(autoEnter)
            builder.setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    private fun applyPipParams(autoEnter: Boolean) {
        if (isFinishing || isDestroyed) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        if (!packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) return
        val params = buildPipParams(autoEnter) ?: return
        try {
            setPictureInPictureParams(params)
        } catch (_: Exception) {
            // Ignored when activity is transitioning or finishing.
        }
    }

    private fun enterPipIfSupported(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        if (!packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) return false
        val params = buildPipParams(pipAutoEnterEnabled) ?: return false
        return try {
            enterPictureInPictureMode(params)
        } catch (_: Exception) {
            false
        }
    }

    private fun updateDownloadService(activeCount: Int, title: String, progress: Int) {
        val intent = Intent(applicationContext, DownloadForegroundService::class.java)
        if (activeCount <= 0) {
            intent.action = DownloadForegroundService.ACTION_STOP
            applicationContext.stopService(intent)
            return
        }
        intent.action = DownloadForegroundService.ACTION_UPDATE
        intent.putExtra(DownloadForegroundService.EXTRA_ACTIVE_COUNT, activeCount)
        intent.putExtra(DownloadForegroundService.EXTRA_TITLE, title)
        intent.putExtra(DownloadForegroundService.EXTRA_PROGRESS, progress)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            applicationContext.startForegroundService(intent)
        } else {
            applicationContext.startService(intent)
        }
    }

    companion object {
        private const val CHANNEL_NAME = "com.lumen.lumen_app/platform"
        private const val ACTION_PIP_TOGGLE_PLAY = "com.lumen.lumen_app.PIP_TOGGLE_PLAY"
        private const val REQ_POST_NOTIFICATIONS = 5102
        private const val REQ_LOGIN_WEBVIEW = 5103
        private const val REQ_QR_SCAN = 5104
        @Volatile
        private var activeChannel: MethodChannel? = null

        fun notifyScheduleTick() {
            activeChannel?.invokeMethod("onScheduleJobTick", null)
        }
    }
}
