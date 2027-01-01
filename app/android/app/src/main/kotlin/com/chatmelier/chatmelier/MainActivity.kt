package com.chatmelier.chatmelier

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.tensorflow.lite.DataType
import org.tensorflow.lite.Interpreter
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.MappedByteBuffer
import java.nio.channels.FileChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference

class MainActivity : FlutterActivity() {
    private val ocrExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private val detectorExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private val lecteurDeTuiles = LecteurDeTuiles()
    private var textRecognizer: TextRecognizer? = null
    private var bottleInterpreter: Interpreter? = null
    private var bottleModelLoadFailed = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.chatmelier/ocr_ar")
            .setMethodCallHandler { call, result ->
                val chemin = call.argument<String>("chemin")
                val zone = listOf("x0", "y0", "x1", "y1").mapNotNull { call.argument<Double>(it) }.toDoubleArray()
                if (call.method == "prechauffer") {
                    lecteurDeTuiles.prechauffer()
                    result.success(null)
                } else if (call.method != "lireTuile") {
                    result.notImplemented()
                } else if (chemin == null || zone.size != 4) {
                    result.success(emptyList<Map<String, Any>>())
                } else {
                    val echelle = (call.argument<Double>("echelle") ?: 1.0).coerceIn(0.25, 1.0)
                    lecteurDeTuiles.lire(chemin, zone, echelle) { lignes -> runOnUiThread { result.success(lignes) } }
                }
            }

