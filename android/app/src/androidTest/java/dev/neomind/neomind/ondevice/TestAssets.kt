package dev.neomind.neomind.ondevice

import androidx.test.platform.app.InstrumentationRegistry
import java.io.File

/** Copies a bundled androidTest asset to a real file (our wrappers take
 * file paths, not asset streams) - shared by all four wrapper tests. */
fun copyAssetToFile(assetName: String): File {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val outFile = File(instrumentation.targetContext.cacheDir, assetName)
    instrumentation.context.assets.open(assetName).use { input ->
        outFile.outputStream().use { output -> input.copyTo(output) }
    }
    return outFile
}
