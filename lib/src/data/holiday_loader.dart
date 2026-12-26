import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';

import 'database.dart';

/// 打包的节假日数据来源。
///
/// 数据来自国务院办公厅公告，经 [NateScarlet/holiday-cn](https://github.com/NateScarlet/holiday-cn)
/// 整理成 JSON。三态：休（`isOffDay = true`）/ 班（`isOffDay = false`）/ 无记录。
///
/// **注意 `isOffDay = false` 的那批恰恰是周末补班** —— 它们才是"班"角标。
const String kHolidayAssetDir = 'assets/holidays/';

/// 数据里覆盖的年份（用来在设置页显示"内置数据版本"）。
const List<int> kBundledHolidayYears = [
  2018, 2019, 2020, 2021, 2022, 2023, 2024, 2025, 2026,
];

/// CDN 与 GitHub API 地址模板
const String kHolidayCdnUrlPattern =
    'https://cdn.jsdelivr.net/gh/NateScarlet/holiday-cn@master/{year}.json';
const String kHolidayRawUrlPattern =
    'https://raw.githubusercontent.com/NateScarlet/holiday-cn/master/{year}.json';

/// 从 JSON 字符串解析节假日行。
List<HolidaysCompanion> parseHolidayJson(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! Map) return const [];

  final days = decoded['days'];
  if (days is! List) return const [];

  final rows = <HolidaysCompanion>[];
  for (final d in days) {
    if (d is! Map) continue;
    final date = d['date'];
    final off = d['isOffDay'];
    if (date is! String || off is! bool) continue;

    rows.add(
      HolidaysCompanion.insert(
        date: date,
        name: Value(d['name'] as String?),
        isOffDay: off,
      ),
    );
  }
  return rows;
}

/// 从打包资源灌入 `holidays` 表。
///
/// 幂等，可以每次启动都调 —— 总共 300 多行，upsert 一次是毫秒级。
Future<int> loadHolidaysFromAssets(AppDatabase db) async {
  // 若库内已包含最新打包年份数据且条目充足，跳过冷启动期全量 JSON 解析与写库
  final latestYearPrefix = '${kBundledHolidayYears.last}-';
  final hasLatest = await (db.selectOnly(db.holidays)
        ..addColumns([db.holidays.date])
        ..where(db.holidays.date.like('$latestYearPrefix%'))
        ..limit(1))
      .getSingleOrNull() != null;
  if (hasLatest) {
    final cntRow = await db
        .customSelect('SELECT COUNT(*) AS cnt FROM holidays')
        .getSingle();
    if (cntRow.read<int>('cnt') >= 200) return 0;
  }

  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final paths = manifest
      .listAssets()
      .where((p) => p.startsWith(kHolidayAssetDir) && p.endsWith('.json'))
      .toList()
    ..sort();

  if (paths.isEmpty) return 0;

  final rows = <HolidaysCompanion>[];
  for (final path in paths) {
    final raw = await rootBundle.loadString(path);
    rows.addAll(parseHolidayJson(raw));
  }

  if (rows.isEmpty) return 0;

  await db.batch((b) {
    b.insertAllOnConflictUpdate(db.holidays, rows);
  });
  return rows.length;
}

/// 在线同步 API 结果。
class HolidaySyncResult {
  const HolidaySyncResult({
    required this.success,
    required this.insertedCount,
    required this.syncedYears,
    this.errorMessage,
  });

  final bool success;
  final int insertedCount;
  final List<int> syncedYears;
  final String? errorMessage;
}

/// 查询数据库中已包含的节假日年份列表与总条数（SQL 聚合，避免整表拉入内存）。
Future<({List<int> years, int totalCount})> getHolidayDatabaseStats(
  AppDatabase db,
) async {
  final countRow = await db
      .customSelect('SELECT COUNT(*) AS cnt FROM holidays')
      .getSingle();
  final totalCount = countRow.read<int>('cnt');
  if (totalCount == 0) return (years: const <int>[], totalCount: 0);

  final yearRows = await db
      .customSelect(
        'SELECT DISTINCT substr(date, 1, 4) AS y FROM holidays ORDER BY y ASC',
      )
      .get();
  final years = <int>[
    for (final row in yearRows)
      if (int.tryParse(row.read<String?>('y') ?? '') != null)
        int.parse(row.read<String>('y')),
  ];
  return (years: years, totalCount: totalCount);
}

/// 从开源 API 在线拉取并更新法定节假日与调休数据。
///
/// 默认拉取前后各 1 年（如当前 2025，则拉取 2024、2025、2026、2027），
/// 复用单个 [HttpClient] 并通过 `Future.wait` 并发拉取，将最坏耗时缩减至 1/4。
Future<HolidaySyncResult> syncHolidaysFromApi(
  AppDatabase db, {
  List<int>? targetYears,
  String? customCdnPattern,
}) async {
  final nowYear = DateTime.now().year;
  final years = targetYears ?? [nowYear - 1, nowYear, nowYear + 1, nowYear + 2];

  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  final rows = <HolidaysCompanion>[];
  final successfulYears = <int>[];

  try {
    final results = await Future.wait(
      years.map((y) async {
        // 优先尝试 CDN 加速源，若失败则回退至 GitHub 原生 Raw 源
        final cdnUrl = (customCdnPattern ?? kHolidayCdnUrlPattern)
            .replaceAll('{year}', '$y');
        final rawUrl = kHolidayRawUrlPattern.replaceAll('{year}', '$y');

        var content = await _httpGet(client, cdnUrl);
        if (content == null || content.isEmpty) {
          content = await _httpGet(client, rawUrl);
        }

        if (content != null && content.isNotEmpty) {
          try {
            final parsed = parseHolidayJson(content);
            if (parsed.isNotEmpty) {
              return (year: y, parsed: parsed);
            }
          } catch (_) {
            // 容错单个年份 JSON 异常
          }
        }
        return null;
      }),
    );

    for (final res in results) {
      if (res != null) {
        rows.addAll(res.parsed);
        successfulYears.add(res.year);
      }
    }
    successfulYears.sort();
  } finally {
    client.close(force: true);
  }

  if (rows.isEmpty) {
    return HolidaySyncResult(
      success: false,
      insertedCount: 0,
      syncedYears: const [],
      errorMessage: '网络连接超时或未能获取到最新节假日数据',
    );
  }

  await db.batch((b) {
    b.insertAllOnConflictUpdate(db.holidays, rows);
  });

  return HolidaySyncResult(
    success: true,
    insertedCount: rows.length,
    syncedYears: successfulYears,
  );
}

Future<String?> _httpGet(HttpClient client, String url) async {
  try {
    final request =
        await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 8));
    final response = await request.close().timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      await response.drain<void>().timeout(const Duration(seconds: 8));
      return null;
    }
    return await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 8));
  } catch (_) {
    return null;
  }
}
