package dev.flowkit.android.capture

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import android.security.KeyChain
import java.io.File
import java.security.KeyStore
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate

/** Getting the Mac's Flowkit CA into the phone's user certificate store. */
object CertInstaller {
    const val FILE_NAME = "Flowkit-CA.crt"

    /** Whether a user-installed CA matches these DER bytes. */
    fun isInstalled(der: ByteArray): Boolean = try {
        val wanted = CertificateFactory.getInstance("X.509").generateCertificate(der.inputStream()) as X509Certificate
        val store = KeyStore.getInstance("AndroidCAStore").apply { load(null) }
        store.aliases().toList().any { alias ->
            alias.startsWith("user:") && (store.getCertificate(alias) as? X509Certificate)?.encoded?.contentEquals(wanted.encoded) == true
        }
    } catch (_: Exception) {
        false
    }

    /**
     * Android 10 and older install a CA straight from the app. From Android 11 the system only accepts
     * CA certificates picked in Settings, so the file goes to Downloads and Settings opens.
     * Returns true when the user still has to pick the file in Settings.
     */
    fun install(context: Context, der: ByteArray): Boolean {
        if (Build.VERSION.SDK_INT < 30) {
            val intent = KeyChain.createInstallIntent()
                .putExtra(KeyChain.EXTRA_CERTIFICATE, der)
                .putExtra(KeyChain.EXTRA_NAME, "Flowkit CA")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(intent)
            return false
        }
        saveToDownloads(context, der)
        return true
    }

    fun openSecuritySettings(context: Context) {
        val intents = listOf(
            Intent("android.settings.SECURITY_ADVANCED_SETTINGS"),
            Intent(Settings.ACTION_SECURITY_SETTINGS),
            Intent(Settings.ACTION_SETTINGS),
        )
        for (intent in intents) {
            try {
                context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return
            } catch (_: Exception) {
            }
        }
    }

    private fun saveToDownloads(context: Context, der: ByteArray) {
        val resolver = context.contentResolver
        if (Build.VERSION.SDK_INT >= 29) {
            // Replace an older copy so the file name stays stable for the user.
            resolver.delete(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                "${MediaStore.Downloads.DISPLAY_NAME} = ?",
                arrayOf(FILE_NAME),
            )
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, FILE_NAME)
                put(MediaStore.Downloads.MIME_TYPE, "application/x-x509-ca-cert")
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: return
            resolver.openOutputStream(uri)?.use { it.write(der) }
        } else {
            @Suppress("DEPRECATION")
            val directory = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            File(directory, FILE_NAME).writeBytes(der)
        }
    }
}
