import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_ai/flutter_local_ai.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('native session snapshot and compaction lifecycle', (
    tester,
  ) async {
    if (!Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS) {
      markTestSkipped(
        'Native maintenance is implemented on Android and Apple.',
      );
      return;
    }
    if (await LocalAi.availability() != LocalAiAvailability.available) {
      markTestSkipped('Requires a device with its on-device model available.');
      return;
    }
    final model = await LocalAiModel.create();
    try {
      final session = await model.openSession(systemInstruction: 'Be concise.');
      final features = await session.features();
      expect(features.supportsSnapshots, isTrue);
      expect(features.supportsCompaction, isTrue);
      expect(features.supportsPrewarming, isTrue);
      expect(features.supportsPromptPrefixPrewarming, !Platform.isAndroid);

      await session.compact(summary: 'The user lives in Rome.');
      final snapshot = await session.exportSnapshot();
      final decoded = jsonDecode(snapshot) as Map<String, dynamic>;
      expect(decoded['version'], 1);
      expect(decoded['transcript'], contains('The user lives in Rome.'));

      final restored = await model.openSession(
        systemInstruction: 'Be concise.',
      );
      await restored.restoreSnapshot(snapshot);
      final restoredData = jsonDecode(await restored.exportSnapshot()) as Map;
      // JSON serialization order is not part of the Apple transcript format.
      if (Platform.isAndroid) {
        expect(restoredData['transcript'], decoded['transcript']);
      } else {
        expect(
          jsonDecode(restoredData['transcript'] as String),
          jsonDecode(decoded['transcript'] as String),
        );
      }

      final mismatched = await model.openSession(
        systemInstruction: 'Different instructions.',
      );
      await expectLater(
        mismatched.restoreSnapshot(snapshot),
        throwsA(
          isA<PlatformException>().having(
            (error) => error.code,
            'code',
            'INVALID_SESSION_SNAPSHOT',
          ),
        ),
      );
      // Failure must leave a fresh session usable.
      await mismatched.compact(summary: 'A new context.');
      await restored.addQueryChunk('Pending input');
      await expectLater(
        restored.compact(summary: 'Must not replace pending input'),
        throwsA(
          isA<PlatformException>().having(
            (error) => error.code,
            'code',
            'SESSION_HAS_PENDING_INPUT',
          ),
        ),
      );
      // Prewarming is last because it may asynchronously allocate model resources.
      await session.prewarm();
    } finally {
      await model.close();
    }
  });
}
