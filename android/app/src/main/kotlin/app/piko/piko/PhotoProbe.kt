package app.piko.piko

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import java.io.File

/** Reads the size of a picture and writes a small preview of it. Photos are held on the timeline like a still. */
object PhotoProbe {
    /** Photos last this long at most (the same limit as frozen frames); the timeline shows them for less. */
    const val MAX_DURATION_MS = 10_000L
    private const val MAX_PIXELS = 100_000_000L

    private val MIMES = mapOf("jpg" to "image/jpeg", "jpeg" to "image/jpeg", "png" to "image/png", "webp" to "image/webp",
        "heic" to "image/heic", "heif" to "image/heif", "bmp" to "image/bmp")

    fun mimeFor(file: File): String = MIMES[file.extension.lowercase()] ?: "image/png"

    /** Rotation in degrees that EXIF asks for, a multiple of 90. */
    fun exifRotation(file: File): Int = try {
        when (ExifInterface(file.path).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
            ExifInterface.ORIENTATION_ROTATE_90, ExifInterface.ORIENTATION_TRANSPOSE -> 90
            ExifInterface.ORIENTATION_ROTATE_180, ExifInterface.ORIENTATION_FLIP_VERTICAL -> 180
            ExifInterface.ORIENTATION_ROTATE_270, ExifInterface.ORIENTATION_TRANSVERSE -> 270
            else -> 0
        }
    } catch (_: Exception) { 0 }

    /** The shown size (after EXIF turning) and a duration, and writes a JPEG preview to [thumbnail]. */
    fun read(file: File, thumbnail: File): Map<String, Any> {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, bounds)
        val w = bounds.outWidth
        val h = bounds.outHeight
        require(w > 0 && h > 0) { "This picture could not be read. Use a JPG, PNG or WebP." }
        require(w.toLong() * h <= MAX_PIXELS) { "This picture is too large." }
        val turn = exifRotation(file)
        var sample = 1
        while (maxOf(w, h) / sample > 960) sample *= 2
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        val decoded = BitmapFactory.decodeFile(file.path, options) ?: throw IllegalArgumentException("This picture could not be read.")
        try {
            val scale = 480f / maxOf(decoded.width, decoded.height)
            val matrix = Matrix().apply { postScale(minOf(1f, scale), minOf(1f, scale)); postRotate(turn.toFloat()) }
            val small = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)
            try {
                // JPEG has no transparency, so a sticker's clear parts would turn black; give them a neutral grey.
                val flat = Bitmap.createBitmap(small.width, small.height, Bitmap.Config.ARGB_8888)
                val canvas = android.graphics.Canvas(flat)
                canvas.drawColor(0xFF2A2A2A.toInt())
                canvas.drawBitmap(small, 0f, 0f, null)
                try { thumbnail.outputStream().use { flat.compress(Bitmap.CompressFormat.JPEG, 85, it) } } finally { flat.recycle() }
            } finally { if (small !== decoded) small.recycle() }
        } finally { decoded.recycle() }
        val turned = turn % 180 != 0
        return mapOf("durationMs" to MAX_DURATION_MS, "width" to if (turned) h else w, "height" to if (turned) w else h)
    }
}
