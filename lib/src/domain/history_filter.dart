import '../calendar/calendar_math.dart';

/// 明细页记录状态过滤枚举：便于快速筛出「已完成 / 进行中 / 未记结束」记录以排查异常数据。
enum HistoryRecordStatus {
  /// 不限状态（默认）。
  all('全部'),

  /// 已有结束时间且非未记结束。
  done('已完成'),

  /// 尚未结束且未标记未记结束（含正在进行与超时未结束，便于排查漏传或忘点结束的记录）。
  ongoing('进行中'),

  /// 已标记为「未记结束」（时长不详）。
  endUnknown('未记结束');

  const HistoryRecordStatus(this.label);

  final String label;
}

/// 历史检索的筛选条件（视觉稿 ⑦）。
///
/// 做成不可变值对象，是为了让它能直接被 Riverpod 的 `family` 当 key ——
/// 所以必须实现 `==` / `hashCode`。否则每次重建都会当成"新条件"重新查库。
class HistoryFilter {
  const HistoryFilter({
    this.pooperIds = const {},
    this.keyword = '',
    this.from,
    this.to,
    this.status = HistoryRecordStatus.all,
  });

  /// 选中的屙屎人。**空集合 = 不限**（不是"谁都不选"）。
  ///
  /// 这个约定很重要：新建的筛选器默认就该是"全部"，
  /// 如果空集合表示"一个都不选"，用户一进来会看到空列表。
  final Set<String> pooperIds;

  /// 关键词。空白字符串 = 不限。
  final String keyword;

  /// 起始日期（含当天）。null = 不限。
  final DateTime? from;

  /// 结束日期（**含当天**）。null = 不限。
  ///
  /// 查询时会转成"次日零点"并用 `<` 比较 —— 用户选"到 10 月 12 日"
  /// 显然包含那天 23:00 的记录。
  final DateTime? to;

  /// 记录状态过滤（默认全部）。
  final HistoryRecordStatus status;

  bool get isEmpty =>
      pooperIds.isEmpty &&
      keyword.trim().isEmpty &&
      from == null &&
      to == null &&
      status == HistoryRecordStatus.all;

  /// 实际上会参与筛选的条件数（用来在入口上显示"已筛选 N 项"）。
  int get activeCount {
    var n = 0;
    if (pooperIds.isNotEmpty) n++;
    if (keyword.trim().isNotEmpty) n++;
    if (from != null || to != null) n++;
    if (status != HistoryRecordStatus.all) n++;
    return n;
  }

  HistoryFilter copyWith({
    Set<String>? pooperIds,
    String? keyword,
    DateTime? from,
    DateTime? to,
    HistoryRecordStatus? status,
    bool clearFrom = false,
    bool clearTo = false,
  }) {
    return HistoryFilter(
      pooperIds: pooperIds ?? this.pooperIds,
      keyword: keyword ?? this.keyword,
      from: clearFrom ? null : (from ?? this.from),
      to: clearTo ? null : (to ?? this.to),
      status: status ?? this.status,
    );
  }

  /// 切换某个屙屎人的选中状态。
  void togglePooper(String id, void Function(HistoryFilter) emit) =>
      emit(copyWith(pooperIds: _toggled(pooperIds, id)));

  static Set<String> _toggled(Set<String> set, String id) {
    final next = {...set};
    if (!next.remove(id)) next.add(id);
    return next;
  }

  /// 把两个日期归一化：**保证 from <= to**。
  ///
  /// 用户在筛选页上可能先点结束日期再点起始日期，得到反过来的区间。
  /// 与其报错，不如直接交换 —— 他要的显然是那个区间。
  HistoryFilter normalized() {
    if (from == null || to == null) return this;
    final f = startOfDay(from!);
    final t = startOfDay(to!);
    if (f.isAfter(t)) {
      return HistoryFilter(
        pooperIds: pooperIds,
        keyword: keyword,
        from: t,
        to: f,
        status: status,
      );
    }
    return HistoryFilter(
      pooperIds: pooperIds,
      keyword: keyword,
      from: f,
      to: t,
      status: status,
    );
  }

  /// 给查询用的起始时刻（本地零点）。
  DateTime? get fromInstant => from == null ? null : startOfDay(from!);

  /// 给查询用的结束时刻，**次日零点**（左闭右开）。
  DateTime? get toExclusiveInstant =>
      to == null ? null : addDays(startOfDay(to!), 1);

  @override
  bool operator ==(Object other) =>
      other is HistoryFilter &&
      _sameSet(pooperIds, other.pooperIds) &&
      keyword.trim() == other.keyword.trim() &&
      _sameDay(from, other.from) &&
      _sameDay(to, other.to) &&
      status == other.status;

  @override
  int get hashCode => Object.hash(
        Object.hashAllUnordered(pooperIds),
        keyword.trim(),
        from == null ? null : dayKey(from!),
        to == null ? null : dayKey(to!),
        status,
      );

  static bool _sameSet(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  static bool _sameDay(DateTime? a, DateTime? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    return isSameDay(a, b);
  }

  @override
  String toString() =>
      'HistoryFilter(poopers=${pooperIds.length}, '
      'kw="${keyword.trim()}", '
      'status=${status.name}, '
      'from=${from == null ? '-' : dayKey(from!)}, '
      'to=${to == null ? '-' : dayKey(to!)})';
}
