import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// UI 规范自动化守卫测试（将设计文档 §6a 规则固化为 CI 门禁）。
///
/// 相比按行正则，本守卫会先剥离块注释 `/* */`、行注释 `//` 及字符串字面量（含三引号），
/// 并检测跨行调用与嵌套泛型形式的原生弹窗 / 选择器 / 裸底部弹层。
void main() {
  test('lib/ 下严禁使用原生弹窗 / 日期时间选择器 / 裸 showModalBottomSheet', () {
    final rules = <({String label, RegExp pattern, Set<String> allowFiles})>[
      (
        label: 'AlertDialog(',
        pattern: RegExp(r'\bAlertDialog\s*\('),
        allowFiles: const {},
      ),
      (
        label: 'CupertinoAlertDialog(',
        pattern: RegExp(r'\bCupertinoAlertDialog\s*\('),
        allowFiles: const {},
      ),
      (
        label: 'SimpleDialog(',
        pattern: RegExp(r'\bSimpleDialog\s*\('),
        allowFiles: const {},
      ),
      (
        label: 'showDialog(',
        pattern: RegExp(r'\bshowDialog\s*(?:<(?:[^<>]|<(?:[^<>]|<[^<>]*>)*>)*>)?\s*\('),
        allowFiles: const {
          'lib/src/ui/widgets/settings_widgets.dart',
          'lib/src/ui/widgets/sheet_shell.dart',
          // 自定义手帐风备份/恢复分类勾选 Dialog（已统一风格与滚动兜底）
          'lib/src/ui/settings/backup/sync_form_widgets.dart',
        },
      ),
      (
        label: 'showGeneralDialog(',
        pattern: RegExp(r'\bshowGeneralDialog\s*(?:<(?:[^<>]|<(?:[^<>]|<[^<>]*>)*>)*>)?\s*\('),
        allowFiles: const {},
      ),
      (
        label: 'showBottomSheet(',
        pattern: RegExp(r'\bshowBottomSheet\s*(?:<(?:[^<>]|<(?:[^<>]|<[^<>]*>)*>)*>)?\s*\('),
        allowFiles: const {},
      ),
      (
        label: 'showCupertinoDialog(',
        pattern: RegExp(r'\bshowCupertinoDialog\s*(?:<(?:[^<>]|<(?:[^<>]|<[^<>]*>)*>)*>)?\s*\('),
        allowFiles: const {},
      ),
      (
        label: 'showCupertinoModalPopup(',
        pattern: RegExp(r'\bshowCupertinoModalPopup\s*(?:<(?:[^<>]|<(?:[^<>]|<[^<>]*>)*>)*>)?\s*\('),
        allowFiles: const {},
      ),
      (
        label: 'CupertinoDatePicker(',
        pattern: RegExp(r'\bCupertinoDatePicker\s*\('),
        allowFiles: const {},
      ),
      (
        label: 'CupertinoTimerPicker(',
        pattern: RegExp(r'\bCupertinoTimerPicker\s*\('),
        allowFiles: const {},
      ),
      (
        label: 'CupertinoActionSheet(',
        pattern: RegExp(r'\bCupertinoActionSheet\s*\('),
        allowFiles: const {},
      ),
      (
        label: 'showDatePicker(',
        pattern: RegExp(r'\bshowDatePicker\s*\('),
        allowFiles: const {},
      ),
      (
        label: 'showDateRangePicker(',
        pattern: RegExp(r'\bshowDateRangePicker\s*\('),
        allowFiles: const {},
      ),
      (
        label: 'showTimePicker(',
        pattern: RegExp(r'\bshowTimePicker\s*\('),
        allowFiles: const {},
      ),
      (
        label: 'showModalBottomSheet(',
        // 支持跨行与两层嵌套泛型（例如 showModalBottomSheet<Map<String, List<int>>>(）
        pattern: RegExp(
          r'\bshowModalBottomSheet\s*(?:<(?:[^<>]|<(?:[^<>]|<[^<>]*>)*>)*>)?\s*\(',
        ),
        allowFiles: const {'lib/src/ui/widgets/sheet_shell.dart'},
      ),
    ];

    final violations = <String>[];
    final files = <File>[
      if (File('lib/main.dart').existsSync()) File('lib/main.dart'),
      ...Directory('lib/src')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart')),
    ]..sort((a, b) => a.path.compareTo(b.path));

    for (final file in files) {
      final relPath = file.path.replaceAll('\\', '/');
      final raw = file.readAsStringSync();
      // 保留换行符以精确定位行号，仅将注释与字符串内容替换为空白
      final stripped = _stripCommentsAndStrings(raw);
      for (final rule in rules) {
        if (rule.allowFiles.contains(relPath)) continue;
        for (final m in rule.pattern.allMatches(stripped)) {
          final lineNo = _lineNumberAt(stripped, m.start);
          violations.add('$relPath:$lineNo 禁止直接调用 ${rule.label}');
        }
      }
    }

    expect(
      violations,
      isEmpty,
      reason: '发现违反设计规范 §6a 的原生弹窗/裸弹层调用：\n${violations.join('\n')}',
    );
  });

  test('AGENTS.md 铁律：SettingsSegmented 必须保留 FittedBox(scaleDown) 防溢出', () {
    final src = File('lib/src/ui/widgets/settings_widgets.dart').readAsStringSync();
    expect(
      src.contains('FittedBox(') && src.contains('BoxFit.scaleDown'),
      isTrue,
      reason: 'SettingsSegmented 必须对选项文字包裹 FittedBox(fit: BoxFit.scaleDown)',
    );
  });
}

