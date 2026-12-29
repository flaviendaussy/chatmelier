import Flutter
import UIKit
import UserNotifications
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Les rappels d'apogée (flutter_local_notifications) s'affichent aussi app ouverte.
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "OcrArPlugin") {
      let channel = FlutterMethodChannel(
        name: "com.chatmelier/ocr_ar",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { call, result in
        guard call.method == "reconnaitreTexte" else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard let args = call.arguments as? [String: Any],
              let typedBytes = args["bytes"] as? FlutterStandardTypedData,
              !typedBytes.data.isEmpty else {
          result([])
          return
        }
        let data = typedBytes.data
        DispatchQueue.global(qos: .userInitiated).async {
          guard let cgImage = UIImage(data: data)?.cgImage else {
            DispatchQueue.main.async { result([]) }
            return
          }
          let request = VNRecognizeTextRequest { req, err in
            guard err == nil,
                  let observations = req.results as? [VNRecognizedTextObservation] else {
              DispatchQueue.main.async { result([]) }
              return
            }
            var out: [[String: Any]] = []
            for obs in observations {
              guard let best = obs.topCandidates(1).first else { continue }
              let txt = best.string.trimmingCharacters(in: .whitespacesAndNewlines)
              if txt.isEmpty { continue }
              let bb = obs.boundingBox
              // Vision utilise l'origine bas-gauche → conversion vers haut-gauche [0..1].
              let y0 = max(0.0, min(1.0, 1.0 - bb.maxY))
              let y1 = max(0.0, min(1.0, 1.0 - bb.minY))
              let x0 = max(0.0, min(1.0, bb.minX))
              let x1 = max(0.0, min(1.0, bb.maxX))
              out.append([
                "t": txt,
                "y0": y0,
                "x0": x0,
                "y1": y1,
                "x1": x1,
              ])
            }
            DispatchQueue.main.async { result(out) }
          }
          request.recognitionLevel = .accurate
          request.usesLanguageCorrection = true
          request.recognitionLanguages = ["fr-FR", "en-US", "es-ES", "it-IT"]

          let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
          do {
            try handler.perform([request])
          } catch {
            DispatchQueue.main.async { result([]) }
          }
        }
      }
    }
  }
}
