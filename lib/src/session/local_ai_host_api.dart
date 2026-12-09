// Not named `*host.dart`: `flutter test --platform chrome` serves every path
// containing `host.dart.js` as its own test-runner script, so a library with
// that suffix never loads in a browser test and the suite hangs at "loading".

import 'dart:typed_data';

import 'package:flutter/services.dart' show PlatformException;

import '../models/tool.dart';

/// Availability of the OS built-in model, as surfaced to app code.
///
/// Deliberately a hand-written mirror of the pigeon wire enum rather than a
/// re-export: the wire enum is regenerated from `pigeon.dart` and must stay
/// free to grow, while this one is public API. The two are kept aligned by
/// `availabilityFromWire` in the native host.
///
/// Android and the web never report [unavailableOsTooOld] or
/// [unavailableDisabled]: AICore has no status for either, and the web host
/// maps Chrome's four `LanguageModel.availability()` states onto
/// [unavailableDeviceUnsupported] / [unavailableOther].
enum LocalAiAvailability {
  /// Ready to use now.
  available,

  /// The feature exists but hasn't been downloaded — `LocalAi.ensureReady()`
  /// triggers it.
  downloadable,

  /// A download is already running; wait rather than starting another.
  downloading,

  /// The device cannot run the built-in model: AICore reports the feature
  /// unavailable (Android — the device is not supported, or AICore has not
  /// finished setting it up), no Apple Intelligence hardware, or no Prompt
  /// API (web). Fall back to a bundled model.
  unavailableDeviceUnsupported,

  /// The OS is below the floor the built-in model requires.
  unavailableOsTooOld,

  /// Present but switched off by the user: Apple Intelligence in Settings.
  /// Not reported on Android or the web.
  unavailableDisabled,

  /// Unclassified failure, or a probe that failed or timed out. On Android
  /// this includes a missing or outdated AICore (`LocalAi.openAICorePlayStore`
  /// opens it); on the web, on-device AI turned off in Chrome or below
  /// Chrome's hardware floor. `LocalAi.availabilityReason()` says which, where
  /// the platform knows; fall back to a bundled model.
  unavailableOther;

  /// Whether this state can still become [available] by waiting or
  /// downloading, as opposed to a terminal `unavailable*`.
  bool get isTransient =>
      this == LocalAiAvailability.downloadable ||
      this == LocalAiAvailability.downloading;
}

/// Thrown when the OS model can't be made ready. [status] is the terminal
/// availability that caused it.
class LocalAiUnavailableException implements Exception {
  LocalAiUnavailableException(this.status, this.message);

  final LocalAiAvailability status;
  final String message;

  @override
  String toString() => 'LocalAiUnavailableException($status): $message';
}

/// Thrown by `LocalAi.ensureReady()` on the web when the model still has to
/// be downloaded and the call did not run inside a user gesture.
///
/// Chrome only lets `LanguageModel.create()` start a download while the page
/// has transient user activation (a click, a key press). Call
/// `ensureReady()` from the button handler that asks for AI, not from
/// `initState` or app start-up. [status] is
/// [LocalAiAvailability.downloadable]: nothing is broken, and the same call
/// succeeds from a gesture.
class LocalAiUserActivationRequiredException
    extends LocalAiUnavailableException {
  LocalAiUserActivationRequiredException(String message)
    : super(LocalAiAvailability.downloadable, message);

  @override
  String toString() => 'LocalAiUserActivationRequiredException: $message';
}

/// Thrown when the running host doesn't implement a capability the call needs
/// — vision on iOS 26, a JSON schema on Android, native tools on web. Callers
/// gate on [LocalAiBackendCapabilities] to avoid it; it names the capability
/// so the message stays actionable when they don't.
class LocalAiUnsupportedException implements Exception {
  LocalAiUnsupportedException(this.capability, this.message);

  /// e.g. `'vision'`, `'structuredOutput'`, `'toolCalling'`.
  final String capability;
  final String message;

