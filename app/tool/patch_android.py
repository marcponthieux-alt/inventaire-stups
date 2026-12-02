"""Complète le projet Android généré par `flutter create` (exécuté dans la CI).

- autorisations : internet, appareil photo
- trafic HTTP local autorisé (serveur du PC sur le Wi-Fi)
- nom affiché de l'application
- visibilité de WhatsApp (Android 11+)
"""
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
manifest = root / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
s = manifest.read_text(encoding="utf-8")

perms = (
    '    <uses-permission android:name="android.permission.INTERNET"/>\n'
    '    <uses-permission android:name="android.permission.CAMERA"/>\n'
)
if "android.permission.INTERNET" not in s:
    s = s.replace("<application", perms + "    <application", 1)

s = re.sub(r'android:label="[^"]*"', 'android:label="Inventaire Stups"', s, count=1)
if "usesCleartextTraffic" not in s:
    s = s.replace("<application", '<application\n        android:usesCleartextTraffic="true"', 1)

wa = (
    '        <package android:name="com.whatsapp"/>\n'
    '        <package android:name="com.whatsapp.w4b"/>\n'
    '        <intent>\n'
    '            <action android:name="android.intent.action.VIEW"/>\n'
    '            <data android:scheme="whatsapp"/>\n'
    '        </intent>\n'
    '        <intent>\n'
    '            <action android:name="android.intent.action.SEND"/>\n'
    '            <data android:mimeType="text/plain"/>\n'
    '        </intent>\n'
)
if "com.whatsapp" not in s:
    if "<queries>" in s:
        s = s.replace("<queries>", "<queries>\n" + wa, 1)
    else:
        s = s.replace("</manifest>", "    <queries>\n" + wa + "    </queries>\n</manifest>", 1)

manifest.write_text(s, encoding="utf-8")
print(s)

# ML Kit : les modèles chinois/japonais/coréens/devanagari ne sont pas embarqués (alphabet latin seulement)
rules = root / "android" / "app" / "proguard-rules.pro"
rules.write_text(
    "-keep class com.google.mlkit.** { *; }\n"
    "-keep class com.google.android.gms.internal.mlkit_vision_** { *; }\n"
    "-keep class com.google_mlkit_** { *; }\n"
    "-dontwarn com.google.mlkit.vision.text.chinese.**\n"
    "-dontwarn com.google.mlkit.vision.text.devanagari.**\n"
    "-dontwarn com.google.mlkit.vision.text.japanese.**\n"
    "-dontwarn com.google.mlkit.vision.text.korean.**\n",
    encoding="utf-8",
)


# Analyse « lint » d'Android désactivée pour la version finale (plante sur certaines versions des outils)
for name in ("build.gradle.kts", "build.gradle"):
    g = root / "android" / "app" / name
    if g.exists():
        t = g.read_text(encoding="utf-8")
        if "checkReleaseBuilds" not in t:
            if name.endswith(".kts"):
                t += ("\nandroid {\n    lint {\n        checkReleaseBuilds = false\n        abortOnError = false\n    }\n"
                      "    buildTypes {\n        getByName(\"release\") {\n"
                      "            isMinifyEnabled = false\n            isShrinkResources = false\n        }\n    }\n}\n")
            else:
                t += ("\nandroid {\n    lint {\n        checkReleaseBuilds false\n        abortOnError false\n    }\n"
                      "    buildTypes {\n        release {\n            minifyEnabled false\n            shrinkResources false\n        }\n    }\n}\n")
            g.write_text(t, encoding="utf-8")
        break

# minSdk 24 (mobile_scanner 7 demande au moins 23)
for name in ("build.gradle.kts", "build.gradle"):
    g = root / "android" / "app" / name
    if g.exists():
        t = g.read_text(encoding="utf-8")
        t = re.sub(r"minSdk(Version)?\s*=?\s*flutter\.minSdkVersion", lambda m: "minSdk = 24" if name.endswith(".kts") else "minSdkVersion 24", t)
        g.write_text(t, encoding="utf-8")
        break
