# Android setup

Use minSdk 26, Kotlin 2.3.21, JVM 11, and the current compiler options DSL.
AICore/Private Compute Core runs Gemini Nano locally; it is not a cloud service.
The plugin pins ML Kit Prompt 1.0.0 GA. Prompt itself requires Kotlin 2.0+;
retain the repository toolchain for the Firebase hybrid integration. Direct
Prompt requests honor session/per-call topP; Firebase's on-device configuration
does not expose it. The current bridge does not use experimental ML Kit APIs.
Adding caching, structured output, or function calling requires a scoped
`@OptIn(ExperimentalGenAiApi::class)` and corresponding capability checks.

Cloud and hybrid policies use Firebase AI Logic. The host app must register
with Firebase, include `google-services.json`, enable AI Logic, initialize
Firebase, and configure Firebase App Check. Use the App Check debug provider
only in debug builds and register its token without committing it. Use Play
Integrity or another production attestation provider for releases.

Always pass an explicit cloud model:

```dart
android: const LocalAiAndroidConfiguration(
  cloudModelName: 'gemini-3.5-flash-lite',
)
```

Firebase Android has no default cloud model. Missing model configuration is
`ANDROID_CLOUD_MODEL_REQUIRED`; missing Firebase initialization is
`FIREBASE_AI_NOT_CONFIGURED`. Android hybrid is experimental and the vendor
API is single-turn; flutter_local_ai replays its transcript. Hybrid and cloud
sessions reject tools (`TOOL_CALLING_UNSUPPORTED`); Dart tools run only on
`onDeviceOnly` sessions whose device reports ML Kit's experimental
`FUNCTION_CALLING` feature.
