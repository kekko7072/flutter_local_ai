import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../models/schema_validation.dart';
import 'local_ai_host_api.dart';

/// A generation session on the OS built-in model.
///
/// Sessions are keyed by [sessionId]; generated tokens arrive on the host's
/// shared event stream tagged with that id, so a session consumes only its
/// own output. Turn shape is buffer-then-generate: [addQueryChunk] (and
/// [addImage]) accumulate the turn, then one of the generate calls consumes
/// it.
class LocalAiSession {
  LocalAiSession({
    required this.sessionId,
    required this._host,
    this.executionLocation = LocalAiExecutionLocation.onDevice,
    this.provider = 'Unknown on-device provider',
    this.fallbackUsed = false,
    required this._onClose,
  });

  final int sessionId;
  final LocalAiExecutionLocation executionLocation;
  final String provider;
  final bool fallbackUsed;
  final LocalAiHost _host;
  final void Function() _onClose;

  bool _isClosed = false;

  /// Whether [close] has run. A closed session throws on every operation
  /// rather than silently reopening native state.
  bool get isClosed => _isClosed;

  void _assertOpen() {
    if (_isClosed) {
      throw StateError('Session $sessionId is closed.');
    }
  }

  /// Adds text to the pending turn. Call repeatedly to build a turn from
  /// parts; the next generate call consumes everything accumulated.
  Future<void> addQueryChunk(String text) {
    _assertOpen();
    return _host.addQueryChunk(sessionId: sessionId, text: text);
  }

  /// Adds an image to the pending turn.
  ///
  /// Throws [LocalAiUnsupportedException] where the host has no vision path
  /// (iOS/macOS 26, web). Check `LocalAi.capabilities().supportsVision`
  /// first. Add images before the text they belong to, matching how the
  /// native hosts assemble a multimodal request.
  Future<void> addImage(Uint8List imageBytes) {
    _assertOpen();
    return _host.addImage(sessionId: sessionId, imageBytes: imageBytes);
  }

  /// Runtime maintenance support for this session and its selected provider.
  Future<LocalAiSessionFeatures> features() {
    _assertOpen();
    final host = _host;
    return host is LocalAiSessionMaintenanceHost
        ? (host as LocalAiSessionMaintenanceHost).sessionFeatures(sessionId)
        : Future.value(const LocalAiSessionFeatures());
  }

  LocalAiSessionMaintenanceHost get _maintenance {
    _assertOpen();
    final host = _host;
    if (host is LocalAiSessionMaintenanceHost) {
      return host as LocalAiSessionMaintenanceHost;
    }
    throw LocalAiUnsupportedException(
      'sessionMaintenance',
      'This host does not support session maintenance.',
    );
  }

  /// Best-effort model preloading; does not generate or append a turn.
  /// Apple also supports a [promptPrefix]. Android only supports prefix-free
  /// warmup for onDeviceOnly sessions. Call ahead of the next generation.
  Future<void> prewarm({String? promptPrefix}) =>
      _maintenance.prewarmSession(sessionId, promptPrefix: promptPrefix);

  /// Exports opaque, versioned conversation state. Store it privately: it can
  /// contain prompts, responses, tool output, and Apple image attachments.
  /// No files are written by this package and no model/KV cache is exported.
  /// Requires an idle session with no pending text/images. Snapshots are
  /// backend-specific and may become incompatible after an OS/SDK update.
  Future<String> exportSnapshot() => _maintenance.exportSession(sessionId);

  /// Restores into a fresh, empty session opened with the same configuration
  /// (including tools, instructions, routing, sampling, and guardrails).
  /// Rebind tool callbacks with openSession before calling this method.
  /// A mismatched/invalid snapshot fails without changing the session.
  /// Only restore trusted snapshots created by your app.
  Future<void> restoreSnapshot(String snapshot) =>
      _maintenance.restoreSession(sessionId, snapshot);

