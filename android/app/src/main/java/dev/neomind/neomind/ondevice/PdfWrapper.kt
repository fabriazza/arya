package dev.neomind.neomind.ondevice

import android.content.Context
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.text.PDFTextStripper
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Wraps `pdfbox-android` for on-device document text extraction - spec
 * section 5.E Document Memo local-mode flow. PDFium has no ergonomic
 * Android text-extraction API, so this replaces the spec's named PDFium
 * with `pdfbox-android` (Apache PDFBox port) - see PLAN.md's Android PDF
 * decision (confirmed). iOS's counterpart uses PDFKit, which ships with
 * iOS and needs no such substitution.
 */
object PdfWrapper {
    private val initialized = AtomicBoolean(false)

    private fun ensureInitialized(context: Context) {
        if (initialized.compareAndSet(false, true)) {
            PDFBoxResourceLoader.init(context.applicationContext)
        }
    }

    fun extractText(context: Context, pdfPath: String): String {
        ensureInitialized(context)

        PDDocument.load(File(pdfPath)).use { document ->
            return PDFTextStripper().getText(document).trim()
        }
    }
}
