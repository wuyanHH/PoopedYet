import 'dart:convert';
import 'dart:io';

/// 时光小组件皮肤单一真理源生成器。
///
/// 从 `assets/skins/skins.json` 生成：
/// - `lib/src/domain/time_skins.g.dart`（Dart 侧列表、元数据与色板常量）
/// - `android/app/src/main/kotlin/com/poopedyet/app/widget/TimeSkins.g.kt`（Kotlin 侧元数据与色板对象）
///
/// 用法：
/// - 生成并写入：`dart run tool/gen_skins.dart`
/// - 仅校验一致性（供测试/CI）：`dart run tool/gen_skins.dart --check`
/// 校验生成产物与 `assets/skins/skins.json` 是否一致；返回不一致文件路径列表（空列表代表 100% 一致）。
List<String> verifySkinsGeneratedInSync() {
  final schemaFile = File('assets/skins/skins.json');
  if (!schemaFile.existsSync()) {
    throw StateError('未找到 assets/skins/skins.json');
  }
  final root = jsonDecode(schemaFile.readAsStringSync()) as Map<String, dynamic>;
  final rawSkins = (root['skins'] as List).cast<Map<String, dynamic>>();
  final skins = rawSkins.map(_SkinSpec.fromJson).toList(growable: false);
  _validateSkins(skins);

  final dartOut = _generateDart(skins);
  final kotlinOut = _generateKotlin(skins);
  final dartFile = File('lib/src/domain/time_skins.g.dart');
  final kotlinFile = File(
    'android/app/src/main/kotlin/com/poopedyet/app/widget/TimeSkins.g.kt',
  );
  final diffs = <String>[];
  if (!dartFile.existsSync() ||
      _normalizeLf(dartFile.readAsStringSync()) != _normalizeLf(dartOut)) {
    diffs.add(dartFile.path);
  }
  if (!kotlinFile.existsSync() ||
      _normalizeLf(kotlinFile.readAsStringSync()) != _normalizeLf(kotlinOut)) {
    diffs.add(kotlinFile.path);
  }
  return diffs;
}

void main(List<String> args) {
  final checkOnly = args.contains('--check');
  final schemaFile = File('assets/skins/skins.json');
  if (!schemaFile.existsSync()) {
    stderr.writeln('错误：未找到 assets/skins/skins.json');
    exitCode = 2;
    return;
  }

  if (checkOnly) {
    final diffs = verifySkinsGeneratedInSync();
    if (diffs.isNotEmpty) {
      stderr.writeln('皮肤生成产物与 assets/skins/skins.json 不一致：');
      for (final p in diffs) {
        stderr.writeln('  - $p');
      }
      stderr.writeln('请执行：dart run tool/gen_skins.dart');
      exitCode = 1;
      return;
    }
    stdout.writeln('OK: 皮肤生成产物与 assets/skins/skins.json 100% 一致。');
    return;
  }

  final root = jsonDecode(schemaFile.readAsStringSync()) as Map<String, dynamic>;
  final rawSkins = (root['skins'] as List).cast<Map<String, dynamic>>();
  final skins = rawSkins.map(_SkinSpec.fromJson).toList(growable: false);
  _validateSkins(skins);

  final dartOut = _generateDart(skins);
  final kotlinOut = _generateKotlin(skins);
  final dartFile = File('lib/src/domain/time_skins.g.dart');
  final kotlinFile = File(
    'android/app/src/main/kotlin/com/poopedyet/app/widget/TimeSkins.g.kt',
  );
  dartFile.parent.createSync(recursive: true);
  kotlinFile.parent.createSync(recursive: true);
  dartFile.writeAsStringSync(dartOut);
  kotlinFile.writeAsStringSync(kotlinOut);
  stdout.writeln('已生成 ${dartFile.path} 与 ${kotlinFile.path}（共 ${skins.length} 套皮肤）。');
}

String _normalizeLf(String s) => s.replaceAll('\r\n', '\n');