  @override
  String toString() => 'LocalAiUnsupportedException($capability): $message';
}

/// Where inference is allowed to run on supported hosts.
///
/// The default is [onDeviceOnly], so upgrading this package never moves an
/// existing workload to the cloud. Windows and web accept only
/// [onDeviceOnly].
enum LocalAiExecutionPolicy {
  onDeviceOnly,
  cloudOnly,
  preferOnDevice,
  preferCloud,
}

/// Where the host actually executes this model's requests.
enum LocalAiExecutionLocation {
  onDevice,
  privateCloudCompute,
  firebaseAiLogicCloud,
  undetermined,
}

/// Android-only settings for Firebase AI Logic hybrid inference.
///
/// Ignored on Apple platforms. [cloudModelName] is required whenever the
/// execution policy permits cloud inference on Android. Firebase and App
/// Check are configured by the consuming Android app, not by this object.
class LocalAiAndroidConfiguration {
  const LocalAiAndroidConfiguration({required this.cloudModelName});

  final String cloudModelName;
}

/// A generated value plus the provider that actually answered the request.
class LocalAiGenerationResult {
  const LocalAiGenerationResult({
    required this.text,
    required this.executionLocation,
    required this.provider,
  });

  final String text;
  final LocalAiExecutionLocation executionLocation;
  final String provider;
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

/// The model selected by a platform host.
class LocalAiModelSelection {
  const LocalAiModelSelection({
    required this.executionLocation,
    required this.provider,
    this.fallbackUsed = false,
  });

  final LocalAiExecutionLocation executionLocation;
  final String provider;

  /// True when a preference policy had to use its secondary provider.
  final bool fallbackUsed;
}

/// Thrown on every platform when a session gets a call while it is still
/// generating. Await the running turn or call `stopGeneration()`, then retry.
///
/// Also a [StateError] (what the web host threw before) and a
/// [PlatformException] with code `SESSION_BUSY` (what the native hosts threw
/// before), so code written against either keeps catching it.
class LocalAiSessionBusyException extends PlatformException
    implements StateError {
  LocalAiSessionBusyException(this.sessionId, String message)
    : super(code: 'SESSION_BUSY', message: message);

  final int sessionId;

  @override
  String get message => super.message!;

  @override
  StackTrace? get stackTrace => null;

  @override
  String toString() => 'LocalAiSessionBusyException($sessionId): $message';
}

/// A failure reported by the model during generation: thrown by the
/// one-shot generate calls for the OS's own generation errors (ML Kit GenAI
/// on Android, FoundationModels on Apple, `GENERATION_ERROR` on Windows), and
/// delivered on the response stream for the session that caused it on every
/// platform.
///
/// Also a [PlatformException] with code `GENERATION_ERROR` (what Windows
/// already threw), carrying [errorCode] and [retryDelay] in its details, so
/// code that catches the native hosts' platform errors keeps catching it.
class LocalAiGenerationException extends PlatformException {
  LocalAiGenerationException(String message, {this.errorCode, this.retryDelay})
    : super(
        code: 'GENERATION_ERROR',
        message: message,
        details: errorCode == null && retryDelay == null
            ? null
            : {
                'errorCode': ?errorCode,
                if (retryDelay != null)
                  'retryDelayMs': retryDelay.inMilliseconds,
              },
      );

  /// The OS's own code for the failure, where it reports one, so callers can
  /// tell a failure worth retrying from one that is not:
  ///
  /// - Android: ML Kit GenAI's `GenAiException.ErrorCode`, an [int]: for
  ///   example `9` (`BUSY`, retry with exponential backoff), `27`
  ///   (`PER_APP_BATTERY_USE_QUOTA_EXCEEDED`) or `30`
  ///   (`BACKGROUND_USE_BLOCKED`).
  /// - Apple: the FoundationModels error case name, a [String]. An app built
  ///   with the iOS/macOS 27 SDK gets the `LanguageModelError`,
  ///   `LanguageModelSession.Error` and `SystemLanguageModel.Error` names on
  ///   OS 27 (`'rateLimited'`, `'contextSizeExceeded'`, `'timeout'`, ...)
  ///   and the `LanguageModelSession.GenerationError` names on OS 26
  ///   (`'rateLimited'`, `'exceededContextWindowSize'`, ...). Some failures
  ///   are spelled differently in the two sets, so match both.
  ///
  /// Null on Windows and the web, and wherever the platform reported no code.
  final Object? errorCode;

