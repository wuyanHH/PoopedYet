import 'package:shared_preferences/shared_preferences.dart';

/// 活跃云同步后端通道。
///
/// 在统一「云同步」中心中，用户可二选一激活一种云端方案（切换时本地数据完全保留）：
/// - [cloudflare]：自建 Cloudflare Workers + D1 增量同步（推荐，毫秒级并发锁、低延迟）；
/// - [webdav]：传统 WebDAV 网盘同步（v2 墓碑与 ETag 乐观锁）。
enum SyncBackendMode {
  none,
  cloudflare,
  webdav;

  static SyncBackendMode fromName(String? raw) => switch (raw) {
        'cloudflare' => SyncBackendMode.cloudflare,
        'webdav' => SyncBackendMode.webdav,
        _ => SyncBackendMode.none,
      };
}

/// Cloudflare Workers + D1 同步配置。
class CloudflareSyncConfig {
  const CloudflareSyncConfig({
    this.endpointUrl = '',
    this.syncToken = '',
    this.autoSync = true,
    this.lastServerSeq = 0,
    this.serverGeneration = 1,
    this.lastTombstoneSyncMs = 0,
    this.lastSyncAt,
    this.lastSyncStatus,
  });

  /// Worker 绑定的自定义域名或 workers.dev 地址（例如 https://sync.yourdomain.com）。
  final String endpointUrl;

  /// 共享访问密钥（对应 Cloudflare Secret `SYNC_TOKEN`）。
  final String syncToken;

  /// 是否启用自动同步（默认开启）。
  final bool autoSync;

  /// 上次已确认拉取到的服务端全局递增游标 `seq`。
  final int lastServerSeq;

  /// 上次见到的服务端数据库代次 `generation`（用于检测云端重置后触发全量重拉）。
  final int serverGeneration;

  /// 上次已确认推送到云端的本地墓碑最大时间戳，避免每次重复上传历史墓碑。
  final int lastTombstoneSyncMs;

  /// 最近一次成功同步时间。
  final DateTime? lastSyncAt;

  /// 最近一次同步结果状态说明。
  final String? lastSyncStatus;

  bool get isConfigured =>
      endpointUrl.trim().isNotEmpty && syncToken.trim().isNotEmpty;

  /// 规范化基础服务地址（自动补全 https:// 并剔除末尾 `/`）。
  String get normalizedBaseUrl {
    var u = endpointUrl.trim();
    if (u.isEmpty) return '';
    if (!u.startsWith('http://') && !u.startsWith('https://')) {
      u = 'https://$u';
    }
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  CloudflareSyncConfig copyWith({
    String? endpointUrl,
    String? syncToken,
    bool? autoSync,
    int? lastServerSeq,
    int? serverGeneration,
    int? lastTombstoneSyncMs,
    DateTime? lastSyncAt,
    String? lastSyncStatus,
  }) {
    return CloudflareSyncConfig(
      endpointUrl: endpointUrl ?? this.endpointUrl,
      syncToken: syncToken ?? this.syncToken,
      autoSync: autoSync ?? this.autoSync,
      lastServerSeq: lastServerSeq ?? this.lastServerSeq,
      serverGeneration: serverGeneration ?? this.serverGeneration,
      lastTombstoneSyncMs: lastTombstoneSyncMs ?? this.lastTombstoneSyncMs,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      lastSyncStatus: lastSyncStatus ?? this.lastSyncStatus,
    );
  }

  static const _kMode = 'sync.backendMode';
  static const _kUrl = 'cfSync.endpointUrl';
  static const _kToken = 'cfSync.syncToken';
  static const _kAutoSync = 'cfSync.autoSync';
  static const _kSeq = 'cfSync.lastServerSeq';
  static const _kGen = 'cfSync.serverGeneration';
  static const _kTombstoneMs = 'cfSync.lastTombstoneSyncMs';
  static const _kSyncAt = 'cfSync.lastSyncAt';
  static const _kSyncStatus = 'cfSync.lastSyncStatus';

  /// 编译期可选注入的默认服务地址与密钥（通过 `--dart-define` 传入，源码不留存密钥）。
  static const String defaultEndpointUrl =
      String.fromEnvironment('CF_SYNC_URL');
  static const String defaultSyncToken =
      String.fromEnvironment('CF_SYNC_TOKEN');

  static bool hasSavedMode(SharedPreferences prefs) =>
      prefs.containsKey(_kMode);

  static SyncBackendMode loadMode(SharedPreferences prefs) =>
      SyncBackendMode.fromName(prefs.getString(_kMode));

  static Future<void> saveMode(
    SharedPreferences prefs,
    SyncBackendMode mode,
  ) =>
      prefs.setString(_kMode, mode.name);

  static CloudflareSyncConfig load(SharedPreferences prefs) {
    final syncAtStr = prefs.getString(_kSyncAt);
    final savedUrl = prefs.getString(_kUrl);
    final savedToken = prefs.getString(_kToken);
    return CloudflareSyncConfig(
      endpointUrl: (savedUrl != null && savedUrl.isNotEmpty)
          ? savedUrl
          : defaultEndpointUrl,
      syncToken: (savedToken != null && savedToken.isNotEmpty)
          ? savedToken
          : defaultSyncToken,
      autoSync: prefs.getBool(_kAutoSync) ?? true,
      lastServerSeq: prefs.getInt(_kSeq) ?? 0,
      serverGeneration: prefs.getInt(_kGen) ?? 1,
      lastTombstoneSyncMs: prefs.getInt(_kTombstoneMs) ?? 0,
      lastSyncAt: syncAtStr != null ? DateTime.tryParse(syncAtStr) : null,
      lastSyncStatus: prefs.getString(_kSyncStatus),
    );
  }

  Future<void> save(SharedPreferences prefs) async {
    await prefs.setString(_kUrl, endpointUrl.trim());
    await prefs.setString(_kToken, syncToken.trim());
    await prefs.setBool(_kAutoSync, autoSync);
    await prefs.setInt(_kSeq, lastServerSeq);
    await prefs.setInt(_kGen, serverGeneration);
    await prefs.setInt(_kTombstoneMs, lastTombstoneSyncMs);
    if (lastSyncAt != null) {
      await prefs.setString(_kSyncAt, lastSyncAt!.toIso8601String());
    }
    if (lastSyncStatus != null) {
      await prefs.setString(_kSyncStatus, lastSyncStatus!);
    }
  }

  Future<void> clear(SharedPreferences prefs) async {
    await prefs.remove(_kUrl);
    await prefs.remove(_kToken);
    await prefs.remove(_kAutoSync);
    await prefs.remove(_kSeq);
    await prefs.remove(_kGen);
    await prefs.remove(_kTombstoneMs);
    await prefs.remove(_kSyncAt);
    await prefs.remove(_kSyncStatus);
  }
}
