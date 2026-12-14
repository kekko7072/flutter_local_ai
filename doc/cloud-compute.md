# Opt-in cloud compute

Version 0.5.0 adds explicit cloud execution policies. Existing calls and the
example default remain strictly `onDeviceOnly`: upgrading never enables cloud
inference, even when the local model is unavailable. `preferOnDevice` permits
cloud fallback and must be explicitly selected. Apple PCC signing and Android
Firebase configuration are opt-in.

## One Dart policy, platform-native providers

| Policy | Apple | Android |
|---|---|---|
| `onDeviceOnly` | SystemLanguageModel only | Gemini Nano through AICore only |
| `cloudOnly` | Private Cloud Compute only | Firebase AI Logic cloud only |
| `preferOnDevice` | system model, then PCC | Nano, then Firebase cloud |
| `preferCloud` | PCC, then system model | Firebase cloud, then Nano when offline |

One request is handled by one provider; platforms may retry it on the fallback
provider. They do not split prompt content between local and cloud. Read
`LocalAiGenerationResult.executionLocation` for the provider that actually
answered a non-streaming request.

## Apple Private Cloud Compute

PCC requires an iOS/macOS 27 SDK and runtime, eligible Apple Intelligence
hardware and region, network access, and Apple's managed
`com.apple.developer.private-cloud-compute` entitlement. **Apple must approve
PCC access for the developer account** before the entitlement can be enabled
for an App ID and included in its provisioning profile. Request approval from
Apple before adding the entitlement to the host app. Check
`privateCloudAvailability`, but still handle session/generation failure: Apple
does not expose an API for an iOS app
to inspect its own signing entitlement. PCC has service, rate, timeout, and
daily per-user quota limits. Physical-device validation is required.

### Opt-in signing for the Apple example

The example does not request PCC in its default signing configuration. This
keeps ordinary builds working for developers whose Apple account has not been
approved. The entitlement plist contains no secret, but adding it to a target
without a matching managed capability and provisioning profile can prevent
signing or installation.

1. [Request PCC access from Apple](https://developer.apple.com/private-cloud-compute/).
   Apple currently requires an eligible developer account and assigns this
   managed capability to the account. Enable it for an explicit App ID in
   Certificates, Identifiers & Profiles. Use your own unique bundle ID for
   the example.
2. Copy the `.example` entitlement and `.xcconfig` files for the target
   platform to the same paths without `.example`. The resulting `*.local.*`
   files are Git ignored. The macOS entitlement template retains the sandbox
   keys and adds network-client access.
3. Open `example/ios/Runner.xcworkspace` or
   `example/macos/Runner.xcworkspace` in Xcode. Set your team and an explicit,
   unique bundle ID for **Runner** in **Signing & Capabilities**. Refresh the
   provisioning profile and verify it grants PCC; signing a plist containing
   the key does not grant account access. For macOS, add
   `DEVELOPMENT_TEAM = YOUR_TEAM_ID` to the ignored local xcconfig file and
   ensure an Apple Development certificate and matching Mac App Development
   profile are installed. `flutter test` does not create that profile for you.
4. From `example/`, run with the local build-setting override:

   ```bash
   XCODE_XCCONFIG_FILE="$PWD/ios/PCC.local.xcconfig" \
     flutter test integration_test/apple_pcc_smoke_test.dart -d YOUR_IPHONE_ID \
       --dart-define=RUN_PCC_SMOKE=1
   # For macOS, use $PWD/macos/PCC.local.xcconfig and -d macos.
   ```

   Apple documents TestFlight and ad hoc distribution for PCC testing; a
   local debug install is not proof that PCC is available.

The templates and instructions are safe to publish; the local plist and
xcconfig copies, signing profiles, and team-specific settings stay on your
machine. No default example target gains PCC from these templates.

## Android Firebase AI Logic hybrid

Private Compute Core and AICore protect and run Nano locally; they are not a
cloud service. The plugin includes Firebase AI Logic `18.2.0` and the
experimental on-device extension `16.0.0-beta08`. The host app must:

1. Register the Android app in Firebase and add `google-services.json`.
2. Open Firebase Console → AI Logic → Get started to enable the Vertex AI in
   Firebase API (`firebasevertexai.googleapis.com`) for the project. Allow a few
   minutes for activation. Choose the Gemini Developer API or Agent Platform API.
3. Configure Firebase App Check. Use its debug provider only in debug builds,
   register the debug token without committing it, and use Play Integrity or
   another production provider for releases.
4. Initialize Firebase and pass an explicit supported cloud model:

```dart
final model = await LocalAiModel.create(
  executionPolicy: LocalAiExecutionPolicy.preferOnDevice,
  android: const LocalAiAndroidConfiguration(
    cloudModelName: 'gemini-3.5-flash-lite',
  ),
);
```

Firebase Android has no default cloud model. Missing model configuration uses
`ANDROID_CLOUD_MODEL_REQUIRED`; missing Firebase setup uses
`FIREBASE_AI_NOT_CONFIGURED`. Firebase decides per request using the policy,
Nano/model availability, request capabilities, network state, and provider
errors. Hybrid token counts are estimates because local and cloud tokenizers
differ. Android tools require an on-device-only session with ML Kit's
function-calling feature; hybrid routing does not carry tools. Hybrid streaming currently emits the completed
answer as one chunk while this experimental SDK stabilizes.

## Privacy and product behavior

Before selecting a cloud-capable policy, disclose that prompts may leave the
device and name the provider. Offer `onDeviceOnly` where practical. Avoid
unnecessary secrets or personal data, log routing metadata without prompt
contents, and handle offline, quota, timeout, permission/entitlement, and
unavailable-model errors explicitly.

## Test the example

The example defaults to `onDeviceOnly`, so it runs without cloud setup. Open
the **Sessions** tab, choose a policy, and open the model. Cloud-capable turns
show the actual response location/provider under the session title.

Apple test prerequisites: Xcode/OS 27, eligible hardware and region, Apple
Intelligence enabled, network access, and a signing profile containing the
managed PCC entitlement. Run the opt-in real-service smoke test with:

```bash
cd example
flutter test integration_test/apple_hybrid_smoke_test.dart -d macos
flutter test integration_test/apple_pcc_smoke_test.dart -d macos \
  --dart-define=RUN_PCC_SMOKE=1
```

The test is opt-in so ordinary CI does not depend on a cloud service or
entitlement. A model can report available/open before a signing, network,
quota, or service problem appears on the first generation.

Android test prerequisites: an AICore-supported physical device for local
fallback plus the Firebase project, AI Logic, `google-services.json`, App
Check provider/token, and cloud model described above. Select the policy in
the example and confirm the displayed last-response location. Do not paste an
API key into Dart: Firebase configuration and App Check belong to the native
host app and Firebase console.

On a connected Android device, these tests check the example screen, hybrid
selection, real hybrid routing, and explicit cloud generation respectively:

```bash
cd example
flutter test integration_test/android_example_ui_test.dart -d DEVICE_ID
flutter test integration_test/android_hybrid_smoke_test.dart -d DEVICE_ID \
  --dart-define=RUN_ANDROID_HYBRID_GENERATION=1
flutter test integration_test/android_cloud_smoke_test.dart -d DEVICE_ID
```

Run integration tests sequentially: Flutter shares example build artifacts
between runs. The cloud-only test requires a registered App Check token; the
hybrid test may succeed locally when Nano is available. Reinstalling a debug
app can generate a new App Check token. If Firebase rejects the token during
an integration test, register the token printed by that installed build, or
keep the normal example app installed and retry there without reinstalling.
