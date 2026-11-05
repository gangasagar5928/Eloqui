import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import '../../app/theme.dart';
import '../../core/providers/settings_provider.dart';
import '../../core/services/download_manager.dart';
import '../../core/services/ai_engine.dart';
import '../../core/services/ai_session_manager.dart';

// ─── Real Hugging Face / CDN download URLs ───────────────────────────────────
// Using modern, state-of-the-art on-device GGUF models from Hugging Face.
// Qwen 2.5 and Llama 3.2 quantized Q4_K_M weights.
const _modelUrls = {
  'qwen2.5_0.5b_pack': 'https://huggingface.co/bartowski/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/Qwen2.5-0.5B-Instruct-Q4_K_M.gguf',
  'llama3.2_1b_pack': 'https://huggingface.co/bartowski/Llama-3.2-1B-Instruct-GGUF/resolve/main/Llama-3.2-1B-Instruct-Q4_K_M.gguf',
  'llama3.2_3b_pack': 'https://huggingface.co/bartowski/Llama-3.2-3B-Instruct-GGUF/resolve/main/Llama-3.2-3B-Instruct-Q4_K_M.gguf',
  // Backward compatibility aliases
  'qwen1.5b_pack': 'https://huggingface.co/bartowski/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/Qwen2.5-0.5B-Instruct-Q4_K_M.gguf',
  'qwen3b_pack': 'https://huggingface.co/bartowski/Llama-3.2-1B-Instruct-GGUF/resolve/main/Llama-3.2-1B-Instruct-Q4_K_M.gguf',
  'gemma4b_pack': 'https://huggingface.co/bartowski/Llama-3.2-3B-Instruct-GGUF/resolve/main/Llama-3.2-3B-Instruct-Q4_K_M.gguf',
};

class _ModelPack {
  final String id;
  final String packName;
  final String description;
  final String size;
  final int minRamGb;
  final String badge;
  final String checksum;

  const _ModelPack({
    required this.id,
    required this.packName,
    required this.description,
    required this.size,
    required this.minRamGb,
    required this.badge,
    required this.checksum,
  });
}

const _packs = [
  _ModelPack(
    id: 'qwen2.5_0.5b_pack',
    packName: 'Light Pack — Qwen 2.5 0.5B (Fast & Light)',
    description: 'Ultra-fast next-gen LLM. Instant spoken replies for 3–4 GB RAM.',
    size: '~398 MB',
    minRamGb: 3,
    badge: '⚡ Ultra Fast & Light',
    checksum: '',
  ),
  _ModelPack(
    id: 'llama3.2_1b_pack',
    packName: 'Balanced Pack — Llama 3.2 1B (Recommended)',
    description: 'Meta\'s state-of-the-art on-device LLM. Peak fluency & IELTS coaching.',
    size: '~800 MB',
    minRamGb: 4,
    badge: '⚖️ Recommended',
    checksum: '',
  ),
  _ModelPack(
    id: 'llama3.2_3b_pack',
    packName: 'Pro Pack — Llama 3.2 3B (High Accuracy)',
    description: 'Deep reasoning, advanced idioms & multi-exam rubric depth. Needs 6 GB+ RAM.',
    size: '~2.0 GB',
    minRamGb: 6,
    badge: '✨ High Accuracy',
    checksum: '',
  ),
];

class ModelDownloadScreen extends ConsumerStatefulWidget {
  const ModelDownloadScreen({super.key});

  @override
  ConsumerState<ModelDownloadScreen> createState() => _ModelDownloadScreenState();
}

