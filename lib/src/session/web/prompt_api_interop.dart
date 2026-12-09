@JS()
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// JS interop for the browser **Prompt API** (`self.LanguageModel`).
///
/// There is no script to load: `LanguageModel` is a bare global that desktop
/// Chrome exposes from 148 on (earlier builds behind an origin trial or
/// `chrome://flags`), and Microsoft Edge from 158 on as a developer preview
/// behind `edge://flags` ("Prompt API"). Both expose the same shape; which
/// browser is answering is decided by `detectPromptApiProvider`. The single feature-detection seam every entry point
/// must gate on is [hasLanguageModel] — without it, touching `LanguageModel`
/// throws a JS `ReferenceError` on Firefox, Safari and mobile Chrome.
///
/// The surface has churned across Chrome releases, so members that exist on
/// some builds and not others get their own `'name' in object` probe
/// ([hasLanguageModelParams], [PromptSessionMembers]) rather than a blind
/// call: a missing member throws `TypeError: … is not a function`, which tells
/// a user nothing about which build they are on.
///
/// Mirrors https://developer.chrome.com/docs/ai/prompt-api:
/// ```js
/// await LanguageModel.availability(opts?)   // 'unavailable' | 'downloadable'
///                                           // | 'downloading' | 'available'
/// await LanguageModel.create(opts?)
/// await LanguageModel.params()              // pre-151 builds only
/// await session.prompt(input, opts?)
/// session.promptStreaming(input, opts?)     // ReadableStream<string>
/// await session.measureContextUsage(input)  // legacy: measureInputUsage
/// session.destroy()
/// ```
@JS('LanguageModel')
extension type LanguageModel._(JSObject _) implements JSObject {
  external static JSPromise<JSString> availability([JSObject? options]);
  external static JSPromise<PromptSession> create([JSObject? options]);

  /// Sampler bounds (`maxTemperature`, `maxTopK`, `defaultTopK`, …), read
  /// through [readSamplerBounds].
  ///
  /// Gate every call on [hasLanguageModelParams]: Chrome 151 dropped this
  /// static, keeping only `availability` and `create`, so calling it blind
  /// throws on every session creation.
  external static JSPromise<JSObject> params();
}

extension type PromptSession._(JSObject _) implements JSObject {
  external JSPromise<JSString> prompt(JSAny input, [JSObject? options]);

  /// A `ReadableStream<string>`. Typed as an opaque [JSObject] because
  /// `dart:js_interop` has no ReadableStream type; drained by
  /// [pumpTextStream], which also normalises the chunk shape.
  external JSObject promptStreaming(JSAny input, [JSObject? options]);

  /// Synchronous per spec — releases the session immediately.
  external void destroy();

  /// Token cost of [input]. The **current** spec name; gate on
  /// [PromptSessionMembers.hasMeasureContextUsage].
  external JSPromise<JSNumber> measureContextUsage(
    JSAny input, [
    JSObject? options,
  ]);

  /// The name earlier builds shipped, kept only as a fallback; gate on
  /// [PromptSessionMembers.hasMeasureInputUsage].
  external JSPromise<JSNumber> measureInputUsage(
    JSAny input, [
    JSObject? options,
  ]);

  /// The session's total context in tokens. The **current** spec name; gate
  /// on [PromptSessionMembers.hasContextWindow].
  external double get contextWindow;

  /// The name earlier builds shipped, kept only as a fallback; gate on
  /// [PromptSessionMembers.hasInputQuota].
  external double get inputQuota;
  external double get contextUsage;
  external double get inputUsage;
}

/// Presence probes for the session members Chrome renamed mid-flight.
///
/// Chrome renamed `measureInputUsage` to `measureContextUsage`. A build
/// exposes one or the other, so both names need a probe: calling the one this
/// build lacks fails with an opaque JS `TypeError` instead of a token count.
extension PromptSessionMembers on PromptSession {
  /// `'measureContextUsage' in session` — the current spec name, tried first.
  bool get hasMeasureContextUsage => has('measureContextUsage');

  /// `'measureInputUsage' in session` — the legacy name. Current Chrome no
  /// longer defines it, so code that knows only this name fails there.
  bool get hasMeasureInputUsage => has('measureInputUsage');

  /// `'contextWindow' in session` — the current spec name, tried first.
  bool get hasContextWindow => has('contextWindow');

  /// `'inputQuota' in session` — the legacy name of `contextWindow`.
  bool get hasInputQuota => has('inputQuota');
}