  /// Replaces prior conversation history with [summary], preserving the
  /// original instructions, tools, sampling, guardrails, and routing policy.
  /// The app supplies the summary; this performs no inference or cloud call.
  /// Requires an idle session with no pending input. Removed history and
  /// attachments are discarded; exportSnapshot first if they must be saved.
  Future<void> compact({required String summary}) {
    final host = _maintenance;
    if (summary.trim().isEmpty) {
      throw ArgumentError.value(summary, 'summary', 'Must not be empty.');
    }
    return host.compactSession(sessionId, summary);
  }

  /// Generates the full response for the pending turn.
  ///
  /// [overrides] varies sampling for this call only, leaving the session's
  /// own settings alone. Hosts that fix sampling per session (the Chrome
  /// Prompt API) log once and ignore it.
  Future<String> getResponse({LocalAiGenerationOverrides? overrides}) {
    _assertOpen();
    return getResponseWithMetadata(
      overrides: overrides,
    ).then((result) => result.text);
  }

  /// Generates a full response and reports which provider actually answered.
  Future<LocalAiGenerationResult> getResponseWithMetadata({
    LocalAiGenerationOverrides? overrides,
  }) {
    _assertOpen();
    return _host.generateResponse(
      sessionId,
      overrides: _meaningful(overrides),
    );
  }

  /// Generates the response as a stream of deltas — each event is the newly
  /// produced text, not the running total.
  ///
  /// Cancelling the subscription detaches the Dart side; call
  /// [stopGeneration] to actually stop the model decoding.
  Stream<String> getResponseAsync({LocalAiGenerationOverrides? overrides}) {
    _assertOpen();

    // A StreamController rather than `async*` so cleanup runs on done, on
    // error AND on consumer cancel — an abandoned stream must still drop its
    // subscription to the shared host event stream.
    final controller = StreamController<String>();
    StreamSubscription<LocalAiHostEvent>? subscription;
    var finished = false;

    Future<void> cleanup() async {
      if (finished) return;
      finished = true;
      await subscription?.cancel();
    }

    controller.onListen = () {
      subscription = _host.events.listen(
        (event) {
          if (controller.isClosed) return;
          switch (event) {
            case LocalAiTokenEvent(:final sessionId, :final partialResult)
                when sessionId == this.sessionId:
              if (partialResult.isNotEmpty) controller.add(partialResult);
              if (event.done) {
                cleanup();
                controller.close();
              }
            case LocalAiErrorEvent(
                  :final sessionId,
                  :final message,
                  :final errorCode,
                  :final retryDelay,
                )
                when sessionId == this.sessionId:
              controller.addError(
                LocalAiGenerationException(
                  message,
                  errorCode: errorCode,
                  retryDelay: retryDelay,
                ),
              );
              cleanup();
              controller.close();
            default:
            // Another session's event, or download progress. Not ours.
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!controller.isClosed) controller.addError(error, stackTrace);
          cleanup();
          if (!controller.isClosed) controller.close();
        },
      );

      // Kick off generation. A synchronous native failure — before any event
      // is emitted — must surface here rather than hang the stream forever.
      _host
          .generateResponseAsync(sessionId, overrides: _meaningful(overrides))
          .catchError((Object error, StackTrace stackTrace) {
            if (!controller.isClosed) controller.addError(error, stackTrace);
            cleanup();
            if (!controller.isClosed) controller.close();
          });
    };

    controller.onCancel = cleanup;

    return controller.stream;
  }

  /// Generates a response constrained to [schema] (a JSON Schema document)
  /// and returns the raw JSON text.
  ///
  /// Throws [LocalAiUnsupportedException] on hosts reporting
  /// `supportsStructuredOutput: false` (the Android typed schema API is
  /// not bridged to this dynamic Dart schema interface). [schema] is validated in Dart first, so an unsupported construct
  /// fails with a path-qualified [ArgumentError] rather than an opaque native
  /// error after the round trip.
  Future<String> getStructuredResponse(
    Map<String, dynamic> schema, {
    LocalAiGenerationOverrides? overrides,
  }) {
    _assertOpen();
    validateGenerationSchema(schema);
    return _host.generateStructuredResponse(
      sessionId: sessionId,
      schemaJson: jsonEncode(schema),
      overrides: _meaningful(overrides),
    );
  }

