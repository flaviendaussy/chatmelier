import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:network_info_plus/network_info_plus.dart';
import '../../features/cellar/domain/cellar.dart';
import '../../l10n/app_localizations.dart';
import '../utils/app_logger.dart';
import '../utils/langue.dart';

enum ProximityMatchType { wifi, gps }

class CellarProximityMatch {
  final Cellar cellar;
  final ProximityMatchType matchType;
  final double? distanceMeters;
  final String? wifiSsid;
  final String explanation;

  const CellarProximityMatch({
    required this.cellar,
    required this.matchType,
    this.distanceMeters,
    this.wifiSsid,
    required this.explanation,
  });

  String formatExplanation(AppLocalizations? l10n) {
    if (l10n != null) {
      if (matchType == ProximityMatchType.wifi && wifiSsid != null) {
        return l10n.proximityWifi(wifiSsid!);
      } else if (matchType == ProximityMatchType.gps && distanceMeters != null) {
        final distStr = distanceMeters! < 1000
            ? '${distanceMeters!.toStringAsFixed(0)} m'
            : '${aUneDecimale(distanceMeters! / 1000)} km';
        return l10n.proximityGps(distStr);
      }
    }
    return explanation;
  }
}

class DistantCellarCheck {
  final bool isDistant;
  final double? distanceKm;
  final String? warningMessage;
  final String? wifiSsid;
  final String? otherCellarName;
  final String? targetCellarName;

  const DistantCellarCheck({
    required this.isDistant,
    this.distanceKm,
    this.warningMessage,
    this.wifiSsid,
    this.otherCellarName,
    this.targetCellarName,
  });

  String formatWarning(AppLocalizations? l10n) {
    if (l10n != null) {
      if (wifiSsid != null && otherCellarName != null) {
        return l10n.distantCellarWifiWarning(wifiSsid!, otherCellarName!);
      } else if (distanceKm != null && targetCellarName != null) {
        final distStr = '${distanceKm! > 10 ? distanceKm!.round() : aUneDecimale(distanceKm!)} km';
        return l10n.distantCellarGpsWarning(distStr, targetCellarName!);
      }
    }
    return warningMessage ?? '';
  }
}

class CellarLocationService {
  static final NetworkInfo _networkInfo = NetworkInfo();

  /// Retrieve current connected Wi-Fi SSID (clean of surrounding quotes)
  static Future<String?> getCurrentWifiSsid() async {
    if (kIsWeb) return null;
    try {
      final rawSsid = await _networkInfo.getWifiName();
      if (rawSsid == null || rawSsid.isEmpty || rawSsid == '<unknown ssid>') return null;
      // Strip surrounding quotes that Android/iOS may return e.g. "\"Livebox-1234\""
      return rawSsid.replaceAll(RegExp(r'^"|"$'), '').trim();
    } catch (e) {
      debugPrint('CellarLocationService.getCurrentWifiSsid notice: $e');
      return null;
    }
  }