void _validateSkins(List<_SkinSpec> skins) {
  final ids = <String>{};
  const validScopes = {'general', 'exclusive', 'seasonal', 'dynamic'};
  for (final s in skins) {
    if (s.id.isEmpty) {
      throw FormatException('存在空 skinId');
    }
    if (!ids.add(s.id)) {
      throw FormatException('重复的 skinId: ${s.id}');
    }
    if (!validScopes.contains(s.scope)) {
      throw FormatException('${s.id} 的 scope 非法: ${s.scope}');
    }
    if (s.preview.length != 2) {
      throw FormatException('${s.id} 的 preview 必须包含 2 个颜色');
    }
    for (final hex in s.preview) {
      _parseHexToArgbInt(hex);
    }
    if (s.lightPalette != null) {
      s.lightPalette!.validate(s.id, 'light');
    }
    if (s.darkPalette != null) {
      s.darkPalette!.validate(s.id, 'dark');
    }
  }
}

/// 将 `#RRGGBB` 或 `#AARRGGBB` 转换为 32 位 ARGB 整数（例如 `0xFFFDF8EF`）。
int _parseHexToArgbInt(String raw) {
  final hex = raw.trim().replaceFirst('#', '');
  if (hex.length == 6) {
    return int.parse('FF$hex', radix: 16);
  }
  if (hex.length == 8) {
    return int.parse(hex, radix: 16);
  }
  throw FormatException('非法颜色十六进制字符串: $raw');
}

String _toDartHexLiteral(String raw) {
  final v = _parseHexToArgbInt(raw);
  return '0x${v.toRadixString(16).toUpperCase().padLeft(8, '0')}';
}

String _escapeDart(String s) =>
    s.replaceAll('\\', '\\\\').replaceAll("'", "\\'");

String _escapeKotlin(String s) =>
    s.replaceAll('\\', '\\\\').replaceAll('"', '\\"');

String _camelName(String snake) {
  final parts = snake.split('_');
  final buf = StringBuffer('skin');
  for (final p in parts) {
    if (p.isEmpty) continue;
    buf.write(p[0].toUpperCase());
    if (p.length > 1) buf.write(p.substring(1));
  }
  return buf.toString();
}