/// Current usage, with legacy fallback; unknown values are never estimates.
int? readContextUsage(PromptSession session) {
  final value = session.has('contextUsage')
      ? session.contextUsage
      : session.has('inputUsage')
      ? session.inputUsage
      : null;
  return value != null && value.isFinite && value >= 0 ? value.round() : null;
}

/// Installs one event name, preferring the current browser surface.
/// Returns a disposer retaining the exact JS callback identity.
void Function() listenForContextOverflow(
  PromptSession session,
  void Function() onOverflow,
) {
  final name = session.has('oncontextoverflow')
      ? 'contextoverflow'
      : session.has('onquotaoverflow')
      ? 'quotaoverflow'
      : null;
  if (name == null || !session.has('addEventListener')) return () {};
  final listener = ((JSObject event) => onOverflow()).toJS;
  session.callMethod('addEventListener'.toJS, name.toJS, listener);
  return () =>
      session.callMethod('removeEventListener'.toJS, name.toJS, listener);
}

/// Cancels an in-flight `create` / `prompt` / `promptStreaming` (passed as
/// `signal` in the options object).
extension type AbortController._(JSObject _) implements JSObject {
  external factory AbortController();

  external JSObject get signal;
  external void abort([JSAny? reason]);
}

/// `'LanguageModel' in self`. False on every browser without the Prompt API,
/// which callers map to `unavailableDeviceUnsupported` rather than throwing.
bool get hasLanguageModel => globalContext.has('LanguageModel');

/// `'params' in LanguageModel`.
///
/// The static `params()` shipped in early Prompt API builds and was removed by
/// Chrome 151. Gate the sampler clamp on this so a modern browser skips it
/// silently instead of throwing `TypeError: LanguageModel.params is not a
/// function` on every `createSession`; `create()` validates the sampling
/// regardless, so skipping the clamp costs only the friendlier error.
bool get hasLanguageModelParams {
  if (!hasLanguageModel) return false;
  return globalContext
      .getProperty<JSObject>('LanguageModel'.toJS)
      .has('params');
}

/// The sampler ceilings [LanguageModel.params] reports, as far as this build
/// reports them at all.
///
/// Each bound is read behind `has` rather than through a nullable external
/// getter: an absent JS property is `undefined`, which is not `null` under
/// dart2wasm, so a nullable getter would hand back a bound that is not there
/// and clamp sampling to garbage. A null field here means "this build
/// advertises no such ceiling", which skips that clamp.
({double? maxTemperature, int? maxTopK}) readSamplerBounds(JSObject params) => (
  maxTemperature: params.has('maxTemperature')
      ? params.getProperty<JSNumber>('maxTemperature'.toJS).toDartDouble
      : null,
  maxTopK: params.has('maxTopK')
      ? params.getProperty<JSNumber>('maxTopK'.toJS).toDartInt
      : null,
);

/// The browser's identity as `navigator` reports it, for
/// `detectPromptApiProvider`: the User-Agent Client Hints brand list
/// (`navigator.userAgentData.brands[].brand`, null where the browser or an
/// insecure context withholds client hints) and `navigator.userAgent`.
///
/// [navigator] defaults to the page's own; tests pass a fake. Every member is
/// read behind a `has` probe, so a browser missing any of them yields nulls
/// rather than a JS `TypeError`.
({List<String>? brands, String? userAgent}) readBrowserIdentity([
  JSObject? navigator,
]) {
  navigator ??= globalContext.has('navigator')
      ? globalContext.getProperty<JSObject?>('navigator'.toJS)
      : null;
  if (navigator == null) return (brands: null, userAgent: null);
  final userAgent = navigator.has('userAgent')
      ? navigator.getProperty<JSAny?>('userAgent'.toJS)
      : null;
  List<String>? brands;
  final data = navigator.has('userAgentData')
      ? navigator.getProperty<JSObject?>('userAgentData'.toJS)
      : null;
  if (data != null && data.has('brands')) {
    final list = data.getProperty<JSArray<JSObject>?>('brands'.toJS);
    if (list != null) {
      brands = [
        for (final entry in list.toDart)
          if (entry.getProperty<JSAny?>('brand'.toJS) case final brand?
              when brand.isA<JSString>())
            (brand as JSString).toDart,
      ];
    }
  }
  return (
    brands: brands,
    userAgent: userAgent != null && userAgent.isA<JSString>()
        ? (userAgent as JSString).toDart
        : null,
  );
}

