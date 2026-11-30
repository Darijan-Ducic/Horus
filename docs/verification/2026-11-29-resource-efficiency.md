# Resource efficiency — Horus 1.14.1 (36)

## Changes and preserved behavior

The quiet recording ring reuses its complete immutable CIImage, including placement. Its CGContext is reused when integer raster dimensions match; exact local geometry changes still invalidate artwork and update stroke width. Speech clears obsolete quiet-image references before drawing. The native preview keeps polling at30Hz for voice/visibility changes but skips rebuilding an identical silent 80-stroke path. The camera-mask cache uses exact typed shape/CGRect equality instead of formatting a string for every composed frame.

Capture remains60fps target with real timestamps, the same Retina envelope, bitrate and color configuration, and the same independent microphone/Mac Audio pipeline. Camera min/default/max and the approved white artwork are unchanged. Stream queue depth remains5 to retain current stall tolerance. [Apple documents the queue depth memory/backpressure tradeoff](https://developer.apple.com/documentation/screencapturekit/scstreamconfiguration/queuedepth).

## Regression evidence

- Renderer cache regressions failed on original code (8assertion failures); the preview build counter separately failed three assertions on original behavior. These exercise actual avoided work rather than relying on CAShapeLayer path identity, which can remain identical even after a redundant rebuild.
- Final `swift test`: **251tests, zero failures**,80.524seconds. Includes exact unencoded raster comparisons against the original renderer at150/220/360points,1×/2×, fractional movement/resize, quiet/voice/hidden transitions; independent source switches, decoded AAC/H.264, backpressure tails, start/cancel and Studio geometry.
- Synthetic Retina2940×1912 decode: camera overlay59.15fps(maxPTSgap0.0450s), screen-only59.90fps(maxPTSgap0.0417s). These are adaptive results on this machine, not a fixed cadence guarantee.
- Independent read-only review found no correctness issue in caching, geometry invalidation, visibility, mask keys or benchmark reporting.

## Component benchmark

Reproduce with `./scripts/benchmark-resources.sh 0840999` for baseline and `./scripts/benchmark-resources.sh` for the current tree. Both use the same optimized synthetic harness with generated ring artwork, a Core Image render target,30warmup iterations, and three fresh-process repetitions per mode. Speaking starts from quiet to include the real cache transition. No devices are opened, screen content captured or audio played.

Medians across three runs:

| Component | Work per run | Baseline CPU seconds | Optimized CPU seconds | Baseline wall seconds | Optimized wall seconds |
|---|---:|---:|---:|---:|---:|
| Recording ring, quiet |600renders|0.932640|0.752485|1.452617|1.448317|
| Recording ring, speaking |600renders|1.799322|1.245323|3.081736|1.740510|
| Native preview, quiet |6000updates|0.027408|0.000803|0.032497|0.000861|
| Native preview, speaking |6000updates|0.064076|0.070837|0.066604|0.077057|

These measurements establish less redundant component work, especially silent path construction; they do **not** establish a whole-app CPU/battery percentage. Speaking preview arithmetic is unchanged; its small measured slowdown illustrates run variability. PeakRSS includes initialization and unrelated benchmark scaffolding: recording quiet median31.21→27.89MB, speaking30.36→31.95MB. The mixed memory results do not support an overall RAM-reduction claim. GPU utilization and energy were not profiled. A single installed idle sample before changes reported0.0%CPU and15568KiBRSS; this is not a sustained average or complete GPU/IOSurface footprint.

## Release and native check

Stable-certificate release build passed (10.19 seconds). Strict bundle signature validation passed and its designated requirement matches the existing installation. The new signed build reports1.14.1(36).

Installation/native acceptance is pending: the computer-use service currently reports `cgWindowNotFound` for Horus, Finder and Preview. The current installed1.14.0 process remains running; it was not killed. The user has been asked to reopen Horus visibly so it can quit normally before replacement. No new capture was started and no privacy settings changed. No private media is included in this repository.