String _generateDart(List<_SkinSpec> skins) {
  final general = skins
      .where((s) => s.scope == 'general' || s.scope == 'dynamic')
      .map((s) => s.id)
      .toList();
  final seasonal = skins.where((s) => s.scope == 'seasonal').map((s) => s.id).toList();
  final dynamicSkins = skins.where((s) => s.scope == 'dynamic').map((s) => s.id).toList();
  final loveExcl = skins
      .where((s) => s.scope == 'exclusive' && s.templates.contains('love'))
      .map((s) => s.id)
      .toList();
  final journalExcl = skins
      .where((s) => s.scope == 'exclusive' && s.templates.contains('journal'))
      .map((s) => s.id)
      .toList();
  final milestoneExcl = skins
      .where((s) => s.scope == 'exclusive' && s.templates.contains('milestone'))
      .map((s) => s.id)
      .toList();
  final ticketExcl = skins
      .where((s) => s.scope == 'exclusive' && s.templates.contains('ticket'))
      .map((s) => s.id)
      .toList();
  final specialArt = skins.where((s) => s.art).map((s) => s.id).toList();

  final buf = StringBuffer()
    ..writeln('// GENERATED CODE - DO NOT MODIFY BY HAND')
    ..writeln('// 来源：assets/skins/skins.json')
    ..writeln('// 重新生成命令：dart run tool/gen_skins.dart')
    ..writeln()
    ..writeln("import 'package:flutter/material.dart';")
    ..writeln()
    ..writeln('/// 单个时光小组件皮肤的完整色板定义（与 Android 原生 `TimeSkins.g.kt` 同源）。')
    ..writeln('@immutable')
    ..writeln('class TimeSkinPalette {')
    ..writeln('  const TimeSkinPalette({')
    ..writeln('    required this.bgStart,')
    ..writeln('    required this.bgEnd,')
    ..writeln('    required this.border,')
    ..writeln('    required this.ink,')
    ..writeln('    required this.ink2,')
    ..writeln('    required this.accent,')
    ..writeln('    required this.accentSoft,')
    ..writeln('    required this.badgeBg,')
    ..writeln('    required this.badgeText,')
    ..writeln('    required this.track,')
    ..writeln('    required this.tape,')
    ..writeln('  });')
    ..writeln()
    ..writeln('  final Color bgStart;')
    ..writeln('  final Color bgEnd;')
    ..writeln('  final Color border;')
    ..writeln('  final Color ink;')
    ..writeln('  final Color ink2;')
    ..writeln('  final Color accent;')
    ..writeln('  final Color accentSoft;')
    ..writeln('  final Color badgeBg;')
    ..writeln('  final Color badgeText;')
    ..writeln('  final Color track;')
    ..writeln('  final Color tape;')
    ..writeln('}')
    ..writeln()
    ..writeln('/// 单个时光小组件皮肤的声明式元数据。')
    ..writeln('@immutable')
    ..writeln('class TimeSkinMeta {')
    ..writeln('  const TimeSkinMeta({')
    ..writeln('    required this.id,')
    ..writeln('    required this.label,')
    ..writeln('    required this.shortLabel,')
    ..writeln('    required this.desc,')
    ..writeln('    required this.scope,')
    ..writeln('    required this.templates,')
    ..writeln('    required this.art,')
    ..writeln('    required this.trainTicket,')
    ..writeln('    required this.isDynamic,')
    ..writeln('    required this.translucent,')
    ..writeln('    required this.photo,')
    ..writeln('    required this.minSdk,')
    ..writeln('    required this.previewStart,')
    ..writeln('    required this.previewEnd,')
    ..writeln('    this.lightPalette,')
    ..writeln('    this.darkPalette,')
    ..writeln('  });')
    ..writeln()
    ..writeln('  final String id;')
    ..writeln('  final String label;')
    ..writeln('  final String shortLabel;')
    ..writeln('  final String desc;')
    ..writeln('  final String scope;')
    ..writeln('  final List<String> templates;')
    ..writeln('  final bool art;')
    ..writeln('  final bool trainTicket;')
    ..writeln('  final bool isDynamic;')
    ..writeln('  final bool translucent;')
    ..writeln('  final bool photo;')
    ..writeln('  final int minSdk;')
    ..writeln('  final Color previewStart;')
    ..writeln('  final Color previewEnd;')
    ..writeln('  final TimeSkinPalette? lightPalette;')
    ..writeln('  final TimeSkinPalette? darkPalette;')
    ..writeln('}')
    ..writeln();

  void writeListConst(String doc, String name, List<String> values) {
    buf.writeln('/// $doc');
    buf.writeln('const List<String> $name = [');
    for (final v in values) {
      buf.writeln("  '${_escapeDart(v)}',");
    }
    buf.writeln('];');
    buf.writeln();
  }

  writeListConst('通用氛围皮肤（所有模板均可用）。', 'kGeneralTimeWidgetSkins', general);
  writeListConst('节日/季节限定皮肤（所有模板均可用，支持按日期自动切换）。', 'kSeasonalTimeWidgetSkins', seasonal);
  writeListConst('系统动态取色皮肤（Android 12+ 可用）。', 'kDynamicTimeWidgetSkins', dynamicSkins);
  writeListConst('相恋时光专属主题皮肤（仅限 `love` 模板使用）。', 'kLoveExclusiveSkins', loveExcl);
  writeListConst('手帐倒数专属主题皮肤（仅限 `journal` 模板使用）。', 'kJournalExclusiveSkins', journalExcl);
  writeListConst('里程碑进度专属主题皮肤（仅限 `milestone` 模板使用）。', 'kMilestoneExclusiveSkins', milestoneExcl);
  writeListConst('交通票根专属皮肤（仅限 `ticket` 模板使用）。', 'kTicketExclusiveSkins', ticketExcl);
  writeListConst('采用全幅 Canvas 专属艺术直绘的皮肤集合。', 'kSpecialArtTimeWidgetSkins', specialArt);

  buf.writeln('/// 全部时光小组件皮肤声明表（按 `assets/skins/skins.json` 顺序）。');
  buf.writeln('const List<TimeSkinMeta> kAllTimeSkins = [');
  for (final s in skins) {
    buf.writeln('  _${_camelName(s.id)},');
  }
  buf.writeln('];');
  buf.writeln();

  buf.writeln('/// 按 ID 快速索引皮肤元数据。');
  buf.writeln('const Map<String, TimeSkinMeta> kTimeSkinById = {');
  for (final s in skins) {
    buf.writeln("  '${_escapeDart(s.id)}': _${_camelName(s.id)},");
  }
  buf.writeln('};');
  buf.writeln();

  for (final s in skins) {
    final camel = _camelName(s.id);
    if (s.lightPalette != null) {
      buf.writeln('/// `${s.id}` 皮肤浅色色板常量（供需要编译期 `const` 的绘制组件直接引用）。');
      buf.writeln('const TimeSkinPalette k${camel[0].toUpperCase()}${camel.substring(1)}LightPalette = ${_dartPaletteExpr(s.lightPalette!, '')};');
      buf.writeln();
    }
    if (s.darkPalette != null) {
      buf.writeln('/// `${s.id}` 皮肤深色色板常量。');
      buf.writeln('const TimeSkinPalette k${camel[0].toUpperCase()}${camel.substring(1)}DarkPalette = ${_dartPaletteExpr(s.darkPalette!, '')};');
      buf.writeln();
    }
    buf.writeln('const TimeSkinMeta _$camel = TimeSkinMeta(');
    buf.writeln("  id: '${_escapeDart(s.id)}',");
    buf.writeln("  label: '${_escapeDart(s.label)}',");
    buf.writeln("  shortLabel: '${_escapeDart(s.shortLabel)}',");
    buf.writeln("  desc: '${_escapeDart(s.desc)}',");
    buf.writeln("  scope: '${_escapeDart(s.scope)}',");
    final tpls = s.templates.map((t) => "'${_escapeDart(t)}'").join(', ');
    buf.writeln('  templates: [$tpls],');
    buf.writeln('  art: ${s.art},');
    buf.writeln('  trainTicket: ${s.trainTicket},');
    buf.writeln('  isDynamic: ${s.isDynamic},');
    buf.writeln('  translucent: ${s.translucent},');
    buf.writeln('  photo: ${s.photo},');
    buf.writeln('  minSdk: ${s.minSdk},');
    buf.writeln('  previewStart: Color(${_toDartHexLiteral(s.preview[0])}),');
    buf.writeln('  previewEnd: Color(${_toDartHexLiteral(s.preview[1])}),');
    if (s.lightPalette != null) {
      buf.writeln('  lightPalette: k${camel[0].toUpperCase()}${camel.substring(1)}LightPalette,');
    }
    if (s.darkPalette != null) {
      buf.writeln('  darkPalette: k${camel[0].toUpperCase()}${camel.substring(1)}DarkPalette,');
    }
    buf.writeln(');');
    buf.writeln();
  }

  buf.writeln('/// 获取皮肤展示名（支持紧凑模式 [short]）。');
  buf.writeln('String timeSkinLabel(String skinId, {bool short = false}) {');
  buf.writeln("  if (skinId.isEmpty) return short ? '跟随事件默认' : '跟随默认';");
  buf.writeln('  final meta = kTimeSkinById[skinId];');
  buf.writeln('  if (meta == null) return skinId;');
  buf.writeln('  return short ? meta.shortLabel : meta.label;');
  buf.writeln('}');
  buf.writeln();

  buf.writeln('/// 获取皮肤完整色板；深色优先取 `darkPalette`，缺省时回退 `lightPalette`。');
  buf.writeln('TimeSkinPalette? timeSkinPalette(String skinId, {bool isDark = false}) {');
  buf.writeln('  final meta = kTimeSkinById[skinId];');
  buf.writeln('  if (meta == null) return null;');
  buf.writeln('  if (isDark && meta.darkPalette != null) return meta.darkPalette;');
  buf.writeln('  return meta.lightPalette;');
  buf.writeln('}');
  buf.writeln();

  buf.writeln('/// 判断皮肤是否为全幅 Canvas 专属艺术直绘皮肤。');
  buf.writeln('bool isSpecialArtTimeSkin(String skinId) =>');
  buf.writeln('    kTimeSkinById[skinId]?.art ?? false;');
  buf.writeln();

  buf.writeln('/// 获取指定模板下按「专属优先 + 通用兜底」排列的合法皮肤 ID 列表。');
  buf.writeln('List<String> generatedAllowedSkinsForTemplate(String template) => switch (template) {');
  buf.writeln("      'love' => const [...kLoveExclusiveSkins, ...kSeasonalTimeWidgetSkins, ...kGeneralTimeWidgetSkins],");
  buf.writeln("      'journal' => const [...kJournalExclusiveSkins, ...kSeasonalTimeWidgetSkins, ...kGeneralTimeWidgetSkins],");
  buf.writeln("      'milestone' => const [...kMilestoneExclusiveSkins, ...kSeasonalTimeWidgetSkins, ...kGeneralTimeWidgetSkins],");
  buf.writeln("      'ticket' => const [...kTicketExclusiveSkins, ...kSeasonalTimeWidgetSkins, ...kGeneralTimeWidgetSkins],");
  buf.writeln('      _ => const [...kSeasonalTimeWidgetSkins, ...kGeneralTimeWidgetSkins],');
  buf.writeln('    };');

  return buf.toString();
}

