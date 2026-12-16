package dev.salimocasio.coqui.platform

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin
import java.io.File
import java.security.KeyStore
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import org.json.JSONObject

private const val KEY_STORE = "AndroidKeyStore"
private const val KEY_ALIAS = "coqui_credentials_v1"
private const val TRANSFORMATION = "AES/GCM/NoPadding"
private const val IV_BYTES = 12
private const val TAG_BITS = 128
private const val FOLDER = "coqui_credentials"
private val NAME = Regex("^[a-z0-9_.-]{1,64}$")

/**
 * One file per credential, AES-256-GCM under a key that never leaves the Android Keystore.
 * The files are outside Android's backup.
 */
@CapacitorPlugin(name = "CoquiCredentials")
class CoquiCredentialsPlugin : Plugin() {
    @PluginMethod
    fun get(call: PluginCall) = PluginWork.run(call) {
        JSObject().put("value", decrypt(credentialFile(call)) ?: JSONObject.NULL)
    }

    @PluginMethod
    fun set(call: PluginCall) = PluginWork.run(call) {
        val file = credentialFile(call)
        val value = call.requireString("value")
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val sealed = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
        writeAtomically(file, cipher.iv + sealed)
        null
    }

    @PluginMethod
    fun delete(call: PluginCall) = PluginWork.run(call) {
        deleteIfPresent(credentialFile(call))
        null
    }

    // A file this key cannot open (restored from another phone, or damaged) is removed.
    private fun decrypt(file: File): String? {
        if (!file.exists()) return null
        val bytes = file.readBytes()
        if (bytes.size > IV_BYTES + TAG_BITS / 8 - 1) {
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(TAG_BITS, bytes, 0, IV_BYTES))
            try {
                return String(cipher.doFinal(bytes, IV_BYTES, bytes.size - IV_BYTES), Charsets.UTF_8)
            } catch (e: AEADBadTagException) {
                // Falls through to the removal.
            }
        }
        deleteIfPresent(file)
        return null
    }

    private fun key(): SecretKey {
        val store = KeyStore.getInstance(KEY_STORE).apply { load(null) }
        (store.getKey(KEY_ALIAS, null) as SecretKey?)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEY_STORE)
        generator.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return generator.generateKey()
    }

    private fun credentialFile(call: PluginCall): File {
        val name = call.requireString("name")
        if (!NAME.matches(name)) throw BadArgumentException("Not a credential name")
        val hex = name.toByteArray(Charsets.UTF_8).joinToString("") { "%02x".format(it) }
        return File(File(context.noBackupFilesDir, FOLDER), "$hex.bin")
    }
}
