import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/database.dart';
import '../../providers.dart';
import '../../state/calendar_data.dart';
import '../../state/settings.dart';
import '../../theme/tokens.dart';
import '../../widget/widget_binding.dart';
import '../../widget/widget_deep_link_handler.dart';
import '../../widget/widget_snapshot_service.dart';
import '../widgets/app_notice.dart';
import '../widgets/pooper_avatar.dart';
import '../widgets/settings_widgets.dart';
import '../widgets/sheet_shell.dart';

/// 桌面小组件管理页。
///
/// 解决两件事：
///  1. **可见** —— 桌面上到底放了几个组件、每个在显示谁，这里一眼看全；
///  2. **可改** —— 想换人不必「删掉组件再重新添加」，选中即刻生效。
///
/// 真正渲染小组件的是 Android 原生侧，本页只负责读写绑定关系。
class WidgetManagerPage extends ConsumerStatefulWidget {
  const WidgetManagerPage({super.key});

  @override
  ConsumerState<WidgetManagerPage> createState() => _WidgetManagerPageState();
}

class _WidgetManagerPageState extends ConsumerState<WidgetManagerPage>
    with WidgetsBindingObserver {
  static const _service = WidgetBindingService();
  static const _keyIncognito = 'pref_incognito_mode';

  /// `null` 表示仍在读取中。
  List<WidgetBinding>? _bindings;

  /// 刷新按钮的旋转圈数：每次点击 +1，交给 AnimatedRotation 做插值。
  /// 之前这个按钮点下去毫无动静，用户根本不知道它到底在更新什么。
  double _refreshTurns = 0;
  bool _refreshing = false;
  bool _isIncognito = false;

  /// 正在发起添加请求的小组件类型（用于防连点与按钮状态反馈）。
  String? _pinningType;

  /// 是否处于等待系统桌面添加确认回调的状态。
  bool _awaitingPinResult = false;

  /// 发起添加请求期间是否真正离开过前台（用于区分「弹出系统确认框」与「ROM 静默吞掉请求」）。
  bool _didLeaveForegroundDuringPin = false;

  /// 发起添加请求前桌面上已有的小组件 ID 集合，回到前台时用于精确核对是否新增成功。
  Set<int> _widgetIdsBeforePin = const {};

  /// 当前等待系统确认的小组件预设与请求结果（用于返回后未落地时给出精准引导）。
  _WidgetPreset? _pendingPinPreset;
  WidgetPinRequestResult? _pendingPinResult;

  /// 静默拦截检测定时器：若 1200ms 内既无回调也无失焦事件，则判定为桌面静默拦截。
  Timer? _pinInterceptTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadIncognito();
    // 进页首次拉取保持静默，避免一打开管理页就莫名弹出「已重新同步到桌面」
    _reload(silent: true);
  }

  @override
  void dispose() {
    _pinInterceptTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _clearPinTracking() {
    _pinInterceptTimer?.cancel();
    _pinInterceptTimer = null;
    _awaitingPinResult = false;
    _didLeaveForegroundDuringPin = false;
    _widgetIdsBeforePin = const {};
    _pendingPinPreset = null;
    _pendingPinResult = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (_awaitingPinResult &&
        (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused)) {
      // 真正拉起了系统确认弹窗或切到桌面，取消「静默拦截」检测
      _didLeaveForegroundDuringPin = true;
      _pinInterceptTimer?.cancel();
      _pinInterceptTimer = null;
      return;
    }
    if (state == AppLifecycleState.resumed) {
      unawaited(_handleResumed());
    }
  }

  Future<void> _handleResumed() async {
    final checkingPin = _awaitingPinResult;
    final beforeIds = _widgetIdsBeforePin;
    final pendingPreset = _pendingPinPreset;
    final pendingResult = _pendingPinResult;
    await _reload(silent: true);
    if (!mounted || !checkingPin || !_awaitingPinResult) return;

    final currentBindings = _bindings ?? const <WidgetBinding>[];
    final hasNewWidget =
        currentBindings.any((b) => !beforeIds.contains(b.widgetId));
    _clearPinTracking();

    if (hasNewWidget) {
      showAppNotice(
        context,
        tone: AppNoticeTone.success,
        title: '小组件已添加到桌面',
        subtitle: '可在下方列表中随时切换绑定成员',
        duration: const Duration(seconds: 3),
      );
    } else if (pendingPreset != null && pendingResult != null) {
      // 从系统确认框切回后桌面实际未新增组件（如 vivo OriginOS 未上架原子组件平台或系统拒绝落地）
      await _showManualPinGuideSheet(
        pendingPreset,
        pendingResult,
        wasSilentlyBlocked: true,
      );
    }
  }

  Future<void> _loadIncognito() async {
    final prefs = ref.read(sharedPrefsProvider);
    if (mounted) {
      setState(() {
        _isIncognito = prefs.getBool(_keyIncognito) ?? false;
      });
    }
  }

  Future<void> _toggleIncognito(bool value) async {
    setState(() => _isIncognito = value);
    final prefs = ref.read(sharedPrefsProvider);
    await prefs.setBool(_keyIncognito, value);
    final db = ref.read(databaseProvider);
    await WidgetSyncManager.sync(db);
  }

  /// 手动刷新 —— 做两件事，缺一不可：
  ///
  ///  1. **重新算一遍快照推给桌面**：在 App 里改了成员、补了记录之后，
  ///     桌面上的组件就该跟着变（平时由写操作自动触发，这里是手动兜底）；
  ///  2. **重读桌面上已放置的组件列表**：用户可能在桌面加了或删了组件。
  ///
  /// 早期只做了第 2 件、而且不给任何反馈，所以看起来「点了没反应」。
  Future<void> _reload({bool silent = false}) async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      if (!silent) _refreshTurns += 1;
    });

    try {
      await WidgetSyncManager.sync(ref.read(databaseProvider));
      final list = await _service.listBindings();
      if (!mounted) return;
      setState(() => _bindings = list);

      if (!silent) {
        showAppNotice(
          context,
          tone: AppNoticeTone.success,
          title: '已重新同步到桌面',
          duration: const Duration(milliseconds: 1600),
        );
      }
    } catch (e) {
      if (!mounted) return;
      if (!silent) {
        showAppNotice(
          context,
          tone: AppNoticeTone.error,
          title: '同步失败：$e',
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  /// 活跃成员里挑出「默认成员」：优先 `isDefault`，没有就取第一位。
  Pooper? _defaultPooper(List<Pooper> poopers) {
    if (poopers.isEmpty) return null;
    for (final p in poopers) {
      if (p.isDefault) return p;
    }
    return poopers.first;
  }

  Pooper? _findPooper(List<Pooper> poopers, String? id) {
    if (id == null) return null;
    for (final p in poopers) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    // 监听原生 WidgetPinReceiver 回传的系统真实添加成功信号
    ref.listen<int>(widgetPinnedSignalProvider, (prev, next) {
      if (prev == next || !mounted) return;
      _clearPinTracking();
      unawaited(_reload(silent: true));
      showAppNotice(
        context,
        tone: AppNoticeTone.success,
        title: '小组件已添加到桌面',
        subtitle: '可在下方列表中随时切换绑定成员',
        duration: const Duration(seconds: 3),
      );
    });

    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final bindings = _bindings;

    final t = context.tokens;

    return SettingsScaffold(
      title: '桌面小组件',
      child: ListView(
        padding: EdgeInsets.fromLTRB(0, 0, 0, 32 + bottomInset),
        children: [
          _IntroCard(
            onRefresh: _reload,
            refreshing: _refreshing,
            turns: _refreshTurns,
          ),

          // ---------------- 防社死暗号设置 ----------------
          const SettingsSectionLabel('暗号设置'),
          SettingsCard(
            children: [
              SettingsRow(
                leading: LucideIcons.shieldCheck,
                leadingColor: t.brandInk,
                leadingBackground: t.brandSoft,
                title: '暗号模式（防社死）',
                subtitle: '小组件标题和打卡动作替换为健康生活暗号，杜绝窥屏尴尬',
                trailing: SettingsSwitch(
                  value: _isIncognito,
                  onChanged: _toggleIncognito,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: t.paperDeep,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: t.lineSoft),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '常规展示效果',
                              style: TextStyle(fontSize: 10.5, color: t.ink3),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '屙了么 · 今日已屙 2 次',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: _isIncognito ? t.ink3 : t.brandInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(width: 1, height: 28, color: t.lineSoft),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '暗号保护效果',
                              style: TextStyle(fontSize: 10.5, color: t.ink3),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '日常轻体 · 放空减负 2 次',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: _isIncognito ? t.brandInk : t.ink3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          // 三款组件的真实预览图 —— 让用户在 App 里就能比较「哪个更适合我」，
          // 而不是先拖到桌面再删掉重来。
          const SettingsSectionLabel('添加到桌面'),
          for (final preset in _kWidgetPresets)
            _WidgetPreviewCard(
              preset: preset,
              busy: _pinningType == preset.type,
              onAdd: () => _requestPin(preset),
            ),

          const SettingsSectionLabel('桌面上的小组件'),
          if (bindings == null)
            const SettingsCard(
              children: [
                SettingsRow(title: '正在读取…', subtitle: '查询桌面上已放置的小组件'),
              ],
            )
          else if (bindings.isEmpty)
            const SettingsCard(
              children: [
                SettingsRow(
                  leading: LucideIcons.layoutGrid,
                  title: '还没有把小组件放到桌面',
                  subtitle: '长按桌面空白处 → 小组件 → 找到「屙了么」，'
                      '选一个尺寸拖出来。添加时会弹出选择屙屎人的浮层，选谁就显示谁。',
                ),
              ],
            )
          else
            SettingsCard(
              children: [
                for (final binding in bindings) _buildBindingRow(context, binding),
              ],
            ),

          const SettingsSectionLabel('说明'),
          SettingsCard(
            children: [
              SettingsRow(
                leading: LucideIcons.mousePointerClick,
                title: '在桌面上就能换人',
                subtitle: '点击小组件上的头像区域，会直接弹出选择浮层，不用打开 App。',
              ),
              SettingsRow(
                leading: LucideIcons.smartphone,
                title: '每个组件各自独立',
                subtitle: '同一个尺寸放多个，可以一个看你、一个看家人，互不影响。',
              ),
              SettingsRow(
                leading: LucideIcons.refreshCw,
                title: '改完立即生效',
                subtitle: '选择后桌面上对应的小组件会马上重画，不需要重启或重新添加。',
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildBindingRow(BuildContext context, WidgetBinding binding) {
    final t = context.tokens;
    final poopers = ref.watch(activePoopersProvider).value ?? const <Pooper>[];
    final boundPooper = _findPooper(poopers, binding.pooperId);

    return SettingsRow(
      leading: _iconForType(binding.type),
      title: binding.typeLabel,
      subtitleWidget: Row(
        children: [
          if (boundPooper != null) ...[
            PooperAvatar(pooper: boundPooper, size: 20, radius: 7, iconSize: 11),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              binding.isFollowingDefault
                  ? '跟随默认成员 · ${binding.pooperName}'
                  : '显示 ${binding.pooperName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: t.ink3, height: 1.35),
            ),
          ),
        ],
      ),
      trailing: const SettingsChevron(),
      onTap: () => _pickPooper(binding),
    );
  }

  IconData _iconForType(String type) => switch (type) {
        'small' => LucideIcons.square,
        'medium' => LucideIcons.rectangleHorizontal,
        _ => LucideIcons.layoutGrid,
      };

  /// 请求把某款小组件钉到桌面。
  Future<void> _requestPin(_WidgetPreset preset) async {
    if (_pinningType != null) return;
    unawaited(HapticFeedback.lightImpact());
    setState(() => _pinningType = preset.type);
    _clearPinTracking();

    try {
      // 请求前先同步最新快照并记录当前桌面组件 ID，便于回前台精确核对是否真正新增
      await WidgetSyncManager.sync(ref.read(databaseProvider));
      final beforeList = await _service.listBindings();
      if (!mounted) return;
      _widgetIdsBeforePin = {for (final b in beforeList) b.widgetId};

      final result = await _service.requestPin(preset.type);
      if (!mounted) return;

      if (!result.supported || !result.requested) {
        await _showManualPinGuideSheet(
          preset,
          result,
          wasSilentlyBlocked: false,
        );
        return;
      }

      // 部分国产 ROM（vivo OriginOS / 小米 HyperOS 等）会返回 true 但静默拦截弹窗。
      // 若 1200ms 内既没有收到系统成功回调，也没有任何失焦事件，则判定为被桌面拦截并弹出精准引导。
      _awaitingPinResult = true;
      _didLeaveForegroundDuringPin = false;
      _pendingPinPreset = preset;
      _pendingPinResult = result;
      _pinInterceptTimer = Timer(const Duration(milliseconds: 1200), () {
        if (!mounted || !_awaitingPinResult || _didLeaveForegroundDuringPin) {
          return;
        }
        _clearPinTracking();
        unawaited(
          _showManualPinGuideSheet(
            preset,
            result,
            wasSilentlyBlocked: true,
          ),
        );
      });
    } finally {
      if (mounted) {
        setState(() => _pinningType = null);
      }
    }
  }

  /// 当系统桌面不支持一键添加或拒绝落地时，展示清晰的 3 步手动添加指引与「回到桌面去添加」按钮。
  Future<void> _showManualPinGuideSheet(
    _WidgetPreset preset,
    WidgetPinRequestResult result, {
    required bool wasSilentlyBlocked,
  }) async {
    final t = context.tokens;
    final isVivo = result.isVivoOriginOs;
    final showShortcutPerm = !isVivo && result.mayNeedShortcutPermission;

    final subtitle = isVivo
        ? 'OriginOS 系统策略仅允许原子组件库认证应用一键直添，请在桌面手动拖出（开启快捷方式权限也无法绕过）'
        : wasSilentlyBlocked
            ? '当前桌面未完成一键添加，请按以下步骤从桌面手动添加'
            : '当前桌面环境不支持应用内一键添加';

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => SheetShell(
        title: '手动添加「${preset.title}」',
        subtitle: subtitle,
        scrollable: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _GuideStepRow(
                step: '1',
                title: '回到手机桌面',
                subtitle: isVivo
                    ? '双指在桌面轻轻向内捏合，或长按桌面空白处'
                    : '长按桌面空白处，或双指在桌面轻轻向内捏合进入编辑模式',
              ),
              const SizedBox(height: 10),
              _GuideStepRow(
                step: '2',
                title: isVivo ? '打开「原子组件」' : '打开组件选择器',
                subtitle: isVivo
                    ? '点击底部原子组件 / 小组件入口'
                    : '点击底部的「小组件 / 原子组件 / 卡片 / 窗口小工具」',
              ),
              const SizedBox(height: 10),
              _GuideStepRow(
                step: '3',
                title: '搜索并拖出「屙了么」',
                subtitle: isVivo
                    ? '选择对应尺寸拖到桌面即可（放好后可在本页随时换人）'
                    : '找到「屙了么」并选择对应尺寸拖到桌面空白位置即可生效',
              ),
              if (showShortcutPerm) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: t.brandSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '提示：部分国产系统（如小米 HyperOS / OPPO ColorOS / 华为）默认限制应用内创建桌面组件，可尝试开启「桌面快捷方式」权限后再试。',
                    style: TextStyle(
                      fontSize: 12,
                      color: t.ink2,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: t.brandFill,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  unawaited(_service.goToHomeScreen());
                },
                icon: const Icon(LucideIcons.home, size: 16),
                label: const Text(
                  '立即回到桌面去添加',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              if (showShortcutPerm) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: t.ink,
                    side: BorderSide(color: t.lineSoft),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    unawaited(_service.openAppDetailsSettings());
                  },
                  icon: const Icon(LucideIcons.settings, size: 15),
                  label: const Text(
                    '前往系统权限设置',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: t.ink,
                  side: BorderSide(color: t.lineSoft),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text(
                  '知道了',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 弹出成员选择浮层；选中后立刻写回原生并刷新桌面。
  Future<void> _pickPooper(WidgetBinding binding) async {
    final poopers = ref.read(activePoopersProvider).value ?? const <Pooper>[];
    final defaultPooper = _defaultPooper(poopers);

    final picked = await showModalBottomSheet<_PickResult>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => SheetShell(
        title: '谁的小组件',
        subtitle: binding.typeLabel,
        scrollable: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PickTile(
                title: '跟随默认成员',
                subtitle: defaultPooper == null
                    ? '跟随 App 里设置的默认屙屎人'
                    : '当前默认「${defaultPooper.name}」，改默认人选它会一起变',
                pooper: null,
                selected: binding.isFollowingDefault,
                onTap: () => Navigator.of(ctx).pop(const _PickResult(null)),
              ),
              const SizedBox(height: 4),
              for (final pooper in poopers)
                _PickTile(
                  title: pooper.name,
                  subtitle: (pooper.remark?.trim().isNotEmpty ?? false)
                      ? pooper.remark!.trim()
                      : '点选后这个小组件只显示 TA 的数据',
                  pooper: pooper,
                  selected: !binding.isFollowingDefault && binding.pooperId == pooper.id,
                  onTap: () => Navigator.of(ctx).pop(_PickResult(pooper.id)),
                ),
            ],
          ),
        ),
      ),
    );

    if (picked == null || !mounted) return;

    final ok = await _service.setBinding(
      widgetId: binding.widgetId,
      pooperId: picked.pooperId,
    );
    if (!mounted) return;

    await _reload();
    if (!mounted) return;

    showAppNotice(
      context,
      tone: ok ? AppNoticeTone.success : AppNoticeTone.error,
      title: ok
          ? '已更新：${binding.typeLabel} 现在显示「${picked.displayName(poopers)}」'
          : '更新失败，请重试',
    );
  }
}

/// 弹层返回值：`pooperId == null` 表示「跟随默认成员」。
///
/// 用一个包装类而不是裸 `String?`，是为了把「用户取消」和
/// 「用户明确选了跟随默认」区分开 —— 后者必须真的写回一次 null。
@immutable
class _PickResult {
  const _PickResult(this.pooperId);

  final String? pooperId;

  String displayName(List<Pooper> poopers) {
    if (pooperId == null) return '跟随默认成员';
    for (final p in poopers) {
      if (p.id == pooperId) return p.name;
    }
    return '已选成员';
  }
}

class _PickTile extends StatelessWidget {
  const _PickTile({
    required this.title,
    required this.subtitle,
    required this.pooper,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Pooper? pooper;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? t.brandSoft : t.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? t.brandInk : t.lineSoft,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                if (pooper != null)
                  PooperAvatar(pooper: pooper!, size: 40, radius: 13, iconSize: 20)
                else
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: t.paperDeep,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    alignment: Alignment.center,
                    child: Icon(LucideIcons.userRound, size: 20, color: t.ink3),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: selected ? t.brandInk : t.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        style: TextStyle(fontSize: 11.5, color: t.ink3, height: 1.3),
                      ),
                    ],
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 8),
                  Icon(LucideIcons.check, size: 20, color: t.brandInk),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// App 内可一键添加的三款小组件。
@immutable
class _WidgetPreset {
  const _WidgetPreset({
    required this.type,
    required this.title,
    required this.subtitle,
    required this.asset,
  });

  /// 与原生 `requestPinWidget` 约定的类型标识。
  final String type;

  final String title;
  final String subtitle;

  /// 预览图。由 `.design/build-widget-previews.py` 生成，
  /// 与原生 `previewImage` 用的是同一张位图，不会出现「预览与实际不符」。
  final String asset;
}

const _kWidgetPresets = <_WidgetPreset>[
  _WidgetPreset(
    type: 'small',
    title: '成员打卡 · 2×2',
    subtitle: '头像 + 今日次数 + 一键开屙',
    asset: 'assets/widget_previews/widget_preview_small.webp',
  ),
  _WidgetPreset(
    type: 'medium',
    title: '行动周历 · 4×2',
    subtitle: '距上次多久 + 7 天打卡周历',
    asset: 'assets/widget_previews/widget_preview_medium.webp',
  ),
  _WidgetPreset(
    type: 'large',
    title: '家庭看板 · 4×4',
    subtitle: '全员今日状态 + 最新便签',
    asset: 'assets/widget_previews/widget_preview_large.webp',
  ),
];

/// 一张「预览图 + 名称 + 添加到桌面」卡片。
class _WidgetPreviewCard extends StatelessWidget {
  const _WidgetPreviewCard({
    required this.preset,
    required this.onAdd,
    this.busy = false,
  });

  final _WidgetPreset preset;
  final VoidCallback onAdd;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(PoopRadii.card),
        border: Border.all(color: t.lineSoft),
      ),
      child: Row(
        children: [
          // 预览图本身画成直角、不透明（启动器会自己裁圆角，透明区在那边
          // 会被渲染成黑色）。App 内这里自己裁一下，保持圆角观感。
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 104,
              height: 76,
              child: Image.asset(preset.asset, fit: BoxFit.contain),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  preset.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  preset.subtitle,
                  style: TextStyle(fontSize: 11.5, color: t.ink3, height: 1.35),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: busy ? t.brandFill.withValues(alpha: 0.65) : t.brandFill,
            borderRadius: BorderRadius.circular(99),
            child: InkWell(
              onTap: busy ? null : onAdd,
              borderRadius: BorderRadius.circular(99),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                child: Text(
                  busy ? '请求中…' : '添加',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 手动添加小组件的步骤指引行。
class _GuideStepRow extends StatelessWidget {
  const _GuideStepRow({
    required this.step,
    required this.title,
    required this.subtitle,
  });

  final String step;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          margin: const EdgeInsets.only(top: 1),
          decoration: BoxDecoration(
            color: t.brandSoft,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            step,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: t.brandInk,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: t.ink3,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 顶部说明卡：讲清「能做什么」并提供一个手动同步入口。
class _IntroCard extends StatelessWidget {
  const _IntroCard({
    required this.onRefresh,
    required this.refreshing,
    required this.turns,
  });

  final VoidCallback onRefresh;

  /// 同步进行中：按钮置灰并禁用，避免连点。
  final bool refreshing;

  /// 已旋转的圈数，用来驱动 AnimatedRotation。
  final double turns;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
      decoration: BoxDecoration(
        color: t.brandSoft,
        borderRadius: BorderRadius.circular(PoopRadii.card),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(LucideIcons.info, size: 16, color: t.brandInk),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '每个小组件都能独立绑定一位屙屎人：放一个看自己，再放一个看家人。'
              '绑定后，该组件上的今日次数、上次时间、周历打卡都只统计这一位。'
              '右侧按钮可把最新数据重新同步到桌面。',
              style: TextStyle(fontSize: 12, color: t.ink2, height: 1.5),
            ),
          ),
          IconButton(
            tooltip: '把最新数据重新同步到桌面',
            onPressed: refreshing ? null : onRefresh,
            icon: AnimatedRotation(
              turns: turns,
              duration: const Duration(milliseconds: 620),
              curve: Curves.easeInOutCubic,
              child: Icon(
                LucideIcons.refreshCw,
                size: 16,
                color: refreshing ? t.ink3 : t.brandInk,
              ),
            ),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}
