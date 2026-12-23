#!/bin/bash
# Tải mô hình đo xa gần (Depth Anything V2 Small, Apache 2.0) từ kho chính thức của Apple, ghim đúng một phiên bản.
set -euo pipefail
B=https://huggingface.co/apple/coreml-depth-anything-v2-small/resolve/cfef6f6f2a70783dedc0bfae40cecbc2052285d3/DepthAnythingV2SmallF16P8.mlpackage
D="$(dirname "$0")/../NangFilm/Resources/XaGan.mlpackage"
for f in Manifest.json Data/com.apple.CoreML/model.mlmodel Data/com.apple.CoreML/weights/weight.bin; do
  mkdir -p "$(dirname "$D/$f")"
  [ -s "$D/$f" ] && continue
  curl -fsSL --retry 8 --retry-delay 20 --retry-all-errors -o "$D/$f.tam" "$B/$f"; mv "$D/$f.tam" "$D/$f"
done
cat "$D/Manifest.json"; du -sh "$D"; shasum -a 256 "$D/Data/com.apple.CoreML/weights/weight.bin"
