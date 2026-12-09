@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop_unsafe';

import 'package:flutter_local_ai/src/session/local_ai_host_api.dart';
import 'package:flutter_local_ai/src/session/web/local_ai_host_web.dart';
import 'package:flutter_local_ai/src/session/web/prompt_api_interop.dart';
import 'package:flutter_local_ai/src/session/web/prompt_api_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_prompt_api.dart';

/// The same web arm, against a fake Chrome and a fake Edge: one
/// `LanguageModel` global, two browsers, two models.
void main() {
  setUp(FakeLanguageModel.uninstall);
  tearDown(FakeLanguageModel.uninstall);

  group('readBrowserIdentity', () {
    test('reads client-hint brands and the UA string', () {
      final identity = readBrowserIdentity(
        fakeNavigator(brands: edgeBrands, userAgent: edgeUserAgent),
      );
      expect(identity.brands, edgeBrands);
      expect(identity.userAgent, edgeUserAgent);
      expect(
        detectPromptApiProvider(
          brands: identity.brands,
          userAgent: identity.userAgent,
        ),
        LocalAiPromptApiProvider.edge,
      );
    });

    test('a navigator without client hints falls back to the UA', () {
      final identity = readBrowserIdentity(
        fakeNavigator(userAgent: chromeUserAgent),
      );
      expect(identity.brands, isNull);
      expect(
        detectPromptApiProvider(
          brands: identity.brands,
          userAgent: identity.userAgent,
        ),
        LocalAiPromptApiProvider.chrome,
      );
    });

    test('an empty navigator yields nothing, without throwing', () {
      final identity = readBrowserIdentity(fakeNavigator());
      expect(identity.brands, isNull);
      expect(identity.userAgent, isNull);
    });

    test('the real navigator is readable', () {
      // Whatever browser runs the suite (Chromium in CI): it must answer.
      final identity = readBrowserIdentity();
      expect(identity.userAgent, isNotEmpty);
    });
  });

  group('Chrome', () {
    test('reports Gemini Nano, unchanged from earlier releases', () async {
      FakeLanguageModel.chrome().install();
      final host = WebLocalAiHost(provider: LocalAiPromptApiProvider.chrome);

      final caps = await host.getBackendInfo();
      expect(caps.backend, LocalAiBackendKind.chromePromptApi);
      expect(caps.apiName, 'Chrome Prompt API (Gemini Nano)');
      expect(caps.vendor, 'Google Chrome');
      expect(caps.modelName, 'Gemini Nano');
      expect(caps.promptApiProvider, LocalAiPromptApiProvider.chrome);
      expect(caps.supportsTokenCount, isTrue);
      expect(caps.supportsStructuredOutput, isTrue);
      expect(caps.isConfigured, isTrue);
      expect(await host.availabilityReason(), 'Gemini Nano is ready.');
    });

    test('reasonless unavailable points at Chrome', () async {
      FakeLanguageModel.chrome(availability: 'unavailable').install();
      final host = WebLocalAiHost(provider: LocalAiPromptApiProvider.chrome);

      final reason = await host.availabilityReason();
      expect(reason, contains('22 GB'));
      expect(reason, contains('chrome://on-device-internals'));
    });

    test('download progress reaches 100 from fractional loaded', () async {
      FakeLanguageModel.chrome(availability: 'downloadable').install();
      final host = WebLocalAiHost(
        provider: LocalAiPromptApiProvider.chrome,
        hasUserActivation: () => true,
      );
      final progress = _collectProgress(host);
      await host.downloadFeature();
      expect(await progress.values, [0, 50, 100]);
    });

    test('a user-gesture refusal names Chrome and Gemini Nano', () async {
      FakeLanguageModel.chrome(availability: 'downloadable').install();
      final host = WebLocalAiHost(
        provider: LocalAiPromptApiProvider.chrome,
        hasUserActivation: () => false,
      );
      await expectLater(
        host.downloadFeature(),
        throwsA(
          isA<LocalAiUserActivationRequiredException>().having(
            (e) => e.message,
            'message',
            contains('Chrome only starts the Gemini Nano download'),
          ),
        ),
      );
    });

    test('still asks for image input when the model wants it', () async {
      final languageModel = FakeLanguageModel.chrome()..install();
      final host = WebLocalAiHost(provider: LocalAiPromptApiProvider.chrome);
      final selection = await host.createModel(supportImage: true);
      expect(selection.provider, 'Chrome Prompt API (Gemini Nano)');
      await host.createSession(sessionId: 1, temperature: 0.8, topK: 3);
      expect(languageModel.createOptions.single!.has('expectedInputs'), isTrue);
    });
  });

  group('Edge', () {
    test('reports Aion Instruct, not Gemini Nano', () async {
      FakeLanguageModel.edge().install();
      final host = WebLocalAiHost(provider: LocalAiPromptApiProvider.edge);

      final caps = await host.getBackendInfo();
      // The backend kind is kept for compatibility; the provider says Edge.
      expect(caps.backend, LocalAiBackendKind.chromePromptApi);
      expect(caps.apiName, 'Edge Prompt API (Aion Instruct)');
      expect(caps.apiName, isNot(contains('Gemini')));
      expect(caps.vendor, 'Microsoft Edge');
      expect(caps.modelName, 'Aion Instruct');
      expect(caps.promptApiProvider, LocalAiPromptApiProvider.edge);
      expect(caps.isConfigured, isTrue);
      expect(await host.availabilityReason(), 'Aion Instruct is ready.');
    });

    test('does not claim a tokenizer the preview does not document', () async {
      FakeLanguageModel.edge().install();
      final host = WebLocalAiHost(provider: LocalAiPromptApiProvider.edge);
      expect((await host.getBackendInfo()).supportsTokenCount, isFalse);

      await host.createModel(supportImage: false);
      await host.createSession(sessionId: 1, temperature: 0.8, topK: 3);
      await expectLater(
        host.countTokens(sessionId: 1, text: 'hi'),
        throwsA(isA<LocalAiTokenizerUnavailable>()),
      );
      expect(await host.tokenLimit(sessionId: 1), isNull);
      expect(await host.contextUsage(sessionId: 1), isNull);
    });

    test('generates, without sampling or image options', () async {
      final languageModel = FakeLanguageModel.edge()..install();
      final host = WebLocalAiHost(provider: LocalAiPromptApiProvider.edge);
      final selection = await host.createModel(supportImage: true);
      expect(selection.provider, 'Edge Prompt API (Aion Instruct)');
      await host.createSession(
        sessionId: 1,
        temperature: 0.8,
        topK: 3,
        systemInstruction: 'Be brief.',
      );
      final options = languageModel.createOptions.single!;
      expect(options.has('temperature'), isFalse);
      expect(options.has('topK'), isFalse);
      expect(options.has('expectedInputs'), isFalse);
      // Edge throws unless the system prompt is initialPrompts[0].
      expect(options.has('initialPrompts'), isTrue);

      await host.addQueryChunk(sessionId: 1, text: 'hi');
      final result = await host.generateResponse(1);
      expect(result.text, '');
      // The response metadata names the model that actually answered.
      expect(result.provider, 'Edge Prompt API (Aion Instruct)');
      expect(languageModel.lastSession!.promptCalls, ['hi']);
    });

    test('download progress is normalised from loaded/total bytes', () async {
      FakeLanguageModel.edge(availability: 'downloadable').install();
      final host = WebLocalAiHost(
        provider: LocalAiPromptApiProvider.edge,
        hasUserActivation: () => true,
      );
      final progress = _collectProgress(host);
      await host.downloadFeature();
      expect(await progress.values, [0, 25, 100]);
    });

    test('availability reasons point at Edge setup', () async {
      FakeLanguageModel.edge(availability: 'downloadable').install();
      final host = WebLocalAiHost(provider: LocalAiPromptApiProvider.edge);
      expect(
        await host.availabilityReason(),
        startsWith('Aion Instruct is not downloaded yet.'),
      );

      FakeLanguageModel.edge(availability: 'unavailable').install();
      final reason = await host.availabilityReason();
      expect(reason, contains('edge://flags'));
      expect(reason, contains('edge://on-device-internals'));
      expect(reason, isNot(contains('Chrome')));
    });

    test('without LanguageModel, explains the Edge flag', () async {
      final host = WebLocalAiHost(provider: LocalAiPromptApiProvider.edge);
      final caps = await host.getBackendInfo();
      expect(caps.backend, LocalAiBackendKind.unsupported);
      expect(caps.modelName, isNull);
      expect(caps.promptApiProvider, isNull);
      expect(
        await host.checkAvailability(),
        LocalAiAvailability.unavailableDeviceUnsupported,
      );
      final reason = await host.availabilityReason();
      expect(reason, contains('Edge 158'));
      expect(reason, contains('edge://flags'));
    });
  });

  test('an unknown browser claims no model', () async {
    FakeLanguageModel.chrome().install();
    final host = WebLocalAiHost(provider: LocalAiPromptApiProvider.other);
    final caps = await host.getBackendInfo();
    expect(caps.apiName, 'Prompt API');
    expect(caps.modelName, isNull);
    expect(caps.promptApiProvider, LocalAiPromptApiProvider.other);
    expect(await host.availabilityReason(), 'The on-device model is ready.');
  });

  test('detects the provider from navigator when not pinned', () async {
    FakeLanguageModel.chrome().install();
    final identity = readBrowserIdentity();
    final expected = detectPromptApiProvider(
      brands: identity.brands,
      userAgent: identity.userAgent,
    );
    final host = WebLocalAiHost();
    expect(host.provider, expected);
    expect((await host.getBackendInfo()).promptApiProvider, expected);
  });
}

class _Progress {
  _Progress(this._subscription);

  final StreamSubscription<LocalAiHostEvent> _subscription;
  final List<int> _values = [];

  Future<List<int>> get values async {
    await Future<void>.delayed(Duration.zero);
    await _subscription.cancel();
    return _values;
  }
}

_Progress _collectProgress(WebLocalAiHost host) {
  late final _Progress progress;
  progress = _Progress(
    host.events.listen((event) {
      if (event is LocalAiDownloadProgressEvent) {
        progress._values.add(event.bytesDownloaded);
      }
    }),
  );
  return progress;
}
