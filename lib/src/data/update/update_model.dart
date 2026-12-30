/// 字节数的人话格式化。
///
/// 放在模型层是刻意的：安装包体积（`ReleaseAssetInfo.formattedSize`）与
/// 下载进度（`UpdateDownloadState`）必须用同一套口径，
/// 否则更新抽屉上会同时出现「17.2 MB」和「17.20 MB」两种写法。
String formatBytes(int bytes, {String zeroLabel = '大小未知'}) {
  if (bytes <= 0) return zeroLabel;
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

/// 对应 GitHub Releases Assets 安装包模型
class ReleaseAssetInfo {
  const ReleaseAssetInfo({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
    required this.archType,
  });

  final String name;
  final String downloadUrl;
  final int sizeBytes;
  final String archType; // 'arm64-v8a', 'armeabi-v7a', 'universal', 'x86_64', 'other'

  String get formattedSize => formatBytes(sizeBytes);

  static String detectArch(String filename) {
    final lower = filename.toLowerCase();
    if (lower.contains('arm64-v8a') || lower.contains('arm64')) {
      return 'arm64-v8a';
    } else if (lower.contains('armeabi-v7a') || lower.contains('armv7') || lower.contains('arm32')) {
      return 'armeabi-v7a';
    } else if (lower.contains('x86_64')) {
      return 'x86_64';
    } else if (lower.contains('universal')) {
      return 'universal';
    }
    return 'other';
  }

  factory ReleaseAssetInfo.fromJson(Map<String, dynamic> json) {
    final name = json['name'] as String? ?? '';
    final url = json['browser_download_url'] as String? ?? '';
    final size = json['size'] as int? ?? 0;
    return ReleaseAssetInfo(
      name: name,
      downloadUrl: url,
      sizeBytes: size,
      archType: detectArch(name),
    );
  }
}

/// GitHub 最新 Release 信息模型
class UpdateReleaseInfo {
  const UpdateReleaseInfo({
    required this.tagName,
    required this.versionName,
    required this.publishedAt,
    required this.changelog,
    required this.htmlUrl,
    required this.assets,
    required this.recommendedAsset,
    required this.isNewer,
    this.deviceAbi,
  });

  final String tagName;
  final String versionName;
  final DateTime? publishedAt;
  final String changelog;
  final String htmlUrl;
  final List<ReleaseAssetInfo> assets;
  final ReleaseAssetInfo? recommendedAsset;
  final bool isNewer;

  /// 解析当前 Release 时已获取到的本机 ABI，供上层复用，避免重复走原生通道。
  final String? deviceAbi;

  /// 语义化版本号比较：v1 > v2 返回 >0，v1 == v2 返回 0，v1 < v2 返回 <0。
  ///
  /// 遵循 SemVer 2.0 规则：
  /// - 忽略 `+build` 构建元数据；
  /// - 正确解析 `-prerelease` 预发布后缀（无后缀正式版 > 有后缀预发布版，如 `1.2.1 > 1.2.1-beta.1`）。
  static int compareSemVer(String v1, String v2) {
    ({List<int> core, List<String> pre}) parse(String raw) {
      var s = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
      final plusIdx = s.indexOf('+');
      if (plusIdx >= 0) s = s.substring(0, plusIdx);
      final dashIdx = s.indexOf('-');
      final coreStr = dashIdx >= 0 ? s.substring(0, dashIdx) : s;
      final preStr = dashIdx >= 0 ? s.substring(dashIdx + 1) : '';
      final core = coreStr
          .split('.')
          .map((e) => int.tryParse(e.trim()) ?? 0)
          .toList();
      final pre = preStr.isEmpty
          ? const <String>[]
          : preStr.split('.').where((e) => e.isNotEmpty).toList();
      return (core: core, pre: pre);
    }

    final a = parse(v1);
    final b = parse(v2);

    final maxLen = a.core.length > b.core.length ? a.core.length : b.core.length;
    for (var i = 0; i < maxLen; i++) {
      final num1 = i < a.core.length ? a.core[i] : 0;
      final num2 = i < b.core.length ? b.core[i] : 0;
      if (num1 != num2) {
        return num1.compareTo(num2);
      }
    }

    // 核心数字相等时比较预发布段：正式版（空）高于任何预发布版
    if (a.pre.isEmpty && b.pre.isEmpty) return 0;
    if (a.pre.isEmpty) return 1;
    if (b.pre.isEmpty) return -1;

    final preMax = a.pre.length > b.pre.length ? a.pre.length : b.pre.length;
    for (var i = 0; i < preMax; i++) {
      if (i >= a.pre.length) return -1;
      if (i >= b.pre.length) return 1;
      final p1 = a.pre[i];
      final p2 = b.pre[i];
      final n1 = int.tryParse(p1);
      final n2 = int.tryParse(p2);
      if (n1 != null && n2 != null) {
        if (n1 != n2) return n1.compareTo(n2);
      } else if (n1 != null) {
        return -1; // 纯数字标识符优先级低于非数字
      } else if (n2 != null) {
        return 1;
      } else {
        final cmp = p1.compareTo(p2);
        if (cmp != 0) return cmp;
      }
    }
    return 0;
  }
}
