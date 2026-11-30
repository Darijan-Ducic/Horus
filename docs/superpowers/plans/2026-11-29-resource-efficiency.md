# Resource Efficiency Implementation Plan

**Goal:** Remove redundant rendering/allocation work while preserving current quality and recording behavior.

**Architecture:** Retain the existing recording/capture queues and media formats. Cache the immutable quiet ring as Core Image artwork instead of wrapping its bitmap each frame; reuse native preview paths while exact silence remains visually identical. Use a typed shape/rectangle key for the existing camera-mask cache. Keep caches bounded to current geometry and invalidate correctly on resize, speech and visibility changes.

**Tech Stack:** Swift, Core Image/Core Graphics, AppKit/Core Animation, XCTest, synthetic H.264/AAC tests.

## Tasks

- [x] Audit real callsites and run an optimized standalone 600-frame raster/upload benchmark on baseline sources. Baseline component CPU quiet0.369087s / speaking0.650389s; wall0.668958s /0.880696s. Save repeatable benchmark source in scripts after implementation review.
- [x] Add tests asserting repeated silent preview updates reuse the same path, while speech/time, resizing and Off/On still update artwork. Add ring-raster equivalence and quiet-image reuse coverage.
- [x] Update CameraRingRenderer quiet caching and context invalidation without changing approved paths, alpha/color rendering, scale or placement; update AudioReactiveRingLayer to skip only identical quiet artwork while retaining polling.
- [x] Replace MovieRecorder mask string cache key with exact typed CameraShape/CGRect equality, preserving all mask invalidation and pixel results.
- [x] Run optimized before/after component benchmark and full swift test suite. Inspect decoded Retina cadence and all source/voice/mute/composite tests; obtain independent read-only review.
- [ ] Bump to1.14.1(36), build with the stable signing identity, install a single app copy, exercise native Ready/start/stop and restore Camera/Microphone/Mac Audio On. Record exact evidence and limits.
- [ ] Commit reviewed work and verification, push authorized private main after deployment checks, verify remote SHA and clean status.

## Scope limit

ScreenCaptureKit queue depth remains5. Apple documents that fewer queued frames save memory but reduce tolerance for processing stalls: https://developer.apple.com/documentation/screencapturekit/scstreamconfiguration/queuedepth . A separate real-stream experiment would be required before changing that setting. This pass changes no fps/bitrate/resolution/audio policy and adds no settings.