/// Whether a `LanguageModel` session can measure token cost under either
/// name — `measureContextUsage` (current) or `measureInputUsage` (legacy) —
/// probed on `LanguageModel.prototype` so it can be answered before any
/// session exists.
///
/// Null when there is no prototype to probe (a non-standard global), meaning
/// "cannot tell"; the caller keeps its default and `countTokens` still
/// reports a missing tokenizer as `LocalAiTokenizerUnavailable`.
bool? get promptApiCanMeasureUsage {
  if (!hasLanguageModel) return false;
  final model = globalContext.getProperty<JSObject>('LanguageModel'.toJS);
  if (!model.has('prototype')) return null;
  final prototype = model.getProperty<JSAny?>('prototype'.toJS);
  if (prototype == null || !prototype.isA<JSObject>()) return null;
  prototype as JSObject;
  return prototype.has('measureContextUsage') ||
      prototype.has('measureInputUsage');
}

/// `navigator.userActivation.isActive`: whether the page is inside a user
/// gesture right now (transient activation), which Chrome requires before
/// `LanguageModel.create()` may start a model download.
///
/// True on a browser without the `userActivation` API, so the check never
/// blocks a download it cannot judge; `create()` still rejects with a
/// `NotAllowedError` there, which [isNotAllowedError] catches.
bool get hasTransientUserActivation {
  final navigator = globalContext.getProperty<JSObject?>('navigator'.toJS);
  if (navigator == null || !navigator.has('userActivation')) return true;
  final activation = navigator.getProperty<JSObject?>('userActivation'.toJS);
  if (activation == null || !activation.has('isActive')) return true;
  return activation.getProperty<JSBoolean>('isActive'.toJS).toDart;
}

/// Whether [error] is the JS `NotAllowedError` `create()` rejects with when a
/// download needs a user gesture the page does not have. Matches the
/// structured `DOMException.name` only, for the reasons [isAbortError] gives.
bool isNotAllowedError(Object error) =>
    _domExceptionName(error) == 'NotAllowedError';

String? _domExceptionName(Object error) {
  try {
    return (error as JSObject).getProperty<JSString?>('name'.toJS)?.toDart;
  } catch (_) {
    return null;
  }
}

/// Whether [error] is the JS `AbortError` that `AbortController.abort()`
/// produces on an in-flight `prompt()` / `promptStreaming()` — i.e. the user
/// pressing stop, not a generation failure.
///
/// Matches **only** the structured `DOMException.name`. A substring test on
/// the stringified error would classify a genuine failure whose message merely
/// mentions `AbortError` as a clean stop, and the caller would report an
/// empty, successful-looking turn instead of the error that actually happened
/// — exactly the outcome this check exists to prevent. No `is`/`as` runtime
/// check against an interop type either (unreliable across compile modes):
/// attempt the property read and treat anything not JS-shaped as "not an
/// abort".
bool isAbortError(Object error) => _domExceptionName(error) == 'AbortError';

/// Builds the `create()` options object.
///
/// `temperature` and `topK` are emitted only together — the Prompt API
/// rejects one without the other. [onDownloadProgress] is wired through the
/// `monitor` callback and always receives a 0..1 fraction: Chrome's
/// `downloadprogress` event carries `loaded` as that fraction (with `total`
/// 1), while Edge documents `loaded` against `total`, so `loaded / total` is
/// used whenever a positive `total` is present.
JSObject buildCreateOptions({
  String? systemInstruction,
  double? temperature,
  int? topK,
  List<String>? expectedInputTypes,
  JSObject? signal,
  void Function(double loaded)? onDownloadProgress,
}) {
  final map = <String, Object?>{
    if (systemInstruction != null && systemInstruction.isNotEmpty)
      'initialPrompts': [
        {'role': 'system', 'content': systemInstruction},
      ],
    if (temperature != null && topK != null) ...{
      'temperature': temperature,
      'topK': topK,
    },
    if (expectedInputTypes != null && expectedInputTypes.isNotEmpty)
      'expectedInputs': [
        for (final type in expectedInputTypes) {'type': type},
      ],
    'signal': ?signal,
  };
  final options = map.jsify()! as JSObject;
  if (onDownloadProgress != null) {
    options.setProperty(
      'monitor'.toJS,
      ((JSObject monitor) {
        monitor.callMethod(
          'addEventListener'.toJS,
          'downloadprogress'.toJS,
          ((JSObject event) {
            onDownloadProgress(downloadFraction(event));
          }).toJS,
        );
      }).toJS,
    );
  }
  return options;
}

