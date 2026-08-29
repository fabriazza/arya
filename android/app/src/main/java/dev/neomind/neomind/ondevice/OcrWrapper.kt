package dev.neomind.neomind.ondevice

import android.graphics.BitmapFactory
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.tasks.await
import java.io.File

/**
 * Wraps ML Kit Text Recognition v2 for on-device OCR - spec section 5.D
 * Image Memo local-mode flow. Bundled/auto-managed model (no manual
 * download code needed here, unlike Whisper/LLM). Chosen over Tesseract
 * per the approved Phase 4 plan (native OCR beats Tesseract.js on size/
 * speed - see PLAN.md's OCR decision). iOS's counterpart uses the Vision
 * framework for the same reason.
 */
object OcrWrapper {
    suspend fun recognizeText(imagePath: String): String {
        val bitmap = BitmapFactory.decodeFile(imagePath)
            ?: throw IllegalArgumentException("Could not decode image at $imagePath")

        val image = InputImage.fromBitmap(bitmap, 0)
        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        val result = recognizer.process(image).await()
        return result.text.trim()
    }

    suspend fun recognizeText(imageFile: File): String = recognizeText(imageFile.absolutePath)
}
