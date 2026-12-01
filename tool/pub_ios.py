#!/usr/bin/env python3
"""La pub sur iPhone, allumée ou coupée d'un seul geste (01/12/2026).

    python3 tool/pub_ios.py etat
    python3 tool/pub_ios.py couper      # l'état de la sortie sur l'App Store
    python3 tool/pub_ios.py activer     # le jour où la pub revient

Flavien, 01/12 : aucun suivi déclaré pour la sortie, « mais faut se souvenir de le remettre quand
on mettra la pub ». Quatre endroits doivent dire la même chose, sinon Apple refuse l'app, ou l'app
plante en demandant un suivi dont `Info.plist` n'a pas la phrase :

  1. `lib/features/monetization/pub_compilee.dart` — la constante `surIphone` ;
  2. `ios/Runner/Info.plist` — `NSUserTrackingUsageDescription` ;
  3. `ios/Runner/*.lproj/InfoPlist.strings` — la même phrase, en quatre langues ;
  4. `ios/Runner/PrivacyInfo.xcprivacy` — `NSPrivacyTracking` et les données de la pub.

Ce script les écrit tous. `test/features/pub_ios_coherente_test.dart` refuse qu'ils se contredisent.
"""
import re
import sys
from pathlib import Path

APP = Path(__file__).resolve().parents[1] / 'app'
CONSTANTE = APP / 'lib/features/monetization/pub_compilee.dart'
PLIST = APP / 'ios/Runner/Info.plist'
MANIFESTE = APP / 'ios/Runner/PrivacyInfo.xcprivacy'

CLE = 'NSUserTrackingUsageDescription'
PHRASES = {
    'fr': "Avec votre accord, les courtes vidéos qui offrent des questions au sommelier seront choisies pour vous. Sans lui, elles restent anonymes ; rien d'autre ne change dans l'app.",
    'en': "With your permission, the short videos that give you extra questions for the sommelier will be chosen for you. Without it, they stay anonymous; nothing else in the app changes.",
    'es': "Con tu permiso, los vídeos cortos que regalan preguntas al sumiller se elegirán para ti. Sin él, siguen siendo anónimos; nada más cambia en la app.",
    'it': "Con il tuo consenso, i brevi video che regalano domande al sommelier saranno scelti per te. Senza, restano anonimi; nient'altro cambia nell'app.",
}

F, A, P = 'AppFunctionality', 'Analytics', 'ThirdPartyAdvertising'
# Les données que l'app collecte : (type Apple, lié à la personne, sert au suivi, finalités). Le même
# tableau que la fiche de l'App Store (SORTIE_APP_STORE.md § 5), jeton de notification compris.
TOUJOURS = [
    ('EmailAddress', True, False, [F]),
    ('Name', True, False, [F]),
    ('PhoneNumber', True, False, [F]),
    ('PhotosorVideos', True, False, [F]),
    ('OtherUserContent', True, False, [F]),
    ('CustomerSupport', True, False, [F]),
    ('PreciseLocation', True, False, [F]),
    ('UserID', True, False, [F, A]),
    ('ProductInteraction', True, False, [A]),
    ('CrashData', True, False, [F]),
    ('OtherDiagnosticData', True, False, [F]),
]
# Sans la pub, l'identifiant de l'appareil n'est que le jeton des notifications (FCM, APNs).
SANS_PUB = [('DeviceID', True, False, [F])]
AVEC_PUB = [
    ('DeviceID', True, True, [F, P]),
    ('CoarseLocation', False, False, [P, A]),
    ('AdvertisingData', True, False, [P, A]),
]
DOMAINES_DE_SUIVI = ['googleads.g.doubleclick.net']

# Ce que l'app et ses greffons lisent du système, et pourquoi (ITMS-91053).
ACCES = [
    ('UserDefaults', 'CA92.1'),     # les préférences de l'app (shared_preferences)
    ('FileTimestamp', 'C617.1'),    # les fichiers de l'app (photos gardées, cache des étiquettes)
    ('DiskSpace', 'E174.1'),        # vérifier la place avant d'écrire une photo
    ('SystemBootTime', '35F9.1'),   # mesurer une durée entre deux événements de l'app
]


