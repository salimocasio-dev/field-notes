package dev.salimocasio.coqui.platform

import android.system.Os
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction
import java.util.concurrent.atomic.AtomicInteger

private val sequence = AtomicInteger()

/**
 * Writes [bytes] to a temporary file beside [target], flushes it to disk and renames it over
 * [target], so a failure leaves the earlier file as it was.
 */
internal fun writeAtomically(target: File, bytes: ByteArray) {
    val folder = target.parentFile ?: throw IOException("No folder for ${target.name}")
    if (!folder.isDirectory && !folder.mkdirs() && !folder.isDirectory) {
        throw IOException("Could not create ${folder.name}")
    }
    val temp = File(
        folder,
        "${target.name}.${System.currentTimeMillis()}-${sequence.getAndIncrement()}.tmp",
    )
    try {
        FileOutputStream(temp).use {
            it.write(bytes)
            it.fd.sync()
        }
        Os.rename(temp.path, target.path)
    } catch (e: Exception) {
        temp.delete()
        throw e
    }
}

/** The text of [file], or null when there is none. Bytes that are not UTF-8 throw. */
internal fun readUtf8(file: File): String? {
    if (!file.exists()) return null
    return Charsets.UTF_8.newDecoder()
        .onMalformedInput(CodingErrorAction.REPORT)
        .onUnmappableCharacter(CodingErrorAction.REPORT)
        .decode(ByteBuffer.wrap(file.readBytes()))
        .toString()
}

/** Removes [file]; a missing one is fine. */
internal fun deleteIfPresent(file: File) {
    if (!file.delete() && file.exists()) throw IOException("Could not delete ${file.name}")
}
