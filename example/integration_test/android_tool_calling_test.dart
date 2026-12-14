import 'dart:io';

import 'package:flutter_local_ai/flutter_local_ai.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Device check for Android function calling: Gemini Nano asks for a Dart
/// tool, the handler runs, and the answer uses its result.
///
/// Run from `example`:
///   flutter test integration_test/android_tool_calling_test.dart -d DEVICE_ID
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<LocalAiModel?> readyModel() async {
    if (!Platform.isAndroid) {
      markTestSkipped('Android function calling only.');
      return null;
    }
    if (await LocalAi.availability() != LocalAiAvailability.available) {
      markTestSkipped('Requires Gemini Nano to be available.');
      return null;
    }
    if (!(await LocalAi.capabilities()).supportsToolCalling) {
      markTestSkipped('This device does not report FUNCTION_CALLING.');
      return null;
    }
    return LocalAiModel.create();
  }

  LocalAiTool weatherTool(List<Map<String, dynamic>> calls) => LocalAiTool(
    name: 'getWeather',
    description: 'Returns the current weather for a city.',
    parameters: const [
      ToolParameter(
        name: 'city',
        type: ToolArgumentType.string,
        description: 'The city name, for example Rome.',
      ),
    ],
    onCall: (arguments) async {
      calls.add(arguments);
      return {'city': arguments['city'], 'condition': 'snow', 'celsius': -7};
    },
  );

  testWidgets('generate runs a Dart tool and uses its result', (tester) async {
    final model = await readyModel();
    if (model == null) return;
    final calls = <Map<String, dynamic>>[];
    try {
      final session = await model.openSession(
        temperature: 0.1,
        systemInstruction: 'Use the tools you are given to answer.',
        tools: [weatherTool(calls)],
      );
      await session.addQueryChunk(
        'What is the weather in Rome right now? Use getWeather.',
      );
      final result = await session.getResponseWithMetadata();
      // ignore: avoid_print
      print('[tool test] calls=$calls answer=${result.text}');
      expect(calls, isNotEmpty);
      expect(result.text, isNotEmpty);
      expect(result.text.toLowerCase(), anyOf(contains('snow'), contains('7')));

      // A second turn after a tool round must still work.
      await session.addQueryChunk('Thanks. Answer in one word: ok?');
      final followUp = await session.getResponse();
      // ignore: avoid_print
      print('[tool test] follow-up=$followUp');
      expect(followUp, isNotEmpty);
    } finally {
      await model.close();
    }
  });

  testWidgets('stream runs a Dart tool and streams the answer', (tester) async {
    final model = await readyModel();
    if (model == null) return;
    final calls = <Map<String, dynamic>>[];
    try {
      final session = await model.openSession(
        temperature: 0.1,
        systemInstruction: 'Use the tools you are given to answer.',
        tools: [weatherTool(calls)],
      );
      await session.addQueryChunk(
        'What is the weather in Milan? Use getWeather.',
      );
      final text = await session.getResponseAsync().join();
      // ignore: avoid_print
      print('[tool test] stream calls=$calls answer=$text');
      expect(calls, isNotEmpty);
      expect(text, isNotEmpty);
    } finally {
      await model.close();
    }
  });

  testWidgets('FlutterLocalAi.registerTools works on Android', (tester) async {
    final model = await readyModel();
    if (model == null) return;
    await model.close();
    final calls = <Map<String, dynamic>>[];
    final ai = FlutterLocalAi();
    expect(
      await ai.initialize(instructions: 'Use your tools to answer.'),
      isTrue,
    );
    expect((await ai.getPlatformInfo()).supportsToolCalling, isTrue);
    await ai.registerTools([weatherTool(calls)]);
    final response = await ai.generateText(
      prompt: 'What is the weather in Turin? Use getWeather.',
    );
    // ignore: avoid_print
    print('[tool test] facade calls=$calls answer=${response.text}');
    expect(calls, isNotEmpty);
    expect(response.text, isNotEmpty);
    await ai.registerTools(const []);
  });
}