String _dartPaletteExpr(_PaletteSpec p, String indent) {
  return 'TimeSkinPalette(\n'
      '$indent  bgStart: Color(${_toDartHexLiteral(p.bgStart)}),\n'
      '$indent  bgEnd: Color(${_toDartHexLiteral(p.bgEnd)}),\n'
      '$indent  border: Color(${_toDartHexLiteral(p.border)}),\n'
      '$indent  ink: Color(${_toDartHexLiteral(p.ink)}),\n'
      '$indent  ink2: Color(${_toDartHexLiteral(p.ink2)}),\n'
      '$indent  accent: Color(${_toDartHexLiteral(p.accent)}),\n'
      '$indent  accentSoft: Color(${_toDartHexLiteral(p.accentSoft)}),\n'
      '$indent  badgeBg: Color(${_toDartHexLiteral(p.badgeBg)}),\n'
      '$indent  badgeText: Color(${_toDartHexLiteral(p.badgeText)}),\n'
      '$indent  track: Color(${_toDartHexLiteral(p.track)}),\n'
      '$indent  tape: Color(${_toDartHexLiteral(p.tape)}),\n'
      '$indent)';
}

String _generateKotlin(List<_SkinSpec> skins) {
  final general = skins
      .where((s) => s.scope == 'general' || s.scope == 'dynamic')
      .map((s) => s.id)
      .toList();
  final seasonal = skins.where((s) => s.scope == 'seasonal').map((s) => s.id).toList();
  final dynamicSkins = skins.where((s) => s.scope == 'dynamic').map((s) => s.id).toList();
  final loveExcl = skins
      .where((s) => s.scope == 'exclusive' && s.templates.contains('love'))
      .map((s) => s.id)
      .toList();
  final journalExcl = skins
      .where((s) => s.scope == 'exclusive' && s.templates.contains('journal'))
      .map((s) => s.id)
      .toList();
  final milestoneExcl = skins
      .where((s) => s.scope == 'exclusive' && s.templates.contains('milestone'))
      .map((s) => s.id)
      .toList();
  final ticketExcl = skins
      .where((s) => s.scope == 'exclusive' && s.templates.contains('ticket'))
      .map((s) => s.id)
      .toList();
  final artIds = skins.where((s) => s.art).map((s) => s.id).toList();
  final trainIds = skins.where((s) => s.trainTicket).map((s) => s.id).toList();

  String ktList(List<String> list) =>
      'listOf(${list.map((e) => '"${_escapeKotlin(e)}"').join(', ')})';
  String ktSet(List<String> list) =>
      'setOf(${list.map((e) => '"${_escapeKotlin(e)}"').join(', ')})';

  final buf = StringBuffer()
    ..writeln('// GENERATED CODE - DO NOT MODIFY BY HAND')
    ..writeln('// 来源：assets/skins/skins.json')
    ..writeln('// 重新生成命令：dart run tool/gen_skins.dart')
    ..writeln('package com.poopedyet.app.widget')
    ..writeln()
    ..writeln('import android.graphics.Color')
    ..writeln('import com.poopedyet.app.R')
    ..writeln()
    ..writeln('/**')
    ..writeln(' * 时光小组件皮肤单一真理源（由 `tool/gen_skins.dart` 自动生成）。')
    ..writeln(' */')
    ..writeln('internal object TimeSkins {')
    ..writeln()
    ..writeln('    val generalSkins: List<String> = ${ktList(general)}')
    ..writeln('    val seasonalSkins: List<String> = ${ktList(seasonal)}')
    ..writeln('    val dynamicSkins: List<String> = ${ktList(dynamicSkins)}')
    ..writeln('    val loveExclusiveSkins: List<String> = ${ktList(loveExcl)}')
    ..writeln('    val journalExclusiveSkins: List<String> = ${ktList(journalExcl)}')
    ..writeln('    val milestoneExclusiveSkins: List<String> = ${ktList(milestoneExcl)}')
    ..writeln('    val ticketExclusiveSkins: List<String> = ${ktList(ticketExcl)}')
    ..writeln('    val specialArtSkinIds: Set<String> = ${ktSet(artIds)}')
    ..writeln('    val trainTicketSkinIds: Set<String> = ${ktSet(trainIds)}')
    ..writeln()
    ..writeln('    fun allowedSkinsForTemplate(template: String): List<String> = when (template) {')
    ..writeln('        "love" -> loveExclusiveSkins + seasonalSkins + generalSkins')
    ..writeln('        "journal" -> journalExclusiveSkins + seasonalSkins + generalSkins')
    ..writeln('        "milestone" -> milestoneExclusiveSkins + seasonalSkins + generalSkins')
    ..writeln('        "ticket" -> ticketExclusiveSkins + seasonalSkins + generalSkins')
    ..writeln('        else -> seasonalSkins + generalSkins')
    ..writeln('    }')
    ..writeln()
    ..writeln('    fun isSpecialArtSkin(skinId: String): Boolean = skinId in specialArtSkinIds')
    ..writeln()
    ..writeln('    fun isTrainTicketSkin(skinId: String): Boolean = skinId in trainTicketSkinIds')
    ..writeln()
    ..writeln('    fun previewColors(skinId: String): Pair<Int, Int> = when (skinId) {');

  for (final s in skins) {
    buf.writeln(
      '        "${_escapeKotlin(s.id)}" -> Color.parseColor("${s.preview[0]}") to Color.parseColor("${s.preview[1]}")',
    );
  }
  buf
    ..writeln('        else -> Color.parseColor("#FFFDF8") to Color.parseColor("#F3E8D8")')
    ..writeln('    }')
    ..writeln()
    ..writeln('    fun displayName(skinId: String): String = when (skinId) {')
    ..writeln('        "" -> "跟随默认"');

  for (final s in skins) {
    buf.writeln('        "${_escapeKotlin(s.id)}" -> "${_escapeKotlin(s.label)}"');
  }
  buf
    ..writeln('        else -> skinId')
    ..writeln('    }')
    ..writeln()
    ..writeln('    fun paletteOrNull(skinId: String, dark: Boolean = false): TimeWidgetRenderer.SkinPalette? = when (skinId) {');

  for (final s in skins) {
    if (s.lightPalette == null) continue;
    final lp = s.lightPalette!;
    buf.writeln('        "${_escapeKotlin(s.id)}" -> TimeWidgetRenderer.SkinPalette(');
    if (s.darkPalette != null) {
      buf.writeln('            bgResId = R.drawable.${s.bgDrawable},');
      buf.writeln('            bgStart = Color.parseColor(if (dark) "${s.darkPalette!.bgStart}" else "${lp.bgStart}"),');
      buf.writeln('            bgEnd = Color.parseColor(if (dark) "${s.darkPalette!.bgEnd}" else "${lp.bgEnd}"),');
      buf.writeln('            border = Color.parseColor(if (dark) "${s.darkPalette!.border}" else "${lp.border}"),');
      buf.writeln('            ink = Color.parseColor(if (dark) "${s.darkPalette!.ink}" else "${lp.ink}"),');
      buf.writeln('            ink2 = Color.parseColor(if (dark) "${s.darkPalette!.ink2}" else "${lp.ink2}"),');
      buf.writeln('            accent = Color.parseColor(if (dark) "${s.darkPalette!.accent}" else "${lp.accent}"),');
      buf.writeln('            accentSoft = Color.parseColor(if (dark) "${s.darkPalette!.accentSoft}" else "${lp.accentSoft}"),');
      buf.writeln('            badgeBg = Color.parseColor(if (dark) "${s.darkPalette!.badgeBg}" else "${lp.badgeBg}"),');
      buf.writeln('            badgeText = Color.parseColor(if (dark) "${s.darkPalette!.badgeText}" else "${lp.badgeText}"),');
      buf.writeln('            track = Color.parseColor(if (dark) "${s.darkPalette!.track}" else "${lp.track}"),');
      buf.writeln('            tape = Color.parseColor(if (dark) "${s.darkPalette!.tape}" else "${lp.tape}"),');
    } else {
      buf.writeln('            bgResId = R.drawable.${s.bgDrawable},');
      buf.writeln('            bgStart = Color.parseColor("${lp.bgStart}"),');
      buf.writeln('            bgEnd = Color.parseColor("${lp.bgEnd}"),');
      buf.writeln('            border = Color.parseColor("${lp.border}"),');
      buf.writeln('            ink = Color.parseColor("${lp.ink}"),');
      buf.writeln('            ink2 = Color.parseColor("${lp.ink2}"),');
      buf.writeln('            accent = Color.parseColor("${lp.accent}"),');
      buf.writeln('            accentSoft = Color.parseColor("${lp.accentSoft}"),');
      buf.writeln('            badgeBg = Color.parseColor("${lp.badgeBg}"),');
      buf.writeln('            badgeText = Color.parseColor("${lp.badgeText}"),');
      buf.writeln('            track = Color.parseColor("${lp.track}"),');
      buf.writeln('            tape = Color.parseColor("${lp.tape}"),');
    }
    buf.writeln('        )');
  }
  buf
    ..writeln('        else -> null')
    ..writeln('    }')
    ..writeln('}');

  return buf.toString();
}

