import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../update/app_version.dart';
import 'cloudflare_sync_config.dart';

/// Cloudflare 同步测试连接结果。
class CloudflarePingResult {
  const CloudflarePingResult({
    required this.success,
    required this.message,
    this.serverSeq,
    this.generation,
  });

  final bool success;
  final String message;
  final int? serverSeq;
  final int? generation;
}

/// 远端 Cloudflare D1 拉取返回的数据包。
class CloudflarePullPayload {
  const CloudflarePullPayload({
    required this.serverSeq,
    required this.generation,
    required this.resetRequired,
    required this.poopers,
    required this.records,
    required this.notes,
    required this.templates,
    required this.tombstones,
    this.hasMore = false,
    this.latestServerSeq,
  });

  final int serverSeq;
  final int generation;
  final bool resetRequired;
  final bool hasMore;
  final int? latestServerSeq;
  final List<Map<String, dynamic>> poopers;
  final List<Map<String, dynamic>> records;
  final List<Map<String, dynamic>> notes;
  final List<Map<String, dynamic>> templates;
  final List<Map<String, dynamic>> tombstones;
}

/// 远端 Cloudflare D1 推送返回状态。
class CloudflarePushResult {
  const CloudflarePushResult({
    required this.serverSeq,
    required this.generation,
    required this.pushedCount,
  });

  final int serverSeq;
  final int generation;
  final int pushedCount;
}

/// Cloudflare Workers + D1 v2 同步 HTTP 客户端。
class CloudflareSyncClient {
  CloudflareSyncClient({required this.config});

  final CloudflareSyncConfig config;

  static const Duration _connectTimeout = Duration(seconds: 12);
  static const Duration _responseTimeout = Duration(seconds: 25);

  /// 复用长连接 HttpClient，避免每次增量拉取/推送都重新进行 DNS 解析与 TLS 握手。
  static final HttpClient _sharedClient = HttpClient()
    ..connectionTimeout = _connectTimeout
    ..idleTimeout = const Duration(seconds: 30)
    ..maxConnectionsPerHost = 4;

  HttpClient _getClient() => _sharedClient;

  Map<String, String> _authHeaders() => {
        HttpHeaders.authorizationHeader: 'Bearer ${config.syncToken.trim()}',
        HttpHeaders.userAgentHeader: 'PoopedYet/$kAppVersion',
      };

  Uri _buildUri(String path, [Map<String, String>? query]) {
    final base = config.normalizedBaseUrl;
    if (base.isEmpty) {
      throw const FormatException('同步服务地址不能为空');
    }
    return Uri.parse('$base$path').replace(queryParameters: query);
  }

  /// 验证服务连通性与密钥有效性。
  Future<CloudflarePingResult> ping() async {
    final client = _getClient();
    try {
      final uri = _buildUri('/v2/ping');
      final req = await client.getUrl(uri).timeout(_connectTimeout);
      _authHeaders().forEach(req.headers.set);

      final resp = await req.close().timeout(_responseTimeout);
      final bodyText =
          await resp.transform(utf8.decoder).join().timeout(_responseTimeout);
      final decoded = _tryDecodeJsonMap(bodyText);

      if (resp.statusCode == 200 && decoded?['ok'] == true) {
        final seq = (decoded?['serverSeq'] as num?)?.toInt() ?? 0;
        final gen = (decoded?['generation'] as num?)?.toInt() ?? 1;
        return CloudflarePingResult(
          success: true,
          message: '连接成功！服务与密钥验证通过（云端版本 #$seq）',
          serverSeq: seq,
          generation: gen,
        );
      }

      final errMsg = decoded?['message'] as String?;
      return CloudflarePingResult(
        success: false,
        message: errMsg ?? '服务返回异常状态（HTTP ${resp.statusCode}）',
      );
    } on FormatException catch (e) {
      return CloudflarePingResult(success: false, message: '地址格式错误：${e.message}');
    } on SocketException catch (e) {
      return CloudflarePingResult(
        success: false,
        message: '无法连接到域名服务器，请检查域名与网络 (${e.message})',
      );
    } on TimeoutException {
      return const CloudflarePingResult(
        success: false,
        message: '连接超时：Worker 未在规定时间内响应',
      );
    } catch (e) {
      return CloudflarePingResult(success: false, message: '连接异常：$e');
    }
  }

