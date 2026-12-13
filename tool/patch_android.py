"""Applies Turbo Share's Android setup to the project made by `flutter create`:
manifest (permissions, service, FileProvider), Kotlin sources, icons,
res/xml/file_paths.xml, minSdk 26 and the androidx.core dependency."""
import pathlib
import re
import shutil
import sys

app = pathlib.Path(sys.argv[1]).resolve()
root = pathlib.Path(__file__).resolve().parent.parent
src = root / "platform" / "android"
main = app / "android" / "app" / "src" / "main"

shutil.copyfile(src / "AndroidManifest.xml", main / "AndroidManifest.xml")
print("[ok] AndroidManifest.xml")

acts = list(main.rglob("MainActivity.kt")) + list(main.rglob("MainActivity.java"))
if not acts:
    sys.exit("MainActivity not found")
act = acts[0]
pkg_match = re.search(r"^package\s+([\w.]+)", act.read_text(encoding="utf-8"), re.M)
pkg = pkg_match.group(1) if pkg_match else "com.m7mdov.turbo_share"
kdir = act.parent
if act.suffix == ".java":
    act.unlink()
for name in ("MainActivity.kt", "TransferService.kt"):
    code = (src / "kotlin" / name).read_text(encoding="utf-8")
    code = re.sub(r"^package\s+[\w.]+", "package " + pkg, code, count=1, flags=re.M)
    (kdir / name).write_text(code, encoding="utf-8")
    print("[ok]", kdir / name)

res_src = src / "res"
res_dst = main / "res"
for f in res_src.rglob("*"):
    if f.is_file():
        d = res_dst / f.relative_to(res_src)
        d.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(f, d)
print("[ok] res (icons + file_paths.xml)")

for name in ("build.gradle.kts", "build.gradle"):
    g = app / "android" / "app" / name
    if not g.exists():
        continue
    s = g.read_text(encoding="utf-8")
    s = s.replace("flutter.minSdkVersion", "26")
    s = re.sub(r"minSdk\s*=\s*\d+", "minSdk = 26", s)
    s = re.sub(r"minSdkVersion\s+\d+", "minSdkVersion 26", s)
    if "androidx.core:core" not in s:
        if name.endswith(".kts"):
            s += '\ndependencies {\n    implementation("androidx.core:core:1.13.1")\n}\n'
        else:
            s += "\ndependencies {\n    implementation 'androidx.core:core:1.13.1'\n}\n"
    g.write_text(s, encoding="utf-8")
    print("[ok]", g)