  /// How long the OS asks the app to wait before retrying, where it says:
  /// ML Kit GenAI's `GenAiException.retryDelay` on Android, set for requests
  /// over quota. Null elsewhere, and when ML Kit reports no delay.
  final Duration? retryDelay;

  @override
  String get message => super.message!;

  @override
  String toString() => errorCode == null
      ? 'LocalAiGenerationException: $message'
      : 'LocalAiGenerationException($errorCode): $message';
}

/// Which OS API is answering.
enum LocalAiBackendKind {
  androidMlKitGenAi,
  appleFoundationModels,
  windowsAiFoundry,

  /// Windows AI Foundry is present but this build could not resolve the
  /// Windows App SDK projection, so no inference can run.
  windowsAiFoundryUnconfigured,

  /// The browser Prompt API (`self.LanguageModel`). Named for Chrome, where
  /// it shipped first, but reported by every browser that exposes the API —
  /// Microsoft Edge included. Read [LocalAiBackendCapabilities.promptApiProvider]
  /// for which browser, and [LocalAiBackendCapabilities.modelName] for which
  /// model, is actually answering.
  chromePromptApi,
  unsupported,
}

/// Which browser serves the Prompt API (`self.LanguageModel`) on the web.
///
/// Chrome and Edge expose the same global with the same shape, but back it
/// with different models (Gemini Nano and Aion Instruct) and different
/// requirements, so an app that wants to say which model it runs, or link the
/// right setup page, needs to know which one it got.
enum LocalAiPromptApiProvider {
  /// Google Chrome, backed by Gemini Nano.
  chrome,

  /// Microsoft Edge, backed by Aion Instruct (developer preview).
  edge,

  /// Another browser exposing `LanguageModel` (Opera, Brave, a Chromium
  /// build …): the model behind it is not known.
  other,
}

/// What the *running* host can do. Every field is a runtime property of this
/// device + OS + build: the same binary reports `supportsVision: false` on
/// iOS 26 and can report `true` on iOS 27 when built with its SDK.
class LocalAiBackendCapabilities {
  const LocalAiBackendCapabilities({
    required this.backend,
    required this.platform,
    required this.apiName,
    this.supportsToolCalling = false,
    this.supportsStructuredOutput = false,
    this.supportsVision = false,
    this.supportsTokenCount = false,
    this.supportsModelDownload = false,
    this.supportsPlayStoreRedirect = false,
    this.supportsPrivateCloudCompute = false,
    this.privateCloudAvailability =
        LocalAiPrivateCloudAvailability.unavailableOther,
    this.isConfigured = false,
    this.vendor,
    this.modelName,
    this.promptApiProvider,
  });

  final LocalAiBackendKind backend;
  final String platform;

  /// A human-readable label for the API and, where known, its model, such as
  /// `'Chrome Prompt API (Gemini Nano)'` or `'Edge Prompt API (Aion
  /// Instruct)'`. For display only: branch on [backend],
  /// [promptApiProvider] or the capability flags instead.
  final String apiName;

  /// Who ships the backend, such as `'Google Chrome'` or `'Microsoft Edge'`.
  /// Null when the host does not report it. Not to be confused with
  /// [LocalAiModelSelection.provider], the label of the API that answered.
  final String? vendor;

  /// The on-device model answering, such as `'Gemini Nano'` or `'Aion
  /// Instruct'`. Null when the host cannot tell which model it is.
  final String? modelName;

