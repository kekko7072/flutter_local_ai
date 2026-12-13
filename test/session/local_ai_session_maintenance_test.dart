import 'package:flutter/services.dart';
import 'package:flutter_local_ai/flutter_local_ai.dart';
import 'package:flutter_local_ai/src/pigeon/local_ai_api.g.dart' as wire;
import 'package:flutter_local_ai/src/session/local_ai_host_native.dart';
import 'package:flutter_local_ai/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const prefix = 'dev.flutter.pigeon.flutter_local_ai.LocalAiService.';
  const codec = wire.LocalAiService.pigeonChannelCodec;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const methods = [
    'sessionFeatures',
    'prewarmSession',
    'exportSession',
    'restoreSession',
    'compactSession',
    'closeSession',
  ];

  late LocalAiSession session;
  setUp(() {
    session = LocalAiSession(
      sessionId: 7,
      host: NativeLocalAiHost(),
      onClose: () {},
    );
  });
  tearDown(() {
    for (final method in methods) {
      messenger.setMockMessageHandler('$prefix$method', null);
    }
  });

  void reply(String method, List<Object?> Function(List<Object?>) handle) {
    messenger.setMockMessageHandler('$prefix$method', (data) async {
      return codec.encodeMessage(
        handle(codec.decodeMessage(data)! as List<Object?>),
      );
    });
  }

  test(
    'per-session capabilities distinguish Android warmup from prefix caching',
    () async {
      reply('sessionFeatures', (args) {
        expect(args, [7]);
        return [
          ['prewarm', 'snapshots', 'compaction'],
        ];
      });
      final features = await session.features();
      expect(features.supportsPrewarming, isTrue);
      expect(features.supportsPromptPrefixPrewarming, isFalse);
      expect(features.supportsSnapshots, isTrue);
      expect(features.supportsCompaction, isTrue);
    },
  );

  test(
    'snapshot, summary and optional prefix survive the native channel',
    () async {
      const snapshot = '{"version":1,"transcript":"Hello 🌍"}';
      reply('exportSession', (args) {
        expect(args, [7]);
        return [snapshot];
      });
      reply('restoreSession', (args) {
        expect(args, [7, snapshot]);
        return [null];
      });
      reply('compactSession', (args) {
        expect(args, [7, 'User lives in Rome.']);
        return [null];
      });
      final prefixes = <Object?>[];
      reply('prewarmSession', (args) {
        expect(args.first, 7);
        prefixes.add(args[1]);
        return [null];
      });
      expect(await session.exportSnapshot(), snapshot);
      await session.restoreSnapshot(snapshot);
      await session.compact(summary: 'User lives in Rome.');
      await session.prewarm();
      await session.prewarm(promptPrefix: 'Hello');
      expect(prefixes, [null, 'Hello']);
    },
  );

  test('busy and unsupported operations expose typed errors', () async {
    reply('exportSession', (_) => ['SESSION_BUSY', 'Generating', null]);
    await expectLater(
      session.exportSnapshot(),
      throwsA(isA<LocalAiSessionBusyException>()),
    );
    reply(
      'prewarmSession',
      (_) => ['SESSION_FEATURE_UNSUPPORTED', 'No prefix warmup', null],
    );
    await expectLater(
      session.prewarm(promptPrefix: 'Hi'),
      throwsA(isA<LocalAiUnsupportedException>()),
    );
  });

  test(
    'invalid snapshots and pending input retain native error codes',
    () async {
      reply(
        'restoreSession',
        (_) => ['INVALID_SESSION_SNAPSHOT', 'Mismatch', null],
      );
      await expectLater(
        session.restoreSnapshot('{}'),
        throwsA(
          isA<PlatformException>().having(
            (error) => error.code,
            'code',
            'INVALID_SESSION_SNAPSHOT',
          ),
        ),
      );
      reply(
        'compactSession',
        (_) => ['SESSION_HAS_PENDING_INPUT', 'Pending', null],
      );
      await expectLater(
        session.compact(summary: 'Summary'),
        throwsA(
          isA<PlatformException>().having(
            (error) => error.code,
            'code',
            'SESSION_HAS_PENDING_INPUT',
          ),
        ),
      );
    },
  );

  test(
    'empty summary and closed session are rejected before channel calls',
    () async {
      expect(() => session.compact(summary: '  '), throwsArgumentError);
      reply('closeSession', (_) => [null]);
      await session.close();
      expect(() => session.prewarm(), throwsStateError);
      expect(() => session.exportSnapshot(), throwsStateError);
      expect(() => session.restoreSnapshot('{}'), throwsStateError);
      expect(() => session.compact(summary: 'Summary'), throwsStateError);
      expect(() => session.features(), throwsStateError);
    },
  );

  test(
    'older custom hosts remain compatible and report no maintenance support',
    () async {
      final host = FakeLocalAiHost();
      addTearDown(host.dispose);
      final older = LocalAiSession(sessionId: 1, host: host, onClose: () {});
      expect((await older.features()).supportsSnapshots, isFalse);
      expect(
        () => older.prewarm(),
        throwsA(isA<LocalAiUnsupportedException>()),
      );
      expect(
        () => older.exportSnapshot(),
        throwsA(isA<LocalAiUnsupportedException>()),
      );
    },
  );
}
