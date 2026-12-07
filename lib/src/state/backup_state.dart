import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/backup/backup_service.dart';
import '../data/backup/webdav_client.dart';
import '../data/backup/webdav_config.dart';
import '../data/sync/cloudflare_sync_client.dart';
import '../data/sync/cloudflare_sync_config.dart';
import '../data/sync/sync_service.dart';
import 'settings.dart';

/// 备份服务提供者。
final backupServiceProvider = Provider<BackupService>((ref) {
  return const BackupService();
});

/// 当前激活的云同步通道模式提供者。
///
/// 平滑升级兼容：如果历史用户已配置过 WebDAV 且本地尚未存过通道模式，
/// 自动将默认活跃模式识别为 [SyncBackendMode.webdav]。
final syncBackendModeProvider =
    NotifierProvider<SyncBackendModeNotifier, SyncBackendMode>(
  SyncBackendModeNotifier.new,
);

class SyncBackendModeNotifier extends Notifier<SyncBackendMode> {
  @override
  SyncBackendMode build() {
    final prefs = ref.watch(sharedPrefsProvider);
    return SyncService.resolveActiveMode(prefs);
  }

  /// 从 SharedPreferences 重新加载活跃同步模式（用于跨引擎写库后对齐内存状态）。
  void reloadFromPrefs() {
    final prefs = ref.read(sharedPrefsProvider);
    state = SyncService.resolveActiveMode(prefs);
  }

  Future<void> setMode(SyncBackendMode mode) async {
    final prefs = ref.read(sharedPrefsProvider);
    await CloudflareSyncConfig.saveMode(prefs, mode);
    state = mode;
  }
}

/// Cloudflare Workers + D1 同步配置提供者。
final cloudflareSyncConfigProvider =
    NotifierProvider<CloudflareSyncConfigNotifier, CloudflareSyncConfig>(
  CloudflareSyncConfigNotifier.new,
);

class CloudflareSyncConfigNotifier extends Notifier<CloudflareSyncConfig> {
  @override
  CloudflareSyncConfig build() {
    final prefs = ref.watch(sharedPrefsProvider);
    return CloudflareSyncConfig.load(prefs);
  }

  /// 从 SharedPreferences 重新加载配置与游标，避免主进程旧游标覆盖后台引擎刚推进的 seq。
  void reloadFromPrefs() {
    final prefs = ref.read(sharedPrefsProvider);
    state = CloudflareSyncConfig.load(prefs);
  }

  Future<void> updateConfig(CloudflareSyncConfig newConfig) async {
    final prefs = ref.read(sharedPrefsProvider);
    await newConfig.save(prefs);
    state = newConfig;
  }

  Future<void> updateSyncCursor({
    required int serverSeq,
    required int generation,
    required int lastTombstoneSyncMs,
    required String status,
  }) async {
    final updated = state.copyWith(
      lastServerSeq: serverSeq,
      serverGeneration: generation,
      lastTombstoneSyncMs: lastTombstoneSyncMs,
      lastSyncAt: DateTime.now(),
      lastSyncStatus: status,
    );
    await updateConfig(updated);
  }
}

/// Cloudflare 客户端提供者。
final cloudflareSyncClientProvider = Provider<CloudflareSyncClient>((ref) {
  final config = ref.watch(cloudflareSyncConfigProvider);
  return CloudflareSyncClient(config: config);
});

/// WebDAV 配置状态提供者。
final webDavConfigProvider =
    NotifierProvider<WebDavConfigNotifier, WebDavConfig>(
  WebDavConfigNotifier.new,
);

class WebDavConfigNotifier extends Notifier<WebDavConfig> {
  @override
  WebDavConfig build() {
    final prefs = ref.watch(sharedPrefsProvider);
    return WebDavConfig.load(prefs);
  }

  /// 从 SharedPreferences 重新加载配置与上次同步状态。
  void reloadFromPrefs() {
    final prefs = ref.read(sharedPrefsProvider);
    state = WebDavConfig.load(prefs);
  }

  Future<void> updateConfig(WebDavConfig newConfig) async {
    final prefs = ref.read(sharedPrefsProvider);
    await newConfig.save(prefs);
    state = newConfig;
  }

  Future<void> updateSyncResult({
    required String status,
  }) async {
    final updated = state.copyWith(
      lastSyncAt: DateTime.now(),
      lastSyncStatus: status,
    );
    await updateConfig(updated);
  }
}

/// WebDAV 客户端提供者。
final webDavClientProvider = Provider<WebDavClient>((ref) {
  final config = ref.watch(webDavConfigProvider);
  return WebDavClient(config: config);
});
