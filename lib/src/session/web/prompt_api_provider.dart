import '../local_ai_host_api.dart';

/// Which browser answers `self.LanguageModel`, decided from what the browser
/// says about itself.
///
/// No Prompt API member names the browser or the model: Chrome and Edge
/// expose the same `LanguageModel` global with the same shape. What *does*
/// tell them apart is the browser's own identity, read in order of
/// reliability:
///
/// 1. **User-Agent Client Hints** (`navigator.userAgentData.brands`). Each
///    browser lists its own brand — `'Google Chrome'`, `'Microsoft Edge'` —
///    next to `'Chromium'` and a GREASE entry. When the list is present it is
///    trusted outright, including a list naming neither browser (Opera,
///    Brave, a plain Chromium build), which is [LocalAiPromptApiProvider.other].
/// 2. **The User-Agent string**, for a page without client hints (an
///    insecure context, or a browser that does not implement them). Edge's
///    string also says `Chrome/`, so the Edge token `Edg/` is checked first,
///    and other Chromium browsers' tokens rule Chrome out.
///
/// Neither source is a security boundary — a user can spoof both — but the
/// answer only labels the model and picks the setup advice, so a spoofed
/// browser just gets the other browser's wording.
LocalAiPromptApiProvider detectPromptApiProvider({
  List<String>? brands,
  String? userAgent,
}) {
  if (brands != null && brands.isNotEmpty) {
    // `startsWith`: Edge's embedded WebView2 reports `Microsoft Edge WebView2`.
    if (brands.any((brand) => brand.startsWith('Microsoft Edge'))) {
      return LocalAiPromptApiProvider.edge;
    }
    if (brands.contains('Google Chrome')) {
      return LocalAiPromptApiProvider.chrome;
    }
    return LocalAiPromptApiProvider.other;
  }
  final ua = userAgent ?? '';
  if (RegExp(r'\bEdg(e|A|iOS)?/').hasMatch(ua)) {
    return LocalAiPromptApiProvider.edge;
  }
  const otherChromium = [
    'OPR/',
    'Brave',
    'YaBrowser/',
    'Vivaldi/',
    'SamsungBrowser/',
  ];
  if (otherChromium.any(ua.contains)) return LocalAiPromptApiProvider.other;
  if (ua.contains('Chrome/')) return LocalAiPromptApiProvider.chrome;
  return LocalAiPromptApiProvider.other;
}

/// What the web host says about the browser it runs in: names, the model,
/// and the setup advice that differs between browsers.
class PromptApiProviderInfo {
  const PromptApiProviderInfo._({
    required this.provider,
    required this.apiName,
    required this.browserName,
    required this.vendorName,
    required this.modelName,
    required this.unavailableHint,
    required this.missingApiHint,
  });

  factory PromptApiProviderInfo.of(LocalAiPromptApiProvider provider) =>
      switch (provider) {
        LocalAiPromptApiProvider.chrome => chrome,
        LocalAiPromptApiProvider.edge => edge,
        LocalAiPromptApiProvider.other => other,
      };

  static const chrome = PromptApiProviderInfo._(
    provider: LocalAiPromptApiProvider.chrome,
    // Unchanged from earlier releases, which reported it on every browser.
    apiName: 'Chrome Prompt API (Gemini Nano)',
    browserName: 'Chrome',
    vendorName: 'Google Chrome',
    modelName: 'Gemini Nano',
    unavailableHint:
        'Common causes are on-device AI turned off in Chrome Settings or by '
        'enterprise policy, too little free disk (~22 GB needed), or an '
        'ineligible GPU (more than 4 GB VRAM, or 16 GB RAM and 4 CPU cores). '
        'chrome://on-device-internals shows the details.',
    missingApiHint:
        'Use desktop Chrome 148 or newer, on a page served from localhost or '
        'HTTPS.',
  );

  static const edge = PromptApiProviderInfo._(
    provider: LocalAiPromptApiProvider.edge,
    apiName: 'Edge Prompt API (Aion Instruct)',
    browserName: 'Edge',
    vendorName: 'Microsoft Edge',
    modelName: 'Aion Instruct',
    unavailableHint:
        'Common causes are the "Prompt API" flag off in edge://flags, '
        'On-device AI turned off under Settings > Copilot and AI or by policy, '
        'too little free disk (~20 GB needed), a GPU with less than 3 GB VRAM, '
        'or a device performance class below "Medium". '
        'edge://on-device-internals shows the details.',
    missingApiHint:
        'Edge exposes the Prompt API as a developer preview: use Edge 158 or '
        'newer (159 on Linux), enable "Prompt API" in edge://flags, and serve '
        'the page from localhost or HTTPS.',
  );

  static const other = PromptApiProviderInfo._(
    provider: LocalAiPromptApiProvider.other,
    apiName: 'Prompt API',
    browserName: 'the browser',
    vendorName: null,
    modelName: null,
    unavailableHint:
        'Common causes are on-device AI turned off in the browser settings or '
        'by policy, too little free disk, or an ineligible GPU.',
    missingApiHint:
        'Use desktop Chrome 148 or newer, or Edge 158 or newer with the '
        '"Prompt API" flag enabled, on a page served from localhost or HTTPS.',
  );

  final LocalAiPromptApiProvider provider;

  /// [LocalAiBackendCapabilities.apiName].
  final String apiName;

  /// The short name used in messages ("Chrome only starts …").
  final String browserName;

  /// [LocalAiBackendCapabilities.provider].
  final String? vendorName;

  /// [LocalAiBackendCapabilities.modelName].
  final String? modelName;

  /// Appended to a reasonless `'unavailable'`.
  final String unavailableHint;

  /// Returned when this browser has no `LanguageModel` at all.
  final String missingApiHint;

  /// The model's name for messages, or a neutral stand-in when unknown.
  String get modelLabel => modelName ?? 'The on-device model';
}
