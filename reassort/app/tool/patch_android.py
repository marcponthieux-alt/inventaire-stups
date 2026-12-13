"""Complète le projet Android généré par `flutter create` (exécuté dans la CI)."""
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
manifest = root / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
s = manifest.read_text(encoding="utf-8")
s = re.sub(r'android:label="[^"]*"', 'android:label="Réassort Tiroirs"', s, count=1)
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