  /// Stops the current generation at the model, not just at the Dart
  /// subscription. Safe to call when nothing is generating.
  Future<void> stopGeneration() => _host.stopGeneration(sessionId);

  /// Token count for [text].
  ///
  /// Exact where the host has a tokenizer. Where it doesn't — Apple below
  /// iOS/macOS 26.4, or a build made with an older Xcode — this falls back to
  /// a `length / 4` estimate so token budgeting degrades instead of failing;
  /// `LocalAi.capabilities().supportsTokenCount` says which you are getting.
  Future<int> sizeInTokens(String text) async {
    _assertOpen();
    try {
      return await _host.countTokens(sessionId: sessionId, text: text);
    } on LocalAiTokenizerUnavailable {
      return (text.length / 4).ceil();
    }
  }

  /// The model's total context window in tokens: ML Kit's per-device
  /// `getTokenLimit` on Android, Apple's `SystemLanguageModel.contextSize`,
  /// and the session's `contextWindow` on the web.
  ///
  /// The session's earlier turns, the next request and its answer all share
  /// it, so `sizeInTokens(prompt)` plus the expected answer is an exact check
  /// only for a fresh session or a one-shot call.
  ///
  /// Apple reports 4096 on OS 26, even while the model is unavailable, and
  /// the size OS 27 reports from 27. Null where the platform reports none:
  /// Windows, an Apple OS older than 26 or a build made with an SDK older
  /// than 26.4, or a browser with no limit. Throws the native
  /// `PlatformException` where the model cannot answer, such as Android
  /// before the model is ready.
  Future<int?> tokenLimit() async {
    _assertOpen();
    return _host.tokenLimit(sessionId: sessionId);
  }

  /// Current retained context in tokens, or null when unavailable.
  /// Web reads contextUsage first, falling back to inputUsage. Pending Dart
  /// query chunks are not included until sent to the browser.
  Future<int?> contextUsage() async {
    _assertOpen();
    final host = _host;
    return host is LocalAiContextUsageHost
        ? (host as LocalAiContextUsageHost).contextUsage(sessionId: sessionId)
        : null;
  }

  /// Broadcast notifications that this session lost earlier context.
  /// Subscribe before generating. Currently emitted only by the web host;
  /// no events on another backend does not guarantee full history retention.
  /// Cancel the subscription when it is no longer needed.
  Stream<LocalAiContextOverflowEvent> get contextOverflows {
    _assertOpen();
    return (_overflowController ??= _createOverflowController()).stream;
  }

  StreamController<LocalAiContextOverflowEvent>? _overflowController;
  StreamSubscription<LocalAiHostEvent>? _overflowSubscription;

  StreamController<LocalAiContextOverflowEvent> _createOverflowController() {
    late final StreamController<LocalAiContextOverflowEvent> controller;
    controller = StreamController<LocalAiContextOverflowEvent>.broadcast(
      sync: true,
      onListen: () {
        _overflowSubscription = _host.events.listen(
          (event) {
            if (event is LocalAiContextOverflowEvent &&
                event.sessionId == sessionId) {
              controller.add(event);
            }
          },
          onError: controller.addError,
          onDone: controller.close,
        );
      },
      onCancel: () {
        unawaited(_overflowSubscription?.cancel());
        _overflowSubscription = null;
      },
    );
    return controller;
  }

  /// Normalizes an override that overrides nothing to null, so every host
  /// sees either null or a real change. Sending an empty one would make a
  /// host rebuild its options for no reason — and on Apple, rebuilding can
  /// flip the sampling mode off greedy.
  static LocalAiGenerationOverrides? _meaningful(
    LocalAiGenerationOverrides? overrides,
  ) => overrides == null || overrides.isEmpty ? null : overrides;

  Future<void>? _closing;

  /// Releases the native session. Idempotent; a failed close can be retried.
  Future<void> close() => _closing ??= () async {
    _isClosed = true;
    try {
      await _host.closeSession(sessionId);
    } catch (_) {
      _isClosed = false;
      _closing = null;
      rethrow;
    }
    await _overflowSubscription?.cancel();
    unawaited(_overflowController?.close());
    _onClose();
  }();
}
