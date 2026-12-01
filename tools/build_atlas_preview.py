"""Export a playable offline review copy. Requires Godot 4.7.2 and its export templates."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=("web", "android"))
    parser.add_argument("output", type=Path)
    parser.add_argument("--web-template", type=Path)
    parser.add_argument("--android-compatibility", action="store_true", help="Use OpenGL ES on Android emulators without a working Vulkan surface")
    args = parser.parse_args()
    output = args.output.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    godot = os.environ.get("GODOT_BIN", "godot")
    with tempfile.TemporaryDirectory(prefix="empire-preview-") as work:
        project = Path(work)
        for file in ("project.godot", "main.tscn", "main.gd", "main.gd.uid", "icon.svg", "icon.svg.import"):
            shutil.copyfile(ROOT / file, project / file)
        shutil.copytree(ROOT / "empire", project / "empire", ignore=shutil.ignore_patterns("tests", "build.json"))
        (project / "empire/data/online.json").write_text('{"server_url":""}\n')
        config = (project / "project.godot").read_text().replace('config/name="Empire World"', 'config/name="Empire World Atlas Preview"')
        if args.platform == "android" and args.android_compatibility:
            config = config.replace('renderer/rendering_method="mobile"', 'renderer/rendering_method="gl_compatibility"\nrenderer/rendering_method.mobile="gl_compatibility"')
        (project / "project.godot").write_text(config)
        presets = (ROOT / "export_presets.cfg").read_text()
        if args.web_template:
            presets = presets.replace('[preset.1.options]', '[preset.1.options]\ncustom_template/release="' + args.web_template.resolve().as_posix() + '"')
        presets = presets.replace('architectures/x86_64=false', 'architectures/x86_64=true')
        presets = presets.replace('package/unique_name="com.example.$genname"', 'package/unique_name="fun.empworld.atlaspreview"')
        (project / "export_presets.cfg").write_text(presets)
        subprocess.run([godot, "--headless", "--path", work, "--editor", "--import"], check=True)
        mode, preset = ("--export-release", "Firefox") if args.platform == "web" else ("--export-debug", "Android")
        subprocess.run([godot, "--headless", "--path", work, mode, preset, str(output)], check=True)


if __name__ == "__main__":
    main()
