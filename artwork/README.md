# PuffPuff artwork

The Finder icon and size preview use the bundled PufferRuntime.usdz model. The small app representations omit ornament and frame the face more closely. PuffPuffSettings.png uses a separate near-frontal studio view of that same model, with both fins breaking the edge of a small circular water lens. Its 256 px canvas oversamples the 41 pt header avatar. The original application ICNS stays unchanged.

- The menu bar uses a native, 20 × 18 pt template drawn by PufferMenuMark.swift at 1× and 2×. Its shape is taken from the frontal model: three rounded spines, a pair of fins, large eye apertures and an open smile. macOS tints the mask, including when highlighted.
- PetSettingsTheme.swift draws the controls on a 24-unit grid; labels, keyboard actions and the original panel layout are unchanged.
- Normal builds copy the finished assets; opening Settings loads a small PNG, not SceneKit or Metal.
- To regenerate on macOS, run `scripts/generate-pet-icons.sh` from the source distribution. This is an explicit maintenance operation. It needs a working display/Metal device, no network and no real touch input. The iconset contains native 16, 32, 128, 256 and 512 pt entries at 1× and 2×.

PuffPuffPortrait.png is the same model shown facing the size controls, rendered offline with transparency and sized for a static lightweight preview in Settings.

The optional guide uses three silent HEVC-with-alpha movies, rendered at 720 × 432 at 60 independently rendered samples per second. The motion-reduced presentation uses a matching eight-keyframe contact sheet per route; only the selected sheet is loaded. All artwork comes from the same USDZ and local gesture state machines. The guide does not open a 3D scene, a live input source or a second pet. See scripts/GuideArtwork.swift for regeneration. These clips use an isolated demonstration camera with room around each turn, not desktop recordings.