  /// 拉取 `seq > since` 的增量变更（支持可选按 batch seq 分页限制 [limit]）。
  Future<CloudflarePullPayload> pull({
    required int since,
    required int generation,
    int? limit,
  }) async {
    final client = _getClient();
    final query = <String, String>{
      'since': '$since',
      'generation': '$generation',
      if (limit != null && limit > 0) 'limit': '$limit',
    };
    final uri = _buildUri('/v2/pull', query);
      final req = await client.getUrl(uri).timeout(_connectTimeout);
      _authHeaders().forEach(req.headers.set);

      final resp = await req.close().timeout(_responseTimeout);
      final bodyText =
          await resp.transform(utf8.decoder).join().timeout(_responseTimeout);
      final decoded = _tryDecodeJsonMap(bodyText);

      if (resp.statusCode != 200 || decoded == null || decoded['ok'] != true) {
        final msg = decoded?['message'] as String? ?? 'HTTP ${resp.statusCode}';
        throw HttpException('拉取云端增量失败：$msg');
      }

      final changes = decoded['changes'] as Map<String, dynamic>? ?? const {};
      final serverSeq = (decoded['serverSeq'] as num?)?.toInt() ?? 0;
      return CloudflarePullPayload(
        serverSeq: serverSeq,
        latestServerSeq: (decoded['latestServerSeq'] as num?)?.toInt() ?? serverSeq,
        hasMore: decoded['hasMore'] as bool? ?? false,
        generation: (decoded['generation'] as num?)?.toInt() ?? 1,
        resetRequired: decoded['resetRequired'] as bool? ?? false,
        poopers: _asMapList(changes['poopers']),
        records: _asMapList(changes['records']),
        notes: _asMapList(changes['notes']),
        templates: _asMapList(changes['templates']),
        tombstones: _asMapList(changes['tombstones']),
      );
  }

  /// 推送一批增量变更与墓碑到 Cloudflare D1。
  Future<CloudflarePushResult> push({
    required String clientId,
    required Map<String, dynamic> changes,
  }) async {
    final client = _getClient();
    final uri = _buildUri('/v2/push');
      final req = await client.postUrl(uri).timeout(_connectTimeout);
      _authHeaders().forEach(req.headers.set);
      req.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/json; charset=utf-8',
      );

      final payloadBytes = utf8.encode(
        jsonEncode({'clientId': clientId, 'changes': changes}),
      );
      req.contentLength = payloadBytes.length;
      req.add(payloadBytes);

      final resp = await req.close().timeout(_responseTimeout);
      final bodyText =
          await resp.transform(utf8.decoder).join().timeout(_responseTimeout);
      final decoded = _tryDecodeJsonMap(bodyText);

      if (resp.statusCode != 200 || decoded == null || decoded['ok'] != true) {
        final msg = decoded?['message'] as String? ?? 'HTTP ${resp.statusCode}';
        throw HttpException('推送变更到云端失败：$msg');
      }

      return CloudflarePushResult(
        serverSeq: (decoded['serverSeq'] as num?)?.toInt() ?? 0,
        generation: (decoded['generation'] as num?)?.toInt() ?? 1,
        pushedCount: (decoded['pushedCount'] as num?)?.toInt() ?? 0,
      );
  }

  static Map<String, dynamic>? _tryDecodeJsonMap(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static List<Map<String, dynamic>> _asMapList(dynamic raw) {
    if (raw is! List) return const [];
    return raw.whereType<Map<String, dynamic>>().toList();
  }
}
