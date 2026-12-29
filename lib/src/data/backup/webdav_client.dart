import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../update/app_version.dart';
import '../update/update_model.dart';
import 'webdav_config.dart';

/// HTTP 412 条件请求冲突异常：表示远端同步文件已被另一台设备抢先修改，需重拉合并后重试。
class WebDavPreconditionFailedException extends HttpException {
  WebDavPreconditionFailedException([super.message = '云端文件已被其他设备更新 (HTTP 412)']);
}

/// 下载同步文件的结果（携带内容与可选 HTTP ETag 用于乐观锁回写）。
class WebDavDownloadResult {
  const WebDavDownloadResult({required this.content, this.etag});

  final String content;
  final String? etag;
}

/// 远端备份文件条目。
class WebDavRemoteFile {
  const WebDavRemoteFile({
    required this.name,
    required this.href,
    required this.sizeBytes,
    this.modifiedAt,
  });

  final String name;
  final String href;
  final int sizeBytes;
  final DateTime? modifiedAt;

  String get formattedSize => formatBytes(sizeBytes, zeroLabel: '0 B');
}

/// 连接测试结果。
class WebDavTestResult {
  const WebDavTestResult({
    required this.success,
    required this.message,
    this.statusCode,
  });

  final bool success;
  final String message;
  final int? statusCode;
}

/// 纯 Dart 原生实现的轻量安全 WebDAV 客户端。
class WebDavClient {
  WebDavClient({required this.config});

  final WebDavConfig config;

  static const Duration _connectTimeout = Duration(seconds: 12);
  static const Duration _responseTimeout = Duration(seconds: 25);
  static String get _userAgent => 'PoopedYet/$kAppVersion';

  HttpClient _createHttpClient() {
    final client = HttpClient();
    client.connectionTimeout = _connectTimeout;
    if (config.allowSelfSignedCert) {
      // 安全边界：仅放行用户配置的 WebDAV 目标域名及其端口，绝不对任意第三方 host/port 盲信自签名证书
      final targetUri = Uri.tryParse(_cleanBaseUrl);
      final targetHost = targetUri?.host.toLowerCase();
      final targetPort = targetUri == null
          ? null
          : (targetUri.hasPort
              ? targetUri.port
              : (targetUri.scheme.toLowerCase() == 'https' ? 443 : 80));
      client.badCertificateCallback = (cert, host, port) =>
          targetHost != null &&
          targetHost.isNotEmpty &&
          host.toLowerCase() == targetHost &&
          port == targetPort;
    }
    return client;
  }

  String _getAuthHeader() {
    final bytes = utf8.encode('${config.username}:${config.password}');
    return 'Basic ${base64Encode(bytes)}';
  }

