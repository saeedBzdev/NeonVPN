package com.neonvpn.neonvpn

import android.graphics.Bitmap
import android.graphics.Matrix
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.LuminanceSource
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.GlobalHistogramBinarizer
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader

/** QR decoding for the "Add servers" feature (ZXing core, pure Java - no native code). */
object QrUtils {
    private val hints: Map<DecodeHintType, Any> = mapOf(
        DecodeHintType.TRY_HARDER to true,
        DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.QR_CODE),
        DecodeHintType.CHARACTER_SET to "UTF-8",
    )

    private fun decode(src: LuminanceSource): String? {
        for (binarizer in listOf(HybridBinarizer(src), GlobalHistogramBinarizer(src))) {
            val reader = QRCodeReader()
            try {
                val r = reader.decode(BinaryBitmap(binarizer), hints)
                if (r.text.isNotBlank()) return r.text
            } catch (_: Exception) {
                // not found in this frame / binarizer - try the next one
            } finally {
                reader.reset()
            }
        }
        return null
    }

    /** A camera preview frame (NV21: the Y plane comes first). Tries portrait and landscape. */
    fun decodeFrame(data: ByteArray, width: Int, height: Int): String? {
        val n = width * height
        if (n <= 0 || data.size < n) return null
        val y = if (data.size == n) data else data.copyOf(n)
        // Preview frames arrive in sensor orientation (90° rotated on phones): try portrait first.
        val rotated = rotate90(y, width, height)
        decode(PlanarYUVLuminanceSource(rotated, height, width, 0, 0, height, width, false))?.let { return it }
        return decode(PlanarYUVLuminanceSource(y, width, height, 0, 0, width, height, false))
    }

    /** QR text of an arbitrary image (gallery picture). Tries all four orientations. */
    fun decodeBitmap(bitmap: Bitmap): String? {
        var bmp = bitmap
        val max = maxOf(bmp.width, bmp.height)
        if (max > 1600) {
            val scale = 1600f / max
            val m = Matrix()
            m.postScale(scale, scale)
            bmp = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
        }
        try {
            for (quarter in 0 until 4) {
                val w = bmp.width
                val h = bmp.height
                val pixels = IntArray(w * h)
                bmp.getPixels(pixels, 0, w, 0, 0, w, h)
                decode(RGBLuminanceSource(w, h, pixels))?.let { return it }
                if (quarter == 3) break
                val m = Matrix()
                m.postRotate(90f)
                bmp = Bitmap.createBitmap(bmp, 0, 0, w, h, m, true)
            }
        } finally {
            if (bmp != bitmap && !bmp.isRecycled) bmp.recycle()
        }
        return null
    }

    /** Rotates a w×h byte plane 90° clockwise (result is h wide, w high). */
    private fun rotate90(src: ByteArray, w: Int, h: Int): ByteArray {
        val out = ByteArray(w * h)
        for (x in 0 until w) {
            val base = x * w
            val col = (w - 1 - x) * h
            for (y in 0 until h) out[col + y] = src[base + y]
        }
        return out
    }
}
