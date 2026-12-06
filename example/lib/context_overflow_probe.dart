// From example/: flutter run -d web-server -t lib/context_overflow_probe.dart
// Open the printed localhost URL in the Chrome profile containing Gemini Nano.
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

// Flutter 3.44 provides these Material widgets through this library.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_local_ai/flutter_local_ai.dart';

@JS('navigator.userAgent')
external JSString get _userAgent;

void main() => runApp(const MaterialApp(home: _Probe()));

class _Probe extends StatefulWidget {
  const _Probe();

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  bool running = false;
  final rows = <Map<String, Object?>>[];

  void record(Map<String, Object?> row) => setState(() => rows.add(row));

  Future<void> run() async {
    setState(() {
      running = true;
      rows.clear();
    });
    LocalAiModel? model;
    try {
      final availability = await LocalAi.availability();
      record({'chrome': _userAgent.toDart, 'availability': availability.name});
      if (availability != LocalAiAvailability.available) return;
      model = await LocalAiModel.create();
      final session = await model.openSession();
      final limit = await session.tokenLimit();
      record({'window': limit});
      if (limit == null || limit <= 0) throw StateError('Missing token limit');
      const unit = 'The blue box contains a small red ball. ';
      final unitSize = await session.sizeInTokens(unit);
      final filler = unit * (limit ~/ (8 * unitSize)).clamp(1, 2048);
      final done = Completer<void>();
      var eventCount = 0;
      var mode = '';
      var turn = 0;
      Future<void>? stopping;
      session.contextOverflows.listen((event) {
        eventCount++;
        record({
          'mode': mode,
          'turn': turn,
          'beforeCall': event.usageBefore,
          'atDispatch': event.usageAfter,
        });
        if (mode == 'abort') stopping ??= session.stopGeneration();
      }, onDone: done.complete);
      for (final generation in ['prompt', 'stream', 'abort']) {
        mode = generation;
        final startCount = eventCount;
        for (
          var attempt = 0;
          attempt < 40 && eventCount == startCount;
          attempt++
        ) {
          turn++;
          await session.addQueryChunk(
            'Turn $turn. $filler Reply with just OK.',
          );
          final before = await session.contextUsage();
          var chunks = 0;
          var length = 0;
          if (mode == 'stream') {
            await for (final chunk in session.getResponseAsync()) {
              chunks++;
              length += chunk.length;
            }
          } else {
            length = (await session.getResponse()).length;
          }
          final after = await session.contextUsage();
          await stopping;
          record({
            'mode': mode,
            'turn': turn,
            'before': before,
            'after': after,
            'chunks': chunks,
            'responseLength': length,
          });
          if (mode == 'abort' && stopping != null && length != 0) {
            throw StateError('Generation returned text after stop');
          }
        }
        if (eventCount == startCount) throw StateError('No overflow in $mode');
        if (mode == 'abort' && stopping == null) {
          throw StateError('Stop not observed');
        }
      }
      await session.close();
      await done.future.timeout(const Duration(seconds: 5));
      record({'eventsClosed': true, 'passed': true});
    } catch (error) {
      record({'passed': false, 'error': error.toString()});
    } finally {
      try {
        await model?.close();
      } finally {
        setState(() => running = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Gemini Nano context overflow')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ElevatedButton(
          onPressed: running ? null : run,
          child: const Text('Run local probe'),
        ),
        SelectableText(rows.map(jsonEncode).join('\n')),
      ],
    ),
  );
}
