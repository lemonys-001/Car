"""Install the Godot editor and export templates for the CI build."""
import os
import pathlib
import sys
import urllib.request
import zipfile

platform = sys.argv[1]
root = pathlib.Path(os.environ.get("RUNNER_TEMP", ".")) / "godot"
root.mkdir(parents=True, exist_ok=True)
base = "https://github.com/godotengine/godot/releases/download/4.3-stable/"
editor = {"windows": "Godot_v4.3-stable_win64.exe.zip", "linux": "Godot_v4.3-stable_linux.x86_64.zip"}[platform]
for filename in [editor, "Godot_v4.3-stable_export_templates.tpz"]:
    archive = root / filename
    urllib.request.urlretrieve(base + filename, archive)
    if filename == editor:
        with zipfile.ZipFile(archive) as z:
            z.extractall(root)
    else:
        if platform == "windows":
            destination = pathlib.Path(os.environ["APPDATA"]) / "Godot/export_templates/4.3.stable"
        else:
            destination = pathlib.Path.home() / ".local/share/godot/export_templates/4.3.stable"
        destination.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(archive) as z:
            for member in z.infolist():
                if member.filename.startswith("templates/") and not member.is_dir():
                    target = destination / pathlib.PurePosixPath(member.filename).name
                    target.write_bytes(z.read(member))
if platform == "linux":
    (root / "Godot_v4.3-stable_linux.x86_64").chmod(0o755)
