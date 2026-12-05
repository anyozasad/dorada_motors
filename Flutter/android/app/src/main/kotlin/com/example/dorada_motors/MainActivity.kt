package com.example.dorada_motors

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.security.SecureRandom
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

class MainActivity : FlutterActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null
    private var payload: ByteArray? = null
    private var password: String? = null
    private var action: String? = null
    private var reportFormat: String? = null
    private val maxBytes = 40 * 1024 * 1024
    private val magic = "DORADA-BACKUP-1".toByteArray(Charsets.US_ASCII)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dorada_motors/archivos")
            .setMethodCallHandler { call, result ->
                if (call.method !in listOf("guardarCsv", "guardarReporte", "guardarCopia", "abrirCopia")) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (pending != null) {
                    result.error("BUSY", "Ya hay una operación de archivo abierta.", null)
                    return@setMethodCallHandler
                }
                val isOpen = call.method == "abrirCopia"
                val clave = call.argument<String>("clave")
                val formato = call.argument<String>("formato")
                if (call.method == "guardarReporte" && formato !in listOf("pdf", "xlsx")) {
                    result.error("FORMAT", "Formato de reporte inválido.", null)
                    return@setMethodCallHandler
                }
                if (call.method in listOf("guardarCopia", "abrirCopia") && (clave == null || clave.length !in 12..128)) {
                    result.error("KEY", "La contraseña de la copia requiere de 12 a 128 caracteres.", null)
                    return@setMethodCallHandler
                }
                val bytes = if (isOpen) null else call.argument<String>("texto")?.toByteArray(Charsets.UTF_8)
                if (!isOpen && (bytes == null || bytes.size > maxBytes)) {
                    result.error("SIZE", "Archivo inválido o demasiado grande.", null)
                    return@setMethodCallHandler
                }
                pending = result
                payload = bytes
                password = clave
                action = call.method
                reportFormat = formato
                try {
                    val intent = Intent(if (isOpen) Intent.ACTION_OPEN_DOCUMENT else Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = when {
                            isOpen -> "*/*"
                            call.method == "guardarCsv" -> "text/csv"
                            formato == "pdf" && call.method == "guardarReporte" -> "application/pdf"
                            formato == "xlsx" && call.method == "guardarReporte" -> "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
                            else -> "application/octet-stream"
                        }
                        if (!isOpen) putExtra(Intent.EXTRA_TITLE,
                            if (call.method in listOf("guardarCsv","guardarReporte")) call.argument<String>("nombre") ?: "dorada.csv"
                            else "Dorada_Motors_" + System.currentTimeMillis() + ".dorada")
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, 7601)
                } catch (e: Exception) {
                    clearPending()
                    result.error("PICKER", "No se pudo abrir el selector de archivos.", null)
                }
            }
    }

    private fun clearPending() {
        pending = null
        payload = null
        password = null
        action = null
        reportFormat = null
    }

    @Deprecated("Deprecated in Android; used for the system document picker.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 7601) return
        val callback = pending ?: return
        val mode = action
        val formato = reportFormat
        val bytes = payload
        val clave = password
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            clearPending()
            callback.success(if (mode == "abrirCopia") null else false)
            return
        }
        executor.execute {
            try {
                val value: Any = if (mode == "abrirCopia") {
                    val encrypted = contentResolver.openInputStream(uri)?.use { input ->
                        val out = ByteArrayOutputStream()
                        val buffer = ByteArray(8192)
                        while (true) {
                            val n = input.read(buffer)
                            if (n < 0) break
                            if (out.size() + n > maxBytes + 100) throw IllegalArgumentException("size")
                            out.write(buffer, 0, n)
                        }
                        out.toByteArray()
                    } ?: throw IllegalArgumentException("empty")
                    decrypt(encrypted, clave!!).toString(Charsets.UTF_8)
                } else {
                    val output = when (mode) {
                        "guardarCopia" -> encrypt(bytes!!, clave!!)
                        "guardarReporte" -> ReportesComerciales.generar(bytes!!, formato!!)
                        else -> bytes!!
                    }
                    contentResolver.openOutputStream(uri, "wt")?.use { it.write(output) }
                        ?: throw IllegalArgumentException("output")
                    true
                }
                runOnUiThread { clearPending(); callback.success(value) }
            } catch (e: Exception) {
                runOnUiThread {
                    clearPending()
                    callback.error("FILE", "No se pudo procesar el archivo. Comprueba la contraseña, formato y espacio disponible.", null)
                }
            }
        }
    }

    private fun key(password: String, salt: ByteArray): SecretKeySpec {
        val spec = PBEKeySpec(password.toCharArray(), salt, 310000, 256)
        return try {
            SecretKeySpec(SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded, "AES")
        } finally {
            spec.clearPassword()
        }
    }

    private fun encrypt(data: ByteArray, password: String): ByteArray {
        val random = SecureRandom()
        val salt = ByteArray(16).also { random.nextBytes(it) }
        val nonce = ByteArray(12).also { random.nextBytes(it) }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key(password, salt), GCMParameterSpec(128, nonce))
        cipher.updateAAD(magic)
        return magic + salt + nonce + cipher.doFinal(data)
    }

    private fun decrypt(data: ByteArray, password: String): ByteArray {
        val offset = magic.size
        require(data.size >= offset + 16 + 12 + 16 && data.copyOfRange(0, offset).contentEquals(magic))
        val salt = data.copyOfRange(offset, offset + 16)
        val nonce = data.copyOfRange(offset + 16, offset + 28)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(password, salt), GCMParameterSpec(128, nonce))
        cipher.updateAAD(magic)
        return cipher.doFinal(data.copyOfRange(offset + 28, data.size))
    }
}
