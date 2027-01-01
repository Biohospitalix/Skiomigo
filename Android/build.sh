#!/bin/bash
# Produit Skiomigo.apk : ressources, jeu Godot, application Java, signature locale.
set -eu
cd "$(dirname "$0")"
mkdir -p .local
if [[ -d .local/amazon-corretto-17.jdk ]]; then export JAVA_HOME="$PWD/.local/amazon-corretto-17.jdk/Contents/Home"; fi
if [[ -d .local/sdk ]]; then export ANDROID_HOME="$PWD/.local/sdk"; fi
: "${GODOT:?Indiquer Godot 4.8.0 dans GODOT}" "${ANDROID_HOME:?Indiquer le SDK Android dans ANDROID_HOME}"
export GRADLE_USER_HOME="${GRADLE_USER_HOME:-$PWD/.local/gradle}"
python3 assets.py
# Le moteur lit le jeu exporté dans les ressources de l'APK. Un script invalide arrête la compilation.
"$GODOT" --headless --path jeu --import > .local/godot.log 2>&1 || true
"$GODOT" --headless --path jeu --export-pack Android ../.local/jeu.zip >> .local/godot.log 2>&1
if grep -E "SCRIPT ERROR|SHADER ERROR|Parse Error" -A2 .local/godot.log; then exit 1; fi
rm -rf .local/assets/.godot
unzip -q -o .local/jeu.zip -d .local/assets
if [[ ! -e .local/local.jks ]]; then
 umask 077
 openssl rand -hex 32 > .local/password
 "$JAVA_HOME/bin/keytool" -genkeypair -keystore .local/local.jks -storepass:file .local/password -alias skiomigo -keyalg RSA -keysize 3072 -validity 10000 -dname "CN=Skiomigo Android Local"
fi
"${GRADLE:-gradle}" -p "$PWD" assembleRelease --project-cache-dir "$PWD/.local/gradle-projet" --console=plain -q ${ABIS:+-Pabis=$ABIS}
"$(ls -d "$ANDROID_HOME"/build-tools/* | tail -1)/apksigner" verify .local/gradle-sortie/outputs/apk/release/Skiomigo-release.apk
cp .local/gradle-sortie/outputs/apk/release/Skiomigo-release.apk "${SORTIE:-Skiomigo.apk}"
