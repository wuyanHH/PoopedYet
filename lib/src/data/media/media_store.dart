import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// 本地无损原图内容寻址存储库（`<appSupportDir>/time_media/`）。
///
/// 设计铁律：
/// 1. 所有原图 **0 压缩原样落盘**，文件名为 `<sha256>.<ext>`，去重且内容不可变；
/// 2. 单图安全上限 20 MB，防止异常超大文件拖垮手机内存与云端 Worker；
/// 3. 内置零外部依赖的标准 FIPS 180-4 SHA-256 计算，不改动 `pubspec.yaml`。
class MediaStore {
  MediaStore({Directory? baseDir}) : _overrideBaseDir = baseDir;

  static const int maxOriginalBytes = 20 * 1024 * 1024; // 20 MB
  static const String _subDirName = 'time_media';

  final Directory? _overrideBaseDir;
  Directory? _resolvedDir;

  /// 允许的常见图片扩展名（统一小写）。
  static const Set<String> _allowedExts = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'bmp',
    'heic',
    'heif',
  };

  /// 根据扩展名推断标准 MIME 类型。
  static String mimeTypeForExt(String ext) {
    final normalized = normalizeExt(ext);
    return switch (normalized) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'bmp' => 'image/bmp',
      'heic' => 'image/heic',
      'heif' => 'image/heif',
      _ => 'image/jpeg',
    };
  }

  /// 根据 MIME 类型推断安全扩展名。
  static String extForMimeType(String? mime) {
    final m = (mime ?? '').toLowerCase();
    if (m.contains('png')) return 'png';
    if (m.contains('webp')) return 'webp';
    if (m.contains('gif')) return 'gif';
    if (m.contains('bmp')) return 'bmp';
    if (m.contains('heic')) return 'heic';
    if (m.contains('heif')) return 'heif';
    return 'jpg';
  }

  static String normalizeExt(String rawExt) {
    final cleaned = rawExt.toLowerCase().replaceAll('.', '').trim();
    if (_allowedExts.contains(cleaned)) {
      return cleaned == 'jpeg' ? 'jpg' : cleaned;
    }
    return 'jpg';
  }

  /// 通过文件魔数兜底识别真实图片格式，避免扩展名缺失导致解码失败。
  static String detectExtFromBytes(Uint8List bytes, {String fallback = 'jpg'}) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }
    if (bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46) {
      return 'gif';
    }
    return normalizeExt(fallback);
  }

  Future<Directory> _ensureDir() async {
    if (_resolvedDir != null) return _resolvedDir!;
    final base = _overrideBaseDir ?? await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}$_subDirName');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _resolvedDir = dir;
    return dir;
  }

  /// 原样保存未压缩原图字节，返回 `{hash, ext, file}`。
  ///
  /// 传入 [expectedHash] 时强制校验内容摘要，避免网关截断或脏数据以错误哈希落盘引发无限重下死循环。
  Future<({String hash, String ext, File file})> saveOriginalBytes(
    Uint8List bytes, {
    String ext = 'jpg',
    String? expectedHash,
  }) async {
    if (bytes.isEmpty) {
      throw ArgumentError('图片内容为空');
    }
    if (bytes.length > maxOriginalBytes) {
      throw ArgumentError('单张原图不能超过 20 MB（当前 ${(bytes.length / 1024 / 1024).toStringAsFixed(1)} MB）');
    }
    final realExt = detectExtFromBytes(bytes, fallback: ext);
    final hash = await sha256HexAsync(bytes);
    if (expectedHash != null &&
        expectedHash.isNotEmpty &&
        hash != expectedHash.toLowerCase()) {
      throw FormatException(
        '原图 SHA-256 校验不匹配（期望 $expectedHash，实际 $hash）',
      );
    }
    final dir = await _ensureDir();
    final file = File('${dir.path}${Platform.pathSeparator}$hash.$realExt');
    if (!await file.exists()) {
      await file.writeAsBytes(bytes, flush: true);
    }
    return (hash: hash, ext: realExt, file: file);
  }

  /// 按 SHA-256 哈希查找本地已缓存的原图文件。
  Future<File?> findFileByHash(String hash) async {
    if (!_isValidHash(hash)) return null;
    final dir = await _ensureDir();
    if (!await dir.exists()) return null;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (name.startsWith('$hash.')) {
        return entity;
      }
    }
    return null;
  }

  /// 读取本地原图字节（不存在返回 null）。
  Future<Uint8List?> readBytes(String hash) async {
    final file = await findFileByHash(hash);
    if (file == null) return null;
    return file.readAsBytes();
  }

  /// 读取本地全部原图的 `hash -> File` 映射。
  Future<Map<String, File>> listLocalFiles() async {
    final dir = await _ensureDir();
    final map = <String, File>{};
    if (!await dir.exists()) return map;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      final dot = name.indexOf('.');
      final hash = dot > 0 ? name.substring(0, dot) : name;
      if (_isValidHash(hash)) {
        map[hash] = entity;
      }
    }
    return map;
  }

  /// 清理本地未被任何时光手帐引用的孤儿原图，返回删除数量与释放字节数。
  Future<({int removedCount, int freedBytes})> pruneOrphanMedia(
    Set<String> referencedHashes,
  ) async {
    final files = await listLocalFiles();
    var removed = 0;
    var freed = 0;
    for (final entry in files.entries) {
      if (referencedHashes.contains(entry.key)) continue;
      try {
        freed += await entry.value.length();
        await entry.value.delete();
        removed += 1;
      } catch (_) {}
    }
    return (removedCount: removed, freedBytes: freed);
  }

  static bool _isValidHash(String hash) =>
      RegExp(r'^[a-f0-9]{64}$').hasMatch(hash);
}

