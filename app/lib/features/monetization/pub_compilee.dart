/// La pub existe-t-elle dans ce binaire ? Décidé à la construction, pas depuis la console.
///
/// **Ne pas modifier à la main** : `python3 tool/pub_ios.py activer | couper | etat` règle d'un coup
/// cette constante, `Info.plist`, ses traductions et le manifeste de confidentialité, et un essai
/// (`test/features/pub_ios_coherente_test.dart`) refuse qu'ils se contredisent.
///
/// Sur iPhone, coupée depuis le 01/12/2026 : la fiche de l'App Store ne déclare aucun suivi, et un
/// réglage à distance ne doit pas pouvoir rallumer la pub dans une app qui ne l'a pas déclarée.
/// **Le jour où la pub revient : `python3 tool/pub_ios.py activer`** (Flavien, 01/12 : « faut se
/// souvenir de le remettre quand on mettra la pub »).
class PubCompilee {
  PubCompilee._();

  static const bool surIphone = false;
  static const bool surAndroid = true;
}