int _lineNumberAt(String text, int offset) {
  var line = 1;
  for (var i = 0; i < offset && i < text.length; i++) {
    if (text.codeUnitAt(i) == 10) line++;
  }
  return line;
}

/// 剥离 Dart 源码中的行注释、块注释与字符串字面量（保留 `\n` 以维持原始行号）。
String _stripCommentsAndStrings(String source) {
  final out = StringBuffer();
  final len = source.length;
  var i = 0;

  void writePreservingNewline(String ch) => out.write(ch == '\n' ? '\n' : ' ');

  while (i < len) {
    final c = source[i];
    final next = i + 1 < len ? source[i + 1] : '';

    // 单行注释 //
    if (c == '/' && next == '/') {
      while (i < len && source[i] != '\n') {
        out.write(' ');
        i++;
      }
      continue;
    }
    // 块注释 /* ... */（支持嵌套）
    if (c == '/' && next == '*') {
      var depth = 1;
      out.write('  ');
      i += 2;
      while (i < len && depth > 0) {
        if (source[i] == '/' && i + 1 < len && source[i + 1] == '*') {
          depth++;
          out.write('  ');
          i += 2;
        } else if (source[i] == '*' && i + 1 < len && source[i + 1] == '/') {
          depth--;
          out.write('  ');
          i += 2;
        } else {
          writePreservingNewline(source[i]);
          i++;
        }
      }
      continue;
    }
    // 原始字符串 r'''...''' / r"""...""" / r'...' / r"..."（反斜杠不转义）
    if (c == 'r' &&
        (next == "'" || next == '"') &&
        (i == 0 || !RegExp(r'[A-Za-z0-9_$]').hasMatch(source[i - 1]))) {
      final quote = next;
      final isTriple = i + 3 < len && source[i + 2] == quote && source[i + 3] == quote;
      if (isTriple) {
        out.write('    ');
        i += 4;
        while (i < len) {
          if (source[i] == quote &&
              i + 2 < len &&
              source[i + 1] == quote &&
              source[i + 2] == quote) {
            out.write('   ');
            i += 3;
            break;
          }
          writePreservingNewline(source[i]);
          i++;
        }
      } else {
        out.write('  ');
        i += 2;
        while (i < len) {
          if (source[i] == quote) {
            out.write(' ');
            i++;
            break;
          }
          writePreservingNewline(source[i]);
          i++;
        }
      }
      continue;
    }
    // 三引号字符串 ''' / """
    if ((c == "'" || c == '"') &&
        i + 2 < len &&
        source[i + 1] == c &&
        source[i + 2] == c) {
      final quote = c;
      out.write('   ');
      i += 3;
      while (i < len) {
        if (source[i] == '\\' && i + 1 < len) {
          writePreservingNewline(source[i]);
          writePreservingNewline(source[i + 1]);
          i += 2;
        } else if (source[i] == quote &&
            i + 2 < len &&
            source[i + 1] == quote &&
            source[i + 2] == quote) {
          out.write('   ');
          i += 3;
          break;
        } else {
          writePreservingNewline(source[i]);
          i++;
        }
      }
      continue;
    }
    // 普通字符串 '...' / "..."
    if (c == "'" || c == '"') {
      final quote = c;
      out.write(' ');
      i++;
      while (i < len) {
        if (source[i] == '\\' && i + 1 < len) {
          writePreservingNewline(source[i]);
          writePreservingNewline(source[i + 1]);
          i += 2;
        } else if (source[i] == quote) {
          out.write(' ');
          i++;
          break;
        } else {
          writePreservingNewline(source[i]);
          i++;
        }
      }
      continue;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}