  /// On the web, which browser serves the Prompt API. Null on every other
  /// platform, and on a browser without the Prompt API.
  final LocalAiPromptApiProvider? promptApiProvider;

  /// Native function calling. False where tool use has to be woven into the
  /// prompt instead.
  final bool supportsToolCalling;

  /// Generation constrained to a JSON schema.
  final bool supportsStructuredOutput;
  final bool supportsVision;

  /// A real tokenizer is reachable, so token counts are exact rather than a
  /// character estimate.
  final bool supportsTokenCount;
  final bool supportsModelDownload;
  final bool supportsPlayStoreRedirect;
  final bool supportsPrivateCloudCompute;
  final LocalAiPrivateCloudAvailability privateCloudAvailability;

  /// Whether this backend has a cloud execution path. Apple uses Private
  /// Cloud Compute; Android uses Firebase AI Logic and requires app setup.
  bool get supportsCloudInference =>
      supportsPrivateCloudCompute ||
      backend == LocalAiBackendKind.androidMlKitGenAi;

  /// The backend is present AND this build can drive it.
  final bool isConfigured;

  static const unsupported = LocalAiBackendCapabilities(
    backend: LocalAiBackendKind.unsupported,
    platform: 'unknown',
    apiName: 'Unknown',
  );
}

/// Sampling for a single call, overriding what the session was created with.
///
/// A session fixes its sampling at creation, which is what an engine-style
/// caller wants. Both Apple's `respond(options:)` and ML Kit's request
/// builder also take options per request, though, so a prompt-oriented caller
/// can vary temperature or length for one turn without disturbing the
/// conversation. Every field is null-means-inherit.
class LocalAiGenerationOverrides {
  const LocalAiGenerationOverrides({
    this.temperature,
    this.topP,
    this.topK,
    this.maxOutputTokens,
  });

  final double? temperature;
  final double? topP;
  final int? topK;
  final int? maxOutputTokens;

  /// True when nothing is actually overridden, so callers can skip sending
  /// an object that would change nothing.
  bool get isEmpty =>
      temperature == null &&
      topP == null &&
      topK == null &&
      maxOutputTokens == null;
}

/// An event from the host, tagged with the session it belongs to.
sealed class LocalAiHostEvent {
  const LocalAiHostEvent();
}

/// The browser reported that it evicted earlier conversation context.
/// Usage snapshots do not identify which messages were removed.
class LocalAiContextOverflowEvent extends LocalAiHostEvent {
  const LocalAiContextOverflowEvent({
    required this.sessionId,
    this.usageBefore,
    this.usageAfter,
  });

  final int sessionId;

  /// Usage immediately before the generating call (not before each eviction).
  final int? usageBefore;

  /// Usage when the browser dispatched the event, not the final turn usage.
  final int? usageAfter;
}

/// Optional host support for reading the context currently retained.
/// Keeps existing third-party LocalAiHost implementations compatible.
abstract interface class LocalAiContextUsageHost {
  Future<int?> contextUsage({required int sessionId});
}

/// A slice of generated text. [partialResult] is a delta, not the running
/// total, and [done] marks the final event of a generation.
class LocalAiTokenEvent extends LocalAiHostEvent {
  const LocalAiTokenEvent({
    required this.sessionId,
    required this.partialResult,
    required this.done,
  });

  final int sessionId;
  final String partialResult;
  final bool done;
}

/// A generation failure, delivered as a tagged data event rather than a stream
/// error so it reaches only the session that caused it.
class LocalAiErrorEvent extends LocalAiHostEvent {
  const LocalAiErrorEvent({
    required this.sessionId,
    required this.message,
    this.errorCode,
    this.retryDelay,
  });

  final int sessionId;
  final String message;

  /// The OS's own code for the failure, where it reports one; see
  /// `LocalAiGenerationException.errorCode`.
  final Object? errorCode;

