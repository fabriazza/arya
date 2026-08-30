package dev.arya.arya.ondevice

import android.graphics.BitmapFactory
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.label.ImageLabeling
import com.google.mlkit.vision.label.defaults.ImageLabelerOptions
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
 *
 * Phase 6 decision 7 adds `classify`: ML Kit **Image Labeling**, a
 * *distinct* on-device signal from OCR (what an image depicts, not what
 * it says) - used even when an image has no legible text in it at all
 * (e.g. a photo of a cat). iOS's counterpart is Vision's
 * `VNClassifyImageRequest`.
 */
object OcrWrapper {
    /** Top-N confident labels to keep when synthesizing a description -
     * picked pragmatically (Phase 6 decision 7 left this unspecified),
     * not from any spec requirement. */
    private const val MAX_LABELS = 3
    private const val MIN_CONFIDENCE = 0.3f

    suspend fun recognizeText(imagePath: String): String {
        val bitmap = BitmapFactory.decodeFile(imagePath)
            ?: throw IllegalArgumentException("Could not decode image at $imagePath")

        val image = InputImage.fromBitmap(bitmap, 0)
        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        val result = recognizer.process(image).await()
        return result.text.trim()
    }

    suspend fun recognizeText(imageFile: File): String = recognizeText(imageFile.absolutePath)

    /** On-device image classification (Phase 6 decision 7): synthesizes a
     * short, comma-joined description from the top confident labels
     * ("cat, pet, animal") - used even when an image has no legible text
     * at all. Returns "" if nothing clears [MIN_CONFIDENCE]. */
    suspend fun classify(imagePath: String): String {
        val bitmap = BitmapFactory.decodeFile(imagePath)
            ?: throw IllegalArgumentException("Could not decode image at $imagePath")

        val image = InputImage.fromBitmap(bitmap, 0)
        val labeler = ImageLabeling.getClient(ImageLabelerOptions.DEFAULT_OPTIONS)
        val labels = labeler.process(image).await()

        return labels
            .filter { it.confidence >= MIN_CONFIDENCE }
            .sortedByDescending { it.confidence }
            .take(MAX_LABELS)
            .joinToString(", ") { it.text }
    }

    suspend fun classify(imageFile: File): String = classify(imageFile.absolutePath)
}
