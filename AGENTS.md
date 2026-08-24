# Instructions for coding agents

Read `README.md` and `MIGRATION_PLAN.md` before editing.

## Product boundary

- This target is a reusable framework. Do not import SwiftUI or add app screens, pickers,
  permission prompts or global `AVAudioSession` policy.
- Prefer Foundation, CoreGraphics, AVFoundation, CoreML and Metal APIs that compile on both
  iOS 17 and macOS 14.
- Never use `Bundle.main` inside inference code. Resolve resources through an injected provider
  or a caller-supplied URL.
- Do not embed or commit Core ML weights. Production assets are large and independently
  versioned/downloadable.
- Do not claim arbitrary-photo support. V2.8 is a single-identity renderer.

## Test discipline

- Every duration, tensor-shape, cache or orchestration change needs a Mac unit test.
- Numerical ports need a small golden fixture and explicit cosine/RMSE tolerances.
- Run the macOS tests and generic arm64 iOS build from `README.md`.
- A successful compile is not a physical-device performance result; label it accurately.
- Keep the current app implementation as the oracle until the framework passes the full
  394-frame fixture comparison.

## Architecture

- Public API types belong in `TalkingHeadKit/API`.
- Audio decoding/resampling belongs in `Audio`.
- Clip orchestration and cancellation belong in `Pipeline`.
- Core ML wrappers belong in `Models` and accept `TalkingHeadModelAssetProviding`.
- Motion postprocessing and stitching belong in `Motion`.
- Core ML renderer and Metal composition belong in `Rendering`.
- App-specific playback and UI remain outside the framework.