        val pose = PoseCourte(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.chatmelier/pose")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "regler" -> pose.regler(
                        call.argument<Number>("ns")?.toLong() ?: 0L,
                        call.argument<Number>("iso")?.toInt() ?: 0,
                    ) { result.success(it) }
                    "automatique" -> {
                        pose.automatique()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.chatmelier/detecteur_ar")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "detecterBouteilles" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null || bytes.isEmpty()) {
                            result.success(emptyList<Map<String, Double>>())
                            return@setMethodCallHandler
                        }
                        detectorExecutor.execute {
                            val out = try {
                                val bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                                if (bmp == null || bmp.width <= 0 || bmp.height <= 0) {
                                    emptyList()
                                } else {
                                    try {
                                        executerDetectionSurBitmap(bmp)
                                    } finally {
                                        try {
                                            if (!bmp.isRecycled) bmp.recycle()
                                        } catch (_: Throwable) {
                                        }
                                    }
                                }
                            } catch (_: Throwable) {
                                emptyList()
                            }
                            runOnUiThread { result.success(out) }
                        }
                    }

                    // AR V17 : 1 seul décodage Bitmap pour EfficientDet-Lite0 + ML Kit en parallèle.
                    "analyserTrameAr" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null || bytes.isEmpty()) {
                            result.success(
                                mapOf(
                                    "boites" to emptyList<Map<String, Double>>(),
                                    "lignes" to emptyList<Map<String, Any>>(),
                                )
                            )
                            return@setMethodCallHandler
                        }
                        detectorExecutor.execute {
                            val bmp = try {
                                BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                            } catch (_: Throwable) {
                                null
                            }
                            if (bmp == null || bmp.width <= 0 || bmp.height <= 0) {
                                runOnUiThread {
                                    result.success(
                                        mapOf(
                                            "boites" to emptyList<Map<String, Double>>(),
                                            "lignes" to emptyList<Map<String, Any>>(),
                                        )
                                    )
                                }
                                return@execute
                            }

                            val restant = AtomicInteger(2)
                            val boitesOut = AtomicReference<List<Map<String, Double>>>(emptyList())
                            val lignesOut = AtomicReference<List<Map<String, Any>>>(emptyList())

                            fun terminerUneBranche() {
                                if (restant.decrementAndGet() == 0) {
                                    try {
                                        if (!bmp.isRecycled) bmp.recycle()
                                    } catch (_: Throwable) {
                                    }
                                    runOnUiThread {
                                        result.success(
                                            mapOf(
                                                "boites" to boitesOut.get(),
                                                "lignes" to lignesOut.get(),
                                            )
                                        )
                                    }
                                }
                            }

                            ocrExecutor.execute {
                                executerOcrSurBitmap(bmp) { lignes ->
                                    lignesOut.set(lignes)
                                    terminerUneBranche()
                                }
                            }

                            boitesOut.set(
                                try {
                                    executerDetectionSurBitmap(bmp)
                                } catch (_: Throwable) {
                                    emptyList()
                                }
                            )
                            terminerUneBranche()
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun executerOcrSurBitmap(bmp: Bitmap, onDone: (List<Map<String, Any>>) -> Unit) {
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
                    onDone(out)
                }
                .addOnFailureListener {
                    onDone(emptyList())
                }
        } catch (_: Throwable) {
            onDone(emptyList())
        }
    }

    private fun chargerModeleBouteilles(): Interpreter? {
        bottleInterpreter?.let { return it }
        if (bottleModelLoadFailed) return null
        return try {
            val afd = assets.openFd("efficientdet_lite0.tflite")
            val mapped: MappedByteBuffer = FileInputStream(afd.fileDescriptor).use { fis ->
                fis.channel.map(FileChannel.MapMode.READ_ONLY, afd.startOffset, afd.declaredLength)
            }
            afd.close()
            val options = Interpreter.Options().setNumThreads(4)
            Interpreter(mapped, options).also {
                it.allocateTensors()
                bottleInterpreter = it
            }
        } catch (_: Throwable) {
            bottleModelLoadFailed = true
            null
        }
    }

    private fun executerDetectionSurBitmap(decoded: Bitmap): List<Map<String, Double>> {
        val interpreter = chargerModeleBouteilles() ?: return emptyList()
        var scaled: Bitmap? = null
        try {
            val inputTensor = interpreter.getInputTensor(0)
            val inputShape = inputTensor.shape() // [1, H, W, 3]
            val targetH = if (inputShape.size >= 3 && inputShape[1] > 0) inputShape[1] else 320
            val targetW = if (inputShape.size >= 3 && inputShape[2] > 0) inputShape[2] else 320
            scaled = Bitmap.createScaledBitmap(decoded, targetW, targetH, true)

            val isFloat = inputTensor.dataType() == DataType.FLOAT32
            val bytesPerChannel = if (isFloat) 4 else 1
            val inputBuffer = ByteBuffer
                .allocateDirect(targetW * targetH * 3 * bytesPerChannel)
                .order(ByteOrder.nativeOrder())

            val pixels = IntArray(targetW * targetH)
            scaled.getPixels(pixels, 0, targetW, 0, 0, targetW, targetH)
            for (px in pixels) {
                val r = Color.red(px)
                val g = Color.green(px)
                val b = Color.blue(px)
                if (isFloat) {
                    inputBuffer.putFloat(r / 255.0f)
                    inputBuffer.putFloat(g / 255.0f)
                    inputBuffer.putFloat(b / 255.0f)
                } else {
                    inputBuffer.put(r.toByte())
                    inputBuffer.put(g.toByte())
                    inputBuffer.put(b.toByte())
                }
            }
            inputBuffer.rewind()

            val outCount = interpreter.outputTensorCount
            if (outCount < 4) return emptyList()

            var boxesIdx = -1
            var countIdx = -1
            val pairIndices = ArrayList<Int>(2)
            for (i in 0 until outCount) {
                val sh = interpreter.getOutputTensor(i).shape()
                if (sh.size == 3 && sh[2] == 4) {
                    boxesIdx = i
                } else if (sh.size == 1 && sh[0] == 1) {
                    countIdx = i
                } else if (sh.size == 2 && sh[0] == 1) {
                    pairIndices.add(i)
                }
            }
            if (boxesIdx < 0 || pairIndices.size < 2) {
                boxesIdx = 0
                pairIndices.clear()
                pairIndices.add(1)
                pairIndices.add(2)
                countIdx = 3
            }

            val boxShape = interpreter.getOutputTensor(boxesIdx).shape()
            val maxDet = if (boxShape.size >= 2 && boxShape[1] > 0) boxShape[1] else 25
            val boxesArr = Array(1) { Array(maxDet) { FloatArray(4) } }
            val pairA = Array(1) { FloatArray(maxDet) }
            val pairB = Array(1) { FloatArray(maxDet) }
            val countArr = FloatArray(1)

            val outputsMap = HashMap<Int, Any>()
            outputsMap[boxesIdx] = boxesArr
            outputsMap[pairIndices[0]] = pairA
            outputsMap[pairIndices[1]] = pairB
            if (countIdx >= 0) outputsMap[countIdx] = countArr

            interpreter.runForMultipleInputsOutputs(arrayOf(inputBuffer), outputsMap)

            val aHasClass = pairA[0].any { it > 1.01f }
            val bHasClass = pairB[0].any { it > 1.01f }
            val name0 = interpreter.getOutputTensor(pairIndices[0]).name().lowercase()
            val name1 = interpreter.getOutputTensor(pairIndices[1]).name().lowercase()
            val classesArr: FloatArray
            val scoresArr: FloatArray
            if (aHasClass && !bHasClass) {
                classesArr = pairA[0]
                scoresArr = pairB[0]
            } else if (bHasClass && !aHasClass) {
                classesArr = pairB[0]
                scoresArr = pairA[0]
            } else if (name0.contains("class") || name0.contains("category") || name0.endsWith(":2")) {
                classesArr = pairA[0]
                scoresArr = pairB[0]
            } else if (name1.contains("class") || name1.contains("category") || name1.endsWith(":2")) {
                classesArr = pairB[0]
                scoresArr = pairA[0]
            } else {
                classesArr = pairA[0]
                scoresArr = pairB[0]
            }

            val nb = if (countIdx >= 0) countArr[0].toInt().coerceIn(0, maxDet) else maxDet
            val resultats = ArrayList<Map<String, Double>>()
            for (i in 0 until nb) {
                val score = scoresArr[i]
                val classId = Math.round(classesArr[i])
                // COCO labelmap index 43 = "bottle" (efficientdet_lite0_detection_metadata_1.tflite).
                if (classId != 43 || score < 0.26f) continue
                val y0 = boxesArr[0][i][0].toDouble().coerceIn(0.0, 1.0)
                val x0 = boxesArr[0][i][1].toDouble().coerceIn(0.0, 1.0)
                val y1 = boxesArr[0][i][2].toDouble().coerceIn(0.0, 1.0)
                val x1 = boxesArr[0][i][3].toDouble().coerceIn(0.0, 1.0)
                val w = x1 - x0
                val h = y1 - y0
                if (w < 0.025 || w > 0.48 || h < 0.08 || h > 0.95) continue
                if (h / w < 1.05) continue
                resultats.add(
                    mapOf(
                        "x0" to x0,
                        "y0" to y0,
                        "x1" to x1,
                        "y1" to y1,
                        "ly0" to (y0 + 0.28 * h).coerceIn(0.0, 1.0),
                        "ly1" to (y0 + 0.80 * h).coerceIn(0.0, 1.0),
                        "s" to score.toDouble(),
                    )
                )
            }
            resultats.sortByDescending { it["s"] ?: 0.0 }
            return if (resultats.size > 24) resultats.subList(0, 24) else resultats
        } finally {
            try {
                if (scaled != null && scaled !== decoded && !scaled.isRecycled) scaled.recycle()
            } catch (_: Throwable) {
            }
        }
    }

    override fun onDestroy() {
        try {
            textRecognizer?.close()
            textRecognizer = null
        } catch (_: Throwable) {
        }
        try {
            bottleInterpreter?.close()
            bottleInterpreter = null
        } catch (_: Throwable) {
        }
        lecteurDeTuiles.fermer()
        ocrExecutor.shutdown()
        detectorExecutor.shutdown()
        super.onDestroy()
    }
}
