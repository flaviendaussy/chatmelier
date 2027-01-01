#!/bin/bash
# La Loupe AR devant un faux rayon, sur l'émulateur : ni compte, ni IA, ni donnée réelle. Voir LISEZMOI.md.
set -u
ICI=$(cd "$(dirname "$0")" && pwd); APP=$ICI/../../../app
D=${BANC_AR:-${XDG_RUNTIME_DIR:-/tmp}/banc_ar}; mkdir -p "$D"
A=~/Android/Sdk/platform-tools/adb; P=com.chatmelier.chatmelier.essai
case "${1:-}" in
  rayon)      python3 "$ICI/rayon.py" "$D" ;;
  serveur)    exec python3 -u "$ICI/serveur.py" "$D" ;;
  emulateur)  exec ~/Android/Sdk/emulator/emulator -avd "${2:-medium_phone}" -read-only -no-snapshot-load -no-snapshot-save \
                -no-boot-anim -gpu host -memory 4096 -camera-back virtualscene -virtualscene-poster wall="$D/rayon.png" ;;
  construire) # Un identifiant à part, retiré aussitôt : la vraie application reste intacte à côté.
    cd "$APP" || exit 1
    cp android/app/build.gradle.kts "$D/build.gradle.kts.avant"
    trap 'cp "$D/build.gradle.kts.avant" android/app/build.gradle.kts' EXIT
    sed -i 's/^        applicationId = "com.chatmelier.chatmelier"$/        applicationId = "com.chatmelier.chatmelier.essai"/' android/app/build.gradle.kts
    lourd flutter build apk --profile -t test/_bench/main_essai_loupe.dart --target-platform android-x64 \
      --dart-define=SUPABASE_URL=http://10.0.2.2:8799 --dart-define=SUPABASE_ANON_KEY=essai ;;
  installer)
    $A shell settings put global sys_storage_threshold_max_bytes 50000000; $A shell settings put global sys_storage_threshold_percentage 1
    $A uninstall $P >/dev/null; $A install -g "$APP/build/app/outputs/flutter-apk/app-profile.apk" | tail -1
    $A shell pm grant $P android.permission.CAMERA ;;
  ouvrir)     $A shell am start -n $P/com.chatmelier.chatmelier.MainActivity | tail -1 ;;
  bouger)     # bouger '[[secondes, x cm, y cm, distance cm, lacet°, tangage°], …]'
    python3 "$ICI/balayage.py" "$D/mouvement.mac" "$2" && $A emu automation stop-play; $A emu automation play "$D/mouvement.mac" ;;
  suite)      # suite nom nombre pause : des captures côte à côte dans nom.jpg
    for i in $(seq 1 "$3"); do $A exec-out screencap -p > "$D/$2$i.png"; sleep "$4"; done
    python3 - "$D" "$2" "$3" <<'PY'
import sys
from PIL import Image
d, nom, n = sys.argv[1], sys.argv[2], int(sys.argv[3])
o = Image.new('RGB', (409 * n, 900), (255, 255, 255))
for i in range(n): o.paste(Image.open(f'{d}/{nom}{i + 1}.png').convert('RGB').resize((405, 900)), (i * 409, 0))
o.save(f'{d}/{nom}.jpg', quality=85); print(f'{d}/{nom}.jpg')
PY
    ;;
  seance)     # seance nom : la dernière archive de « Rec », ouverte dans un dossier neuf
    S=/sdcard/Android/data/$P/cache/ar_seances
    z=$($A shell ls -t $S | tr -d '\r' | grep '\.zip$' | head -1); [ -z "$z" ] && { echo "aucune archive"; exit 1; }
    mkdir "$D/$2" && $A exec-out cat "$S/$z" > "$D/$2/s.zip" && cd "$D/$2" && unzip -q s.zip && ls ;;
  *) sed -n '2p' "$0"; grep -oE '^  [a-z]+\)' "$0" | tr -d ' )' | tr '\n' ' '; echo; exit 1 ;;
esac