  /// 规范化基础 URL，去除末尾斜线。
  String get _cleanBaseUrl {
    var u = config.serverUrl.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  /// 规范化目录路径，内部构造 URL 时以 `/` 开头并以 `/` 结尾。
  String get _cleanDirPath {
    final folder = config.cleanFolderName;
    return '/$folder/';
  }

  /// 对路径中的每个非空段执行 RFC 3986 编码，兼容中文文件夹名与含空格的文件名。
  String _encodePathSegments(String rawPath) {
    final segments = rawPath
        .split('/')
        .where((s) => s.trim().isNotEmpty)
        .map(Uri.encodeComponent)
        .toList();
    return segments.isEmpty ? '/' : '/${segments.join('/')}';
  }

  Uri _buildUri(String subPath) {
    var cleanSub = subPath.trim();
    if (cleanSub.startsWith('/')) cleanSub = cleanSub.substring(1);
    final encodedDir = _encodePathSegments(_cleanDirPath);
    final encodedSub = _encodePathSegments(cleanSub);
    final prefix = encodedDir == '/' ? '' : encodedDir;
    return Uri.parse('$_cleanBaseUrl$prefix$encodedSub');
  }

  Uri _buildDirUri([String? customPath]) {
    final p = customPath ?? _cleanDirPath;
    final encoded = _encodePathSegments(p);
    return Uri.parse(
      '$_cleanBaseUrl${encoded.endsWith('/') ? encoded : '$encoded/'}',
    );
  }

  /// 统一构造并发送带鉴权与超时的 WebDAV 请求，可选读取响应正文。
  Future<({int status, String? etag, String body})> _send(
    String method,
    Uri uri, {
    HttpClient? sharedClient,
    Map<String, String> headers = const {},
    String? body,
    bool readBody = false,
  }) async {
    final client = sharedClient ?? _createHttpClient();
    try {
      final request = await client.openUrl(method, uri).timeout(_connectTimeout);
      request.headers.set(HttpHeaders.authorizationHeader, _getAuthHeader());
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      headers.forEach(request.headers.set);
      if (body != null) {
        final bytes = utf8.encode(body);
        request.contentLength = bytes.length;
        request.add(bytes);
      }
      final response = await request.close().timeout(_responseTimeout);
      final status = response.statusCode;
      final etag = response.headers.value(HttpHeaders.etagHeader);
      final respBody = readBody
          ? await response.transform(utf8.decoder).join().timeout(_responseTimeout)
          : '';
      if (!readBody) await response.drain<void>().timeout(_responseTimeout);
      return (status: status, etag: etag, body: respBody);
    } finally {
      if (sharedClient == null) client.close(force: true);
    }
  }

  /// 测试与 WebDAV 服务器的连通性与账号密码有效性。
  Future<WebDavTestResult> testConnection() async {
    try {
      final res = await _send('PROPFIND', _buildDirUri(), headers: const {'Depth': '0'});
      if (res.status == 200 || res.status == 207) {
        return const WebDavTestResult(
          success: true,
          message: '连接成功！服务器与认证均正常',
          statusCode: 200,
        );
      }
      if (res.status == 401 || res.status == 403) {
        return WebDavTestResult(
          success: false,
          message: '认证失败（HTTP ${res.status}）：用户名或授权密码错误',
          statusCode: res.status,
        );
      }
      if (res.status == 404) {
        final root = await _send('PROPFIND', Uri.parse(_cleanBaseUrl), headers: const {'Depth': '0'});
        if (root.status == 200 || root.status == 207) {
          return const WebDavTestResult(
            success: true,
            message: '连接成功！目标目录不存在，同步时将自动创建',
            statusCode: 200,
          );
        }
        return WebDavTestResult(
          success: false,
          message: '目标路径未找到（HTTP 404），且根目录返回 HTTP ${root.status}',
          statusCode: root.status,
        );
      }
      return WebDavTestResult(
        success: false,
        message: '服务器响应状态异常（HTTP ${res.status}）',
        statusCode: res.status,
      );
    } on SocketException catch (e) {
      return WebDavTestResult(
        success: false,
        message: '网络连接失败：请检查服务器地址是否正确、网络是否通畅 (${e.message})',
      );
    } on TimeoutException {
      return const WebDavTestResult(
        success: false,
        message: '连接超时：服务器未能及时响应，请检查端口与防火墙',
      );
    } on HandshakeException catch (e) {
      return WebDavTestResult(
        success: false,
        message: 'SSL/TLS 安全握手失败：如果是自签名证书，请开启「允许自签名证书」(${e.message})',
      );
    } catch (e) {
      return WebDavTestResult(success: false, message: '连接异常：$e');
    }
  }

  /// 确保远端备份目录存在，若不存在则逐级创建（MKCOL）。
  Future<void> ensureRemoteDirectory({HttpClient? sharedClient}) async {
    final client = sharedClient ?? _createHttpClient();
    try {
      var currentPath = '';
      for (final segment
          in _cleanDirPath.split('/').where((s) => s.trim().isNotEmpty)) {
        currentPath += '/$segment';
        final dirUri = _buildDirUri(currentPath);
        final check = await _send(
          'PROPFIND',
          dirUri,
          sharedClient: client,
          headers: const {'Depth': '0'},
        );
        if (check.status == 404) {
          final mk = await _send('MKCOL', dirUri, sharedClient: client);
          if (mk.status != 201 && mk.status != 200 && mk.status != 405) {
            throw HttpException('创建远端目录失败：HTTP ${mk.status}');
          }
        }
      }
    } finally {
      if (sharedClient == null) client.close(force: true);
    }
  }

  /// 上传文件到 WebDAV 远端目录（支持 `If-Match` 乐观锁与 501 自动降级）。
  ///
  /// 仅当调用方明确确认远端文件尚不存在（如 GET 返回 404）时传 [failIfExists]: true，
  /// 避免在远端已存在但服务端未返回 ETag 时误发 `If-None-Match: *` 造成永久 412 死循环。
  Future<void> uploadFile({
    required String fileName,
    required String content,
    String? expectedEtag,
    bool failIfExists = false,
  }) async {
    final client = _createHttpClient();
    try {
      await ensureRemoteDirectory(sharedClient: client);
      final uri = _buildUri(fileName);
      Future<int> put(String? etag, {bool useIfNoneMatch = false}) async {
        final headers = <String, String>{
          HttpHeaders.contentTypeHeader: 'application/json; charset=utf-8',
          if (etag != null && etag.isNotEmpty)
            HttpHeaders.ifMatchHeader: etag
          else if (useIfNoneMatch)
            HttpHeaders.ifNoneMatchHeader: '*',
        };
        return (await _send('PUT', uri, sharedClient: client, headers: headers, body: content))
            .status;
      }

      var status = await put(expectedEtag, useIfNoneMatch: failIfExists);
      if (status == 412) throw WebDavPreconditionFailedException();
      // 部分简陋 WebDAV 服务不支持条件写（返回 501），自动降级为无条件 PUT
      if (status == 501 &&
          ((expectedEtag != null && expectedEtag.isNotEmpty) || failIfExists)) {
        status = await put(null);
      }
      if (status != 200 && status != 201 && status != 204) {
        throw HttpException('上传失败：HTTP $status');
      }
    } finally {
      client.close(force: true);
    }
  }

  /// 从 WebDAV 远端下载指定文件文本。
  Future<String> downloadFile({required String fileName}) async {
    final res = await _send('GET', _buildUri(fileName), readBody: true);
    if (res.status != 200) throw HttpException('下载失败：HTTP ${res.status}');
    return res.body;
  }

  /// 下载文件及其 HTTP ETag；**文件不存在时返回 null，而不是抛异常**。
  Future<WebDavDownloadResult?> downloadFileIfExistsWithEtag({
    required String fileName,
  }) async {
    final res = await _send('GET', _buildUri(fileName), readBody: true);
    if (res.status == 404) return null;
    if (res.status != 200) throw HttpException('下载失败：HTTP ${res.status}');
    return WebDavDownloadResult(content: res.body, etag: res.etag);
  }

  /// 获取远端目录中的所有备份文件列表。
  Future<List<WebDavRemoteFile>> listRemoteBackups() async {
    final res = await _send(
      'PROPFIND',
      _buildDirUri(),
      headers: const {'Depth': '1'},
      readBody: true,
    );
    if (res.status == 404) return [];
    if (res.status != 207 && res.status != 200) {
      throw HttpException('获取备份列表失败：HTTP ${res.status}');
    }
    return _parsePropfindXml(res.body);
  }

  /// 纯正则解析 WebDAV PROPFIND 返回的标准 XML 报文。
  List<WebDavRemoteFile> _parsePropfindXml(String xml) {
    final results = <WebDavRemoteFile>[];

    // 匹配每一个 <response> 块
    final responseRegex = RegExp(
      r'<(?:[a-zA-Z0-9_-]+:)?response\b[^>]*>(.*?)</(?:[a-zA-Z0-9_-]+:)?response>',
      caseSensitive: false,
      dotAll: true,
    );

    final hrefRegex = RegExp(
      r'<(?:[a-zA-Z0-9_-]+:)?href\b[^>]*>(.*?)</(?:[a-zA-Z0-9_-]+:)?href>',
      caseSensitive: false,
    );

    final lengthRegex = RegExp(
      r'<(?:[a-zA-Z0-9_-]+:)?getcontentlength\b[^>]*>(.*?)</(?:[a-zA-Z0-9_-]+:)?getcontentlength>',
      caseSensitive: false,
    );

    final modifiedRegex = RegExp(
      r'<(?:[a-zA-Z0-9_-]+:)?getlastmodified\b[^>]*>(.*?)</(?:[a-zA-Z0-9_-]+:)?getlastmodified>',
      caseSensitive: false,
    );

    final collectionRegex = RegExp(
      r'<(?:[a-zA-Z0-9_-]+:)?collection\b',
      caseSensitive: false,
    );

    final matches = responseRegex.allMatches(xml);

    for (final match in matches) {
      final block = match.group(1) ?? '';
      final hrefMatch = hrefRegex.firstMatch(block);
      if (hrefMatch == null) continue;

      var href = hrefMatch.group(1)?.trim() ?? '';
      try {
        href = Uri.decodeFull(href);
      } catch (_) {}

      // 如果是目录，跳过
      if (collectionRegex.hasMatch(block) || href.endsWith('/')) {
        continue;
      }

      // 提取文件名并排除实时同步状态信封，防止用户误删或误拿来当快照恢复
      final name = href.split('/').where((s) => s.isNotEmpty).lastOrNull ?? '';
      if (!name.endsWith('.json') ||
          name == 'pooped_yet_sync.json' ||
          name == 'pooped_yet_time_sync.json') {
        continue;
      }

      final lenMatch = lengthRegex.firstMatch(block);
      final size = int.tryParse(lenMatch?.group(1)?.trim() ?? '') ?? 0;

      final modMatch = modifiedRegex.firstMatch(block);
      DateTime? modDate;
      final modStr = modMatch?.group(1)?.trim();
      if (modStr != null && modStr.isNotEmpty) {
        try {
          modDate = HttpDate.parse(modStr);
        } catch (_) {
          modDate = DateTime.tryParse(modStr);
        }
      }

      results.add(
        WebDavRemoteFile(
          name: name,
          href: href,
          sizeBytes: size,
          modifiedAt: modDate,
        ),
      );
    }

    // 按修改时间倒序排列（null 严格排在末尾，确保比较器满足全序传递性）
    results.sort((a, b) {
      final am = a.modifiedAt;
      final bm = b.modifiedAt;
      if (am == null && bm == null) return b.name.compareTo(a.name);
      if (am == null) return 1;
      if (bm == null) return -1;
      final cmp = bm.compareTo(am);
      return cmp != 0 ? cmp : b.name.compareTo(a.name);
    });

    return results;
  }

  /// 删除远端文件。
  Future<void> deleteRemoteFile(String fileName) async {
    final uri = _buildUri(fileName);
    final res = await _send('DELETE', uri);
    if (res.status >= 400 && res.status != 404) {
      throw HttpException('删除远端文件失败 (HTTP ${res.status})', uri: uri);
    }
  }

  /// 确保同步根目录下的子目录（如 `media`）存在。
  Future<void> ensureSubDirectory(String subDir, {HttpClient? sharedClient}) async {
    final cleaned = subDir.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    if (cleaned.isEmpty) return;
    final client = sharedClient ?? _createHttpClient();
    try {
      await ensureRemoteDirectory(sharedClient: client);
      var currentPath = _cleanDirPath;
      for (final seg in cleaned.split('/').where((s) => s.trim().isNotEmpty)) {
        currentPath = '${currentPath.endsWith('/') ? currentPath : '$currentPath/'}$seg/';
        final dirUri = _buildDirUri(currentPath);
        final check = await _send(
          'PROPFIND',
          dirUri,
          sharedClient: client,
          headers: const {'Depth': '0'},
        );
        if (check.status == 404) {
          final mk = await _send('MKCOL', dirUri, sharedClient: client);
          if (mk.status != 201 && mk.status != 200 && mk.status != 405) {
            throw HttpException('创建远端子目录失败：HTTP ${mk.status}');
          }
        }
      }
    } finally {
      if (sharedClient == null) client.close(force: true);
    }
  }

  /// 检查远端文件是否存在（优先 `PROPFIND Depth: 0`，兼容不支持 `HEAD` 的网盘）。
  Future<bool> remoteExists(String subPath) async {
    final uri = _buildUri(subPath);
    final res = await _send('PROPFIND', uri, headers: const {'Depth': '0'});
    if (res.status == 200 || res.status == 207) return true;
    if (res.status == 404) return false;
    final head = await _send('HEAD', uri);
    return head.status >= 200 && head.status < 300;
  }

  /// 原样上传未压缩的二进制原图（0 Base64 膨胀）。
  Future<void> uploadBytes(
    String subPath,
    List<int> bytes, {
    String contentType = 'application/octet-stream',
  }) async {
    final client = _createHttpClient();
    try {
      final lastSlash = subPath.lastIndexOf('/');
      if (lastSlash > 0) {
        await ensureSubDirectory(subPath.substring(0, lastSlash), sharedClient: client);
      }
      final uri = _buildUri(subPath);
      final req = await client.openUrl('PUT', uri).timeout(_connectTimeout);
      req.headers.set(HttpHeaders.authorizationHeader, _getAuthHeader());
      req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      req.headers.set(HttpHeaders.contentTypeHeader, contentType);
      req.contentLength = bytes.length;
      req.add(bytes);
      final res = await req.close().timeout(const Duration(seconds: 90));
      await res.drain<void>().timeout(_responseTimeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('上传原图失败 (HTTP ${res.statusCode})', uri: uri);
      }
    } finally {
      client.close(force: true);
    }
  }

  /// 原样下载未压缩的二进制原图，不存在返回 `null`。
  Future<List<int>?> downloadBytes(String subPath) async {
    final client = _createHttpClient();
    try {
      final uri = _buildUri(subPath);
      final req = await client.openUrl('GET', uri).timeout(_connectTimeout);
      req.headers.set(HttpHeaders.authorizationHeader, _getAuthHeader());
      req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      final res = await req.close().timeout(const Duration(seconds: 90));
      if (res.statusCode == 404) {
        await res.drain<void>();
        return null;
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        await res.drain<void>();
        throw HttpException('下载原图失败 (HTTP ${res.statusCode})', uri: uri);
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in res) {
        builder.add(chunk);
      }
      return builder.takeBytes();
    } finally {
      client.close(force: true);
    }
  }
}
