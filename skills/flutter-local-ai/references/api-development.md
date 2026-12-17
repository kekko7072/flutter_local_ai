# API development

Use `FlutterLocalAi` for the simple facade and `LocalAiModel` /
`LocalAiSession` for explicit lifecycle, concurrent conversations, images,
cancellation, token information, and execution policies.

```dart
final caps = await LocalAi.capabilities();
final model = await LocalAiModel.create(
  executionPolicy: LocalAiExecutionPolicy.preferOnDevice,
  android: const LocalAiAndroidConfiguration(
    cloudModelName: 'gemini-3.5-flash-lite',
  ),
);
final session = await model.openSession(systemInstruction: 'Be concise.');
try {
  await session.addQueryChunk('Explain the result.');
  final result = await session.getResponseWithMetadata();
  print('${result.executionLocation}: ${result.text}');
} finally {
  await session.close();
  await model.close();
}
```

Policies are `onDeviceOnly`, `cloudOnly`, `preferOnDevice`, and `preferCloud`.
The default never uses a network model. Model/session location is an initial
selection; response metadata is authoritative for hybrid requests.

Gate vision, structured output, tools, and exact token counting on capabilities.
Android tools require `onDeviceOnly` and a runtime function-calling capability.
Hybrid token counts use an estimate because
local and cloud tokenizers differ. Test app logic with `FakeLocalAiHost` and
configure `policySelections`; assert policy, fallback, provider, and response
location. Catch `LocalAiGenerationException` and branch on stable `errorCode`,
not message text.
On Apple, model or session creation can throw `LocalAiUnavailableException`
if the on-device model becomes unavailable after a readiness check. Use its
`status` to decide whether to retry or offer another backend.


Session maintenance is optional: query `await session.features()`. Android and
Apple support `exportSnapshot()`, `restoreSnapshot(snapshot)` into a fresh
session with identical configuration, and `compact(summary: ...)` using an
app-provided summary. These history operations reject pending input or active
generation. Keep snapshots private and backend-local; they are not KV caches.
Rebind tool callbacks when opening a session to restore. Prewarming is best
effort: Apple supports a prompt prefix, Android only prefix-free onDeviceOnly
warmup. Custom hosts can opt into `LocalAiSessionMaintenanceHost` without
changing the existing `LocalAiHost` contract.
