#!/usr/bin/env bash
# Captures Godot's actual viewport. Requires an existing X11 display (Xvfb in CI).
# No headless renderer, reconstructed artwork, or image-generation substitute.
set -euo pipefail

sunwake_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
sunwake_output="${1:-$sunwake_root/captures/ci}"
sunwake_godot="${GODOT_BIN:-godot}"
sunwake_views="${SUNWAKE_CAPTURE_VIEWS:-flight station yard}"

if [[ -z "${DISPLAY:-}" ]]; then
  printf '%s\n' 'A real X11 display is required. Run this script inside xvfb-run or a desktop session.' >&2
  exit 2
fi

mkdir -p "$sunwake_output/screenshots" "$sunwake_output/logs"
sunwake_output="$(cd -- "$sunwake_output" && pwd)"
"$sunwake_godot" --version > "$sunwake_output/engine.txt"
git -C "$sunwake_root" rev-parse HEAD > "$sunwake_output/revision.txt"
if command -v glxinfo >/dev/null 2>&1; then
  glxinfo -B > "$sunwake_output/renderer.txt" 2>&1
fi

for sunwake_view in $sunwake_views; do
  if [[ ! "$sunwake_view" =~ ^[a-z][a-z0-9_-]*$ ]]; then
    printf 'Invalid capture view: %s\n' "$sunwake_view" >&2
    exit 2
  fi
  sunwake_png="$sunwake_output/screenshots/$sunwake_view.png"
  timeout 60 "$sunwake_godot" --path "$sunwake_root" \
    --display-driver x11 --rendering-method gl_compatibility \
    --rendering-driver opengl3 --audio-driver Dummy \
    --resolution 1440x810 --fixed-fps 60 --disable-vsync --quit-after 120 \
    -- --test "--view=$sunwake_view" "--capture=$sunwake_png" \
    2>&1 | tee "$sunwake_output/logs/capture_$sunwake_view.log"
  test -s "$sunwake_png"
done

# Check the real captured PNG containers and record exact provenance. These
# checks establish file validity and dimensions, not visual or artistic quality.
python3 - "$sunwake_output" <<'PY'
import hashlib
import json
import pathlib
import struct
import sys

output = pathlib.Path(sys.argv[1])
captures = []
for image_path in sorted((output / "screenshots").glob("*.png")):
    data = image_path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR":
        raise SystemExit(f"Invalid PNG capture: {image_path}")
    width, height = struct.unpack(">II", data[16:24])
    if width < 320 or height < 180:
        raise SystemExit(f"Unexpected capture dimensions: {image_path}: {width}x{height}")
    captures.append({
        "file": str(image_path.relative_to(output)),
        "width": width,
        "height": height,
        "sha256": hashlib.sha256(data).hexdigest(),
    })
if not captures:
    raise SystemExit("No viewport captures were produced")
manifest = {
    "revision": (output / "revision.txt").read_text().strip(),
    "engine": (output / "engine.txt").read_text().strip(),
    "source": "Godot game viewport captured after RenderingServer.frame_post_draw",
    "display": "X11 (CI uses Xvfb and Mesa software OpenGL)",
    "timing": "Fixed 60 FPS capture timing; not a performance measurement",
    "captures": captures,
}
(output / "capture_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
print(json.dumps(manifest, indent=2))
PY
