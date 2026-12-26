import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 把 camelCase key（如 `graduationCap`）转换成 Android 资源命名（`graduation_cap`）。
String _toSnakeCase(String input) => input
    .replaceAllMapped(
      RegExp(r'([A-Z])'),
      (m) => '_${m.group(1)!.toLowerCase()}',
    )
    .toLowerCase();

void main() {
  test('PooperIcons 全部 40 个内置 key 与 Android ic_pooper_*.xml 一一对应', () {
    // 通过 pooperIconFor 探测：先收集所有已定义的可渲染资源名
    final androidDrawableDir =
        Directory('android/app/src/main/res/drawable');
    expect(androidDrawableDir.existsSync(), isTrue);

    final xmlKeys = androidDrawableDir
        .listSync()
        .whereType<File>()
        .map((f) => f.uri.pathSegments.last)
        .where((name) => name.startsWith('ic_pooper_') && name.endsWith('.xml'))
        .map((name) =>
            name.substring('ic_pooper_'.length, name.length - '.xml'.length))
        .toSet();

    // 从源码读取 _kAllLegacyIcons 的全部 key（包含当前精选与向后兼容历史图标）
    final iconSource =
        File('lib/src/theme/pooper_icons.dart').readAsStringSync();
    final keyMatches =
        RegExp(r"PooperIcon\('([^']+)'").allMatches(iconSource);
    final dartKeys = {
      for (final m in keyMatches) _toSnakeCase(m.group(1)!),
    };

    expect(dartKeys.length, 40, reason: '预期内置与兼容图标共 40 个');
    expect(
      xmlKeys,
      dartKeys,
      reason: 'Flutter pooper_icons.dart 与 Android ic_pooper_*.xml 必须完全一致',
    );
  });
}
