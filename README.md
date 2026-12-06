# PR #41 local validation — 2026-12-06

Tested commit: 693c3a9dd7e0a9f7de278a6f41175ce6e3fbd3e5

Environment: macOS, Chrome 158.0.8127.108, installed Gemini Nano GPU model, Flutter 3.50.0 / Dart 3.14.0.

## Live Chrome probe

Ran `flutter run -d web-server --web-port 8765 -t lib/context_overflow_probe.dart` from `example/` and selected Run local probe in Chrome.

- Availability: available. Context window: 9,216 tokens.
- Prompt overflow at turn 14: usage before and at dispatch 9,158; after completion 9,158; response length 2.
- Streaming overflow at turn 15: same usage; one streamed chunk, response length 2.
- Abort on overflow at turn 16: response length 0.
- Final result: `{"eventsClosed":true,"passed":true}`.

The equal usage readings are valid: this run does not demonstrate a lower retained count after completion. It does confirm immediate overflow delivery, working streaming, cancellation from the overflow listener, and stream completion on session close. No code fix was needed.

![Overflow events](overflow-events.png)

![Completed probe](probe-result.png)

## Local checks

- `flutter test`: all 163 VM tests passed.
- `flutter analyze`: no issues found.
- Existing GitHub CI: all nine checks passed for the tested commit.

Native AI inference and the separate browser fake-host suite were not run in this validation. Flutter-generated lockfile and analyzer migrations were reverted after testing; application source was unchanged.
