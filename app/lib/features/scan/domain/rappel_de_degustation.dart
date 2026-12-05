import '../../../shared/utils/langue.dart';

/// Quand rappeler de noter un vin retenu pour plus tard (05/12).
enum RappelDeDegustation {
  deuxHeures('2h'),
  ceSoir('ce_soir'),
  demainMatin('demain'),
  sans('sans');

  final String code;
  const RappelDeDegustation(this.code);

  static RappelDeDegustation? depuis(String? code) => RappelDeDegustation.values.where((r) => r.code == code).firstOrNull;

  /// Sans choix retenu : le lendemain à 11 h pour un vin du soir (à partir de 19 h), sinon dans deux heures.
  static RappelDeDegustation parDefaut(DateTime maintenant) =>
      maintenant.hour >= 19 ? RappelDeDegustation.demainMatin : RappelDeDegustation.deuxHeures;

  String get libelle => switch (this) {
        deuxHeures => tr('Dans 2 h', 'In 2 h'),
        ceSoir => tr('Ce soir 21 h', 'Tonight 9 pm'),
        demainMatin => tr('Demain 11 h', 'Tomorrow 11 am'),
        sans => tr('Sans rappel', 'No reminder'),
      };

  /// L'heure du rappel, ou nulle. « Ce soir 21 h » passé 21 h devient le lendemain soir ; « Demain 11 h » avant
  /// 10 h reste le jour même (comme le rappel du lendemain matin de la cave).
  DateTime? cible(DateTime maintenant) => switch (this) {
        deuxHeures => maintenant.add(const Duration(hours: 2)),
        ceSoir => maintenant.hour >= 21
            ? DateTime(maintenant.year, maintenant.month, maintenant.day + 1, 21)
            : DateTime(maintenant.year, maintenant.month, maintenant.day, 21),
        demainMatin => maintenant.hour < 10
            ? DateTime(maintenant.year, maintenant.month, maintenant.day, 11)
            : DateTime(maintenant.year, maintenant.month, maintenant.day + 1, 11),
        sans => null,
      };
}
