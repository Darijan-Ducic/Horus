# Stronger Voice Ring Implementation Plan

**Goal:** Make the existing white Clean Signal ring more visible during ordinary speech, with slightly longer quiet marks and speaking strokes.

**Architecture:** Tune the shared vector geometry used by both the desktop camera and saved video. Preserve the microphone envelope, noise floor, recorded audio gain, visibility gates and capture startup. Increase reserved outer padding to contain the longer artwork at every camera size.

**Tech Stack:** Swift, Core Graphics, AppKit, XCTest, stable-signed macOS app.

## Chosen tuning

At the reference 220-point face, quiet stroke length becomes **0.8** points, speaking strokes range **8–38** points, and visual activity uses `pow(level, 0.55)`. The same ordinary level of 0.35 therefore reaches about 56% of the quiet-to-maximum excursion instead of 48%. Padding becomes **45** and maximum centerline outset **43.5**, containing the 5.5-point gap, 38-point stroke and rounded cap. Face diameters remain 150–360, default 220. All artwork stays white; silence stays still and Microphone Off hides it.

## Steps

- [x] Update existing geometry, placement and native-layer fixtures for longer strokes and the 310-point reference panel. Add one behavioral ordinary-speech case that fails with the previous response curve.
- [x] Run only that case against the previous production geometry: 80 per-spoke response assertions failed at47.96% versus the required>55% excursion.
- [x] In `AudioReactiveRingGeometry.swift`, set padding45, outset43.5, resting length0.8, visual exponent0.55 and speaking length `8 + 30 * pow(envelope, 1.35)`. Preserve all packet/timing/capture logic.
- [x] Run `swift test` including decoded MP4, source gates and complete-stroke clipping checks:233 tests,0 failures. Review exact changes and update current usage documentation.
- [x] Build/sign version1.13.3(33), quit only the idle installed Horus, and install the exact same-signer bundle. Verify native Ready state and all source settings.
- [x] Record measured results and limitations and commit this bounded change locally. The prior final physical-microphone acceptance remains separate.
