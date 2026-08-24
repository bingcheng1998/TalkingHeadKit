# ``TalkingHeadKit``

Reusable audio-to-talking-head runtime for iOS and macOS.

## Overview

TalkingHeadKit separates the Ditto inference pipeline from application UI and lifecycle code.
Use ``TalkingHeadAudioNormalizer`` to produce canonical PCM, ``TalkingHeadClipPlanner`` to plan
motion generation, and a ``TalkingHeadModelAssetProviding`` implementation to supply versioned
model URLs.

## Topics

### Inputs and planning

- ``TalkingHeadPCM``
- ``TalkingHeadAudioNormalizer``
- ``TalkingHeadClipPlanner``
- ``TalkingHeadModelAssetProviding``
