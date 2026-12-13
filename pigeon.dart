// Wire contract between the flutter_local_ai Dart layer and its native hosts.
//
// Regenerate with:  dart run pigeon --input pigeon.dart
//
// The session half of this API (createModel/createSession/addQueryChunk/
// generateResponse[Async]/stopGeneration/countTokens/close*) is deliberately
// shape-compatible with flutter_gemma_builtin_ai's `BuiltInAiService`, so an
// adapter over this package's session API stays thin. That adapter lives in
// the flutter_gemma repository, not here. Everything past `countTokens` is a
// flutter_local_ai addition (backend introspection, native tool calling,
// schema-constrained output).
//
// Enum member order is FROZEN — append only. The native hosts and the Dart
// layer are generated from this file together, but a released app can hold a
// mixed pair across a hot restart, and reordering silently remaps values.
import 'package:pigeon/pigeon.dart';

/// Availability of the OS built-in model. Mirrors
/// `flutter_gemma_builtin_ai`'s `AvailabilityStatus` one-to-one so the bridge
/// can map it across without a lookup table.
enum AvailabilityStatus {
  available,
  downloadable,
  downloading,
  unavailableDeviceUnsupported,
  unavailableOsTooOld,

  /// The feature exists but the user turned it off — Apple Intelligence in
  /// Settings, or the AICore/Gemini Nano toggle on Android.
  unavailableDisabled,
  unavailableOther,
}

/// Which OS API is answering. `unsupported` is the honest answer on a platform
/// with no built-in model rather than a guess.
enum LocalAiBackend {
  androidMlKitGenAi,
  appleFoundationModels,
  windowsAiFoundry,

  /// Windows AI Foundry is present but the plugin was built without the
  /// Windows AI SDK headers, so no inference can run.
  windowsAiFoundryUnconfigured,
  chromePromptApi,
  unsupported,
}

/// Where inference is allowed to execute. Existing callers default to
/// [onDeviceOnly], preserving the package's local-only behaviour.
enum LocalAiExecutionPolicy {
  onDeviceOnly,
  cloudOnly,
  preferOnDevice,
  preferCloud,
}

/// Where the model selected by the host actually executes.
enum LocalAiExecutionLocation {
  onDevice,
  privateCloudCompute,
  firebaseAiLogicCloud,
  undetermined,
}

/// Runtime readiness of Apple's Private Cloud Compute model.
enum LocalAiPrivateCloudAvailability {
  available,
  unavailableOsTooOld,
  unavailableDeviceUnsupported,
  unavailableSystemNotReady,
  unavailableEntitlementOrConfiguration,
  unavailableOther,
}

/// The model resolved for a model or session. [fallbackUsed] is true only
/// when a preference policy had to use its secondary provider.
class LocalAiModelSelection {
  LocalAiModelSelection({
    required this.executionLocation,
    required this.provider,
    required this.fallbackUsed,
  });

  LocalAiExecutionLocation executionLocation;
  String provider;
  bool fallbackUsed;
}

/// A generated value plus the provider that actually answered this request.
class LocalAiGenerationResult {
  LocalAiGenerationResult({
    required this.text,
    required this.executionLocation,
    required this.provider,
  });

  String text;
  LocalAiExecutionLocation executionLocation;
  String provider;
}

/// What the *running* host can actually do. Every field is a runtime property
/// of this device + OS + build, never a compile-time assumption: the same
/// binary reports `supportsVision: false` on iOS 26 and `true` on iOS 27.
class LocalAiBackendInfo {
  LocalAiBackendInfo({
    required this.backend,
    required this.platform,
    required this.apiName,
    required this.supportsToolCalling,
    required this.supportsStructuredOutput,
    required this.supportsVision,
    required this.supportsTokenCount,
    required this.supportsModelDownload,
    required this.supportsPlayStoreRedirect,
    required this.supportsPrivateCloudCompute,
    required this.privateCloudAvailability,
    required this.isConfigured,
  });

  LocalAiBackend backend;
  String platform;
  String apiName;

  /// Native function calling (Apple `Tool`). False where tool use has to be
  /// woven into the prompt instead.
  bool supportsToolCalling;

  /// Generation constrained to a JSON schema (Apple `GenerationSchema`,
  /// Chrome's `responseConstraint`).
  bool supportsStructuredOutput;
  bool supportsVision;

  /// A real tokenizer is reachable, so `countTokens` is exact rather than a
  /// character heuristic.
  bool supportsTokenCount;
  bool supportsModelDownload;
  bool supportsPlayStoreRedirect;

  /// Whether this build contains Apple's PCC API. Runtime usability is
  /// reported separately by [privateCloudAvailability].
  bool supportsPrivateCloudCompute;
  LocalAiPrivateCloudAvailability privateCloudAvailability;

  /// The backend is present AND this build can drive it.
  bool isConfigured;
}

/// Per-call sampling overrides.
///
/// A session fixes its sampling at creation, which is what flutter_gemma's
/// engine contract expects. Both Apple `respond(options:)` and ML Kit's
/// request builder also accept options per request, though, and the
/// prompt-oriented Dart API applies a `GenerationConfig` to a single call
/// without disturbing the conversation. Every field is nullable: null means
/// "keep what the session was created with".
class GenerationOverrides {
  GenerationOverrides({
    this.temperature,
    this.topP,
    this.topK,
    this.maxOutputTokens,
  });

  double? temperature;
  double? topP;
  int? topK;
  int? maxOutputTokens;
}

class ToolSpec {
  ToolSpec({
    required this.name,
    required this.description,
    required this.parametersSchemaJson,
  });

