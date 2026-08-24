# TalkingHeadKit

Reusable Apple-platform runtime for the Ditto talking-head port. The framework owns audio
normalization, motion planning, model loading, Audio-to-Motion and rendering. Consumer apps own
UI, permissions, recording controls and playback lifecycle. Cache and movie export are future
extensions, not current capabilities.

## Current baseline

- Dynamic framework with iOS 17 and macOS 14 minimum deployment targets.
- Only iOS, iOS Simulator and macOS are supported during the initial port.
- No production model binaries are stored in this repository.
- Models are supplied through `TalkingHeadModelAssetProviding`, allowing bundled, downloaded or
  test-double assets without changing the pipeline.
- The first public identity type intentionally supports pre-registered identity packages only.
  Passing an arbitrary photo is not supported until source registration and a multi-identity
  renderer exist.

Implemented and Mac-tested:

- Mono 16 kHz Float32 audio normalization using `AVAudioConverter`.
- Duration-derived 25 FPS frame counts.
- Ditto's 80-frame clips, 10-frame overlap and 70-frame committed stride.
- Versioned model-asset names and safe directory/bundle lookup.
- Public errors, progress stages and input types.
- Injected, thread-safe MotionStitch with validated identity calibration and real-model golden test.
- V2.8 identity package, Core ML renderer and Framework-owned Metal compositor.
- Quality V3 encoder, Adapter 0.40 and numerically safe CPU LMDM sampler.
- Arbitrary-duration offline Audio-to-Motion with cancellation and structured progress.
- Public `TalkingHeadEngine`, tested from a real audio file through a 512x512 output frame.
- Full 15.755-second integration test produces exactly 394 finite motion frames.

## Build and test

```bash
xcrun xcodebuild test \
  -project TalkingHeadKit.xcodeproj \
  -scheme TalkingHeadKit \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath /private/tmp/TalkingHeadKitDerived \
  CODE_SIGNING_ALLOWED=NO

xcrun xcodebuild build \
  -project TalkingHeadKit.xcodeproj \
  -scheme TalkingHeadKit \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /private/tmp/TalkingHeadKitIOSDerived \
  CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES
```

Mac tests are the default development loop. Physical iPhone testing is reserved for Core ML
compute-unit behavior, memory, thermals, AVAudioSession and final visual/audio synchronization.

The real MotionStitch model regression automatically uses a sibling `ditto-ios-test` checkout.
In another directory layout, point it at the legacy resources explicitly:

```bash
DITTO_LEGACY_APP_ROOT=/path/to/ditto-ios-test/ditto-ios-test \
xcrun xcodebuild test -project TalkingHeadKit.xcodeproj -scheme TalkingHeadKit \
  -destination 'platform=macOS,arch=arm64'
```

## Public integration

Create a `TalkingHeadEngineConfiguration` with a model provider and the pre-registered identity
directories. Then call:

```swift
let sequence = try await engine.prepare(audio: .file(audioURL))
let frame = try await engine.render(sequence: sequence, frame: frameIndex)
```

`prepare` accepts any audio duration and normalizes file inputs to mono 16 kHz. The current
renderer identity is fixed; arbitrary-photo support is intentionally rejected.

## Integration status

`ditto-ios-test` now links the Framework for its product screen. Legacy research files live in
`../bac/ditto-ios-test-legacy` as an oracle and are outside the App target.

See `MIGRATION_PLAN.md` for the ordered migration and acceptance gates.
