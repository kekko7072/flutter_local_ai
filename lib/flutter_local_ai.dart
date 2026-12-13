library;

export 'src/flutter_local_ai.dart';
export 'src/models/ai_response.dart';
export 'src/models/generation_config.dart';
export 'src/models/model_status.dart';
export 'src/models/platform_info.dart';
export 'src/models/tool.dart';

// Session API: the multi-session, buffer-then-generate surface for apps and
// adapters. It adds images, concurrent sessions, cancellation and exact token
// counts to the one-shot facade.
export 'src/session/local_ai.dart';
export 'src/session/local_ai_host_api.dart'
    show
        LocalAiAvailability,
        LocalAiBackendCapabilities,
        LocalAiBackendKind,
        LocalAiGenerationOverrides,
        LocalAiGenerationResult,
        LocalAiAndroidConfiguration,
        LocalAiExecutionPolicy,
        LocalAiExecutionLocation,
        LocalAiPrivateCloudAvailability,
        LocalAiModelSelection,
        LocalAiHost,
        LocalAiSessionFeatures,
        LocalAiSessionMaintenanceHost,
        LocalAiHostEvent,
        LocalAiContextOverflowEvent,
        LocalAiContextUsageHost,
        LocalAiTokenEvent,
        LocalAiErrorEvent,
        LocalAiDownloadProgressEvent,
        LocalAiGenerationException,
        LocalAiSessionBusyException,
        LocalAiTokenizerUnavailable,
        LocalAiUnavailableException,
        LocalAiUnsupportedException,
        LocalAiUserActivationRequiredException;
export 'src/session/local_ai_model.dart';
// `UnknownToolException` escapes into app-visible code: a tool call the
// session never offered, replayed through `FakeLocalAiHost.invokeTool`.
export 'src/session/local_ai_tool_registry.dart' show UnknownToolException;
// `debugLocalAiHost` lets tests (and the bridge package's tests) swap in a
// fake host without reaching into src/.
export 'src/session/local_ai_runtime.dart';
export 'src/session/local_ai_session.dart';

// genUI integration: turn a user goal into a genui-renderable module spec.
export 'src/genui/genui_module_spec.dart';
export 'src/genui/local_ai_ui_generator.dart';
