"""Complète le projet Android généré par `flutter create` (exécuté dans la CI)."""
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
manifest = root / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
s = manifest.read_text(encoding="utf-8")
s = re.sub(r'android:label="[^"]*"', 'android:label="Alice Réassort Tiroirs"', s, count=1)
manifest.write_text(s, encoding="utf-8")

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

# Icône « Alice Réassort Tiroirs » (générée par tool/make_icon.py)
import shutil
icons = pathlib.Path(__file__).parent / "icon"
res = root / "android" / "app" / "src" / "main" / "res"
for d in icons.glob("mipmap-*"):
    for f in d.glob("*.png"):
        (res / d.name).mkdir(parents=True, exist_ok=True)
        shutil.copy(f, res / d.name / f.name)
(res / "mipmap-anydpi-v26").mkdir(parents=True, exist_ok=True)
(res / "mipmap-anydpi-v26" / "ic_launcher.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <background android:drawable="@color/ic_launcher_background"/>\n'
    '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
    '</adaptive-icon>\n', encoding="utf-8")
(res / "values").mkdir(parents=True, exist_ok=True)
(res / "values" / "ic_launcher_background.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
    '    <color name="ic_launcher_background">#00000000</color>\n</resources>\n', encoding="utf-8")
