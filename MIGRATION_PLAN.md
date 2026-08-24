# Migration plan from ditto-ios-test

The migration is incremental. The old app remains runnable at every step and acts as the output
oracle. No phase deletes the app implementation before its framework replacement passes.

## Phase 0 — framework foundation (complete)

- iOS 17/macOS 14 framework settings.
- Mac unit-test target and shared scheme.
- Public errors, input/progress types and model-asset provider.
- Audio normalization and 80/10/70 clip planning.

## Phase 1 — deterministic motion core (complete)

Move `DittoMotionStitch` into `TalkingHeadKit/Motion`.

Completed:

- MotionStitch receives a compiled model URL and validated identity calibration; it has no
  `Bundle.main` dependency.
- Production processing is separate from opt-in legacy golden tests.
- Mac tests cover calibration validation, clipping, smoothing, invalid values and output shapes.
- The real 80-frame Core ML fixture passes transform and stitch cosine/RMSE gates on CPU.
- The rejected keypoint-based controlled blink is not part of MotionStitch.

Gate: existing 80-frame postprocess/transform/stitch cosine and RMSE remain at or above the
recorded iPhone CPU numerical result.

## Phase 2 — renderer (implementation complete)

Move V2.8 Core ML inference and Metal composition into `Rendering`.

- Accept an identity package containing base image, identity feature and source keypoints.
- Accept final driving keypoints per frame; do not load a hard-coded sequence internally.
- Return `CGImage`/pixel buffers without playback policy.
- Add Mac golden tests for selected normal, mouth and difficult frames.

Gate: selected-frame pixel error matches the current app and the 394-frame renderer leaves
memory flat. Then run one iPhone 15 Pro speed check.

## Phase 3 — Audio-to-Motion (complete)

Move Audio Student Quality V3, adapter, LMDM CPU sampler and continuous clip stitching.

- Audio windows are produced from `TalkingHeadPCM` rather than fixture files.
- Model URLs come from the asset provider.
- Random/reference noise is an explicit option with deterministic tests.
- The pipeline consumes `TalkingHeadClipPlan`; no constant `394` may remain in production code.

Gate: the current 15.755-second fixture reproduces all motion frames within recorded tolerances,
with zero missing/duplicated committed frames.

## Phase 4 — public engine (base API complete)

The actor-based generation API, progress events and cancellation are implemented. Versioned
cache keys and offline MP4 export remain independent follow-up tasks.

Gate: a macOS integration test runs bundled PCM through mocked components, and the real fixture
runs end-to-end without app code.

## Phase 5 — thin iOS app (code complete; physical-device gate pending)

`ditto-ios-test` links and embeds the Framework. Its product screen supports default/imported/
recorded audio and audio-master playback. The research screen preserves the legacy oracle.
Default identity remains the only supported visual input until the multi-identity milestone.

## Research branches

- Quality V3 + LMDM + V2.8 remains the accepted baseline.
- Mobile V4 feature and trajectory adapters failed full rendered-motion gates and must not ship.
- V2.9 and V2.10 blink models failed visual gates and must not ship.
- A future Mobile V4 + one-pass Direct Motion Shortcut is isolated behind the same interfaces.
- For the current single identity, deterministic bilateral eye-patch composition may be tested
  as an optional rendering stage; it must be a zero-op outside scheduled blink frames.
