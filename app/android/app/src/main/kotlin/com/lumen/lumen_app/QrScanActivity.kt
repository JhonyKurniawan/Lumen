package com.lumen.lumen_app

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RectF
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Size
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.LuminanceSource
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.common.GlobalHistogramBinarizer
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import java.util.EnumMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class QrScanActivity : ComponentActivity() {
    private lateinit var previewView: PreviewView
    private lateinit var hintText: TextView
    private lateinit var torchButton: TextView
    private lateinit var retryPermissionButton: TextView
    private lateinit var analyzerExecutor: ExecutorService

    private var camera: Camera? = null
    private var torchEnabled = false
    private val delivered = AtomicBoolean(false)

    private val qrReader = QRCodeReader()
    private val decodeHints: Map<DecodeHintType, Any> = EnumMap<DecodeHintType, Any>(
        DecodeHintType::class.java,
    ).apply {
        put(DecodeHintType.TRY_HARDER, true)
        put(DecodeHintType.POSSIBLE_FORMATS, listOf(BarcodeFormat.QR_CODE))
        put(DecodeHintType.CHARACTER_SET, "UTF-8")
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        analyzerExecutor = Executors.newSingleThreadExecutor()
        setContentView(buildContentView())

        if (hasCameraPermission()) {
            startCamera()
        } else {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), REQ_CAMERA_PERMISSION)
        }
    }

    override fun onDestroy() {
        analyzerExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun hasCameraPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED

    @Suppress("OVERRIDE_DEPRECATION")
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<String>,
        grantResults: IntArray,
    ) {
        @Suppress("DEPRECATION")
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_CAMERA_PERMISSION) {
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                retryPermissionButton.visibility = View.GONE
                hintText.text = DEFAULT_HINT
                startCamera()
            } else {
                hintText.text =
                    "Izin kamera diperlukan untuk memindai QR. Izinkan kamera atau pilih masukkan manual."
                retryPermissionButton.visibility = View.VISIBLE
            }
        }
    }

    private fun startCamera() {
        val providerFuture = ProcessCameraProvider.getInstance(this)
        providerFuture.addListener(
            {
                try {
                    val provider = providerFuture.get()
                    val preview = Preview.Builder().build().also {
                        it.surfaceProvider = previewView.surfaceProvider
                    }
                    val resSelector = ResolutionSelector.Builder()
                        .setResolutionStrategy(
                            ResolutionStrategy(
                                Size(1280, 720),
                                ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER,
                            ),
                        )
                        .build()
                    val analysis = ImageAnalysis.Builder()
                        .setResolutionSelector(resSelector)
                        .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                        .build()
                        .also { ia ->
                            ia.setAnalyzer(analyzerExecutor) { proxy ->
                                analyzeFrame(proxy)
                            }
                        }
                    provider.unbindAll()
                    val bound = provider.bindToLifecycle(
                        this,
                        CameraSelector.DEFAULT_BACK_CAMERA,
                        preview,
                        analysis,
                    )
                    camera = bound
                    torchButton.visibility =
                        if (bound.cameraInfo.hasFlashUnit()) View.VISIBLE else View.GONE
                } catch (_: Exception) {
                    hintText.text = "Kamera tidak tersedia. Gunakan tombol masukkan manual di bawah."
                }
            },
            ContextCompat.getMainExecutor(this),
        )
    }

    private fun analyzeFrame(image: ImageProxy) {
        try {
            if (delivered.get()) return
            val yPlane = image.planes.firstOrNull() ?: return
            val width = image.width
            val height = image.height
            val yBytes = extractTightYPlane(yPlane.buffer, width, height, yPlane.rowStride)
            val source = PlanarYUVLuminanceSource(yBytes, width, height, 0, 0, width, height, false)
            val decoded = decodeQr(source) ?: return
            val trimmed = decoded.trim()
            if (isLumenPairingQr(trimmed)) {
                if (delivered.compareAndSet(false, true)) {
                    runOnUiThread {
                        val out = Intent().apply {
                            putExtra(RESULT_QR_JSON, trimmed)
                            putExtra(RESULT_DEVICE_NAME, readDeviceName(applicationContext))
                        }
                        setResult(RESULT_OK, out)
                        finish()
                    }
                }
            } else {
                runOnUiThread {
                    if (!delivered.get()) {
                        hintText.text = "QR ini bukan kode pairing Lumen. Arahkan ke QR di PC Hub."
                    }
                }
            }
        } finally {
            image.close()
        }
    }

    private fun decodeQr(source: LuminanceSource): String? {
        val candidates = arrayOf(
            BinaryBitmap(HybridBinarizer(source)),
            BinaryBitmap(GlobalHistogramBinarizer(source)),
            BinaryBitmap(HybridBinarizer(source.invert())),
        )
        for (bitmap in candidates) {
            try {
                val res = qrReader.decode(bitmap, decodeHints)
                if (!res.text.isNullOrBlank()) return res.text
            } catch (_: Exception) {
                // Keep scanning next frame.
            } finally {
                qrReader.reset()
            }
        }
        return null
    }

    private fun extractTightYPlane(
        buffer: java.nio.ByteBuffer,
        width: Int,
        height: Int,
        rowStride: Int,
    ): ByteArray {
        val dup = buffer.duplicate()
        dup.rewind()
        val out = ByteArray(width * height)
        if (rowStride == width && dup.remaining() >= out.size) {
            dup.get(out)
            return out
        }
        val rowBuf = ByteArray(rowStride)
        for (row in 0 until height) {
            val remaining = dup.remaining()
            if (remaining <= 0) break
            val toRead = if (row == height - 1) minOf(width, remaining) else minOf(rowStride, remaining)
            dup.get(rowBuf, 0, toRead)
            System.arraycopy(rowBuf, 0, out, row * width, minOf(width, toRead))
        }
        return out
    }

    private fun isLumenPairingQr(text: String): Boolean =
        text.startsWith("{") &&
            text.contains("pairing_code") &&
            text.contains("cert_sha256") &&
            text.contains("host")

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()

    private fun buildContentView(): View {
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
        }

        previewView = PreviewView(this).apply {
            scaleType = PreviewView.ScaleType.FILL_CENTER
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
        }
        root.addView(previewView)
        root.addView(ScanFrameOverlay(this))

        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16), dp(46), dp(16), dp(14))
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP,
            )
        }

        val cancelBtn = makePillButton("Batal") {
            setResult(RESULT_CANCELED)
            finish()
        }
        val titleView = TextView(this).apply {
            text = "Pindai QR PC Hub"
            textSize = 17f
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        torchButton = makePillButton("Senter") {
            torchEnabled = !torchEnabled
            camera?.cameraControl?.enableTorch(torchEnabled)
            torchButton.text = if (torchEnabled) "Senter aktif" else "Senter"
        }.apply {
            visibility = View.GONE
        }

        topBar.addView(cancelBtn)
        topBar.addView(titleView)
        topBar.addView(torchButton)
        root.addView(topBar)

        val bottomBox = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(24), dp(16), dp(24), dp(40))
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM,
            )
        }

        hintText = TextView(this).apply {
            text = DEFAULT_HINT
            textSize = 14f
            setTextColor(Color.parseColor("#E6EEF8"))
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, dp(14))
        }
        retryPermissionButton = makePillButton("Izinkan kamera") {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), REQ_CAMERA_PERMISSION)
        }.apply {
            visibility = View.GONE
        }
        val manualBtn = TextView(this).apply {
            text = "Atau masukkan kode manual"
            textSize = 13f
            setTextColor(Color.parseColor("#B6C7DF"))
            setPadding(dp(16), dp(12), dp(16), dp(10))
            setOnClickListener {
                val out = Intent().apply {
                    putExtra(RESULT_DEVICE_NAME, readDeviceName(applicationContext))
                }
                setResult(RESULT_MANUAL, out)
                finish()
            }
        }

        bottomBox.addView(hintText)
        bottomBox.addView(retryPermissionButton)
        bottomBox.addView(manualBtn)
        root.addView(bottomBox)
        return root
    }

    private fun makePillButton(
        label: String,
        onClick: () -> Unit,
    ): TextView = TextView(this).apply {
        text = label
        textSize = 13f
        setTextColor(Color.WHITE)
        setPadding(dp(14), dp(8), dp(14), dp(8))
        background = GradientDrawable().apply {
            setColor(Color.parseColor("#8C141A24"))
            cornerRadius = dp(999).toFloat()
            setStroke(dp(1), Color.parseColor("#55FFFFFF"))
        }
        setOnClickListener { onClick() }
    }

    private class ScanFrameOverlay(context: Context) : View(context) {
        private val scrimPaint = Paint().apply {
            color = Color.parseColor("#990A0F18")
            style = Paint.Style.FILL
        }
        private val clearPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            xfermode = PorterDuffXfermode(PorterDuff.Mode.CLEAR)
        }
        private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#9DBEFF")
            style = Paint.Style.STROKE
            strokeWidth = 3f * context.resources.displayMetrics.density
        }

        init {
            setLayerType(LAYER_TYPE_SOFTWARE, null)
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val w = width.toFloat()
            val h = height.toFloat()
            val box = minOf(w, h) * 0.68f
            val left = (w - box) / 2f
            val top = (h - box) / 2f - box * 0.06f
            val rect = RectF(left, top, left + box, top + box)
            val radius = 20f * resources.displayMetrics.density

            canvas.drawRect(0f, 0f, w, h, scrimPaint)
            canvas.drawRoundRect(rect, radius, radius, clearPaint)
            canvas.drawRoundRect(rect, radius, radius, borderPaint)
        }
    }

    companion object {
        private const val REQ_CAMERA_PERMISSION = 6101
        private const val DEFAULT_HINT =
            "Arahkan kamera ke kode QR di Lumen PC (Setting -> PC Hub & sinkron)"
        const val RESULT_MANUAL = RESULT_FIRST_USER + 1
        const val RESULT_QR_JSON = "qr_json"
        const val RESULT_DEVICE_NAME = "device_name"

        fun readDeviceName(context: Context): String {
            val custom = try {
                Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME)
            } catch (_: Exception) {
                null
            }?.trim()
            if (!custom.isNullOrEmpty()) return custom
            val mfg = Build.MANUFACTURER?.trim().orEmpty()
            val model = Build.MODEL?.trim().orEmpty()
            if (model.isEmpty()) return "HP Android"
            return if (mfg.isNotEmpty() && !model.startsWith(mfg, ignoreCase = true)) {
                "${mfg.replaceFirstChar { it.uppercase() }} $model"
            } else {
                model
            }
        }
    }
}