  /// Retrieve current GPS Position safely with permission handling
  static Future<Position?> getCurrentPosition() async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return null;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          return null;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        return null;
      }

      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 4),
        ),
      );
    } catch (e) {
      debugPrint('CellarLocationService.getCurrentPosition notice: $e');
      return null;
    }
  }

  /// La position, seulement si la personne l'a déjà permise : rien n'est demandé. Pour
  /// proposer sans déranger (les cartes des lieux proches, K6).
  static Future<Position?> positionSansDemander() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.always && permission != LocationPermission.whileInUse) return null;
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 4)),
      );
    } catch (e) {
      debugPrint('CellarLocationService.positionSansDemander notice: $e');
      return null;
    }
  }

  /// Calculate distance between two coordinates in meters
  static double calculateDistanceMeters(
    double startLatitude,
    double startLongitude,
    double endLatitude,
    double endLongitude,
  ) {
    try {
      return Geolocator.distanceBetween(
        startLatitude,
        startLongitude,
        endLatitude,
        endLongitude,
      );
    } catch (_) {
      // Fallback: Haversine formula
      const earthRadius = 6371000.0; // meters
      final dLat = (endLatitude - startLatitude) * (pi / 180.0);
      final dLon = (endLongitude - startLongitude) * (pi / 180.0);

      final a = sin(dLat / 2) * sin(dLat / 2) +
          cos(startLatitude * (pi / 180.0)) *
              cos(endLatitude * (pi / 180.0)) *
              sin(dLon / 2) *
              sin(dLon / 2);
      final c = 2 * atan2(sqrt(a), sqrt(1 - a));
      return earthRadius * c;
    }
  }

  /// Evaluates whether the user is physically at or close to a specific cellar
  static Future<CellarProximityMatch?> findProximityCellar({
    required List<Cellar> cellars,
    String? currentCellarId,
  }) async {
    if (cellars.isEmpty) return null;

    // 1. Check Wi-Fi SSID Match (100% confidence)
    final currentWifi = await getCurrentWifiSsid();
    if (currentWifi != null && currentWifi.isNotEmpty) {
      for (final c in cellars) {
        if (c.wifiSsid != null && c.wifiSsid!.trim().isNotEmpty) {
          final targetSsid = c.wifiSsid!.trim().toLowerCase();
          if (targetSsid == currentWifi.toLowerCase()) {
            // Ni le nom de la cave, ni celui du réseau : le journal n'a pas à les connaître (25/12).
            AppLogger.info('LOCATION', 'Cave reconnue par le Wi-Fi');
            return CellarProximityMatch(
              cellar: c,
              matchType: ProximityMatchType.wifi,
              wifiSsid: currentWifi,
              explanation: 'Connecté au Wi-Fi "$currentWifi"',
            );
          }
        }
      }
    }

    // 2. Check GPS Coordinates Geofencing
    final position = await getCurrentPosition();
    if (position != null) {
      Cellar? closestCellar;
      double closestDistance = double.infinity;

      for (final c in cellars) {
        if (c.latitude != null && c.longitude != null) {
          final dist = calculateDistanceMeters(
            position.latitude,
            position.longitude,
            c.latitude!,
            c.longitude!,
          );

          final maxRadius = (c.radiusMeters > 0 ? c.radiusMeters : 300).toDouble();
          if (dist <= maxRadius && dist < closestDistance) {
            closestDistance = dist;
            closestCellar = c;
          }
        }
      }

      if (closestCellar != null) {
        final distStr = closestDistance < 1000
            ? '${closestDistance.toStringAsFixed(0)} m'
            : '${aUneDecimale(closestDistance / 1000)} km';
        AppLogger.info('LOCATION', 'Cave reconnue par la position ($distStr)');
        return CellarProximityMatch(
          cellar: closestCellar,
          matchType: ProximityMatchType.gps,
          distanceMeters: closestDistance,
          explanation: 'Position GPS détectée à $distStr',
        );
      }
    }

    return null;
  }

  /// Checks if the target cellar is far from the user's current location
  static Future<DistantCellarCheck> checkDistantCellar({
    required Cellar targetCellar,
    List<Cellar> allCellars = const [],
  }) async {
    // 1. Check Wi-Fi discrepancy: If connected to a known Wi-Fi of ANOTHER cellar
    final currentWifi = await getCurrentWifiSsid();
    if (currentWifi != null && currentWifi.isNotEmpty) {
      for (final other in allCellars) {
        if (other.id != targetCellar.id &&
            other.wifiSsid != null &&
            other.wifiSsid!.trim().toLowerCase() == currentWifi.toLowerCase()) {
          return DistantCellarCheck(
            isDistant: true,
            wifiSsid: other.wifiSsid,
            otherCellarName: other.displayName,
            targetCellarName: targetCellar.displayName,
            warningMessage:
                'Vous êtes actuellement connecté au Wi-Fi "${other.wifiSsid}" associé à votre autre cave "${other.displayName}".',
          );
        }
      }
    }

    // 2. Check GPS discrepancy
    if (targetCellar.latitude != null && targetCellar.longitude != null) {
      final pos = await getCurrentPosition();
      if (pos != null) {
        final distMeters = calculateDistanceMeters(
          pos.latitude,
          pos.longitude,
          targetCellar.latitude!,
          targetCellar.longitude!,
        );

        // Distance threshold for warning: > 5 km (or 5x radius)
        const thresholdMeters = 5000.0;
        if (distMeters > thresholdMeters) {
          final distKm = distMeters / 1000.0;
          return DistantCellarCheck(
            isDistant: true,
            distanceKm: distKm,
            targetCellarName: targetCellar.displayName,
            warningMessage:
                'Vous êtes actuellement situé à environ ${distKm.toStringAsFixed(distKm > 10 ? 0 : 1)} km de "${targetCellar.displayName}".',
          );
        }
      }
    }

    return const DistantCellarCheck(isDistant: false);
  }
}
