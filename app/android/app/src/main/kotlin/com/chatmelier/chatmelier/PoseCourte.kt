package com.chatmelier.chatmelier

import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureRequest
import androidx.annotation.OptIn
import androidx.camera.camera2.interop.Camera2CameraControl
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.camera2.interop.CaptureRequestOptions
import androidx.camera.camera2.interop.ExperimentalCamera2Interop
import androidx.camera.core.CameraControl
import androidx.camera.core.CameraSelector
import androidx.camera.core.CameraState
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.LiveData
import androidx.lifecycle.Observer
import io.flutter.embedding.android.FlutterActivity

/**
 * La pose imposée à l'appareil photo, assez courte pour qu'une photo prise en marchant soit nette.
 *
 * L'extension `camera` ne sait pas la régler : on retrouve ici la caméra qu'elle a ouverte, et on lui parle par Camera2.
 * Tout se passe sur le fil principal.
 */
@OptIn(ExperimentalCamera2Interop::class)
class PoseCourte(private val activite: FlutterActivity) {
    private companion object {
        /** La caméra qui a reçu une pose, et son état, qui dira quand elle rouvre. */
        var controle: Camera2CameraControl? = null
        var etat: LiveData<CameraState>? = null

        /** La Loupe veut encore sa pose. */
        var voulue = false

        /** Un réglage demandé avant qu'on ait rendu la main, et arrivé après, n'a plus lieu d'être. */
        var tour = 0

        /**
         * Quand la caméra se ferme, CameraX met la pose de côté, et la lui rend quand elle rouvre. L'ôter entre les deux
         * ne sert à rien : on recommence ici, sans quoi la photo d'une étiquette, ailleurs dans l'application, serait
         * toute noire.
         */
        val aLaReouverture = object : Observer<CameraState> {
            override fun onChanged(value: CameraState) {
                if (voulue || value.type != CameraState.Type.OPEN) return
                controle?.clearCaptureRequestOptions()
                etat?.removeObserver(this)
            }
        }
    }

    init {
        automatique()
    }

    /** Rend la main à l'exposition automatique, que la caméra soit ouverte ou non. */
    fun automatique() {
        tour++
        voulue = false
        controle?.clearCaptureRequestOptions()
    }

    /**
     * La pose et la sensibilité que la caméra a acceptées, ou la « raison » de son refus. Un refus n'est que partie
     * remise (la caméra vient de se fermer), sauf si le capteur ne sait pas faire : « jamais ».
     */
    fun regler(ns: Long, iso: Int, fini: (Map<String, Any>) -> Unit) {
        fun refus(e: Throwable) =
            fini(mapOf("raison" to (e.message ?: e.toString()), "jamais" to (e is UnsupportedOperationException)))
        val monTour = tour
        val principal = ContextCompat.getMainExecutor(activite)
        val cameras = ProcessCameraProvider.getInstance(activite)
        cameras.addListener({
            try {
                check(monTour == tour) { "rendue entre-temps" }
                val fournisseur = cameras.get()
                val info = fournisseur.availableCameraInfos.firstOrNull {
                    it.lensFacing == CameraSelector.LENS_FACING_BACK && it.cameraState.value?.type == CameraState.Type.OPEN
                } ?: error("aucune caméra ouverte")
                // Sans rien y attacher, CameraX rend la caméra déjà ouverte.
                val camera = fournisseur.bindToLifecycle(activite, info.cameraSelector)
                val (options, accepte) = options(Camera2CameraInfo.from(camera.cameraInfo), ns, iso)
                voulue = true
                controle = Camera2CameraControl.from(camera.cameraControl)
                etat = info.cameraState.also { it.observeForever(aLaReouverture) }
                val fait = controle!!.addCaptureRequestOptions(options)
                fait.addListener({
                    try {
                        fait.get()
                        fini(accepte)
                    } catch (e: Throwable) {
                        // Un autre réglage est arrivé avant que celui-ci soit confirmé : CameraX applique les deux.
                        if (e.cause is CameraControl.OperationCanceledException) fini(accepte) else refus(e)
                    }
                }, principal)
            } catch (e: Throwable) {
                refus(e)
            }
        }, principal)
    }

    private fun options(info: Camera2CameraInfo, ns: Long, iso: Int): Pair<CaptureRequestOptions, Map<String, Any>> {
        val capacites = info.getCameraCharacteristic(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES)
        val poses = info.getCameraCharacteristic(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE)
        val isos = info.getCameraCharacteristic(CameraCharacteristics.SENSOR_INFO_SENSITIVITY_RANGE)
        if (capacites?.contains(CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_SENSOR) != true ||
            poses == null || isos == null
        ) {
            throw UnsupportedOperationException("capteur sans réglage manuel")
        }
        val pose = poses.clamp(ns)
        val sensibilite = isos.clamp(iso)
        val options = CaptureRequestOptions.Builder()
            .setCaptureRequestOption(CaptureRequest.CONTROL_AE_MODE, CameraMetadata.CONTROL_AE_MODE_OFF)
            .setCaptureRequestOption(CaptureRequest.SENSOR_EXPOSURE_TIME, pose)
            .setCaptureRequestOption(CaptureRequest.SENSOR_SENSITIVITY, sensibilite)
            .setCaptureRequestOption(CaptureRequest.SENSOR_FRAME_DURATION, 33_333_333L)
            .build()
        return options to mapOf("ns" to pose, "iso" to sensibilite)
    }
}
