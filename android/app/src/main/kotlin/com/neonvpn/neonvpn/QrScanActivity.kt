package com.neonvpn.neonvpn

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.hardware.Camera
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Gravity
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.TextView

/**
 * Full-screen QR scanner (v2.2.0 "Add servers" → Scan QR code). Uses the platform camera with a
 * preview callback and decodes frames with [QrUtils]; returns the QR text in the result intent.
 */
class QrScanActivity : Activity(), SurfaceHolder.Callback, Camera.PreviewCallback {
    private val reqCamera = 0x51
    private var camera: Camera? = null
    private var surface: SurfaceView? = null
    private var frameW = 0
    private var frameH = 0
    private var busy = false
    private var done = false
    private var lastTry = 0L
    private val main = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), reqCamera)
        } else {
            showUi()
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (requestCode == reqCamera) {
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                showUi()
            } else {
                finishWith(RESULT_CANCELED, Intent().putExtra("denied", true))
            }
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private fun finishWith(code: Int, data: Intent) {
        if (done) return
        done = true
        setResult(code, data)
        finish()
    }

    private fun showUi() {
        val root = FrameLayout(this)
        root.setBackgroundColor(Color.BLACK)
        val sv = SurfaceView(this)
        root.addView(sv, FrameLayout.LayoutParams(-1, -1))
        root.addView(FrameOverlay(this), FrameLayout.LayoutParams(-1, -1))
        val hint = TextView(this)
        hint.text = "کد QR را داخل کادر قرار دهید\nPut the QR code inside the frame"
        hint.setTextColor(Color.WHITE)
        hint.textSize = 15f
        hint.gravity = Gravity.CENTER
        hint.setShadowLayer(4f, 0f, 1f, Color.BLACK)
        root.addView(
            hint,
            FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM).apply {
                bottomMargin = (72 * resources.displayMetrics.density).toInt()
            },
        )
        setContentView(root)
        surface = sv
        sv.holder.addCallback(this)
    }

    override fun surfaceCreated(holder: SurfaceHolder) = openCamera()

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {}

    override fun surfaceDestroyed(holder: SurfaceHolder) = release()

    private fun openCamera() {
        try {
            val c = pickCamera() ?: throw RuntimeException("no camera")
            val p = c.parameters
            val size = p.supportedPreviewSizes
                ?.filter { it.width >= 640 && it.width * it.height <= 1920 * 1080 }
                ?.minByOrNull { Math.abs(it.width.toLong() * it.height - 1280L * 720L) }
            if (size != null) {
                frameW = size.width
                frameH = size.height
                p.setPreviewSize(frameW, frameH)
            }
            val focus = p.supportedFocusModes
            if (focus != null) {
                if (focus.contains(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE)) {
                    p.focusMode = Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE
                } else if (focus.contains(Camera.Parameters.FOCUS_MODE_AUTO)) {
                    p.focusMode = Camera.Parameters.FOCUS_MODE_AUTO
                }
            }
            c.parameters = p
            c.setPreviewDisplay(surface?.holder)
            c.setDisplayOrientation(90)
            c.startPreview()
            c.setPreviewCallback(this)
            camera = c
        } catch (e: Exception) {
            finishWith(RESULT_CANCELED, Intent().putExtra("error", e.message ?: "camera"))
        }
    }

    private fun pickCamera(): Camera? {
        val n = Camera.getNumberOfCameras()
        val info = Camera.CameraInfo()
        for (i in 0 until n) {
            Camera.getCameraInfo(i, info)
            if (info.facing == Camera.CameraInfo.CAMERA_FACING_BACK) return Camera.open(i)
        }
        return if (n > 0) Camera.open(0) else null
    }

    private fun release() {
        val c = camera
        camera = null
        if (c != null) {
            try {
                c.setPreviewCallback(null)
                c.stopPreview()
            } catch (_: Exception) {
            }
            try {
                c.release()
            } catch (_: Exception) {
            }
        }
    }

    override fun onPreviewFrame(data: ByteArray?, cam: Camera?) {
        if (data == null || done || busy) return
        val now = SystemClock.elapsedRealtime()
        if (now - lastTry < 160) return
        lastTry = now
        if (frameW <= 0 || frameH <= 0) return
        busy = true
        val w = frameW
        val h = frameH
        val copy = data.copyOf()
        Thread({
            val text = try {
                QrUtils.decodeFrame(copy, w, h)
            } catch (_: Exception) {
                null
            }
            main.post {
                busy = false
                if (text != null && !done) finishWith(RESULT_OK, Intent().putExtra("text", text))
            }
        }, "neon-qr-scan").start()
    }

    override fun onDestroy() {
        release()
        super.onDestroy()
    }
}

/** Dimmed backdrop with a clear square window where the QR code goes. */
private class FrameOverlay(context: Context) : View(context) {
    private val dim = Paint().apply { color = Color.argb(150, 0, 0, 0) }
    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        style = Paint.Style.STROKE
        strokeWidth = 4f * resources.displayMetrics.density
    }
    private val window = Paint().apply { color = Color.TRANSPARENT }

    override fun onDraw(canvas: Canvas) {
        val w = width.toFloat()
        val h = height.toFloat()
        val side = Math.min(w, h) * 0.72f
        val l = (w - side) / 2f
        val t = (h - side) / 2f
        val r = l + side
        val b = t + side
        canvas.drawRect(0f, 0f, w, t, dim)
        canvas.drawRect(0f, b, w, h, dim)
        canvas.drawRect(0f, t, l, b, dim)
        canvas.drawRect(r, t, w, b, dim)
        canvas.drawRoundRect(RectF(l, t, r, b), 28f, 28f, line)
        canvas.drawRect(l + 4f, t + 4f, r - 4f, b - 4f, window)
    }
}
