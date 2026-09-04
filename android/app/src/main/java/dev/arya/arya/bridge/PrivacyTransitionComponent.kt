package dev.arya.arya.bridge

import android.app.AlertDialog
import android.content.Intent
import androidx.core.content.FileProvider
import dev.hotwire.core.bridge.BridgeComponent
import dev.hotwire.core.bridge.BridgeDelegate
import dev.hotwire.core.bridge.Message
import dev.hotwire.navigation.destinations.HotwireDestination
import dev.arya.arya.ondevice.LocalMemoStorage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID
import kotlin.coroutines.resume

@Serializable private data class LocalRequest(val memoId: String)
@Serializable private data class PreviewRequest(val memoId: String, val kind: String, val index: Int)
@Serializable private data class TextReply(val text: String)
@Serializable private data class LinksReply(val links: List<String>)
@Serializable private data class TransferRequest(val memoId: String, val direction: String, val capability: String, val baseUrl: String)
@Serializable private data class TransferReply(val success: Boolean, val error: String? = null)

/**
 * Read-only sandbox access plus capability transfer coordination - Kotlin
 * counterpart of iOS's `PrivacyTransitionComponent.swift`. File paths are
 * never exposed to WebKit: `preview` hands the file to a platform-native
 * viewer via a `FileProvider` content:// URI (see AndroidManifest.xml /
 * res/xml/file_paths.xml), and `transfer` performs the entire capability-
 * authenticated multipart upload/download itself. See
 * PHASE7_ARCHITECTURE.md for the full transfer protocol.
 */
