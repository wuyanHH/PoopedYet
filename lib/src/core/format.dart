/// 轻量日期与时间格式化工具（单一来源）。
///
/// 集中收拢各业务层重复编写的 `padLeft(2, '0')`、`HH:mm` 与 `yyyy-MM-dd` 拼接逻辑，
/// 保证无时区纯日期键与时刻展示口径完全一致。
String pad2(int value) => value.toString().padLeft(2, '0');

/// 将小时与分钟格式化为 `HH:mm`。
String formatHmFromParts(int hour, int minute) => '${pad2(hour)}:${pad2(minute)}';

/// 将 [DateTime] 时刻格式化为 `HH:mm`（本地时区字段，不做 UTC 转换）。
String formatHm(DateTime dateTime) =>
    formatHmFromParts(dateTime.hour, dateTime.minute);

/// 将 [DateTime] 日期部分格式化为 `yyyy-MM-dd`（本地年月日，不做 UTC 转换）。
String formatYmd(DateTime dateTime) =>
    '${dateTime.year.toString().padLeft(4, '0')}-${pad2(dateTime.month)}-${pad2(dateTime.day)}';
