"""Package the Tauri output for a release runner. Run from the repository root."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile

TARGETS = {
    "aarch64-apple-darwin": "macos-arm64",
    "x86_64-apple-darwin": "macos-x64",
    "x86_64-pc-windows-msvc": "windows-x64",
}
NOTICES = [Path("LICENSE"), Path("CREDITS.md"), Path("packs/LICENSE-kbsim.txt")]


def package(target, build):
    version = json.loads(Path("package.json").read_text())["version"]
    assert version == json.loads(Path("src-tauri/tauri.conf.json").read_text())["version"]
    output = Path("release")
    output.mkdir(exist_ok=True)
    name = f"Tock-{version}-{TARGETS[target]}"
    if target.endswith("darwin"):
        app = build / "bundle/macos/Tock.app"
        resources = app / "Contents/Resources"
        for notice in NOTICES:
            dest = resources / notice
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(notice, dest)
        subprocess.run(["codesign", "--force", "--sign", "-", str(app)], check=True)
        subprocess.run(["xattr", "-cr", str(app)], check=True)
        subprocess.run(["codesign", "--verify", "--strict", "--deep", str(app)], check=True)
        subprocess.run(["ditto", "-c", "-k", "--keepParent", str(app), str(output / (name + ".zip"))], check=True)
    else:
        installers = list((build / "bundle/msi").glob("*.msi"))
        if len(installers) != 1:
            raise RuntimeError(f"Expected one MSI, found {installers}")
        shutil.copyfile(installers[0], output / (name + ".msi"))
        with ZipFile(output / (name + "-portable.zip"), "w", ZIP_DEFLATED) as archive:
            archive.write(build / "tock.exe", "Tock.exe")
            for notice in NOTICES:
                archive.write(notice, notice.as_posix())


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("target", choices=TARGETS)
    parser.add_argument("--build", type=Path)
    args = parser.parse_args()
    package(args.target, args.build or Path("target") / args.target / "release")
