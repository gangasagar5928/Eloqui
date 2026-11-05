import 'dart:async';
import 'dart:io';
import 'download_manager.dart';
import '../database/db_helper.dart';

class LocalModelPack {
  final String packId;
  final String packName;
  final String version;
  final String sizeStr;
  final bool isInstalled;   // file exists on disk
  final bool isActive;       // loaded in AISessionManager AND file exists
  final bool isVerified;
  final bool updateAvailable;

  const LocalModelPack({
    required this.packId,
    required this.packName,
    required this.version,
    required this.sizeStr,
    required this.isInstalled,
    required this.isActive,
    required this.isVerified,
    this.updateAvailable = false,
  });
}

class ModelManagerService {
  static final ModelManagerService instance = ModelManagerService._();
  ModelManagerService._();

  /// List installed and available model packs.
  /// isInstalled = DB record exists AND file is on disk.
  /// isActive    = isInstalled AND settingsProvider.aiModel matches this pack.
  Future<List<LocalModelPack>> getPacks(String currentActivePackId) async {
    final packs = <LocalModelPack>[];

    final knownPacks = [
      ('qwen2.5_0.5b_pack', 'Light Pack (Qwen 2.5 0.5B)', '2.5.0', '~398 MB'),
      ('llama3.2_1b_pack',  'Balanced Pack (Llama 3.2 1B)', '3.2.0', '~800 MB'),
      ('llama3.2_3b_pack',  'Pro Pack (Llama 3.2 3B)',      '3.2.0', '~2.0 GB'),
    ];

    // Map backwards-compatible legacy IDs to new modern packs
    final legacyMap = {
      'qwen2.5_0.5b_pack': 'qwen1.5b_pack',
      'llama3.2_1b_pack':  'qwen3b_pack',
      'llama3.2_3b_pack':  'gemma4b_pack',
    };

    for (final p in knownPacks) {
      var record = await DbHelper.instance.getDownloadRecord(p.$1);
      final legacyId = legacyMap[p.$1];
      if (record == null && legacyId != null) {
        record = await DbHelper.instance.getDownloadRecord(legacyId);
      }

      // A pack is only "installed" if the file actually exists on disk
      bool fileExists = false;
      if (record != null) {
        final filePath = record['file_path'] as String?;
        if (filePath != null && filePath.isNotEmpty) {
          fileExists = await File(filePath).exists();
        }
      }

      final isInstalled = record != null && fileExists;

      // Active = preference matches (either new ID or legacy alias) AND file is on disk
      final isActive = isInstalled &&
          (currentActivePackId == p.$1 ||
           (legacyId != null && currentActivePackId == legacyId));
      final isVerified = isInstalled && (record['is_verified'] ?? 0) == 1;

      packs.add(LocalModelPack(
        packId: p.$1,
        packName: p.$2,
        version: (record != null ? record['version'] as String? : null) ?? p.$3,
        sizeStr: p.$4,
        isInstalled: isInstalled,
        isActive: isActive,
        isVerified: isVerified,
        updateAvailable: false,
      ));
    }

    return packs;
  }

  /// Perform model pack deletion (file + DB record)
  Future<void> deletePack(String packId) async {
    final record = await DbHelper.instance.getDownloadRecord(packId);
    if (record != null) {
      final filePath = record['file_path'] as String?;
      if (filePath != null) {
        final file = File(filePath);
        if (await file.exists()) await file.delete();
      }
      // Remove DB record so it no longer shows as installed
      final db = await DbHelper.instance.database;
      await db.delete('downloads', where: 'pack_id = ?', whereArgs: [packId]);
    }
  }

  /// Check for automatic model updates
  Future<bool> checkForAutomaticUpdates(String packId) async {
    final record = await DbHelper.instance.getDownloadRecord(packId);
    if (record == null) return false;
    final currentVersion = record['version'] as String;
    return currentVersion != '1.0.1';
  }
}
