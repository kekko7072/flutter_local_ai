# December 2026 GenAI compatibility review

Version 0.5.1 upgrades Android to ML Kit Prompt 1.0.0 and applies `topP` to
direct on-device requests and Firebase cloud requests. Firebase's on-device
hybrid configuration still has no `topP` option. Kotlin 2.3.21 and minSdk 26
remain the project settings.

Version 0.6.0 adds session prewarming, snapshot export/restore, explicit
compaction, and Android function calling. The additive Dart session-maintenance
API is backed by regenerated Pigeon bindings; existing custom hosts remain
compatible via an optional interface.

The [December 8 ML Kit release](https://developers.google.com/ml-kit/release-notes)
makes Prompt GA while keeping caching, structured output, and function calling
experimental. Since 0.6.0, Android opts into `ExperimentalGenAiApi` for its on-device
tool bridge and checks `Feature.FUNCTION_CALLING` at runtime.

| Feature | Android | iOS compatibility / follow-up |
| --- | --- | --- |
| Nucleus sampling (`topP`) | Applied by 0.5.1 to direct Prompt and cloud requests | Already implemented with `GenerationOptions.SamplingMode.random(probabilityThreshold:)`; Apple's positive `topK` takes precedence |
| Structured output and tools | Dynamic Dart tools use ML Kit function calling on compatible on-device models; structured output remains unbridged | Tools and dynamic schemas are bridged through Foundation Models; use advertised capabilities |
| Session history / caching | Plugin replays its transcript; stable prefix-free warmup for onDeviceOnly | Native session caching plus explicit optional-prefix prewarming |
| Snapshot save/restore and compaction | Export/restore the plugin text transcript; replace history with an app-supplied summary, without adding Agent alpha | Encode/decode the native transcript, restore with the same model/tools, and rebuild history from original instructions plus an app-supplied summary |
| Boolean / choice / score decisions | Decision alpha1 could support a future typed API, gated on Gemini Nano v4 availability | Structured generation can express labels/scores, but the reviewed Apple APIs do not expose the same calibrated probabilities; do not claim equivalent decision confidence |
| AppFunctions tools | Separate Android integration requiring Kotlin 2.1.20+ | Android-specific; Apple tools continue to use existing Dart callbacks |
| Speech / image-description artifacts | Not dependencies of this plugin | No corresponding dependency upgrade is needed |

Apple references: [generation options](https://developer.apple.com/documentation/foundationmodels/generationoptions),
[sessions](https://developer.apple.com/documentation/foundationmodels/languagemodelsession),
and [tool calling](https://developer.apple.com/documentation/foundationmodels/expanding-generation-with-tool-calling).
The [Decision API guide](https://developers.google.com/ml-kit/genai/decision/android)
documents its typed questions, probabilities, and runtime availability checks.
Since 0.6.0, Apple implements prewarming, snapshots, and explicit summary-based compaction
on iOS/macOS 26+. Deployment floors remain unchanged and older OS versions
continue to fail availability checks safely. No automatic summarization,
Agent SDK, App Intents, or calibrated Decision API is introduced.

## Apple feature comparison

The iOS 27 Foundation Models additions do not require a separate package API
for the features shared with Android. `LocalAi.capabilities()` already reports
runtime vision, tools, token counting, and PCC support. `LocalAiModel` selects
the on-device system model or PCC through the execution policy; Android uses
the same policy interface for on-device ML Kit or Firebase AI Logic. Images use
`LocalAiSession.addImage()` on both platforms, with Apple's OS 27 SDK/runtime
gate. Session snapshots and compaction retain their backend-specific formats.

Apple's `DynamicProfile`, `ToolCallingMode`, session properties, system Vision
tools, and custom `LanguageModel` protocols have no direct equivalent in the
Android Prompt session contract. They remain Apple-specific SDK features;
adding them to the shared Flutter session would require a distinct use case
and capability contract. Android Decisions' calibrated probabilities also
have no Apple Foundation Models equivalent.

As of December 2026, Apple's
[Foundation Models updates](https://developer.apple.com/documentation/Updates/FoundationModels)
still list June 2026 (iOS/macOS 27) as the newest API release. The December
addition is a guide on detecting the available models, with no new symbols or
model revision to migrate to. The plugin already follows that guidance:
`LocalAi.availability()` maps `SystemLanguageModel.availability` reasons, and
`LocalAi.capabilities()` reports PCC, vision, tools, and token counting at
runtime. The macOS `fm` command and the Python SDK are developer tools outside
an app's process and are out of scope. `ToolCallingMode`, `DynamicProfile`,
and `SessionProperty` are candidates for a later release. They need iOS 27 SDK
symbols that the `macos-26` CI runner does not compile, so they must wait until
the Apple build job moves to an SDK 27 toolchain.

## Regression checks

Run `flutter test` and `flutter analyze`. From `example/android`, run
`./gradlew :flutter_local_ai:testDebugUnitTest :flutter_local_ai:assembleDebugAndroidTest`.
With an Android device/emulator connected, run
`./gradlew :flutter_local_ai:connectedDebugAndroidTest`.

The JVM tests exercise sampling overrides and bitmap ownership on API 26.
The instrumentation test builds an actual ML Kit image request and verifies
that completing a turn leaves the SDK's borrowed bitmap readable. This test
runs on ART because the optimized vendor `ImagePart` URI constructor fails
desktop JVM bytecode verification. It requires no model download or inference.
Generation and Firebase hybrid runtime compatibility still require a supported
physical device; compilation alone cannot establish those behaviors.

Session maintenance additionally has Dart channel/lifecycle tests and native
Android snapshot validation tests. Run the cross-platform device test from
`example` with `flutter test integration_test/session_maintenance_test.dart -d <device>`.
It checks availability explicitly and reports a skipped test when no ready
on-device model exists. It tests snapshot/compaction/prewarming without asking
for model-generated content.
