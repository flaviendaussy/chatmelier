import 'dart:async';
import 'dart:io';

import 'package:chatmelier/features/notifications/data/inscription_push.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// L'identifiant de notification n'existe que si la personne a permis les notifications (25/12). La Play Console et la page
/// de confidentialité le disent ; ces essais le tiennent.
class _Telephone {
  bool compte = true, permises = false, horsLigne = false;
  String? jeton = 'jeton-1';

  /// Ce que le serveur connaît, et ce que Firebase garde.
  final auServeur = <String>{};
  bool firebaseAllume = false;
  int jetonsLus = 0;

  late InscriptionPush push = InscriptionPush(
    connecte: () => compte,
    permises: () async => permises,
    lireLeJeton: () async {
      jetonsLus++;
      firebaseAllume = true;
      return jeton;
    },
    inscrire: (j) async => horsLigne ? throw const SocketException('hors ligne') : auServeur.add(j),
    oublier: (j) async => horsLigne ? throw const SocketException('hors ligne') : auServeur.remove(j),
    eteindre: () async => firebaseAllume = false,
  );

  /// L'app se relance : la mémoire repart de zéro, le téléphone garde ses préférences.
  Future<void> relancer() async {
    push = InscriptionPush(
      connecte: push.connecte,
      permises: push.permises,
      lireLeJeton: push.lireLeJeton,
      inscrire: push.inscrire,
      oublier: push.oublier,
      eteindre: push.eteindre,
    );
    await push.reprendre();
    await push.accorder();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Telephone t;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    t = _Telephone();
  });

  test('app neuve, notifications jamais demandées : aucun jeton, ni à la connexion ni aux lancements suivants', () async {
    t.compte = false;
    await t.relancer();
    t.compte = true;
    await t.push.accorder(); // la connexion
    await t.relancer();
    await t.push.effacer(); // la déconnexion
    expect(t.jetonsLus, 0);
    expect(t.firebaseAllume, isFalse);
    expect(t.auServeur, isEmpty);
  });

  test('permises : le téléphone s\'inscrit, et se réinscrit à chaque lancement', () async {
    t.compte = false;
    await t.relancer();
    t
      ..compte = true
      ..permises = true;
    await t.push.accorder();
    expect(t.auServeur, {'jeton-1'});
    t.auServeur.clear();
    await t.relancer();
    expect(t.auServeur, {'jeton-1'});
  });

  test('coupées dans les réglages : le serveur oublie, Firebase aussi ; rouvertes : tout revient', () async {
    t.permises = true;
    await t.relancer();
    t.permises = false;
    await t.push.accorder(); // le retour dans l'app
    expect(t.auServeur, isEmpty);
    expect(t.firebaseAllume, isFalse);
    final lus = t.jetonsLus;
    await t.relancer();
    expect(t.jetonsLus, lus, reason: 'une fois oublié, rien ne se recrée');
    t
      ..permises = true
      ..jeton = 'jeton-2';
    await t.push.accorder();
    expect(t.auServeur, {'jeton-2'}, reason: 'pas l\'ancien, que Firebase a effacé');
  });

  test('coupées hors ligne : on réessaie au lancement suivant', () async {
    t.permises = true;
    await t.relancer();
    t
      ..permises = false
      ..horsLigne = true;
    await t.push.accorder();
    expect(t.auServeur, {'jeton-1'});
    t.horsLigne = false;
    await t.relancer();
    expect(t.auServeur, isEmpty);
    expect(t.firebaseAllume, isFalse);
  });

  test('une version d\'avant l\'avait inscrit sans permission : il s\'efface à la mise à jour', () async {
    t
      ..auServeur.add('jeton-1')
      ..firebaseAllume = true;
    await t.relancer();
    expect(t.auServeur, isEmpty);
    expect(t.firebaseAllume, isFalse);
  });

  test('une version d\'avant l\'avait inscrit avec permission : rien ne change pour lui', () async {
    t
      ..auServeur.add('jeton-1')
      ..permises = true;
    await t.relancer();
    expect(t.auServeur, {'jeton-1'});
    expect(t.firebaseAllume, isTrue);
  });

  test('déconnexion : oublié, et le compte suivant s\'inscrit avec le même téléphone', () async {
    t.permises = true;
    await t.relancer();
    await t.push.effacer();
    expect(t.auServeur, isEmpty);
    expect(t.firebaseAllume, isTrue, reason: 'les notifications restent permises');
    await t.push.accorder();
    expect(t.auServeur, {'jeton-1'});
  });

  test('l\'inscription dont la réponse s\'est perdue s\'oublie quand même', () async {
    t.permises = true;
    await t.push.reprendre();
    t.horsLigne = true;
    await t.push.accorder();
    t
      ..horsLigne = false
      ..auServeur.add('jeton-1'); // le serveur, lui, l'avait reçue
    await t.push.effacer();
    expect(t.auServeur, isEmpty);
  });

  test('iPhone : le jeton arrive après la permission, par Firebase', () async {
    t
      ..compte = true
      ..permises = true
      ..jeton = null;
    await t.relancer();
    expect(t.auServeur, isEmpty);
    await t.push.accorder(nouveau: 'jeton-apple');
    expect(t.auServeur, {'jeton-apple'});
  });

  test('Firebase rappelle pendant qu\'on efface : rien ne se rallume', () async {
    t.permises = true;
    await t.relancer();
    t.permises = false;
    final effacement = t.push.accorder();
    unawaited(t.push.accorder(nouveau: 'jeton-surprise'));
    await effacement;
    await t.push.accorder();
    expect(t.auServeur, isEmpty);
    expect(t.firebaseAllume, isFalse);
  });

  test('un invité, ou personne de connecté : rien', () async {
    t
      ..compte = false
      ..permises = true;
    await t.relancer();
    await t.push.accorder(nouveau: 'jeton-1');
    expect(t.auServeur, isEmpty);
    expect(t.jetonsLus, 0);
  });

  test('Android et iPhone : Firebase ne crée rien tout seul au lancement', () {
    final manifeste = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifeste, matches(RegExp(r'firebase_messaging_auto_init_enabled"\s+android:value="false"')));
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, matches(RegExp(r'<key>FirebaseMessagingAutoInitEnabled</key>\s*<false/>')));
  });
}
