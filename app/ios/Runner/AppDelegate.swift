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
          request.minimumTextHeight = 0.012

          let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
          do {
            try handler.perform([request])
          } catch {
            DispatchQueue.main.async { result([]) }
          }
        }
      }
    }

    if let detRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "DetecteurArPlugin") {
      let detChannel = FlutterMethodChannel(
        name: "com.chatmelier/detecteur_ar",
        binaryMessenger: detRegistrar.messenger()
      )
      detChannel.setMethodCallHandler { call, result in
        guard call.method == "detecterBouteilles" || call.method == "analyserTrameAr" else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard let args = call.arguments as? [String: Any],
              let typedBytes = args["bytes"] as? FlutterStandardTypedData,
              !typedBytes.data.isEmpty else {
          if call.method == "analyserTrameAr" {
            result(["boites": [], "lignes": []])
          } else {
            result([])
          }
          return
        }
        let data = typedBytes.data
        let fusion = (call.method == "analyserTrameAr")
        DispatchQueue.global(qos: .userInitiated).async {
          guard let cgImage = UIImage(data: data)?.cgImage else {
            DispatchQueue.main.async {
              result(fusion ? ["boites": [], "lignes": []] : [])
            }
            return
          }
          var boitesOut: [[String: Double]] = []
          var lignesOut: [[String: Any]] = []

          let rectRequest = VNDetectRectanglesRequest { req, err in
            guard err == nil,
                  let observations = req.results as? [VNRectangleObservation] else {
              return
            }
            for obs in observations {
              let bb = obs.boundingBox
              // Vision utilise l'origine bas-gauche → conversion vers haut-gauche [0..1].
              let lx0 = max(0.0, min(1.0, Double(bb.minX)))
              let lx1 = max(0.0, min(1.0, Double(bb.maxX)))
              let ly0 = max(0.0, min(1.0, 1.0 - Double(bb.maxY)))
              let ly1 = max(0.0, min(1.0, 1.0 - Double(bb.minY)))
              let lw = lx1 - lx0
              let lh = ly1 - ly0
              if lw > 0.36 || lh < 0.04 || lw < 0.025 { continue }
              let x0 = max(0.0, lx0 - lw * 0.08)
              let x1 = min(1.0, lx1 + lw * 0.08)
              let y0 = max(0.0, ly0 - lh * 0.65)
              let y1 = min(1.0, ly1 + lh * 0.25)
              boitesOut.append([
                "x0": x0,
                "y0": y0,
                "x1": x1,
                "y1": y1,
                "ly0": ly0,
                "ly1": ly1,
                "s": Double(obs.confidence),
              ])
            }
            boitesOut.sort { ($0["s"] ?? 0.0) > ($1["s"] ?? 0.0) }
            if boitesOut.count > 24 { boitesOut = Array(boitesOut.prefix(24)) }
          }
          rectRequest.minimumAspectRatio = 0.28
          rectRequest.maximumAspectRatio = 1.0
          rectRequest.minimumSize = 0.035
          rectRequest.maximumObservations = 24
          rectRequest.minimumConfidence = 0.50
          rectRequest.quadratureTolerance = 25.0

          let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
          if fusion {
            let textRequest = VNRecognizeTextRequest { req, err in
              guard err == nil,
                    let observations = req.results as? [VNRecognizedTextObservation] else {
                return
              }
              for obs in observations {
                guard let best = obs.topCandidates(1).first else { continue }
                let txt = best.string.trimmingCharacters(in: .whitespacesAndNewlines)
                if txt.isEmpty { continue }
                let bb = obs.boundingBox
                lignesOut.append([
                  "t": txt,
                  "y0": max(0.0, min(1.0, 1.0 - bb.maxY)),
                  "x0": max(0.0, min(1.0, bb.minX)),
                  "y1": max(0.0, min(1.0, 1.0 - bb.minY)),
                  "x1": max(0.0, min(1.0, bb.maxX)),
                ])
              }
            }
            textRequest.recognitionLevel = .accurate
            textRequest.usesLanguageCorrection = true
            textRequest.recognitionLanguages = ["fr-FR", "en-US", "es-ES", "it-IT"]
            textRequest.minimumTextHeight = 0.012
            do {
              try handler.perform([rectRequest, textRequest])
            } catch {
            }
            DispatchQueue.main.async {
              result(["boites": boitesOut, "lignes": lignesOut])
            }
          } else {
            do {
              try handler.perform([rectRequest])
            } catch {
            }
            DispatchQueue.main.async { result(boitesOut) }
          }
        }
      }
    }
  }
}
