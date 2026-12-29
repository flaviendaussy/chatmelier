package com.chatmelier.chatmelier

import android.graphics.BitmapFactory
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val ocrExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private var textRecognizer: TextRecognizer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.chatmelier/ocr_ar")
            .setMethodCallHandler { call, result ->
                if (call.method != "reconnaitreTexte") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null || bytes.isEmpty()) {
                    result.success(emptyList<Map<String, Any>>())
                    return@setMethodCallHandler
                }
                ocrExecutor.execute {
                    var replied = false
                    fun repondre(lignes: List<Map<String, Any>>) {
                        if (replied) return
                        replied = true
                        runOnUiThread { result.success(lignes) }
                    }

                    val bmp = try {
                        BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                    } catch (_: Throwable) {
                        null
                    }
                    if (bmp == null || bmp.width <= 0 || bmp.height <= 0) {
                        repondre(emptyList())
                        return@execute
                    }
                    val w = bmp.width.toDouble()
                    val h = bmp.height.toDouble()
                    try {
                        val recognizer = textRecognizer ?: TextRecognition
                            .getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                            .also { textRecognizer = it }
                        val image = InputImage.fromBitmap(bmp, 0)
                        recognizer.process(image)
                            .addOnSuccessListener { visionText ->
                                val out = ArrayList<Map<String, Any>>()
                                for (block in visionText.textBlocks) {
                                    for (line in block.lines) {
                                        val txt = line.text.trim()
                                        val box = line.boundingBox ?: continue
                                        if (txt.isEmpty()) continue
                                        out.add(
                                            mapOf(
                                                "t" to txt,
                                                "y0" to (box.top / h).coerceIn(0.0, 1.0),
                                                "x0" to (box.left / w).coerceIn(0.0, 1.0),
                                                "y1" to (box.bottom / h).coerceIn(0.0, 1.0),
                                                "x1" to (box.right / w).coerceIn(0.0, 1.0),
                                            )
                                        )
                                    }
                                }
                                repondre(out)
                            }
                            .addOnFailureListener {
                                repondre(emptyList())
                            }
                            .addOnCompleteListener {
                                try {
                                    if (!bmp.isRecycled) bmp.recycle()
                                } catch (_: Throwable) {
                                }
                            }
                    } catch (_: Throwable) {
                        try {
                            if (!bmp.isRecycled) bmp.recycle()
                        } catch (_: Throwable) {
                        }
                        repondre(emptyList())
                    }
                }
            }
    }

    override fun onDestroy() {
        try {
            textRecognizer?.close()
            textRecognizer = null
        } catch (_: Throwable) {
        }
        ocrExecutor.shutdown()
        super.onDestroy()
    }
}
