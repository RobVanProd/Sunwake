#!/usr/bin/env bash
# Captures Godot's actual viewport. Requires an existing X11 display (Xvfb in CI).
# No headless renderer, reconstructed artwork, or image-generation substitute.
set -euo pipefail

sunwake_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
sunwake_output="${1:-$sunwake_root/captures/ci}"
sunwake_godot="${GODOT_BIN:-godot}"
sunwake_views="${SUNWAKE_CAPTURE_VIEWS:-flight station yard ship}"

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

# Replay the complete mission through real game input and capture its native
# checkpoint views. This is a sequence of screenshots, not a continuous video.
# Preserve the baseline provenance and any partial journey evidence on failure.
sunwake_journey_status=0
timeout 180 "$sunwake_godot" --path "$sunwake_root" \
  --display-driver x11 --rendering-method gl_compatibility \
  --rendering-driver opengl3 --audio-driver Dummy \
  --resolution 1440x810 --fixed-fps 60 --disable-vsync \
  --script "$sunwake_root/scripts/capture_suite.gd" \
  -- --test "--output=$sunwake_output/journey" \
  2>&1 | tee "$sunwake_output/logs/capture_journey.log" || sunwake_journey_status=$?

# Check the real captured PNG containers and record exact provenance. These
# checks establish file validity and dimensions, not visual or artistic quality.
python3 - "$sunwake_output" "$sunwake_journey_status" <<'PY'
import hashlib
import json
import pathlib
import re
import struct
import sys

output = pathlib.Path(sys.argv[1])
engine_errors = []
warning_count = 0
engine_error_pattern = re.compile(r"^(?:ERROR|SCRIPT ERROR):")
for log_path in sorted((output / "logs").glob("capture_*.log")):
    for line_number, line in enumerate(log_path.read_text(errors="replace").splitlines(), 1):
        if engine_error_pattern.match(line):
            engine_errors.append({
                "file": str(log_path.relative_to(output)),
                "line": line_number,
                "message": line,
            })
        elif line.startswith("WARNING:"):
            warning_count += 1
captures = []
png_paths = sorted(
    image_path
    for directory in (output / "screenshots", output / "journey")
    for image_path in directory.rglob("*.png")
)
for image_path in png_paths:
    data = image_path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR":
        raise SystemExit(f"Invalid PNG capture: {image_path}")
    width, height = struct.unpack(">II", data[16:24])
    if width < 320 or height < 180:
        raise SystemExit(f"Unexpected capture dimensions: {image_path}: {width}x{height}")
    captures.append({
        "file": str(image_path.relative_to(output)),
        "kind": "static view" if image_path.parent.name == "screenshots" else "scripted journey checkpoint",
        "width": width,
        "height": height,
        "sha256": hashlib.sha256(data).hexdigest(),
    })
if not captures:
    raise SystemExit("No viewport captures were produced")
journey_manifest = output / "journey" / "capture_manifest.json"
manifest = {
    "revision": (output / "revision.txt").read_text().strip(),
    "engine": (output / "engine.txt").read_text().strip(),
    "source": "Godot game viewport captured after RenderingServer.frame_post_draw",
    "display": "X11 (CI uses Xvfb and Mesa software OpenGL)",
    "timing": "Fixed 60 Hz simulation; checkpoint screenshots, not a continuous recording or performance measurement",
    "captures": captures,
    "render_validation": {
        "passed": int(sys.argv[2]) == 0 and not engine_errors,
        "engine_error_count": len(engine_errors),
        "engine_errors": engine_errors,
        "warning_count": warning_count,
        "rule": "Native capture logs must contain no lines beginning ERROR: or SCRIPT ERROR:. WARNING: lines do not fail this gate.",
    },
    "journey": {
        "exit_status": int(sys.argv[2]),
        "manifest": str(journey_manifest.relative_to(output)) if journey_manifest.exists() else None,
        "manifest_sha256": hashlib.sha256(journey_manifest.read_bytes()).hexdigest() if journey_manifest.exists() else None,
    },
}
(output / "capture_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
print(json.dumps(manifest, indent=2))
if engine_errors:
    print(f"Capture validation failed: {len(engine_errors)} engine errors in native capture logs; manifest and images preserved.", file=sys.stderr)
    raise SystemExit(1)
PY
exit "$sunwake_journey_status"
