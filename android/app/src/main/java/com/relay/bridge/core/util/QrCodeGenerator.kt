package com.relay.bridge.core.util

import android.graphics.Bitmap
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.WriterException
import com.google.zxing.qrcode.QRCodeWriter

/**
 * Thread-safe QR code renderer (ZXing core, pure-JVM — no Android-specific
 * zxing artifacts needed). Produces Compose-ready [ImageBitmap]s for the
 * pairing handshake.
 */
object QrCodeGenerator {

    private const val TAG = "QrCodeGenerator"

    private val BLACK = 0xFF000000.toInt()
    private val WHITE = 0xFFFFFFFF.toInt()
    private val lock = Any()

    /**
     * Encodes [content] as a QR code bitmap of [sizePx] × [sizePx pixels
     * (black modules on a white background, ARGB_8888).
     * Returns null gracefully on empty content, invalid size or any
     * [WriterException] / runtime failure.
     */
    fun generateQrBitmap(content: String, sizePx: Int = 512): ImageBitmap? {
        if (content.isEmpty() || sizePx <= 0) {
            return null
        }
        return try {
            synchronized(lock) {
                val hints = mapOf(
                    EncodeHintType.CHARACTER_SET to "UTF-8",
                    EncodeHintType.MARGIN to 1
                )
                val matrix = QRCodeWriter().encode(
                    content,
                    BarcodeFormat.QR_CODE,
                    sizePx,
                    sizePx,
                    hints
                )

                val width = matrix.width
                val height = matrix.height
                val pixels = IntArray(width * height)

                for (y in 0 until height) {
                    val rowOffset = y * width
                    for (x in 0 until width) {
                        pixels[rowOffset + x] = if (matrix[x, y]) BLACK else WHITE
                    }
                }

                val bitmap = Bitmap.createBitmap(pixels, width, height, Bitmap.Config.ARGB_8888)
                bitmap.asImageBitmap()
            }
        } catch (e: WriterException) {
            LogBus.e(TAG, "QR encoding failed: ${e.message}")
            null
        } catch (e: Exception) {
            LogBus.e(TAG, "QR bitmap generation failed: ${e::class.java.simpleName}: ${e.message}")
            null
        }
    }
}