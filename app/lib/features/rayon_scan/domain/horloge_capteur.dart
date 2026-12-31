/// Ramène l'heure d'un capteur à celle de l'application.
///
/// Android livre les mesures du gyroscope par paquets, jusqu'à 430 ms de retard mesurées dans un magasin : l'heure
/// d'arrivée étale le mouvement au mauvais endroit. L'heure du capteur est la bonne, à un décalage constant près,
/// celui de la mesure arrivée le plus vite.
class HorlogeCapteur {
  int? _decalageUs;
  int _dernierUs = -1;
  int _dernierRecuUs = 0;

  DateTime heure(DateTime capteur, DateTime recu) {
    final c = capteur.microsecondsSinceEpoch, r = recu.microsecondsSinceEpoch;
    // Un capteur qui ne donne pas l'heure (toujours la même, ou qui recule) : on garde celle de l'arrivée.
    if (c <= _dernierUs) return recu;
    // Les deux horloges peuvent dériver un peu : le décalage remonte doucement, et redescend tout de suite.
    final derive = ((r - _dernierRecuUs) * 2e-4).round();
    final d = _decalageUs;
    _decalageUs = d == null || (r - c) - d > 2000000 || r - c < d + derive ? r - c : d + derive;
    _dernierUs = c;
    _dernierRecuUs = r;
    return DateTime.fromMicrosecondsSinceEpoch(c + _decalageUs!);
  }
}