class _PaletteSpec {
  const _PaletteSpec({
    required this.bgStart,
    required this.bgEnd,
    required this.border,
    required this.ink,
    required this.ink2,
    required this.accent,
    required this.accentSoft,
    required this.badgeBg,
    required this.badgeText,
    required this.track,
    required this.tape,
  });

  final String bgStart;
  final String bgEnd;
  final String border;
  final String ink;
  final String ink2;
  final String accent;
  final String accentSoft;
  final String badgeBg;
  final String badgeText;
  final String track;
  final String tape;

  factory _PaletteSpec.fromJson(Map<String, dynamic> j) => _PaletteSpec(
        bgStart: j['bgStart'] as String,
        bgEnd: j['bgEnd'] as String,
        border: j['border'] as String,
        ink: j['ink'] as String,
        ink2: j['ink2'] as String,
        accent: j['accent'] as String,
        accentSoft: j['accentSoft'] as String,
        badgeBg: j['badgeBg'] as String,
        badgeText: j['badgeText'] as String,
        track: j['track'] as String,
        tape: j['tape'] as String,
      );

  void validate(String id, String variant) {
    for (final hex in [
      bgStart,
      bgEnd,
      border,
      ink,
      ink2,
      accent,
      accentSoft,
      badgeBg,
      badgeText,
      track,
      tape,
    ]) {
      try {
        _parseHexToArgbInt(hex);
      } catch (_) {
        throw FormatException('$id.$variant 含非法颜色: $hex');
      }
    }
  }
}

