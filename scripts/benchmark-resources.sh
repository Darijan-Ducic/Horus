#!/bin/zsh
set -euo pipefail
project_dir="${0:A:h:h}"
benchmark_dir="$(mktemp -d -t horus-resources)"
trap 'rm -rf "$benchmark_dir"' EXIT
cd "$project_dir"
source_dir="$project_dir"
if [[ $# -gt 0 ]]; then
    source_ref="$(git rev-parse --verify "$1^{commit}")"
    source_dir="$benchmark_dir/source"
    for source_file in Sources/Webcam/Models/CameraEffectState.swift Sources/Webcam/Models/AudioReactiveRingGeometry.swift Sources/Webcam/Capture/CameraRingRenderer.swift Sources/Webcam/UI/AudioReactiveRingLayer.swift; do
        mkdir -p "$source_dir/${source_file:h}"
        git show "$source_ref:$source_file" > "$source_dir/$source_file"
    done
    print "source=$source_ref"
else
    print "source=working-tree"
fi
swiftc -O "$source_dir/Sources/Webcam/Models/CameraEffectState.swift" "$source_dir/Sources/Webcam/Models/AudioReactiveRingGeometry.swift" "$source_dir/Sources/Webcam/Capture/CameraRingRenderer.swift" "$source_dir/Sources/Webcam/UI/AudioReactiveRingLayer.swift" scripts/benchmark-ring.swift -o "$benchmark_dir/ring-benchmark"
for iteration in 1 2 3; do
    print "iteration=$iteration"
    for mode in quiet speaking preview-quiet preview-speaking; do
        "$benchmark_dir/ring-benchmark" "$mode"
    done
done
