# December 2026 GenAI compatibility review

Version 0.5.1 upgrades Android to ML Kit Prompt 1.0.0 and applies `topP` to
direct on-device requests and Firebase cloud requests. Firebase's on-device
hybrid configuration still has no `topP` option. The Dart API and Pigeon wire
schema are unchanged. Kotlin 2.3.21 and minSdk 26 remain the project settings.

The [December 8 ML Kit release](https://developers.google.com/ml-kit/release-notes)
makes Prompt GA while keeping caching, structured output, and function calling
experimental. This bridge does not call those APIs, so it needs no new
`ExperimentalGenAiApi` opt-in. Any future integration should opt in only at its
call sites and retain runtime capability checks.

| Feature | Android | iOS compatibility / follow-up |
| --- | --- | --- |
| Nucleus sampling (`topP`) | Applied by 0.5.1 to direct Prompt and cloud requests | Already implemented with `GenerationOptions.SamplingMode.random(probabilityThreshold:)`; Apple's positive `topK` takes precedence |
| Structured output and tools | Still not bridged; GA does not make these stable | Already bridged through Foundation Models schemas and tool callbacks; use advertised capabilities |
| Session history | Plugin replays its transcript; ML Kit caching remains experimental | Existing native `LanguageModelSession` retains history |
| Persistent sessions / compaction | Agent alpha2 offers vendor APIs, but is not a dependency | A shared persistence or compaction API would need explicit lifecycle, privacy, and transcript design; not part of this release |
| Boolean / choice / score decisions | Decision alpha1 could support a future typed API, gated on Gemini Nano v4 availability | Structured generation can express labels/scores, but the reviewed Apple APIs do not expose the same calibrated probabilities; do not claim equivalent decision confidence |
| AppFunctions tools | Separate Android integration requiring Kotlin 2.1.20+ | Android-specific; Apple tools continue to use existing Dart callbacks |
| Speech / image-description artifacts | Not dependencies of this plugin | No corresponding dependency upgrade is needed |

Apple references: [generation options](https://developer.apple.com/documentation/foundationmodels/generationoptions),
[sessions](https://developer.apple.com/documentation/foundationmodels/languagemodelsession),
and [tool calling](https://developer.apple.com/documentation/foundationmodels/expanding-generation-with-tool-calling).
The [Decision API guide](https://developers.google.com/ml-kit/genai/decision/android)
documents its typed questions, probabilities, and runtime availability checks.
No Apple implementation or deployment-floor change is needed for this release.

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
