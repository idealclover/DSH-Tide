"""Build the same Flutter app with the HarmonyOS SDK in an isolated tree."""
from pathlib import Path
import json
import os
import re
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "platforms/harmony/ohos"
STAGE = ROOT / ".scratch/harmony/app"
PLATFORM = STAGE / "ohos"
DIST = ROOT / "dist"


def run(command, cwd):
    subprocess.run(command, cwd=cwd, check=True, timeout=1200)


def build():
    home = Path(os.environ["FLUTTER_OHOS_HOME"]).resolve()
    flutter = home / "bin/flutter"
    os.environ["PATH"] = str(home / "bin") + os.pathsep + os.environ["PATH"]
    if not (home / "bin/cache/artifacts/engine/ohos-arm64-release").exists():
        raise SystemExit("Install the HarmonyOS Flutter release engine first.")
    STAGE.mkdir(parents=True, exist_ok=True)
    DIST.mkdir(exist_ok=True)
    packages = STAGE.parent / "packages"
    if not packages.exists():
        packages.symlink_to(ROOT / "packages", target_is_directory=True)
    if packages.resolve() != ROOT / "packages":
        raise ValueError("Unexpected HarmonyOS staging directory")
    for name in ("assets", "lib"):
        dest = STAGE / name
        if dest.is_dir():
            shutil.rmtree(dest)
        shutil.copytree(ROOT / "app" / name, dest)
    spec = ROOT / "app/pubspec.yaml"
    shutil.copyfile(spec, STAGE / "pubspec.yaml")
    shutil.copyfile(ROOT / "platforms/harmony/pubspec.lock", STAGE / "pubspec.lock")
    version, code = re.search(r"(?m)^version: ([0-9.]+)\+(\d+)", spec.read_text()).groups()
    if PLATFORM.exists():
        shutil.rmtree(PLATFORM)
    shutil.copytree(SOURCE, PLATFORM, ignore=shutil.ignore_patterns(
        "oh_modules", "node_modules", ".hvigor", "build", ".idea", "local.properties"))
    metadata = PLATFORM / "AppScope/app.json5"
    app = json.loads(metadata.read_text())
    app["app"].update(versionName=version, versionCode=int(code))
    metadata.write_text(json.dumps(app, ensure_ascii=False, indent=2))
    for path in ("AppScope/resources/base/media/app_icon.png",
                 "entry/src/main/resources/base/media/icon.png"):
        shutil.copyfile(ROOT / "docs/branding/tide.png", PLATFORM / path)
    manifest = PLATFORM / "build-profile.json5"
    template = manifest.read_text()
    signing = os.environ.get("TIDE_HARMONY_SIGNING")
    suffix = "signed" if signing else "unsigned"
    filename = "DSH-Tide-HarmonyOS" + ("" if signing else "-unsigned")
    try:
        if signing:
            config = json.loads(Path(signing).read_text())
            if config.get("name") != "default" or config.get("type") != "HarmonyOS":
                raise ValueError("Expected a single default HarmonyOS signingConfig")
            for k in ("profile", "storeFile", "certpath"):
                value = Path(config["material"][k])
                if not value.is_absolute() or not value.is_file():
                    raise ValueError(f"Missing signing file for {k}")
            manifest.chmod(0o600)
            manifest.write_text(template.replace('"signingConfigs": []',
                '"signingConfigs": ' + json.dumps([config])))
        run([str(flutter), "pub", "get", "--enforce-lockfile"], STAGE)
        run([str(flutter), "build", "hap", "--no-pub", "--release", "--tree-shake-icons",
             "--codesign" if signing else "--no-codesign",
             "--target-platform", "ohos-arm64"], STAGE)
        # assembleApp reruns Flutter's asset build. Without this flag it
        # overwrites the subset fonts in both the final HAP and the APP.
        run(["hvigorw", "assembleApp", "-p", "product=default", "-p", "buildMode=release",
             "--no-daemon", "-p", "FLUTTER_TARGET=lib/main.dart", "-p", "TARGET_PLATFORM=ohos-arm64",
             "-p", "TREE_SHAKE_ICONS=true"], PLATFORM)
        for folder, ext in [("entry/build/default", "hap"), ("build", "app")]:
            out = PLATFORM / folder / "outputs/default"
            package, = out.glob(f"*-{suffix}.{ext}")
            shutil.copyfile(package, DIST / f"{filename}.{ext}")
    finally:
        manifest.write_text(template)


if __name__ == "__main__":
    build()