  /// How long the OS asks the app to wait before retrying, where it says;
  /// see `LocalAiGenerationException.retryDelay`.
  final Duration? retryDelay;
}

/// Progress of the OS feature download. Not session-scoped.
class LocalAiDownloadProgressEvent extends LocalAiHostEvent {
  const LocalAiDownloadProgressEvent({
    required this.bytesDownloaded,
    required this.bytesTotal,
  });

  final int bytesDownloaded;
  final int bytesTotal;

  /// 0..100, or null when the host reports no total to divide by.
  int? get percent => bytesTotal > 0
      ? ((bytesDownloaded / bytesTotal) * 100).clamp(0, 100).round()
      : null;
}

/// The operations a platform host must provide. Implemented twice — over
/// pigeon on Android/iOS/macOS/Windows, and over Chrome's Prompt API on web —
/// so everything above this line is written once.
abstract class LocalAiHost {
  /// Host events for every session, plus download progress. Broadcast: each
  /// session filters by its own id.
  Stream<LocalAiHostEvent> get events;

  Future<LocalAiAvailability> checkAvailability();

  Future<String> availabilityReason();

  Future<LocalAiBackendCapabilities> getBackendInfo();

  /// Starts the OS feature download. A failure to *start* is reported by
  /// throwing — `LocalAi.ensureReady()` fails with it instead of waiting out
  /// its timeout. The web host throws
  /// [LocalAiUserActivationRequiredException] outside a user gesture.
  Future<void> downloadFeature();

  Future<bool> openAICorePlayStore();

  Future<LocalAiModelSelection> createModel({
    required bool supportImage,
    LocalAiExecutionPolicy executionPolicy =
        LocalAiExecutionPolicy.onDeviceOnly,
    LocalAiAndroidConfiguration? android,
  });

  Future<void> closeModel();

  Future<LocalAiModelSelection> createSession({
    required int sessionId,
    LocalAiExecutionPolicy executionPolicy =
        LocalAiExecutionPolicy.onDeviceOnly,
    LocalAiAndroidConfiguration? android,
    required double temperature,
    required int topK,
    double? topP,
    int? maxOutputTokens,
    String? systemInstruction,
    List<LocalAiTool>? tools,
    String? guardrails,
  });

  Future<void> closeSession(int sessionId);

  Future<void> addQueryChunk({required int sessionId, required String text});

  Future<void> addImage({
    required int sessionId,
    required Uint8List imageBytes,
  });

  Future<LocalAiGenerationResult> generateResponse(
    int sessionId, {
    LocalAiGenerationOverrides? overrides,
  });

  Future<void> generateResponseAsync(
    int sessionId, {
    LocalAiGenerationOverrides? overrides,
  });

  Future<String> generateStructuredResponse({
    required int sessionId,
    required String schemaJson,
    LocalAiGenerationOverrides? overrides,
  });

  Future<void> stopGeneration(int sessionId);

  /// Exact count where the host has a tokenizer; throws
  /// [LocalAiTokenizerUnavailable] where it doesn't, so the caller decides
  /// whether to estimate.
  ///
  /// Measured against [sessionId]. The native tokenizers are model-wide and
  /// ignore it; the web arm measures on that session, after any turn it is
  /// generating has finished.
  Future<int> countTokens({required int sessionId, required String text});

  /// Total context in tokens, shared by the session's earlier turns, a
  /// request and its answer; null where the host cannot report it.
  ///
  /// Read for [sessionId]. The native limits are model-wide and ignore it;
  /// the web arm reads that session's `contextWindow`.
  Future<int?> tokenLimit({required int sessionId});
}

/// Thrown by [LocalAiHost.countTokens] when the host has no tokenizer to ask.
/// Distinct from a transport failure so `LocalAiSession.sizeInTokens` can fall
/// back to an estimate for this case only, and surface real wiring bugs.
class LocalAiTokenizerUnavailable implements Exception {
  LocalAiTokenizerUnavailable(this.message);

  final String message;

  @override
  String toString() => 'LocalAiTokenizerUnavailable: $message';
}