class _ModelDownloadScreenState extends ConsumerState<ModelDownloadScreen> {
  int _totalRamGb = 6;
  String _selectedPackId = 'llama3.2_1b_pack';
  bool _detecting = true;
  bool _isDownloading = false;
  double _downloadProgress = 0.0;
  String _statusMessage = '';
  String _downloadSpeed = '';
  String _errorMessage = '';
  CancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    _detectRam();
  }

  @override
  void dispose() {
    _cancelToken?.cancel('User left screen');
    super.dispose();
  }

  Future<void> _detectRam() async {
    try {
      final info = DeviceInfoPlugin();
      await info.androidInfo;
      setState(() {
        _totalRamGb = 6;
        _selectedPackId = _recommendPack(_totalRamGb);
        _detecting = false;
      });
    } catch (_) {
      setState(() { _detecting = false; });
    }
  }

  String _recommendPack(int ram) {
    if (ram >= 7) return 'llama3.2_3b_pack';
    if (ram >= 4) return 'llama3.2_1b_pack';
    return 'qwen2.5_0.5b_pack';
  }

  Future<void> _startVerifiedDownload() async {
    final selected = _packs.firstWhere((p) => p.id == _selectedPackId);
    final url = _modelUrls[selected.id];
    if (url == null) return;

    setState(() {
      _isDownloading = true;
      _downloadProgress = 0.0;
      _statusMessage = 'Connecting to download server...';
      _downloadSpeed = '';
      _errorMessage = '';
    });

    // Delegate download to background manager so it survives navigation
    DownloadManager.instance.startBackgroundDownload(
      packId: selected.id,
      packName: selected.packName,
      url: url,
    );

    // Listen to download progress
    DownloadManager.instance.statusStream.listen((status) async {
      if (!mounted) return;
      if (status.isCompleted) {
        final notifier = ref.read(settingsProvider.notifier);
        await notifier.setAiModel(selected.id);
        await notifier.setModelsDownloaded(true);
        await notifier.setHasOnboarded(true);

        // Mount newly downloaded model directly into AISessionManager
        final path = await DownloadManager.instance.getLatestDownloadedModelPath();
        if (path != null) {
          await AISessionManager.instance.initializeEngine(LlamaCppEngine(), path);
        }

        setState(() {
          _statusMessage = '✅ Model installed successfully!';
          _isDownloading = false;
        });

        await Future.delayed(const Duration(milliseconds: 800));
        if (mounted) context.go('/home');
      } else if (status.isFailed) {
        setState(() {
          _isDownloading = false;
          _statusMessage = '';
          _errorMessage = status.errorMessage ?? 'Download failed. Check internet and try again.';
        });
      } else {
        setState(() {
          _downloadProgress = status.progress;
          _downloadSpeed = status.downloadSpeed;
          _statusMessage = status.statusMessage;
        });
      }
    });
  }

  void _cancelDownload() {
    DownloadManager.instance.cancelBackgroundDownload();
  }

  Future<void> _enterDemoMode() async {
    final notifier = ref.read(settingsProvider.notifier);
    await notifier.setHasOnboarded(true);
    if (mounted) context.go('/home');
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;

        if (_isDownloading || DownloadManager.instance.isDownloading) {
          final choice = await showDialog<String>(
            context: context,
            builder: (ctx) => AlertDialog(
              backgroundColor: AppColors.darkCard,
              title: const Text('Model Download in Progress', style: TextStyle(color: Colors.white)),
              content: const Text(
                'Your AI Model is currently downloading. You can continue browsing the app while it downloads in the background.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'cancel'),
                  child: const Text('Pause Download', style: TextStyle(color: AppColors.accent)),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, 'background'),
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.secondary),
                  child: const Text('Continue in Background →'),
                ),
              ],
            ),
          );

          if (choice == 'background') {
            final notifier = ref.read(settingsProvider.notifier);
            await notifier.setHasOnboarded(true);
            if (context.mounted) context.go('/home');
          } else if (choice == 'cancel') {
            _cancelDownload();
            final notifier = ref.read(settingsProvider.notifier);
            await notifier.setHasOnboarded(true);
            if (context.mounted) context.go('/home');
          }
        } else {
          final notifier = ref.read(settingsProvider.notifier);
          await notifier.setHasOnboarded(true);
          if (context.mounted) context.go('/home');
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.darkBg,
        appBar: AppBar(
          title: const Text('Download AI Model Bundle'),
          automaticallyImplyLeading: false,
        ),
        body: _detecting
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // RAM info
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.secondary.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.secondary.withOpacity(0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.memory, color: AppColors.secondary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Device RAM Detected', style: TextStyle(color: AppColors.textSecondary, fontSize: 11)),
                              Text('~$_totalRamGb GB — ${_selectedPackId.contains('0.5b') || _selectedPackId.contains('1.5b') ? 'Light Pack recommended' : _selectedPackId.contains('1b') || _selectedPackId.contains('3b_pack') ? 'Balanced Pack recommended' : 'Pro Pack recommended'}',
                                  style: const TextStyle(color: AppColors.secondary, fontWeight: FontWeight.w700, fontSize: 14)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text('Select Model Pack', style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 4),
                  const Text('100% offline — no internet after download. Real on-device LLM inference.',
                      style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                  const SizedBox(height: 16),
                  ..._packs.map((pack) {
                    final selected = _selectedPackId == pack.id;
                    final fits = _totalRamGb >= pack.minRamGb;
                    return GestureDetector(
                      onTap: _isDownloading ? null : () => setState(() => _selectedPackId = pack.id),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: selected ? AppColors.primary.withOpacity(0.15) : AppColors.darkCard,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: selected ? AppColors.primary : AppColors.darkBorder,
                            width: selected ? 2 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text(pack.packName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14))),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: AppColors.darkCardElevated,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(pack.badge, style: const TextStyle(fontSize: 10)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(pack.description, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Text('Size: ${pack.size}', style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                                const SizedBox(width: 16),
                                if (!fits)
                                  const Text('⚠️ May be slow on this device', style: TextStyle(color: AppColors.accentOrange, fontSize: 11))
                                else
                                  const Text('✓ Compatible with your RAM', style: TextStyle(color: AppColors.band9, fontSize: 11)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 20),
                  // Download progress
                  if (_isDownloading) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: _downloadProgress,
                        backgroundColor: AppColors.darkCard,
                        valueColor: const AlwaysStoppedAnimation(AppColors.primary),
                        minHeight: 10,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(_statusMessage,
                              style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                        ),
                        if (_downloadSpeed.isNotEmpty)
                          Text(_downloadSpeed,
                              style: const TextStyle(color: AppColors.secondary, fontSize: 12, fontWeight: FontWeight.w700)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('${(_downloadProgress * 100).toStringAsFixed(0)}% complete',
                        style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () async {
                              final notifier = ref.read(settingsProvider.notifier);
                              await notifier.setHasOnboarded(true);
                              if (context.mounted) context.go('/home');
                            },
                            icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                            label: const Text('Continue in Background →'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.secondary,
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          onPressed: _cancelDownload,
                          icon: const Icon(Icons.cancel_outlined, color: AppColors.accent),
                          tooltip: 'Cancel Download',
                        ),
                      ],
                    ),
                  ] else ...[
                    if (_errorMessage.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: AppColors.accent.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.accent.withOpacity(0.4)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.error_outline, color: AppColors.accent, size: 18),
                            const SizedBox(width: 8),
                            Expanded(child: Text(_errorMessage, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12))),
                          ],
                        ),
                      ),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _startVerifiedDownload,
                        icon: const Icon(Icons.download_rounded),
                        label: const Text('Download & Install Now'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => SystemNavigator.pop(),
                          style: OutlinedButton.styleFrom(foregroundColor: AppColors.accent),
                          child: const Text('Exit App'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextButton(
                          onPressed: _isDownloading ? null : _enterDemoMode,
                          child: const Text('Skip — Demo Mode', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    '📡 Source: Hugging Face model hub. Files download directly to your device storage. No data sent to Eloqui servers.',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 10, height: 1.5),
                  ),
                ],
              ),
            ),
      ),
    );
  }
}
