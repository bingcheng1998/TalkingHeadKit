# TalkingHeadKit handoff

This file is the starting point for a lower-context coding agent. Read `AGENTS.md`, `README.md`
and `MIGRATION_PLAN.md` first.

Model-quality or architecture work must also read
`../ditto-talkinghead/swift/ORIGINAL_QUALITY_ROADMAP.md`. The roadmap owns quality targets;
this handoff owns safe product engineering around the accepted baseline.

## Accepted architecture — do not redesign casually

- Quality V3 Audio Student, Adapter scale 0.40.
- LMDM: 80 frames, 50 DDIM steps, CPU-only for numerical stability.
- Continuous clips: 10-frame overlap, 70-frame stride, raw-motion crossfade, seam smoothing.
- MotionStitch: CPU-only and injected identity calibration.
- Renderer V2.8: dynamic 21x3 keypoints, Core ML `.all`, 512x512 Metal compositor.
- Generate all motion before playback; use audio time as the video clock.
- Identity is pre-registered and single-person. Never advertise arbitrary-photo support.

Rejected production candidates: Mobile V4, V2.9 blink, V2.10 blink. Do not copy them into the
app or relax their historical gates.

## What is already verified automatically

- Audio conversion to mono 16 kHz.
- Duration-derived clip plans, including the 394-frame 80/10/70 layout.
- MotionStitch transform/stitch golden metrics with the real model.
- Four representative V2.8 output frames by exact pixel checksum on Mac CPU.
- Quality V3, Adapter and all 50 LMDM steps against real numerical fixtures.
- Full 15.755-second audio produces exactly 394 finite keypoint frames.
- Public Engine converts a real audio file and renders a 512x512 image.
- Generic arm64 iPhone Framework and App builds.
- Legacy Ditto Swift/Metal implementations are outside the App folder in
  `../bac/ditto-ios-test-legacy` and remain only as research references.

## Safe delegated tasks

### 1. Model download and cache (highest product value)

Implement a `TalkingHeadModelAssetProviding` actor backed by Application Support. Download a
versioned manifest and five model archives, verify byte size and SHA-256, unpack to a temporary
directory, then atomically promote the complete version. Keep the last working version until the
new set is fully verified. Add mocked-network Mac tests for resume, checksum mismatch, truncated
archive, cancellation and rollback. Do not change any inference class.

Acceptance: a cold install reports deterministic byte progress; a second launch performs no
network request; corrupt content cannot reach Core ML; an interrupted update still launches the
previous model set.

### 2. Motion/cache layer

Cache final `TalkingHeadMotionSequence` by SHA-256(normalized PCM + identity version + model set
version + pipeline version). Store a small manifest and little-endian Float32 payload using atomic
replacement. Validate count, finite values, checksum and FPS on read. Add LRU eviction and clear.

Acceptance: the second default-audio run skips Audio-to-Motion and produces bit-identical motion;
truncated cache is discarded and recomputed; renderer output is unchanged.

### 3. MP4 export

Add an exporter outside `TalkingHeadEngine`: 512x512, 25 FPS H.264 with normalized audio muxed
through AVAssetWriter. Render one frame at a time; never retain all CGImages. Support cancellation
and remove incomplete temporary files. Photos permission belongs in the App, only at save time.

Acceptance: exactly one video sample per motion frame; A/V duration difference below 40 ms;
cancel leaves no partial user-visible file; live preview remains audio-mastered.

### 4. Playback observability

Add a structured playback summary in the App: expected/rendered unique frames, skipped frames,
maximum skip, render p50/p95, preparation stages, peak available memory and audio completion.
Coalesce per-frame logs; print one final `DITTO_TALKING_HEAD_SUMMARY` block.

Acceptance: metrics do not alter scheduling; no catch-up loop renders stale frames; mouth sync
still follows `AVAudioPlayer.currentTime`.

### 5. App UI polish

Add recording duration, imported-audio metadata, error recovery and accessibility labels. Keep
the product screen thin. Do not move AVAudioSession, document picker or recorder into Framework.

## Tasks requiring research-level ownership

- Multi-identity training and source image registration.
- Any replacement of Quality V3 or LMDM.
- DDIM step reduction, ANE execution or schedule changes.
- Blink generation/renderer design.
- Teeth/detail retraining.

## Commands before handoff

```bash
cd TalkingHeadKit
xcrun xcodebuild test -quiet -project TalkingHeadKit.xcodeproj \
  -scheme TalkingHeadKit -destination 'platform=macOS,arch=arm64'

cd ../ditto-ios-test
xcrun xcodebuild build -quiet -project ditto-ios-test.xcodeproj \
  -scheme ditto-ios-test -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath /private/tmp/DittoThinAppDerived \
  CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES
```