class _SkinSpec {
  const _SkinSpec({
    required this.id,
    required this.label,
    required this.shortLabel,
    required this.desc,
    required this.scope,
    required this.templates,
    required this.art,
    required this.trainTicket,
    required this.isDynamic,
    required this.translucent,
    required this.photo,
    required this.minSdk,
    required this.bgDrawable,
    required this.preview,
    this.lightPalette,
    this.darkPalette,
  });

  final String id;
  final String label;
  final String shortLabel;
  final String desc;
  final String scope;
  final List<String> templates;
  final bool art;
  final bool trainTicket;
  final bool isDynamic;
  final bool translucent;
  final bool photo;
  final int minSdk;
  final String bgDrawable;
  final List<String> preview;
  final _PaletteSpec? lightPalette;
  final _PaletteSpec? darkPalette;

  factory _SkinSpec.fromJson(Map<String, dynamic> j) {
    final paletteMap = j['palette'] as Map<String, dynamic>?;
    return _SkinSpec(
      id: j['id'] as String,
      label: j['label'] as String,
      shortLabel: (j['shortLabel'] as String?) ?? (j['label'] as String),
      desc: (j['desc'] as String?) ?? '',
      scope: j['scope'] as String,
      templates: (j['templates'] as List).cast<String>(),
      art: j['art'] == true,
      trainTicket: j['trainTicket'] == true,
      isDynamic: j['dynamic'] == true,
      translucent: j['translucent'] == true,
      photo: j['photo'] == true,
      minSdk: (j['minSdk'] as num?)?.toInt() ?? 21,
      bgDrawable: (j['bgDrawable'] as String?) ?? 'bg_time_skin_paper',
      preview: (j['preview'] as List).cast<String>(),
      lightPalette: paletteMap?['light'] is Map<String, dynamic>
          ? _PaletteSpec.fromJson(paletteMap!['light'] as Map<String, dynamic>)
          : null,
      darkPalette: paletteMap?['dark'] is Map<String, dynamic>
          ? _PaletteSpec.fromJson(paletteMap!['dark'] as Map<String, dynamic>)
          : null,
    );
  }
}
