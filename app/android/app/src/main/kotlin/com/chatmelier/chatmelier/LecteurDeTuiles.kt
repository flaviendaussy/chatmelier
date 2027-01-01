package com.chatmelier.chatmelier

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.media.ExifInterface
import android.os.SystemClock
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Lit le texte d'une tuile de la photo haute définition du rayon.
 *
 * Une photo de douze millions de points n'est jamais ouverte en entier : seule la tuile demandée est décodée, à pleine
 * finesse. Les coordonnées reçues et rendues sont celles de la photo dans le bon sens, de 0 à 1.
 */
class LecteurDeTuiles {
    private val fils: ExecutorService = Executors.newFixedThreadPool(2)
    private val lecteur: TextRecognizer by lazy { TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS) }

    /** Un mot pour rien : la première lecture charge le modèle, autant que ce soit avant la première photo. */
    fun prechauffer() {
        fils.execute {
            val mot = Bitmap.createBitmap(320, 64, Bitmap.Config.ARGB_8888)
            try {
                Canvas(mot).apply {
                    drawColor(Color.WHITE)
                    drawText("Chatmelier", 8f, 46f, Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = 42f })
                }
                Tasks.await(lecteur.process(InputImage.fromBitmap(mot, 0)))
            } catch (_: Throwable) {
            } finally {
                mot.recycle()
            }
        }
    }

    /** [echelle] : 1 à pleine finesse, 0,5 pour lire quatre fois moins de points. */
    fun lire(chemin: String, zone: DoubleArray, echelle: Double, fini: (List<Map<String, Any>>) -> Unit) {
        fils.execute {
            val lignes = try {
                lireTuile(chemin, zone, echelle)
            } catch (_: Throwable) {
                emptyList()
            }
            fini(lignes)
        }
    }

    fun fermer() {
        fils.shutdown()
        try {
            lecteur.close()
        } catch (_: Throwable) {
        }
    }

    private fun lireTuile(chemin: String, zone: DoubleArray, echelle: Double): List<Map<String, Any>> {
        val debut = SystemClock.elapsedRealtime()
        val tuile = ouvrir(chemin, zone, echelle) ?: return emptyList()
        try {
            val ouverte = SystemClock.elapsedRealtime()
            val texte = Tasks.await(lecteur.process(InputImage.fromBitmap(tuile, 0)))
            // Le temps d'ouvrir la photo, puis celui de la lire : pour savoir lequel des deux ralentit un téléphone.
            val mesure = mapOf("mesure" to listOf(ouverte - debut, SystemClock.elapsedRealtime() - ouverte))
            val (x0, y0, x1, y1) = zone
            val l = tuile.width.toDouble()
            val h = tuile.height.toDouble()
            fun x(px: Int) = (x0 + px / l * (x1 - x0)).coerceIn(0.0, 1.0)
            fun y(px: Int) = (y0 + px / h * (y1 - y0)).coerceIn(0.0, 1.0)
            return listOf(mesure) + texte.textBlocks.flatMap { it.lines }.mapNotNull { ligne ->
                val boite = ligne.boundingBox ?: return@mapNotNull null
                mapOf(
                    "t" to ligne.text,
                    "y0" to y(boite.top),
                    "x0" to x(boite.left),
                    "y1" to y(boite.bottom),
                    "x1" to x(boite.right),
                    "m" to ligne.elements.mapNotNull { mot ->
                        mot.boundingBox?.let { listOf(mot.text, x(it.left), x(it.right)) }
                    },
                )
            }
        } finally {
            tuile.recycle()
        }
    }

    private fun ouvrir(chemin: String, zone: DoubleArray, echelle: Double): Bitmap? {
        // L'appareil photo enregistre dans le sens du capteur, et note à côté de combien tourner.
        val degres = when (
            ExifInterface(chemin).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
        ) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90
            ExifInterface.ORIENTATION_ROTATE_180 -> 180
            ExifInterface.ORIENTATION_ROTATE_270 -> 270
            else -> 0
        }
        val (x0, y0, x1, y1) = zone
        val brut = when (degres) {
            90 -> doubleArrayOf(y0, 1 - x1, y1, 1 - x0)
            180 -> doubleArrayOf(1 - x1, 1 - y1, 1 - x0, 1 - y0)
            270 -> doubleArrayOf(1 - y1, x0, 1 - y0, x1)
            else -> zone
        }

        // À moitié de la finesse ou moins, le décodeur saute lui-même les points en trop : c'est gratuit.
        val saut = if (echelle <= 0.5) 2 else 1
        val reste = (echelle * saut).toFloat()

        @Suppress("DEPRECATION")
        val decodeur = BitmapRegionDecoder.newInstance(chemin, false) ?: return null
        val morceau = try {
            val l = decodeur.width
            val h = decodeur.height
            val r = Rect(
                Math.round(brut[0] * l).toInt().coerceIn(0, l - 1),
                Math.round(brut[1] * h).toInt().coerceIn(0, h - 1),
                Math.round(brut[2] * l).toInt().coerceIn(1, l),
                Math.round(brut[3] * h).toInt().coerceIn(1, h),
            )
            decodeur.decodeRegion(r, BitmapFactory.Options().apply { inSampleSize = saut }) ?: return null
        } finally {
            decodeur.recycle()
        }
        if (degres == 0 && reste == 1f) return morceau
        val droit = Bitmap.createBitmap(
            morceau, 0, 0, morceau.width, morceau.height,
            Matrix().apply {
                postScale(reste, reste)
                postRotate(degres.toFloat())
            },
            true,
        )
        if (droit !== morceau) morceau.recycle()
        return droit
    }
}
