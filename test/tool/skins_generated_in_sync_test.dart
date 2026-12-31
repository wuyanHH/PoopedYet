import 'package:flutter_test/flutter_test.dart';

import '../../tool/gen_skins.dart' show verifySkinsGeneratedInSync;

/// 皮肤单一真理源一致性守卫（进程内直接调用纯函数，零外部子进程开销）：
/// 确保 `lib/src/domain/time_skins.g.dart` 与 `TimeSkins.g.kt` 均由当前 `assets/skins/skins.json` 生成。
void main() {
  test('Dart 与 Kotlin 皮肤生成产物与 assets/skins/skins.json 100% 一致', () {
    final diffs = verifySkinsGeneratedInSync();
    expect(
      diffs,
      isEmpty,
      reason: '皮肤生成产物不一致：${diffs.join(', ')}\n请执行：dart run tool/gen_skins.dart',
    );
  });
}
