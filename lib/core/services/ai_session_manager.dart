import 'dart:async';
import 'ai_engine.dart';
import 'native_resource_manager.dart';
import '../models/conversation.dart';

class AISessionManager {
  static final AISessionManager instance = AISessionManager._();
  AISessionManager._();

  AIEngine? _activeEngine;
  bool _isLoading = false;
  String? _lastPackPath;
  String _lastManifestChecksum = '';

  final AIEngine _fallbackEngine = SmartContextAIEngine();
  final _engineChangeController = StreamController<AIEngine>.broadcast();

  AIEngine? get activeEngine => _activeEngine ?? _fallbackEngine;
  bool get isLoaded => _activeEngine != null;
  bool get isRealModelLoaded => _activeEngine?.isRealModelLoaded ?? false;
  bool get isLoading => _isLoading;
  Stream<AIEngine> get stateStream => _engineChangeController.stream;

  /// Load model with memory cleanup and context isolation
  Future<void> initializeEngine(AIEngine engine, String packPath, {String manifestChecksum = ''}) async {
    if (_isLoading) return;
    _isLoading = true;
    _lastPackPath = packPath;
    _lastManifestChecksum = manifestChecksum;

    try {
      // 1. Centralized Memory Cleanup before loading new model
      await cleanupMemory();

      _activeEngine = engine;
      await _activeEngine?.loadModel(packPath, manifestChecksum: manifestChecksum);
      _engineChangeController.add(_activeEngine!);
    } finally {
      _isLoading = false;
    }
  }

  /// Execute chat with timeout handling and automatic recovery
  Future<String> executeChat(String prompt, {String? systemPrompt, List<Message>? historySummary}) async {
    final engine = _activeEngine ?? _fallbackEngine;

    try {
      return await engine
          .chat(prompt, historySummary: historySummary, systemPrompt: systemPrompt)
          .timeout(const Duration(seconds: 90), onTimeout: () {
        throw TimeoutException('AI inference timed out after 90s');
      });
    } catch (e) {
      // If the active engine failed, fall back to the smart context engine.
      // Recover first so a later native call can be retried cleanly.
      if (engine != _fallbackEngine) {
        await recoverEngine();
      }
      // Run the fallback exactly once. If it also fails, let the error propagate
      // to the caller instead of silently double-invoking it.
      return await _fallbackEngine
          .chat(prompt, historySummary: historySummary, systemPrompt: systemPrompt)
          .timeout(const Duration(seconds: 30), onTimeout: () {
        throw TimeoutException('AI inference timed out after 30s');
      });
    }
  }

  /// Perform explicit memory cleanup & native resource release
  Future<void> cleanupMemory() async {
    if (_activeEngine != null) {
      await _activeEngine?.unloadModel();
      _activeEngine?.dispose();
      _activeEngine = null;
      _engineChangeController.add(_fallbackEngine);
    }
    NativeResourceManager.instance.releaseAllResources();
  }

  /// Recover AI engine lifecycle
  Future<void> recoverEngine() async {
    NativeResourceManager.instance.releaseAllResources();
    if (_activeEngine != null && _lastPackPath != null) {
      await _activeEngine?.loadModel(_lastPackPath!, manifestChecksum: _lastManifestChecksum);
      _engineChangeController.add(_activeEngine!);
    }
  }

  void dispose() {
    _engineChangeController.close();
  }

}