// ==========================================================================
//  零外部依赖标准 FIPS 180-4 SHA-256（仅用于原图内容寻址去重）
// ==========================================================================

const List<int> _kSha256 = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

int _rotr32(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xFFFFFFFF;

/// 异步计算 SHA-256：大原图（>= 64KB）切至独立后台 Isolate 执行，避免主线程位运算掉帧。
Future<String> sha256HexAsync(Uint8List data) async {
  if (data.length < 64 * 1024) {
    return sha256Hex(data);
  }
  return Isolate.run(() => sha256Hex(data));
}

/// 计算原始字节数组的 lowercase SHA-256 十六进制摘要。
String sha256Hex(Uint8List data) {
  var h0 = 0x6a09e667;
  var h1 = 0xbb67ae85;
  var h2 = 0x3c6ef372;
  var h3 = 0xa54ff53a;
  var h4 = 0x510e527f;
  var h5 = 0x9b05688c;
  var h6 = 0x1f83d9ab;
  var h7 = 0x5be0cd19;

  final bitLen = data.length * 8;
  final padLen = ((56 - (data.length + 1) % 64) + 64) % 64;
  final padded = Uint8List(data.length + 1 + padLen + 8);
  padded.setAll(0, data);
  padded[data.length] = 0x80;
  final bd = ByteData.sublistView(padded);
  // 高 32 位 / 低 32 位大端长度（支持 Dart 64 位整数）
  bd.setUint32(padded.length - 8, (bitLen >>> 32) & 0xFFFFFFFF, Endian.big);
  bd.setUint32(padded.length - 4, bitLen & 0xFFFFFFFF, Endian.big);

  final w = Uint32List(64);
  for (var offset = 0; offset < padded.length; offset += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = bd.getUint32(offset + i * 4, Endian.big);
    }
    for (var i = 16; i < 64; i++) {
      final s0 = _rotr32(w[i - 15], 7) ^ _rotr32(w[i - 15], 18) ^ (w[i - 15] >>> 3);
      final s1 = _rotr32(w[i - 2], 17) ^ _rotr32(w[i - 2], 19) ^ (w[i - 2] >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
    }

    var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
    for (var i = 0; i < 64; i++) {
      final sigma1 = _rotr32(e, 6) ^ _rotr32(e, 11) ^ _rotr32(e, 25);
      final ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
      final temp1 = (h + sigma1 + ch + _kSha256[i] + w[i]) & 0xFFFFFFFF;
      final sigma0 = _rotr32(a, 2) ^ _rotr32(a, 13) ^ _rotr32(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (sigma0 + maj) & 0xFFFFFFFF;

      h = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xFFFFFFFF;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xFFFFFFFF;
    }

    h0 = (h0 + a) & 0xFFFFFFFF;
    h1 = (h1 + b) & 0xFFFFFFFF;
    h2 = (h2 + c) & 0xFFFFFFFF;
    h3 = (h3 + d) & 0xFFFFFFFF;
    h4 = (h4 + e) & 0xFFFFFFFF;
    h5 = (h5 + f) & 0xFFFFFFFF;
    h6 = (h6 + g) & 0xFFFFFFFF;
    h7 = (h7 + h) & 0xFFFFFFFF;
  }

  final out = [h0, h1, h2, h3, h4, h5, h6, h7];
  final sb = StringBuffer();
  for (final v in out) {
    sb.write(v.toRadixString(16).padLeft(8, '0'));
  }
  return sb.toString();
}