  String name;
  String description;

  /// The tool's parameters as a JSON Schema object, in the same subset
  /// `generateStructuredResponse` accepts. A declaration is carried whole —
  /// nested objects, arrays and string enums included — so the host can
  /// translate it with the one schema builder it already has, and the model
  /// is constrained to the declaration rather than asked to respect it.
  ///
  /// `{"type":"object","properties":{},"required":[]}` is how a
  /// zero-argument tool is spelled.
  String parametersSchemaJson;
}

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/pigeon/local_ai_api.g.dart',
    dartPackageName: 'flutter_local_ai',
    kotlinOut:
        'android/src/main/kotlin/io/vezz/flutter_local_ai/LocalAiPigeon.g.kt',
    kotlinOptions: KotlinOptions(package: 'io.vezz.flutter_local_ai'),
    swiftOut: 'darwin/flutter_local_ai/Classes/LocalAiPigeon.g.swift',
    swiftOptions: SwiftOptions(),
    cppHeaderOut: 'windows/local_ai_pigeon.g.h',
    cppSourceOut: 'windows/local_ai_pigeon.g.cpp',
    cppOptions: CppOptions(namespace: 'flutter_local_ai_pigeon'),
  ),
)
@HostApi()
abstract class LocalAiService {
  // --- Availability -------------------------------------------------------

  @async
  AvailabilityStatus checkAvailability();

  /// One human-readable sentence naming what the user would have to change —
  /// enable Apple Intelligence, update the OS, use an eligible device. Shown
  /// in UI, so it is prose, not a status code.
  @async
  String availabilityReason();

  @async
  LocalAiBackendInfo getBackendInfo();

  /// Starts the OS feature download (AICore). Progress arrives on the event
  /// channel as `{code: DOWNLOAD_PROGRESS, bytesDownloaded, bytesTotal}`.
  /// No-op on darwin, where readiness is user-controlled in Settings.
  @async
  void downloadFeature();

  /// Opens Google AICore in the Play Store. False on every non-Android host.
  @async
  bool openAICorePlayStore();

  // --- Model lifecycle ----------------------------------------------------

  @async
  LocalAiModelSelection createModel({
    required bool supportImage,
    required LocalAiExecutionPolicy executionPolicy,
    String? androidCloudModelName,
  });

  @async
  void closeModel();

  // --- Sessions -----------------------------------------------------------

  /// Sessions are keyed by a caller-allocated [sessionId]; every generated
  /// token on the event channel carries it back so concurrent sessions can be
  /// demultiplexed.
  ///
  /// [tools] must be supplied here rather than per-request: Apple binds tools
  /// at `LanguageModelSession` construction and cannot add them to a live
  /// session.
  ///
  /// [guardrails] is Apple-only: null or `"default"` → default guardrails;
  /// `"permissive"` → `.permissiveContentTransformations`. Other hosts ignore it.
  @async
  LocalAiModelSelection createSession({
    required int sessionId,
    required LocalAiExecutionPolicy executionPolicy,
    String? androidCloudModelName,
    required double temperature,
    required int topK,
    double? topP,
    int? maxOutputTokens,
    String? systemInstruction,
    List<ToolSpec>? tools,
    String? guardrails,
  });

  @async
  void closeSession(int sessionId);

  /// Session-specific maintenance capabilities, including routing limits.
  @async
  List<String> sessionFeatures(int sessionId);

  @async
  void prewarmSession(int sessionId, String? promptPrefix);

  @async
  String exportSession(int sessionId);

  @async
  void restoreSession(int sessionId, String snapshot);

  @async
  void compactSession(int sessionId, String summary);

  @async
  void addQueryChunk({required int sessionId, required String text});

  @async
  void addImage({required int sessionId, required Uint8List imageBytes});

  // --- Generation ---------------------------------------------------------

  @async
  LocalAiGenerationResult generateResponse(
    int sessionId,
    GenerationOverrides? overrides,
  );

  /// Streams the response; tokens arrive on the event channel as
  /// `{sessionId, partialResult, done}` and failures as
  /// `{sessionId, code: ERROR, message}`.
  @async
  void generateResponseAsync(int sessionId, GenerationOverrides? overrides);

  /// Generation constrained to [schemaJson] (a JSON Schema document). Hosts
  /// reporting `supportsStructuredOutput: false` fail this call rather than
  /// silently returning prose.
  @async
  String generateStructuredResponse({
    required int sessionId,
    required String schemaJson,
    GenerationOverrides? overrides,
  });

  @async
  void stopGeneration(int sessionId);

  /// Exact token count where the host has a tokenizer. Hosts reporting
  /// `supportsTokenCount: false` fail with `TOKENIZER_UNAVAILABLE`, which the
  /// Dart layer turns into a documented character-based estimate.
  @async
  int countTokens({required int sessionId, required String text});

  /// The model's total context in tokens, shared by the session's earlier
  /// turns, a request and its answer: ML Kit's `getTokenLimit`, Apple's
  /// `SystemLanguageModel.contextSize`. Null where the host cannot report it.
  @async
  int? tokenLimit(int sessionId);
}

/// Host → Dart callback for native tool calling. The host suspends generation,
/// asks Dart to run the tool, and feeds the result back to the model.
@FlutterApi()
abstract class LocalAiToolRunner {
  /// [argumentsJson] is a JSON object of the arguments the model produced.
  /// Returns the tool's result encoded as JSON, or null when the tool yields
  /// nothing.
  @async
  String? onToolCall(int sessionId, String toolName, String argumentsJson);
}
