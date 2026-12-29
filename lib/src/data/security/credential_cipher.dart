import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 本地敏感凭据加解密桥接层（Android Keystore AES-256-GCM，零三方依赖）。
///
/// 设计要点：
/// 1. 保持同步配置读取（`CloudflareSyncConfig.load` / `WebDavConfig.load`）的零等待体验，
///    启动时由 [hydrate] 一次性将密文解入内存缓存；
/// 2. 存量明文在首次 [hydrate] 时自动加密回写 `SharedPreferences`，实现无感安全升级；
/// 3. 非 Android 平台或单测环境下无原生通道时自动退回直通模式。
class CredentialCipher {
  CredentialCipher._();

  static const _channel = MethodChannel('com.poopedyet.app/widget');
  static const String prefix = 'enc:v1:';

  static const String keyCfSyncToken = 'cfSync.syncToken';
  static const String keyWebDavPassword = 'webdav.password';

  static const List<String> _protectedKeys = [
    keyCfSyncToken,
    keyWebDavPassword,
  ];

  /// 内存中的明文缓存（仅存在于当前进程内存，不落盘）。
  static final Map<String, String> _plainCache = {};

  static bool isEncrypted(String value) => value.startsWith(prefix);

  /// 进程启动时调用（主 App 与小组件无界面后台引擎均需调用一次）：
  /// - 密文 → 解密后写入内存缓存；
  /// - 存量明文 → 缓存明文并自动加密回写磁盘完成平滑迁移。
  static Future<void> hydrate(SharedPreferences prefs) async {
    for (final key in _protectedKeys) {
      final raw = prefs.getString(key) ?? '';
      if (raw.isEmpty) {
        _plainCache.remove(key);
        continue;
      }
      if (isEncrypted(raw)) {
        final plain = await _decryptRemote(raw);
        _plainCache[key] = plain;
      } else {
        _plainCache[key] = raw;
        final encrypted = await _encryptRemote(raw);
        if (encrypted.isNotEmpty && encrypted != raw) {
          await prefs.setString(key, encrypted);
        }
      }
    }
  }

  /// 同步读取凭据明文（优先命中内存缓存；若仍是未加密的存量值则直接返回）。
  static String readSync(SharedPreferences prefs, String key) {
    final raw = prefs.getString(key) ?? '';
    if (raw.isEmpty) {
      _plainCache.remove(key);
      return '';
    }
    if (!isEncrypted(raw)) {
      _plainCache[key] = raw;
      return raw;
    }
    return _plainCache[key] ?? '';
  }

  /// 加密并持久化敏感凭据；空值同时清理缓存与磁盘键。
  static Future<void> write(
    SharedPreferences prefs,
    String key,
    String plainValue,
  ) async {
    if (plainValue.isEmpty) {
      _plainCache.remove(key);
      await prefs.setString(key, '');
      return;
    }
    _plainCache[key] = plainValue;
    final encrypted = await _encryptRemote(plainValue);
    await prefs.setString(key, encrypted);
  }

  @visibleForTesting
  static void clearCacheForTest() => _plainCache.clear();

  static Future<String> _encryptRemote(String plain) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return plain;
    }
    try {
      final res = await _channel.invokeMethod<String>('encryptSecret', {
        'value': plain,
      });
      return (res != null && res.isNotEmpty) ? res : plain;
    } on MissingPluginException {
      return plain;
    } catch (_) {
      return plain;
    }
  }

  static Future<String> _decryptRemote(String stored) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return stored;
    }
    try {
      final res = await _channel.invokeMethod<String>('decryptSecret', {
        'value': stored,
      });
      return res ?? '';
    } on MissingPluginException {
      return '';
    } catch (_) {
      return '';
    }
  }
}