/// A `downloadprogress` event's progress as a 0..1 fraction; see
/// [buildCreateOptions].
double downloadFraction(JSObject event) {
  final loaded = event.has('loaded')
      ? event.getProperty<JSAny?>('loaded'.toJS)
      : null;
  if (loaded == null || !loaded.isA<JSNumber>()) return 0;
  final loadedValue = (loaded as JSNumber).toDartDouble;
  final total = event.has('total')
      ? event.getProperty<JSAny?>('total'.toJS)
      : null;
  final totalValue = total != null && total.isA<JSNumber>()
      ? (total as JSNumber).toDartDouble
      : 0.0;
  final fraction = totalValue > 0 && totalValue.isFinite
      ? loadedValue / totalValue
      : loadedValue;
  return fraction.isFinite ? fraction.clamp(0.0, 1.0) : 0;
}

/// Builds the `prompt()` / `promptStreaming()` options object, or null when
/// there is nothing to pass.
JSObject? buildPromptOptions({Object? responseConstraint, JSObject? signal}) {
  final map = <String, Object?>{
    'responseConstraint': ?responseConstraint,
    'signal': ?signal,
  };
  if (map.isEmpty) return null;
  return map.jsify()! as JSObject;
}

extension type _StreamReadResult._(JSObject _) implements JSObject {
  external bool get done;
  external JSAny? get value;
}

extension type _StreamReader._(JSObject _) implements JSObject {
  external JSPromise<_StreamReadResult> read();
  external JSPromise<JSAny?> cancel([JSAny? reason]);
}

/// Drains a `ReadableStream<string>`, invoking [onChunk] once per non-empty
/// **delta**, then completing. Any reader error propagates to the caller,
/// which decides whether it is a clean stop ([isAbortError]) or a tagged error
/// event.
///
/// The Prompt API spec says every chunk is a delta — only the newly generated
/// text — but early and some current Chrome builds stream *cumulative* chunks,
/// re-sending the whole response so far. Emitting those verbatim gives the app
/// `'Hel'`, `'Hello'`, `'Hello wor'`, which a caller concatenating deltas —
/// what `LocalAiTokenEvent.partialResult` promises — renders as
/// `'HelHelloHello wor'`: every streamed answer visibly duplicating and
/// growing.
///
/// The shape is therefore decided **once, on the second chunk**: if chunk 2
/// starts with chunk 1 the stream is cumulative, otherwise it is delta, and
/// that verdict holds for the rest of the stream. One chunk is not enough to
/// tell the shapes apart, and re-deciding per chunk would be worse, not
/// better: a delta stream whose next chunk happens to begin with everything
/// emitted so far would be misread as cumulative, and re-deciding opens that
/// window at *every* chunk instead of only the second. On real subword streams
/// the second chunk almost never repeats the first, so deciding there narrows
/// the misclassification window about as far as it can go.
Future<void> pumpTextStream(
  JSObject stream,
  void Function(String chunk) onChunk,
) async {
  final reader = stream.callMethod<_StreamReader>('getReader'.toJS);
  // Everything handed to [onChunk] so far, reassembled — the prefix a
  // cumulative chunk would repeat.
  var emitted = '';
  var seenChunk = false;
  // null until the second chunk decides; then held for the whole stream.
  bool? cumulative;
  try {
    while (true) {
      final result = await reader.read().toDart;
      if (result.done) return;
      final value = result.value;
      if (value == null) continue;
      final chunk = (value as JSString).toDart;
      if (chunk.isEmpty) continue;

      final String delta;
      if (!seenChunk) {
        // Nothing to compare against yet; both shapes start the same way.
        seenChunk = true;
        delta = chunk;
        emitted = chunk;
      } else {
        cumulative ??= chunk.startsWith(emitted);
        if (cumulative) {
          // A cumulative chunk shorter than what it supposedly accumulates is
          // not cumulative at all — take it raw rather than crash on a
          // negative substring.
          delta = chunk.length >= emitted.length
              ? chunk.substring(emitted.length)
              : chunk;
          emitted = chunk;
        } else {
          delta = chunk;
          emitted += chunk;
        }
      }
      if (delta.isNotEmpty) onChunk(delta);
    }
  } finally {
    // Releases the underlying source even when the loop exits early; a
    // cancel() on an already-closed stream is a no-op, so this is safe on the
    // normal path too.
    try {
      reader.cancel();
    } catch (_) {
      // Best effort: the stream is already gone.
    }
  }
}