def manifeste(avec_pub):
    def donnee(t):
        nom, lie, suivi, finalites = t
        return f"""		<dict>
			<key>NSPrivacyCollectedDataType</key>
			<string>NSPrivacyCollectedDataType{nom}</string>
			<key>NSPrivacyCollectedDataTypeLinked</key>
			<{'true' if lie else 'false'}/>
			<key>NSPrivacyCollectedDataTypeTracking</key>
			<{'true' if suivi else 'false'}/>
			<key>NSPrivacyCollectedDataTypePurposes</key>
			<array>
""" + ''.join(f"				<string>NSPrivacyCollectedDataTypePurpose{f}</string>\n" for f in finalites) + """			</array>
		</dict>
"""

    def acces(a):
        return f"""		<dict>
			<key>NSPrivacyAccessedAPIType</key>
			<string>NSPrivacyAccessedAPICategory{a[0]}</string>
			<key>NSPrivacyAccessedAPITypeReasons</key>
			<array>
				<string>{a[1]}</string>
			</array>
		</dict>
"""
    domaines = ('	<array>\n' + ''.join(f'		<string>{d}</string>\n' for d in DOMAINES_DE_SUIVI) + '	</array>') if avec_pub else '	<array/>'
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<!-- Écrit par tool/pub_ios.py : ne pas modifier à la main. -->
<plist version="1.0">
<dict>
	<key>NSPrivacyTracking</key>
	<{'true' if avec_pub else 'false'}/>
	<key>NSPrivacyTrackingDomains</key>
{domaines}
	<key>NSPrivacyCollectedDataTypes</key>
	<array>
{''.join(donnee(t) for t in TOUJOURS + (AVEC_PUB if avec_pub else SANS_PUB))}	</array>
	<key>NSPrivacyAccessedAPITypes</key>
	<array>
{''.join(acces(a) for a in ACCES)}	</array>
</dict>
</plist>
"""


def appliquer(avec_pub):
    u = CONSTANTE.read_text()
    u, n = re.subn(r'(static const bool surIphone = )(true|false);', rf'\g<1>{"true" if avec_pub else "false"};', u)
    assert n == 1, 'surIphone introuvable'
    CONSTANTE.write_text(u)

    u = re.sub(rf'\t<key>{CLE}</key>\n\t<string>[^<]*</string>\n', '', PLIST.read_text())
    if avec_pub:
        repere = '\t<key>NSPhotoLibraryUsageDescription</key>\n'
        assert repere in u
        u = u.replace(repere, f'\t<key>{CLE}</key>\n\t<string>{PHRASES["fr"]}</string>\n' + repere, 1)
    PLIST.write_text(u)

    for langue, phrase in PHRASES.items():
        p = APP / f'ios/Runner/{langue}.lproj/InfoPlist.strings'
        u = re.sub(rf'"{CLE}" = "[^"]*";\n', '', p.read_text())
        p.write_text(u + (f'"{CLE}" = "{phrase}";\n' if avec_pub else ''))

    MANIFESTE.write_text(manifeste(avec_pub))


def etat():
    return 'surIphone = true' in CONSTANTE.read_text()


if __name__ == '__main__':
    geste = sys.argv[1] if len(sys.argv) > 1 else 'etat'
    if geste == 'activer':
        appliquer(True)
        print("""La pub est allumée sur iPhone. Il reste, à la main :
  1. App Store Connect → Confidentialité de l'app : déclarer l'identifiant de l'appareil (suivi), la
     localisation approximative et les données publicitaires (SORTIE_APP_STORE.md § 5), sinon Apple refuse.
  2. AdMob → Confidentialité et messages : publier le message RGPD pour l'app iOS.
  3. Console → Réglages → politique_pub : "videos": true, "annonce_tous_les": 12.
  4. Vérifier, ce jour-là, la liste des domaines de suivi dans la documentation de Google.
  5. privacy.html et support.html : remettre la section sur les publicités.
  6. Monter la version, construire, soumettre.""")
    elif geste == 'couper':
        appliquer(False)
        print('La pub est coupée sur iPhone : ni suivi, ni SDK, ni phrase dans Info.plist.')
    elif geste == 'etat':
        print('allumée' if etat() else 'coupée')
    else:
        sys.exit(__doc__)
