# Spatial audio and Freesound — revision 67

`SpatialSound67` is a MainActor ObservableObject for the **existing** ARSCNView. It never starts an ARSession, changes AVAudioSession category/activation, or accesses the microphone. SceneKit's positional audio graph supplies the environment mixer. A dedicated audio listener follows the shared AR frame camera pose at most 10 Hz; it restores the previous listener on suspend. A selected emitter stays at its selection-time world position, initially 0.65 m right and 1.6 m ahead. A second, quiet procedural emitter follows a real `JarvisWallPortal` anchor. No scene geometry traversal or network activity occurs per frame.

The selected emitter and portal pause during non-normal tracking. This is positional audio; a stereo headset makes direction easier to evaluate. Route, voice processing, ducking, output activation and interruption policy remain with the existing audio-session owner. The existing voice capture path can therefore influence the audible result. The manager does not promise hardware head tracking or a particular headphone rendering algorithm.

## Integration API

- `handle(text:view:) -> String?`: nil means the command belongs to another feature. Recognition is also available without a view as `SpatialSoundCommand67.parse(text)`.
- `update(frame:view:)`: call on MainActor using the existing frame/view.
- `enable(view:)`, `play(number:view:)` (one based), `play(choice,view:)`, `setRepeating(value,view:)`, `search(query:)`, `stop()`, `suspend()`.
- Observe `enabled`, `choices`, `status`, `isSearching`, `isDownloading`, `playingTitle`, `repeating`. Choices expose id/title/author/license/sourceURL/previewURL/attribution/isLocal for the projected HUD and gesture menu.
- `suspend()` cancels search/download/portal tasks, stops and removes both players/emitters, removes the listener, restores the former listener and releases the view. Call on AR exit, app inactivity and interruptions. It does not reactivate output automatically.
- `stop()` also suppresses portal ambience until `enable(view:)` is invoked again. Starting another selected sound replaces the previous selected sound. Search never autoplays a result.

Commands normalize through `PhoneIntentPhrases.normalized`: `som espacial`, `silenciar sons do ambiente`, `buscar som de chuva`, `tocar som 1` through `tocar som 6` (numbers or Portuguese words), `parar som`, `repetir som`. `tocar chuva` selects the local procedural rain. Rain and portal are generated locally without an account, network, bundled downloads or external attribution requirements. Merely enabling the feature does not generate a phantom portal: the automatic portal source requires its actual anchor.

## Optional credential

Use an app-owned secure input to call `SpatialSoundKey67.save(value)`; true means Keychain accepted it. `save(nil)` removes the key. `read()` checks presence but must never be printed or put into a UI label. The Keychain generic-password service is `io.jarvis.spatialSound67`, account `freesound-api-key`, accessibility `WhenUnlockedThisDeviceOnly`. There is no checked-in key or Info.plist/UserDefaults secret. The module does not contain its own settings screen. Without a configured key, search makes no request and explains the requirement while local sounds remain usable.

Token authentication uses an Authorization header on the fixed Freesound search origin. Search requests six grouped results with CC0, nonexplicit and 0.1–30-second filters. Rain/forest/birds/wind/ocean/fire queries have a small Portuguese query translation table; all displayed online results still come from the real API. Results are independently checked for CC0, duration, source page and preview origin before display. Empty results and authentication/rate/network failures have explicit states, with no invented fallback result. The raw API error body and credentials are never logged or displayed.

The [current official search documentation](https://freesound.org/docs/api/resources_apiv2.html) specifies `/apiv2/search/`, requested fields and MP3 previews. [Token authentication](https://freesound.org/docs/api/authentication.html) supports an Authorization header. API usage licensing is separate from a sound's CC0 license; check [Freesound's developer terms](https://freesound.org/help/developers/) before commercial distribution.

## Resource and source bounds

HTTPS only, no URL credentials, unexpected ports or fragments. Preview URLs must use `cdn.freesound.org/previews/<digits>/<digits>_<digits>-(lq|hq).mp3` or the legacy `freesound.org/data/previews/…` equivalent, without a query string. Every redirect and final response is revalidated; API credentials cannot redirect to preview or arbitrary hosts. Only public MP3 previews are fetched, without authorization headers; the original download endpoint is unused.

Search response cap: 512 KiB. Preview transfer cap: 4 MiB, enforced against both the announced and streamed size. Timeouts: 20-second request / 35-second resource. No URLCache or cookies. Audio decode cap: 30 seconds (100 ms decoder padding tolerance), one or two channels, 8–96 kHz. It converts to 24 kHz mono CAF off the MainActor. Cache: at most eight audio files and 24 MiB of audio, least-recently-used eviction with paired attribution sidecars. Metadata includes title, author, license, original page and preview URLs. Caches may be purged by iOS. Temporary downloads are removed. A selected sound and portal are the only concurrent emitters.

Apple documents [SCNAudioPlayer's node-relative positional playback](https://developer.apple.com/documentation/scenekit/scnaudioplayer) and the [SceneKit environment mixer](https://developer.apple.com/documentation/scenekit/scnscenerenderer/audioenvironmentnode). The module uses these APIs rather than a pan-only simulation.

## Validation and remaining device checks

`SpatialSound67Tests` covers normalized exact routing; hostile URL/CC license rejection; independent byte/item LRU budgets; mocked real API request construction; missing-key absence of requests; oversized preview rejection; unsafe cache IDs; local mono generation/reuse and attribution persistence. The test transport performs no live calls. No Freesound credential was supplied or tested against the live API.

This Windows checkout has no Swift/iOS SDK. Run the tests and the integrated iOS build on the Mac build host. Device checks: iPhone 13 headset direction/distance while turning; portal removal and relocalization; mute/stop during download; repeated searches with cancellation; voice/wake microphone coexistence; background/foreground and interruptions; online search and playback using a locally configured valid key. Compilation and real listening are required before claiming those checks passed.
