package com.example.app

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.provider.DocumentsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream


class MainActivity: FlutterActivity() {
    private val createFileCode = 1404
    private val confirmDeviceCode = 1405
    private var filePath = ""

    /// Wartet auf das Ende von „Speichern“ (file_operations.dart saveFile):
    /// "ok" | "cancel" | "error". Ursache (Prüfbefund 12.12.26): Vorher kam
    /// nie eine Antwort – das await in Dart endete nie, Schreibfehler
    /// blieben unsichtbar.
    private var pendingSave: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Pfad über einen Neustart des Prozesses retten (Android beendet ihn
        // bei wenig Speicher, während die Dateiauswahl offen ist). Ohne ihn
        // entstand eine LEERE Datei (Prüfbefund 12.12.26). Grenze: Dart ist
        // dann ebenfalls neu gestartet – eine Antwort an „Speichern“ gibt es
        // nicht mehr, die Datei wird trotzdem geschrieben.
        filePath = savedInstanceState?.getString(SAVE_PATH_KEY) ?: filePath
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putString(SAVE_PATH_KEY, filePath)
    }

    /// Wartet auf die Bestätigung mit Geräte-PIN/Muster/Biometrie
    /// (DEVICE_AUTH_CHANNEL, device_auth.dart).
    private var pendingConfirm: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STORAGE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveFile" -> {
                    val path = call.argument<String>("filePath") ?: ""
                    if (path.isEmpty() || !File(path).exists()) {
                        result.success("error")
                        return@setMethodCallHandler
                    }
                    // Ein noch offenes Speichern gilt als abgebrochen; der
                    // neue Pfad ersetzt den alten erst danach.
                    pendingSave?.success("cancel")
                    pendingSave = result
                    filePath = path
                    createFile(call.argument<String>("fileName").toString(), call.argument<String>("mimeType").toString())
                }
                else -> {
                    result.notImplemented()
                }
            }
        }

        // „Im App-Wechsler verbergen“ (screen_privacy.dart, Abnahme
        // 09.12.26): FLAG_SECURE lässt die Vorschau leer und sperrt
        // Bildschirmfotos.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WINDOW_CHANNEL).setMethodCallHandler { call, result ->
            // Android-Version für den randlosen Start (main.dart,
            // enableTransparentNavigationBar) – ersetzt device_info_plus
            // (Paketabbau 09.12.26).
            if (call.method == "sdkInt") {
                result.success(android.os.Build.VERSION.SDK_INT)
                return@setMethodCallHandler
            }
            if (call.method != "secure") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            if (call.argument<Boolean>("on") == true) {
                window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
            }
            result.success(null)
        }

        // Geräte-Anmeldung vor sensiblen Schritten (Sicherheitsprüfung
        // 03.11.26: Geräteübertragung gab alle Passwörter ohne erneute
        // Bestätigung heraus). KeyguardManager statt local_auth: kein neues
        // Plugin, kein Umbau auf FlutterFragmentActivity. Ergebnis:
        // "ok" | "cancel" | "none" (keine Displaysperre eingerichtet).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DEVICE_AUTH_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method != "confirm") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
            if (!km.isDeviceSecure) {
                result.success("none")
                return@setMethodCallHandler
            }
            @Suppress("DEPRECATION")
            val intent = km.createConfirmDeviceCredentialIntent(
                call.argument<String>("title"),
                call.argument<String>("text"),
            )
            if (intent == null) {
                result.success("none")
                return@setMethodCallHandler
            }
            pendingConfirm?.success("cancel")
            pendingConfirm = result
            @Suppress("DEPRECATION")
            startActivityForResult(intent, confirmDeviceCode)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            confirmDeviceCode -> {
                pendingConfirm?.success(if (resultCode == Activity.RESULT_OK) "ok" else "cancel")
                pendingConfirm = null
            }
            createFileCode -> {
                val uri = data?.data
                val answer = if (resultCode != Activity.RESULT_OK || uri == null) {
                    "cancel"
                } else if (filePath.isEmpty() || !File(filePath).exists()) {
                    // Quelle fehlt: die eben angelegte, leere Datei wieder
                    // entfernen statt sie als gespeichert stehen zu lassen.
                    deleteQuietly(uri)
                    "error"
                } else {
                    try {
                        val fd = contentResolver.openFileDescriptor(uri, "w")
                        if (fd == null) {
                            deleteQuietly(uri)
                            "error"
                        } else {
                            fd.use {
                                FileInputStream(filePath).use { inputStream ->
                                    FileOutputStream(it.fileDescriptor).use { outputStream ->
                                        inputStream.copyTo(outputStream)
                                    }
                                }
                            }
                            "ok"
                        }
                    } catch (e: Exception) {
                        // Auch SecurityException/IllegalArgumentException:
                        // sonst bekäme Dart nie eine Antwort.
                        deleteQuietly(uri)
                        "error"
                    }
                }
                pendingSave?.success(answer)
                pendingSave = null
            }
        }
    }

    private fun deleteQuietly(uri: android.net.Uri) {
        try {
            DocumentsContract.deleteDocument(contentResolver, uri)
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun createFile(fileName: String, mimeType: String) {
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mimeType
            putExtra(Intent.EXTRA_TITLE, fileName)
        }
        startActivityForResult(intent, createFileCode)
    }

    companion object {
        private const val STORAGE_CHANNEL = "io.github.lanis-mobile/storage"
        private const val DEVICE_AUTH_CHANNEL = "schulportal/device_auth"
        private const val WINDOW_CHANNEL = "schulportal/window"
        private const val SAVE_PATH_KEY = "schulkompass.savePath"
    }
}