class PrivacyTransitionComponent(
    name: String,
    private val delegate: BridgeDelegate<HotwireDestination>
) : BridgeComponent<HotwireDestination>(name, delegate) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    override fun onReceive(message: Message) {
        when (message.event) {
            "readText" -> {
                val data = message.data<LocalRequest>() ?: return
                val context = delegate.destination.fragment.requireContext()
                scope.launch { replyTo("readText", TextReply(LocalMemoStorage.localText(context, data.memoId))) }
            }
            "readLinks" -> {
                val data = message.data<LocalRequest>() ?: return
                val context = delegate.destination.fragment.requireContext()
                scope.launch { replyTo("readLinks", LinksReply(LocalMemoStorage.localLinks(context, data.memoId))) }
            }
            "preview" -> {
                val data = message.data<PreviewRequest>() ?: return
                scope.launch { preview(data) }
            }
            "clearLocalMemo" -> {
                val data = message.data<LocalRequest>() ?: return
                val context = delegate.destination.fragment.requireContext()
                scope.launch {
                    LocalMemoStorage.clearManifest(context, data.memoId)
                    replyTo("clearLocalMemo", TransferReply(true))
                }
            }
            "transfer" -> {
                val data = message.data<TransferRequest>() ?: return
                scope.launch { transfer(data) }
            }
        }
    }

    private suspend fun preview(request: PreviewRequest) {
        val context = delegate.destination.fragment.requireContext()
        val file = LocalMemoStorage.localFile(context, request.memoId, request.kind, request.index) ?: return
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
        val mimeType = when (request.kind) {
            "audio" -> "audio/*"
            "document" -> "application/pdf"
            else -> "image/*"
        }
        val intent = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, mimeType)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        delegate.destination.fragment.startActivity(intent)
    }

    // MARK: - Transfer

    private suspend fun transfer(request: TransferRequest) {
        when (request.direction) {
            "to_cloud" -> transferToCloud(request)
            "to_local" -> transferToLocal(request)
            else -> replyTo("transfer", TransferReply(false, "unknown transfer direction"))
        }
    }

    // MARK: Local -> Cloud (native multipart upload)

    private suspend fun transferToCloud(request: TransferRequest) {
        val context = delegate.destination.fragment.requireContext()
        val manifest = LocalMemoStorage.contentManifest(context, request.memoId)

        val success = try {
            withContext(Dispatchers.IO) {
                uploadMultipart(request.baseUrl + "/privacy_transitions/to_cloud", request.capability, manifest)
            }
        } catch (e: Exception) {
            false
        }
        if (!success) {
            replyTo("transfer", TransferReply(false, "upload failed"))
            return
        }

        // Second-stage consent: only remove the on-device copy after the
        // user explicitly confirms the cloud upload succeeded and they
        // want the local sandbox copy deleted (see plans/phase7.md).
        val shouldDelete = confirm(
            "Upload finished. Arya Cloud now has this memo's content. " +
                "Delete the copy stored only on this device?"
        )
        if (shouldDelete) {
            LocalMemoStorage.clearManifest(context, request.memoId)
        }
        replyTo("transfer", TransferReply(true))
    }

    private fun uploadMultipart(urlString: String, capability: String, manifest: LocalMemoStorage.ContentManifest): Boolean {
        val boundary = "Arya-${UUID.randomUUID()}"
        val connection = URL(urlString).openConnection() as HttpURLConnection
        connection.requestMethod = "POST"
        connection.doOutput = true
        connection.setRequestProperty("Authorization", "Bearer $capability")
        connection.setRequestProperty("Content-Type", "multipart/form-data; boundary=$boundary")
        connection.connectTimeout = 30_000
        connection.readTimeout = 30_000

        connection.outputStream.use { output ->
            fun field(name: String, value: String) {
                output.write("--$boundary\r\n".toByteArray())
                output.write("Content-Disposition: form-data; name=\"$name\"\r\n\r\n".toByteArray())
                output.write("$value\r\n".toByteArray())
            }
            fun file(name: String, path: String) {
                val file = File(path)
                if (!file.exists()) return
                output.write("--$boundary\r\n".toByteArray())
                output.write("Content-Disposition: form-data; name=\"$name\"; filename=\"${file.name}\"\r\n".toByteArray())
                output.write("Content-Type: ${mimeType(file.name)}\r\n\r\n".toByteArray())
                file.inputStream().use { it.copyTo(output) }
                output.write("\r\n".toByteArray())
            }

            if (!manifest.text.isNullOrEmpty()) field("memo[text_content]", manifest.text)
            manifest.linkUrls.forEach { field("memo[link_urls][]", it) }
            manifest.imageDescriptions.forEach { field("memo[image_descriptions][]", it) }
            manifest.audioPath?.let { file("memo[audio]", it) }
            manifest.imagePaths.forEach { file("memo[images][]", it) }
            manifest.documentPaths.forEach { file("memo[documents][]", it) }
            output.write("--$boundary--\r\n".toByteArray())
        }

        return try {
            connection.responseCode == 200
        } finally {
            connection.disconnect()
        }
    }

    // MARK: Cloud -> Local (manifest download + atomic promote + finalize)

    private suspend fun transferToLocal(request: TransferRequest) {
        val context = delegate.destination.fragment.requireContext()

        val manifest = try {
            withContext(Dispatchers.IO) {
                fetchJson(request.baseUrl + "/privacy_transitions/to_local_manifest", request.capability)
            }
        } catch (e: Exception) {
            null
        }
        if (manifest == null) {
            replyTo("transfer", TransferReply(false, "could not fetch cloud manifest"))
            return
        }

        try {
            withContext(Dispatchers.IO) { downloadAndPromote(context, request.memoId, manifest) }
        } catch (e: Exception) {
            replyTo("transfer", TransferReply(false, "download failed: ${e.message}"))
            return
        }

        // Second-stage consent, after a fully successful local download:
        // only now ask the user to confirm removing the sensitive content
        // from Arya Cloud.
        val shouldFinalize = confirm("Content downloaded to this device. Remove it from Arya Cloud now?")
        if (!shouldFinalize) {
            replyTo("transfer", TransferReply(true, "Downloaded locally; cloud content was left untouched."))
            return
        }

        val finalizationCapability = manifest.optString("finalization_capability", "")
        val finalized = try {
            withContext(Dispatchers.IO) {
                postWithBearer(request.baseUrl + "/privacy_transitions/finalize_to_local", finalizationCapability)
            }
        } catch (e: Exception) {
            false
        }
        if (!finalized) {
            replyTo("transfer", TransferReply(false, "downloaded locally, but could not finalize cloud removal"))
            return
        }

        replyTo("transfer", TransferReply(true))
    }

    /** Stages every download in a scratch directory first - only promotes
     * (moves into the real sandbox paths) once every single download has
     * succeeded, so a failed/partial download never corrupts an existing
     * local manifest. Runs entirely on Dispatchers.IO. */
    private suspend fun downloadAndPromote(context: android.content.Context, memoId: String, manifest: JSONObject) {
        val stagingDirectory = File(context.cacheDir, "arya-transfer-${UUID.randomUUID()}")
        stagingDirectory.mkdirs()
        try {
            val audioAttachment = manifest.optJSONObject("audio")
            val imagesArray = manifest.optJSONArray("images") ?: JSONArray()
            val documentsArray = manifest.optJSONArray("documents") ?: JSONArray()

            val stagedAudio = audioAttachment?.let { downloadAttachment(it, stagingDirectory) }
            val stagedImages = (0 until imagesArray.length()).map { downloadAttachment(imagesArray.getJSONObject(it), stagingDirectory) }
            val stagedDocuments = (0 until documentsArray.length()).map { downloadAttachment(documentsArray.getJSONObject(it), stagingDirectory) }

            val finalAudio = stagedAudio?.let { promote(context, it, memoId, "audio") }
            val finalImages = stagedImages.map { promote(context, it, memoId, "image") }
            val finalDocuments = stagedDocuments.map { promote(context, it, memoId, "document") }

            val metadata = manifest.optJSONObject("metadata") ?: JSONObject()
            val metadataImages = jsonArrayToMaps(metadata.optJSONArray("images"))
            val metadataLinks = jsonArrayToMaps(metadata.optJSONArray("links"))
            val linkUrls = jsonArrayToStrings(manifest.optJSONArray("link_urls"))
            val textContent = if (manifest.isNull("text_content")) null else manifest.optString("text_content", "")

            LocalMemoStorage.replaceContent(
                context, memoId, textContent, linkUrls, finalAudio,
                finalImages, finalDocuments, metadataImages, metadataLinks
            )
        } finally {
            stagingDirectory.deleteRecursively()
        }
    }

    private fun downloadAttachment(attachment: JSONObject, directory: File): File {
        val remoteUrl = attachment.getString("url")
        val filename = attachment.optString("filename", "attachment")
        val connection = URL(remoteUrl).openConnection() as HttpURLConnection
        connection.connectTimeout = 30_000
        connection.readTimeout = 30_000
        try {
            check(connection.responseCode == 200) { "download failed for $filename" }
            val destinationDir = File(directory, UUID.randomUUID().toString())
            destinationDir.mkdirs()
            val destination = File(destinationDir, filename)
            connection.inputStream.use { input -> destination.outputStream().use { output -> input.copyTo(output) } }
            return destination
        } finally {
            connection.disconnect()
        }
    }

    private fun promote(context: android.content.Context, stagedFile: File, memoId: String, kind: String): String {
        val extension = stagedFile.extension.ifEmpty { "bin" }
        val destination = LocalMemoStorage.attachmentFile(context, memoId, kind, extension)
        if (!stagedFile.renameTo(destination)) {
            stagedFile.copyTo(destination, overwrite = true)
            stagedFile.delete()
        }
        return destination.absolutePath
    }

    private fun fetchJson(urlString: String, bearerToken: String): JSONObject? {
        val connection = URL(urlString).openConnection() as HttpURLConnection
        connection.requestMethod = "POST"
        connection.setRequestProperty("Authorization", "Bearer $bearerToken")
        connection.connectTimeout = 30_000
        connection.readTimeout = 30_000
        try {
            if (connection.responseCode != 200) return null
            val body = BufferedReader(InputStreamReader(connection.inputStream)).use { it.readText() }
            return JSONObject(body)
        } finally {
            connection.disconnect()
        }
    }

    private fun postWithBearer(urlString: String, bearerToken: String): Boolean {
        val connection = URL(urlString).openConnection() as HttpURLConnection
        connection.requestMethod = "POST"
        connection.setRequestProperty("Authorization", "Bearer $bearerToken")
        connection.connectTimeout = 30_000
        connection.readTimeout = 30_000
        return try {
            connection.responseCode == 200
        } finally {
            connection.disconnect()
        }
    }

    private fun jsonArrayToStrings(array: JSONArray?): List<String> {
        if (array == null) return emptyList()
        return (0 until array.length()).map { array.getString(it) }
    }

    private fun jsonArrayToMaps(array: JSONArray?): List<Map<String, String>> {
        if (array == null) return emptyList()
        return (0 until array.length()).map { index ->
            val entry = array.getJSONObject(index)
            entry.keys().asSequence().associateWith { key -> entry.optString(key, "") }
        }
    }

    private fun mimeType(filename: String): String = when (filename.substringAfterLast('.', "").lowercase()) {
        "jpg", "jpeg" -> "image/jpeg"
        "png" -> "image/png"
        "m4a" -> "audio/mp4"
        "wav" -> "audio/wav"
        "pdf" -> "application/pdf"
        "docx" -> "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        else -> "application/octet-stream"
    }

    private suspend fun confirm(message: String): Boolean = withContext(Dispatchers.Main) {
        suspendCancellableCoroutine { continuation ->
            val activity = delegate.destination.fragment.requireActivity()
            AlertDialog.Builder(activity)
                .setTitle("Arya")
                .setMessage(message)
                .setCancelable(false)
                .setNegativeButton("Not now") { _, _ -> continuation.resume(false) }
                .setPositiveButton("Confirm") { _, _ -> continuation.resume(true) }
                .show()
        }
    }
}
