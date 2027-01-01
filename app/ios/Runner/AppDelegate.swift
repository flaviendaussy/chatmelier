import Flutter
import ImageIO
import UIKit
import UserNotifications
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let lecteurDeTuiles = LecteurDeTuiles()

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
      channel.setMethodCallHandler { [lecteurDeTuiles] call, result in
        if call.method == "prechauffer" {
          lecteurDeTuiles.prechauffer()
          result(nil)
          return
        }
        guard call.method == "lireTuile" else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard let args = call.arguments as? [String: Any],
              let chemin = args["chemin"] as? String,
              let x0 = args["x0"] as? Double, let y0 = args["y0"] as? Double,
              let x1 = args["x1"] as? Double, let y1 = args["y1"] as? Double else {
          result([])
          return
        }
        let echelle = args["echelle"] as? Double ?? 1
        lecteurDeTuiles.lire(chemin, CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), echelle) { result($0) }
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

/// Lit le texte d'une tuile de la photo haute définition du rayon.
///
/// Les coordonnées reçues et rendues sont celles de la photo dans le bon sens, de 0 à 1. La photo redressée reste en
/// mémoire le temps que ses tuiles soient lues, puis s'en va.
final class LecteurDeTuiles {
  private let ouverture = DispatchQueue(label: "chatmelier.ocr.photo", qos: .userInitiated)
  private let lecture = OperationQueue()
  private var cheminOuvert: String?
  private var photo: CGImage?
  private var oubli: DispatchWorkItem?

  init() {
    lecture.maxConcurrentOperationCount = 2
    lecture.qualityOfService = .userInitiated
  }

  /// Une image vide pour rien : la première lecture charge le modèle, autant que ce soit avant la première photo.
  func prechauffer() {
    lecture.addOperation {
      let cadre = CGRect(x: 0, y: 0, width: 64, height: 64)
      guard let toile = CGContext(
        data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
      ), let vide = toile.makeImage() else { return }
      _ = Self.lignes(de: vide, cadre: cadre, dans: cadre.size)
    }
  }

  /// [echelle] : 0,5 lit la zone deux fois plus petite, pour un premier coup d'œil. Le premier élément rendu dit le temps
  /// passé à ouvrir, puis à lire.
  func lire(_ chemin: String, _ zone: CGRect, _ echelle: Double, fini: @escaping ([[String: Any]]) -> Void) {
    lecture.addOperation {
      let lignes = autoreleasepool { () -> [[String: Any]] in
        let debut = DispatchTime.now()
        guard let image = self.ouvrir(chemin) else { return [] }
        let entiere = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let cadre = CGRect(
          x: zone.minX * entiere.width, y: zone.minY * entiere.height,
          width: zone.width * entiere.width, height: zone.height * entiere.height
        ).integral.intersection(entiere)
        guard !cadre.isEmpty, let entier = image.cropping(to: cadre) else { return [] }
        let tuile = echelle < 1 ? Self.reduire(entier, echelle) ?? entier : entier
        let ouverte = DispatchTime.now()
        let lues = Self.lignes(de: tuile, cadre: cadre, dans: entiere.size)
        return [["mesure": [Self.ms(debut, ouverte), Self.ms(ouverte, DispatchTime.now())]]] + lues
      }
      DispatchQueue.main.async { fini(lignes) }
    }
  }

  private static func ms(_ a: DispatchTime, _ b: DispatchTime) -> Int {
    Int((b.uptimeNanoseconds - a.uptimeNanoseconds) / 1_000_000)
  }

  private static func reduire(_ image: CGImage, _ echelle: Double) -> CGImage? {
    let l = Int(Double(image.width) * echelle), h = Int(Double(image.height) * echelle)
    guard l > 0, h > 0, let toile = CGContext(
      data: nil, width: l, height: h, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else { return nil }
    toile.interpolationQuality = .medium
    toile.draw(image, in: CGRect(x: 0, y: 0, width: l, height: h))
    return toile.makeImage()
  }

  private func ouvrir(_ chemin: String) -> CGImage? {
    ouverture.sync { () -> CGImage? in
      oubli?.cancel()
      let travail = DispatchWorkItem { [weak self] in
        self?.photo = nil
        self?.cheminOuvert = nil
      }
      oubli = travail
      ouverture.asyncAfter(deadline: .now() + 3, execute: travail)
      if cheminOuvert == chemin, let ouverte = photo { return ouverte }
      guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: chemin) as CFURL, nil) else { return nil }
      let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: 8192,
      ]
      photo = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
      cheminOuvert = chemin
      return photo
    }
  }

  private static func lignes(de tuile: CGImage, cadre: CGRect, dans photo: CGSize) -> [[String: Any]] {
    let demande = VNRecognizeTextRequest()
    demande.recognitionLevel = .accurate
    demande.usesLanguageCorrection = true
    demande.recognitionLanguages = ["fr-FR", "en-US", "es-ES", "it-IT"]
    demande.minimumTextHeight = 0.008
    do {
      try VNImageRequestHandler(cgImage: tuile, orientation: .up, options: [:]).perform([demande])
    } catch {
      return []
    }
    // Vision compte depuis le bas à gauche de la tuile.
    func x(_ v: CGFloat) -> Double { Double(min(1, max(0, (cadre.minX + v * cadre.width) / photo.width))) }
    func y(_ v: CGFloat) -> Double { Double(min(1, max(0, (cadre.minY + (1 - v) * cadre.height) / photo.height))) }

    return (demande.results ?? []).compactMap { vue -> [String: Any]? in
      guard let lue = vue.topCandidates(1).first else { return nil }
      let texte = lue.string
      var mots: [[Any]] = []
      var debut = texte.startIndex
      while debut < texte.endIndex {
        let fin = texte[debut...].firstIndex(of: " ") ?? texte.endIndex
        if debut < fin, let mot = try? lue.boundingBox(for: debut..<fin) {
          mots.append([String(texte[debut..<fin]), x(mot.boundingBox.minX), x(mot.boundingBox.maxX)])
        }
        debut = fin < texte.endIndex ? texte.index(after: fin) : texte.endIndex
      }
      return [
        "t": texte,
        "y0": y(vue.boundingBox.maxY),
        "x0": x(vue.boundingBox.minX),
        "y1": y(vue.boundingBox.minY),
        "x1": x(vue.boundingBox.maxX),
        "m": mots,
      ]
    }
  }
}
