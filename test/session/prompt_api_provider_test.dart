import 'package:flutter_local_ai/flutter_local_ai.dart';
import 'package:flutter_local_ai/src/session/web/prompt_api_provider.dart';
import 'package:flutter_test/flutter_test.dart';

const _chromeUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/151.0.0.0 Safari/537.36';
const _edgeUa = '$_chromeUa Edg/158.0.0.0';

void main() {
  group('detectPromptApiProvider', () {
    group('from client hints', () {
      test('Chrome', () {
        expect(
          detectPromptApiProvider(
            brands: ['Chromium', 'Google Chrome', 'Not_A Brand'],
            userAgent: _chromeUa,
          ),
          LocalAiPromptApiProvider.chrome,
        );
      });

      test('Edge, whose brands also list Chromium', () {
        expect(
          detectPromptApiProvider(
            brands: ['Microsoft Edge', 'Chromium', 'Not_A Brand'],
            userAgent: _edgeUa,
          ),
          LocalAiPromptApiProvider.edge,
        );
      });

      test('Edge WebView2', () {
        expect(
          detectPromptApiProvider(
            brands: ['Microsoft Edge WebView2', 'Chromium', 'Not_A Brand'],
          ),
          LocalAiPromptApiProvider.edge,
        );
      });

      test('trusts brands over a User-Agent string that says otherwise', () {
        // Client hints are the more reliable source: a UA override (say,
        // devtools emulation) must not flip a browser that names itself.
        expect(
          detectPromptApiProvider(
            brands: ['Microsoft Edge', 'Chromium'],
            userAgent: _chromeUa,
          ),
          LocalAiPromptApiProvider.edge,
        );
      });

      test('another Chromium browser is other, not Chrome', () {
        for (final brands in [
          ['Opera', 'Chromium', 'Not_A Brand'],
          ['Brave', 'Chromium', 'Not_A Brand'],
          ['Chromium', 'Not_A Brand'],
        ]) {
          expect(
            detectPromptApiProvider(brands: brands, userAgent: _chromeUa),
            LocalAiPromptApiProvider.other,
            reason: '$brands',
          );
        }
      });
    });

    group('falls back to the User-Agent string', () {
      for (final brands in [null, <String>[]]) {
        test('Edge before Chrome (brands: $brands)', () {
          expect(
            detectPromptApiProvider(brands: brands, userAgent: _edgeUa),
            LocalAiPromptApiProvider.edge,
          );
        });

        test('Chrome (brands: $brands)', () {
          expect(
            detectPromptApiProvider(brands: brands, userAgent: _chromeUa),
            LocalAiPromptApiProvider.chrome,
          );
        });
      }

      test('Opera and Firefox are other', () {
        expect(
          detectPromptApiProvider(userAgent: '$_chromeUa OPR/120.0.0.0'),
          LocalAiPromptApiProvider.other,
        );
        expect(
          detectPromptApiProvider(
            userAgent:
                'Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 '
                'Firefox/140.0',
          ),
          LocalAiPromptApiProvider.other,
        );
      });

      test('nothing known is other', () {
        expect(detectPromptApiProvider(), LocalAiPromptApiProvider.other);
      });
    });
  });

  group('PromptApiProviderInfo', () {
    test('keeps the Chrome apiName earlier releases reported', () {
      final chrome = PromptApiProviderInfo.of(LocalAiPromptApiProvider.chrome);
      expect(chrome.apiName, 'Chrome Prompt API (Gemini Nano)');
      expect(chrome.modelName, 'Gemini Nano');
      expect(chrome.vendorName, 'Google Chrome');
    });

    test('names Edge and its model', () {
      final edge = PromptApiProviderInfo.of(LocalAiPromptApiProvider.edge);
      expect(edge.apiName, 'Edge Prompt API (Aion Instruct)');
      expect(edge.modelName, 'Aion Instruct');
      expect(edge.vendorName, 'Microsoft Edge');
      expect(edge.missingApiHint, contains('edge://flags'));
      expect(edge.unavailableHint, contains('edge://on-device-internals'));
    });

    test('claims no model for an unknown browser', () {
      final other = PromptApiProviderInfo.of(LocalAiPromptApiProvider.other);
      expect(other.modelName, isNull);
      expect(other.vendorName, isNull);
      expect(other.apiName, isNot(contains('Gemini')));
    });
  });

  test('LocalAiPlatformInfo carries provider and model through', () {
    final info = LocalAiPlatformInfo.fromCapabilities(
      const LocalAiBackendCapabilities(
        backend: LocalAiBackendKind.chromePromptApi,
        platform: 'web',
        apiName: 'Edge Prompt API (Aion Instruct)',
        vendor: 'Microsoft Edge',
        modelName: 'Aion Instruct',
        promptApiProvider: LocalAiPromptApiProvider.edge,
      ),
    );
    expect(info.backend, LocalAiBackend.chromePromptApi);
    expect(info.vendor, 'Microsoft Edge');
    expect(info.modelName, 'Aion Instruct');
  });
}
