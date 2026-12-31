import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/database.dart';
import '../../data/media/media_store.dart';
import '../../domain/time_entry_calculator.dart';
import '../../providers.dart';
import '../../state/calendar_data.dart';
import '../../state/settings.dart';
import '../../state/time_journal.dart';
import '../../theme/tokens.dart';
import '../../widget/widget_binding.dart';
import '../../widget/widget_deep_link_handler.dart';
import '../../widget/widget_snapshot_service.dart';
import '../time_journal/time_journal_page.dart';
import '../time_journal/widget_studio_page.dart';
import '../widgets/app_notice.dart';
import '../widgets/native_widget_preview.dart';
import '../widgets/pooper_avatar.dart';
import '../widgets/settings_widgets.dart';
import '../widgets/sheet_shell.dart';
import '../widgets/smooth_page_route.dart';

/// 桌面小组件管理页。
///
/// 解决两件事：
///  1. **可见** —— 桌面上到底放了几个组件、每个在显示谁，这里一眼看全；
///  2. **可改** —— 想换人不必「删掉组件再重新添加」，选中即刻生效。
///
/// 真正渲染小组件的是 Android 原生侧，本页只负责读写绑定关系。
class WidgetManagerPage extends ConsumerStatefulWidget {
  const WidgetManagerPage({super.key, this.initialTab = 0});

  /// 初始页签：0 = 打卡小组件，1 = 时光主题组件。
  final int initialTab;

  /// 清空管理页会话级缓存（例如清理孤立原图缓存后调用，避免残留已删文件引用）。
  static void invalidateCache() {
    _WidgetManagerPageState._cachedBindings = null;
    _WidgetManagerPageState._cachedTimeBindings = null;
    _WidgetManagerPageState._cachedMediaFiles = null;
  }

  @override
  ConsumerState<WidgetManagerPage> createState() => _WidgetManagerPageState();
}

class _WidgetManagerPageState extends ConsumerState<WidgetManagerPage>
    with WidgetsBindingObserver {
  static const _service = WidgetBindingService();
  static const _keyIncognito = 'pref_incognito_mode';

  /// 会话级轻量内存缓存：二次进入管理页时 0ms 直接展示上次已放置的组件与原图索引，
  /// 从根源消除首帧区块缺失随后异步插入导致的整页大跳动。
  static List<WidgetBinding>? _cachedBindings;
  static List<Map<String, dynamic>>? _cachedTimeBindings;
  static Map<String, File>? _cachedMediaFiles;

  /// `null` 表示仍在读取中。
  List<WidgetBinding>? _bindings;

  /// 刷新按钮的旋转圈数：每次点击 +1，交给 AnimatedRotation 做插值。
  /// 之前这个按钮点下去毫无动静，用户根本不知道它到底在更新什么。
  double _refreshTurns = 0;
  bool _refreshing = false;
  bool _isIncognito = false;

  /// 打卡预览图刷新令牌：每次手动同步或切换暗号模式后递增，触发原生重绘。
  int _previewRefreshToken = 0;

  /// 正在发起添加请求的小组件类型（用于防连点与按钮状态反馈）。
  String? _pinningType;

  /// 管理页当前页签：0 = 打卡小组件，1 = 时光主题组件。
  int _managerTab = 0;

  /// 桌面上已放置的时光小组件实例绑定列表。
  List<Map<String, dynamic>> _timeBindings = const [];

  /// 本地已缓存的时光小组件原图背景映射（`hash -> File`）。
  Map<String, File> _mediaFiles = const {};

  /// 本地原图索引是否已至少完成一次读取（未就绪前有原图皮肤暂缓发起原生预览请求，防止二次闪烁）。
  bool _mediaReady = false;

  /// 时光小组件绑定列表是否已至少完成一次读取。
  bool _timeBindingsLoaded = false;

  /// 在途的绑定读取 Future，避免重入调用提前穿透拿着旧绑定判断。
  Future<void>? _bindingsInFlight;
  bool _pendingReloadBindings = false;
  /// 防止连续点击「配置小组件」弹出双层抽屉。
  bool _openingPooperPicker = false;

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
    _managerTab = widget.initialTab.clamp(0, 1);
    _bindings = _cachedBindings;
    if (_cachedTimeBindings != null) {
      _timeBindings = _cachedTimeBindings!;
      _timeBindingsLoaded = true;
    }
    if (_cachedMediaFiles != null) {
      _mediaFiles = _cachedMediaFiles!;
      _mediaReady = true;
    }
    WidgetsBinding.instance.addObserver(this);
    _loadIncognito();
    // 进页仅并行读取轻量绑定与原图索引，绝不串行阻塞在全量桌面快照同步上
    unawaited(_loadBindingsAndMedia());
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
    await _loadBindingsAndMedia();
    if (!mounted || !checkingPin || !_awaitingPinResult) return;

    // 打卡组件与时光主题组件统一按「桌面实例 ID 差集」判断是否真正新增
    final nowIds = await _service.listAllWidgetIds();
    if (!mounted) return;
    final hasNewWidget = nowIds.any((id) => !beforeIds.contains(id));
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
    final prev = _isIncognito;
    setState(() => _isIncognito = value);
    try {
      final prefs = ref.read(sharedPrefsProvider);
      await prefs.setBool(_keyIncognito, value);
      final db = ref.read(databaseProvider);
      await WidgetSyncManager.sync(db);
      NativeWidgetPreviewCache.clearPoopPreviews();
      if (mounted) setState(() => _previewRefreshToken++);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isIncognito = prev);
      showAppNotice(
        context,
        tone: AppNoticeTone.error,
        title: '切换隐私模式失败：$e',
      );
    }
  }

  /// 并行读取桌面绑定关系与本地原图索引（轻量只读，不触发全量快照同步，不清预览缓存）。
  ///
  /// 使用在途 Future 串行化：重入调用会等待当前读取及补跑轮次真正完成，
  /// 不会提前返回拿着旧列表做判断；且时光绑定读取失败时保留上一次缓存，不覆盖为空列表。
  Future<void> _loadBindingsAndMedia() {
    final active = _bindingsInFlight;
    if (active != null) {
      _pendingReloadBindings = true;
      return active;
    }
    final future = _runLoadBindingsAndMedia();
    _bindingsInFlight = future;
    return future;
  }

  Future<void> _runLoadBindingsAndMedia() async {
    try {
      do {
        _pendingReloadBindings = false;
        Future<List<WidgetBinding>> readPoopBindings() =>
            _service.listBindings();
        // 返回 null 表示通道异常或解析失败（与「桌面确实 0 个时光组件」区分开）
        Future<List<Map<String, dynamic>>?> readTimeBindings() async {
          try {
            const ch = MethodChannel('com.poopedyet.app/widget');
            final raw =
                await ch.invokeMethod<String>('listTimeWidgetBindings');
            if (raw == null || raw.isEmpty) return const [];
            return (jsonDecode(raw) as List)
                .whereType<Map<String, dynamic>>()
                .toList();
          } catch (e) {
            if (kDebugMode) {
              debugPrint('[WIDGET-MGR] 读取时光小组件绑定失败，保留旧缓存: $e');
            }
            return null;
          }
        }

        Future<Map<String, File>?> readLocalMedia() async {
          try {
            return await MediaStore().listLocalFiles();
          } catch (e) {
            if (kDebugMode) {
              debugPrint('[WIDGET-MGR] 读取本地原图索引失败，保留旧缓存: $e');
            }
            return null;
          }
        }

        final results = await Future.wait<Object?>([
          readPoopBindings(),
          readTimeBindings(),
          readLocalMedia(),
        ]);
        final list = results[0] as List<WidgetBinding>;
        final timeList = results[1] as List<Map<String, dynamic>>?;
        final localMedia = results[2] as Map<String, File>?;

        _cachedBindings = list;
        if (timeList != null) _cachedTimeBindings = timeList;
        if (localMedia != null) _cachedMediaFiles = localMedia;

        if (!mounted) return;
        setState(() {
          _bindings = list;
          if (timeList != null) _timeBindings = timeList;
          if (localMedia != null) _mediaFiles = localMedia;
          _mediaReady = true;
          _timeBindingsLoaded = true;
        });
      } while (_pendingReloadBindings && mounted);
    } catch (e) {
      if (kDebugMode) debugPrint('[WIDGET-MGR] 刷新绑定列表异常: $e');
      if (!mounted) return;
      if (!_mediaReady || !_timeBindingsLoaded) {
        setState(() {
          _mediaReady = true;
          _timeBindingsLoaded = true;
        });
      }
    } finally {
      _bindingsInFlight = null;
      // 若收尾时刻仍被外部标记补跑（例如在 catch 瞬间到达），立即续跑避免丢失
      if (_pendingReloadBindings && mounted) {
        _pendingReloadBindings = false;
        unawaited(_loadBindingsAndMedia());
      }
    }
  }

  /// 手动刷新 —— 做两件事，缺一不可：
  ///
  ///  1. **重新算一遍快照推给桌面**：在 App 里改了成员、补了记录之后，
  ///     桌面上的组件就该跟着变（平时由写操作自动触发，这里是手动兜底）；
  ///  2. **重读桌面上已放置的组件列表**：用户可能在桌面加了或删了组件。
  ///
  /// 早期只做了第 2 件、而且不给任何反馈，所以看起来「点了没反应」。
  bool _pendingReload = false;

  Future<void> _reload({bool silent = false}) async {
    if (_refreshing) {
      // 刷新进行中若收到新请求（如快速连续切换皮肤），收尾后补跑一轮静默刷新防状态陈旧
      _pendingReload = true;
      return;
    }
    setState(() {
      _refreshing = true;
      if (!silent) _refreshTurns += 1;
    });

    try {
      await WidgetSyncManager.sync(ref.read(databaseProvider));
      NativeWidgetPreviewCache.clearPoopPreviews();
      await _loadBindingsAndMedia();
      if (!mounted) return;
      setState(() => _previewRefreshToken++);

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
      if (mounted) {
        setState(() => _refreshing = false);
        if (_pendingReload) {
          _pendingReload = false;
          unawaited(_reload(silent: true));
        }
      } else {
        _pendingReload = false;
      }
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
      unawaited(_loadBindingsAndMedia());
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
    final timeGallery = _TimeWidgetsGallery(
      timeBindings: _timeBindings,
      timeEntries: ref.watch(timeEntriesProvider).value ?? const <TimeEntry>[],
      allPoopers: ref.watch(allPoopersProvider).value ?? const <Pooper>[],
      mediaFiles: _mediaFiles,
      mediaReady: _mediaReady,
      globalShowConfigBtn: ref.watch(
        settingsProvider.select((s) => s.showWidgetConfigButton),
      ),
      onToggleGlobalShowConfigBtn: (v) async {
        final prev = ref.read(settingsProvider).showWidgetConfigButton;
        try {
          ref.read(settingsProvider.notifier).setShowWidgetConfigButton(v);
          await WidgetSyncManager.sync(ref.read(databaseProvider));
          if (mounted) setState(() => _previewRefreshToken++);
        } catch (e) {
          ref.read(settingsProvider.notifier).setShowWidgetConfigButton(prev);
          if (!context.mounted) return;
          showAppNotice(
            context,
            tone: AppNoticeTone.error,
            title: '同步配置按钮开关失败：$e',
          );
        }
      },
      onUpdateTimeBinding: (widgetId, template, entryId, skinId, displayFormat, targetDays, configBtnMode) async {
        try {
          const ch = MethodChannel('com.poopedyet.app/widget');
          final ok = await ch.invokeMethod<bool>('setTimeWidgetConfig', {
            'widgetId': widgetId,
            'template': template,
            'entryId': entryId,
            'skinId': skinId,
            'displayFormat': displayFormat,
            'targetDays': targetDays ?? 0,
            'configBtnMode': configBtnMode,
          });
          if (ok == false) {
            if (context.mounted) {
              showAppNotice(
                context,
                tone: AppNoticeTone.error,
                title: '未能更新桌面小组件配置',
              );
            }
            return false;
          }
          await _loadBindingsAndMedia();
          return true;
        } catch (e) {
          if (context.mounted) {
            showAppNotice(
              context,
              tone: AppNoticeTone.error,
              title: '更新桌面小组件失败：$e',
            );
          }
          return false;
        }
      },
      onPinTemplate: (template) => _requestPin(_timePresetOf(template)),
      onOpenJournal: () => Navigator.of(context).push(
        smoothPageRoute(const TimeJournalPage()),
      ),
    );

    return SettingsScaffold(
      title: '桌面小组件',
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: SettingsSegmented<int>(
                expanded: true,
                options: const [
                  ('打卡小组件', 0),
                  ('时光主题组件', 1),
                ],
                value: _managerTab,
                onChanged: (v) => setState(() => _managerTab = v),
              ),
            ),
          ),
          if (_managerTab == 1) ...[
            SliverToBoxAdapter(child: timeGallery.buildHeader(context)),
            // 4 款时光主题卡片改用 SliverList.builder 按需懒加载，避免 0ms 并发 4 路原生渲染
            SliverList.builder(
              itemCount: _TimeWidgetsGallery.itemCount,
              itemBuilder: (ctx, index) => timeGallery.buildThemeCard(ctx, index),
            ),
          ] else ...[
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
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
                      refreshToken: _previewRefreshToken,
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
            ),
          ],
          // 统一兼容全面屏底部手势小白条安全区
          SliverToBoxAdapter(child: SizedBox(height: 32 + bottomInset)),
        ],
      ),
    );
  }

  String _skinLabel(String skinId) => switch (skinId) {
        'follow_app' => '跟随主题',
        'material_you' => '动态取色',
        'poop_roll' => '卷纸手帐',
        'poop_bristol' => '健康色带',
        'poop_streak' => '连续打卡',
        'poop_sticky' => '便签贴纸',
        _ => '经典',
      };

  Widget _buildBindingRow(BuildContext context, WidgetBinding binding) {
    final t = context.tokens;
    final poopers = ref.watch(activePoopersProvider).value ?? const <Pooper>[];
    final boundPooper = _findPooper(poopers, binding.pooperId);
    final skinText = _skinLabel(binding.skinId);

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
                  ? '跟随默认成员 · ${binding.pooperName} · $skinText'
                  : '显示 ${binding.pooperName} · $skinText',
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
        'quick' => LucideIcons.zap,
        'week_heat' => LucideIcons.flame,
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
      _widgetIdsBeforePin = await _service.listAllWidgetIds();
      if (!mounted) return;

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
    final guide = _PinGuide.of(result, wasSilentlyBlocked: wasSilentlyBlocked);
    final showShortcutPerm = guide.showPermButton;
    final subtitle = guide.subtitle;

    await showPoopSheet<void>(
      context,
      builder: (ctx) => SheetShell(
        title: '手动添加「${preset.title}」',
        subtitle: subtitle,
        scrollable: true,
        bottomBar: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: t.brandFill,
                foregroundColor: Colors.white,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < guide.steps.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _GuideStepRow(
                  step: '${i + 1}',
                  title: guide.steps[i].$1,
                  subtitle: guide.steps[i].$2,
                ),
              ],
              if (guide.tip != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: t.brandSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    guide.tip!,
                    style: TextStyle(
                      fontSize: 12,
                      color: t.ink2,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 弹出成员与外观皮肤选择浮层；选中后立刻写回原生并刷新桌面。
  Future<void> _pickPooper(WidgetBinding binding) async {
    if (_openingPooperPicker) return;
    _openingPooperPicker = true;
    try {
      await _pickPooperInner(binding);
    } finally {
      _openingPooperPicker = false;
    }
  }

  Future<void> _pickPooperInner(WidgetBinding binding) async {
    final poopers = ref.read(activePoopersProvider).value ?? const <Pooper>[];
    final defaultPooper = _defaultPooper(poopers);
    final caps = await _service.getDeviceCaps();
    if (!mounted) return;
    final skinOptions = <(String, String)>[
      ('经典', 'classic'),
      ('跟随主题', 'follow_app'),
      if (caps.supportsMaterialYou) ('动态取色', 'material_you'),
      ('卷纸手帐', 'poop_roll'),
      ('健康色带', 'poop_bristol'),
      ('连续打卡', 'poop_streak'),
      ('便签贴纸', 'poop_sticky'),
    ];
    var selectedSkin = binding.skinId;
    var skinBusy = false;
    if (selectedSkin == 'material_you' && !caps.supportsMaterialYou) {
      selectedSkin = 'follow_app';
    }

    final picked = await showPoopSheet<_PickResult>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SheetShell(
          title: '配置小组件',
          subtitle: binding.typeLabel,
          scrollable: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '外观皮肤',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ctx.tokens.ink3,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final opt in skinOptions)
                      ChoiceChip(
                        label: Text(opt.$1),
                        selected: selectedSkin == opt.$2,
                        showCheckmark: false,
                        selectedColor: ctx.tokens.brandSoft,
                        backgroundColor: ctx.tokens.surface2,
                        side: BorderSide(
                          color: selectedSkin == opt.$2
                              ? ctx.tokens.brand
                              : ctx.tokens.line,
                        ),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: selectedSkin == opt.$2
                              ? ctx.tokens.brandInk
                              : ctx.tokens.ink2,
                        ),
                        onSelected: (sel) async {
                          if (!sel || opt.$2 == selectedSkin || skinBusy) return;
                          final prevSkin = selectedSkin;
                          skinBusy = true;
                          setSheetState(() => selectedSkin = opt.$2);
                          var ok = false;
                          try {
                            ok = await _service.setWidgetSkin(
                              widgetId: binding.widgetId,
                              skinId: opt.$2,
                            );
                          } catch (_) {
                            ok = false;
                          } finally {
                            skinBusy = false;
                          }
                          if (!ok) {
                            if (ctx.mounted) {
                              setSheetState(() => selectedSkin = prevSkin);
                            }
                            if (mounted) {
                              showAppNotice(
                                context,
                                tone: AppNoticeTone.error,
                                title: '切换皮肤失败，已恢复原外观',
                              );
                            }
                            return;
                          }
                          if (mounted) {
                            // 切换皮肤使用静默刷新，不误弹「已重新同步到桌面」Toast
                            unawaited(_reload(silent: true));
                          }
                        },
                      ),
                  ],
                ),
                if (_isIncognito &&
                    (selectedSkin == 'poop_roll' ||
                        selectedSkin == 'poop_bristol')) ...[
                  const SizedBox(height: 8),
                  Text(
                    '已开启职场隐身，建议优先选用「经典 / 跟随主题 / 便签贴纸」以降低辨识度',
                    style: TextStyle(
                      fontSize: 11,
                      color: ctx.tokens.ink3,
                      height: 1.4,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Text(
                  '显示成员',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ctx.tokens.ink3,
                  ),
                ),
                const SizedBox(height: 8),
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
                    selected: !binding.isFollowingDefault &&
                        binding.pooperId == pooper.id,
                    onTap: () => Navigator.of(ctx).pop(_PickResult(pooper.id)),
                  ),
              ],
            ),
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

/// App 内可一键添加的五款打卡小组件。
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
  _WidgetPreset(
    type: 'quick',
    title: '快捷胶囊 · 2×1',
    subtitle: '极简一键开屙与实时计时',
    asset: 'assets/widget_previews/widget_preview_small.webp',
  ),
  _WidgetPreset(
    type: 'week_heat',
    title: '本周热力条 · 4×1',
    subtitle: '7 天打卡强度直达历史页',
    asset: 'assets/widget_previews/widget_preview_medium.webp',
  ),
];

/// 时光主题 8 款固定规格组件的一键添加预设（与原生 `WidgetPinHelper` 一一对应）。
const _kTimePresets = <String, _WidgetPreset>{
  'love': _WidgetPreset(type: 'time_love', title: '时光 · 相恋时长 (4×2)', subtitle: '', asset: ''),
  'love_sq': _WidgetPreset(type: 'time_love_sq', title: '时光 · 相恋时长 (2×2)', subtitle: '', asset: ''),
  'journal': _WidgetPreset(type: 'time_journal', title: '时光 · 手帐倒数 (2×2)', subtitle: '', asset: ''),
  'journal_wide': _WidgetPreset(type: 'time_journal_wide', title: '时光 · 手帐倒数 (4×2)', subtitle: '', asset: ''),
  'milestone': _WidgetPreset(type: 'time_milestone', title: '时光 · 里程碑进度 (4×2)', subtitle: '', asset: ''),
  'milestone_sq': _WidgetPreset(type: 'time_milestone_sq', title: '时光 · 里程碑进度 (2×2)', subtitle: '', asset: ''),
  'ticket': _WidgetPreset(type: 'time_ticket', title: '时光 · 见面票根 (4×2)', subtitle: '', asset: ''),
  'ticket_sq': _WidgetPreset(type: 'time_ticket_sq', title: '时光 · 见面票根 (2×2)', subtitle: '', asset: ''),
};

_WidgetPreset _timePresetOf(String key) =>
    _kTimePresets[key] ?? _kTimePresets['journal']!;

/// 一键添加被系统拦截或不支持时的「按品牌定制」手动添加指引。
///
/// 各家系统策略不同：vivo / iQOO（OriginOS）只放行接入原子组件平台的应用，
/// 与权限无关；小米 / OPPO / 华为 / 荣耀 / 魅族则多半卡在「桌面快捷方式」权限上。
@immutable
class _PinGuide {
  const _PinGuide({
    required this.subtitle,
    required this.steps,
    required this.tip,
    required this.showPermButton,
    required this.isVivo,
  });

  final String subtitle;
  final List<(String, String)> steps;
  final String? tip;
  final bool showPermButton;
  final bool isVivo;

  static _PinGuide of(
    WidgetPinRequestResult r, {
    required bool wasSilentlyBlocked,
  }) {
    final brand = r.brand == 'other' && r.isVivoOriginOs ? 'vivo' : r.brand;
    final isVivo = brand == 'vivo';

    final subtitle = isVivo
        ? 'OriginOS 系统策略仅允许接入原子组件平台的应用一键直添，请在桌面手动拖出（开启权限也无法绕过）'
        : wasSilentlyBlocked
            ? '当前桌面未完成一键添加，请按以下步骤从桌面手动添加'
            : '当前桌面环境不支持应用内一键添加';

    final steps = switch (brand) {
      'vivo' => const [
          ('回到手机桌面', '双指在桌面轻轻向内捏合，或长按桌面空白处'),
          ('打开「原子组件」', '点击底部「原子组件 / 小组件」入口'),
          ('搜索并拖出「屙了么」', '选择对应尺寸拖到桌面即可（放好后可在本页随时换人）'),
        ],
      'xiaomi' => const [
          ('回到手机桌面', '长按桌面空白处，或双指捏合进入编辑模式'),
          ('打开「小工具」', '点击底部「小工具 / 小部件」'),
          ('搜索并拖出「屙了么」', '选择对应尺寸拖到桌面空白位置即可生效'),
        ],
      'huawei' || 'honor' => const [
          ('回到手机桌面', '双指在桌面向内捏合，或长按桌面空白处'),
          ('打开「窗口小工具」', '点击底部「窗口小工具 / 服务卡片」'),
          ('搜索并拖出「屙了么」', '选择对应尺寸添加到桌面即可'),
        ],
      _ => const [
          ('回到手机桌面', '长按桌面空白处，或双指在桌面轻轻向内捏合进入编辑模式'),
          ('打开组件选择器', '点击底部的「小组件 / 小工具 / 卡片 / 窗口小工具」'),
          ('搜索并拖出「屙了么」', '找到「屙了么」并选择对应尺寸拖到桌面空白位置即可生效'),
        ],
    };

    final tip = switch (brand) {
      'xiaomi' =>
        '小米 HyperOS / MIUI：进入「应用详情 → 权限管理 → 桌面快捷方式」设为「允许」，返回后再点一次「添加到桌面」，多数机型即可一键添加。',
      'oppo' =>
        'OPPO / 一加 / realme（ColorOS）：进入「应用详情 → 权限」，把「桌面快捷方式 / 创建桌面快捷方式」设为允许后重试。',
      'huawei' || 'honor' =>
        '华为 / 荣耀：进入「应用详情 → 权限」开启「桌面快捷方式」后重试；若仍无反应，请按上面步骤从「窗口小工具」手动添加。',
      'meizu' => '魅族 Flyme：进入「应用详情 → 权限管理」开启「桌面快捷方式」后重试。',
      _ => null,
    };

    return _PinGuide(
      subtitle: subtitle,
      steps: steps,
      tip: tip,
      showPermButton: tip != null,
      isVivo: isVivo,
    );
  }
}

/// 一张「预览图 + 名称 + 添加到桌面」卡片。
class _WidgetPreviewCard extends StatelessWidget {
  const _WidgetPreviewCard({
    required this.preset,
    required this.onAdd,
    this.busy = false,
    this.refreshToken = 0,
  });

  final _WidgetPreset preset;
  final VoidCallback onAdd;
  final bool busy;
  final int refreshToken;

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
          // Android 真机直接调用原生渲染引擎实时出图；加极淡底衬防止浅色白卡融进列表底色。
          Container(
            width: 104,
            height: 76,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: t.paperDeep,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: t.lineSoft),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: NativePoopWidgetPreview(
                type: preset.type,
                width: 98,
                height: 70,
                fallbackAsset: preset.asset,
                slotKey: 'gallery_poop_${preset.type}',
                scale: 1.5,
                refreshToken: refreshToken,
              ),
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

/// 4 款可自由拖动调整大小的时光主题桌面小组件画廊（实时复用 `TimeCardPreview` 与桌面 1:1 对齐）。
class _TimeWidgetsGallery extends StatelessWidget {
  const _TimeWidgetsGallery({
    required this.timeBindings,
    required this.timeEntries,
    required this.allPoopers,
    required this.mediaFiles,
    required this.mediaReady,
    required this.globalShowConfigBtn,
    required this.onToggleGlobalShowConfigBtn,
    required this.onUpdateTimeBinding,
    required this.onPinTemplate,
    required this.onOpenJournal,
  });

  final List<Map<String, dynamic>> timeBindings;
  final List<TimeEntry> timeEntries;
  final List<Pooper> allPoopers;
  final Map<String, File> mediaFiles;
  final bool mediaReady;
  final bool globalShowConfigBtn;
  final Future<void> Function(bool value) onToggleGlobalShowConfigBtn;
  final Future<bool> Function(
    int widgetId,
    String template,
    String entryId,
    String skinId,
    String displayFormat,
    int? targetDays,
    String configBtnMode,
  ) onUpdateTimeBinding;
  final ValueChanged<String> onPinTemplate;
  final VoidCallback onOpenJournal;

  static int get itemCount => _items.length;

  static const _items = <(String id, String title, String sizeLabel, String desc, String wideKey, String squareKey)>[
    (
      'love',
      '相恋时光卡',
      '默认 4×2 / 2×2 · 支持自由缩放与切换风格',
      '双人头像与日期胶囊，实时展示相恋天数、下个里程碑小卡与阶段进度条',
      'love',
      'love_sq',
    ),
    (
      'journal',
      '手帐倒数卡',
      '默认 4×2 / 2×2 · 支持重要日子/第N天',
      '和纸胶带手帐风，方卡居中竖排、宽卡左右横排，万能适配正数与倒数',
      'journal_wide',
      'journal',
    ),
    (
      'milestone',
      '里程碑进度卡',
      '默认 4×2 / 2×2 · 支持重要日子/第N天',
      '可直接绑定生日、恋爱日等重要日子，支持为单个小组件独立指定 10,000 天等目标',
      'milestone',
      'milestone_sq',
    ),
    (
      'ticket',
      '见面票根卡',
      '默认 4×2 / 2×2 · 仅绑定见面记录',
      '真半圆撕口票根，专属新式蓝票（二维码）/老式红票（圆章+条码）/登机牌（航线与条码）',
      'ticket',
      'ticket_sq',
    ),
  ];

  static String _skinName(String id) => timeSkinLabel(id, short: true);

  TimeEntry _sampleForTemplate(String template) {
    final allowedKinds = allowedKindsForTemplate(template);
    if (template == 'milestone') {
      for (final e in timeEntries) {
        if (e.kind == 'milestone' || (e.kind == 'event' && (e.targetDays ?? 0) > 0)) {
          return e;
        }
      }
    }
    for (final e in timeEntries) {
      if (allowedKinds.contains(e.kind)) return e;
    }
    final now = DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    return switch (template) {
      'love' => TimeEntry(
          id: 'sample_love',
          title: '我们在一起',
          kind: 'event',
          calendarType: 'solar',
          anchorDate: formatIsoDate(addCivilDays(now, -261)),
          lunarIsLeap: false,
          repeatRule: 'none',
          includeStartDay: true,
          displayFormat: 'ymd',
          isPinned: true,
          sortOrder: 0,
          createdAt: now,
          updatedAtMs: nowMs,
          widgetStyleJson: const TimeWidgetStyle(template: 'love', skinId: 'rose').toJsonString(),
        ),
      'milestone' => TimeEntry(
          id: 'sample_ms',
          title: '出生满 10,000 天',
          kind: 'milestone',
          calendarType: 'solar',
          anchorDate: '2001-06-15',
          targetDays: 10000,
          lunarIsLeap: false,
          repeatRule: 'none',
          includeStartDay: true,
          displayFormat: 'days',
          isPinned: false,
          sortOrder: 0,
          createdAt: now,
          updatedAtMs: nowMs,
          widgetStyleJson: const TimeWidgetStyle(template: 'milestone', skinId: 'paper').toJsonString(),
        ),
      'ticket' => TimeEntry(
          id: 'sample_ticket',
          title: '见面重逢',
          kind: 'meeting',
          calendarType: 'solar',
          anchorDate: formatIsoDate(addCivilDays(now, -14)),
          lastMetDate: formatIsoDate(addCivilDays(now, -2)),
          nextMeetDate: formatIsoDate(addCivilDays(now, 3)),
          locationNote: '北京 ⇄ 曲靖',
          lunarIsLeap: false,
          repeatRule: 'none',
          includeStartDay: false,
          displayFormat: 'days',
          isPinned: false,
          sortOrder: 0,
          createdAt: now,
          updatedAtMs: nowMs,
          widgetStyleJson: const TimeWidgetStyle(
            template: 'ticket',
            skinId: 'ticket_modern',
            // 留空让红票 / 蓝票 / 登机牌 / 电影票 / 演唱会 / 地铁卡在画廊各自展示专属 520 语义默认值
            extras: TimeEntryExtras(),
          ).toJsonString(),
        ),
      _ => TimeEntry(
          id: 'sample_journal',
          title: '她的生日',
          kind: 'event',
          calendarType: 'solar',
          anchorDate: formatIsoDate(addCivilDays(now, 31)),
          lunarIsLeap: false,
          repeatRule: 'yearly',
          includeStartDay: true,
          displayFormat: 'days',
          isPinned: false,
          sortOrder: 0,
          createdAt: now,
          updatedAtMs: nowMs,
          widgetStyleJson: const TimeWidgetStyle(template: 'journal', skinId: 'paper').toJsonString(),
        ),
    };
  }

  static IconData _iconForTimeTemplate(String? template) => switch (template) {
        'love' => LucideIcons.heart,
        'journal' => LucideIcons.stickyNote,
        'milestone' => LucideIcons.cake,
        'ticket' => LucideIcons.trainFront,
        _ => LucideIcons.calendarHeart,
      };

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buildHeader(context),
        for (var i = 0; i < _items.length; i++) buildThemeCard(context, i),
      ],
    );
  }

  /// 构建时光主题画廊顶部区域（说明、全局编辑按钮开关、已放置组件列表与分组标题）。
  Widget buildHeader(BuildContext context) {
    final t = context.tokens;

    // 不再在外层套 horizontal: 16 的 Padding，避免与 SettingsCard / SettingsSectionLabel
    // 自带水平边距叠加成 32px 双重缩进；全页卡片统一 16px 左右边界严格齐平。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: t.brandSoft.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: t.brand.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Icon(LucideIcons.sparkles, size: 18, color: t.brandInk),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '4 款主题均提供 4×2 / 2×2 双默认规格，支持桌面自由缩放、随时切换展示风格与 0 压缩双尺寸原图云同步。',
                  style: TextStyle(fontSize: 12, color: t.ink2, height: 1.4),
                ),
              ),
              TextButton(
                onPressed: onOpenJournal,
                child: Text(
                  '去管理',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.brandInk),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SettingsCard(
          children: [
            SettingsRow(
              leading: LucideIcons.ellipsis,
              leadingColor: t.brandInk,
              leadingBackground: t.brandSoft,
              title: '桌面组件默认显示角落编辑按钮',
              subtitle: '关闭后默认隐藏右上角三点按钮，长按小组件仍可编辑；每个组件也可单独覆盖',
              trailing: SettingsSwitch(
                value: globalShowConfigBtn,
                onChanged: (v) => onToggleGlobalShowConfigBtn(v),
              ),
            ),
          ],
        ),
        // 首次冷进页（无缓存）时用平滑 AnimatedSize 展开，避免已放置组件凭空把下方卡片瞬移顶走
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: timeBindings.isEmpty
              ? const SizedBox.shrink()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SettingsSectionLabel('桌面上已放置的时光组件 (${timeBindings.length})'),
                    SettingsCard(
                      children: [
                        for (final b in timeBindings)
                          SettingsRow(
                            leading: _iconForTimeTemplate(b['template'] as String?),
                            title: '${b['templateLabel'] ?? '时光组件'} #${b['widgetId']}',
                            subtitle: () {
                              final entryTitle = (b['entryTitle'] as String? ?? '').trim();
                              final td = (b['targetDays'] as num?)?.toInt() ?? 0;
                              final targetSuffix =
                                  b['template'] == 'milestone' && td > 0 ? ' · 目标 $td 天' : '';
                              return entryTitle.isNotEmpty
                                  ? '绑定：$entryTitle$targetSuffix'
                                  : '跟随默认合法事件$targetSuffix · 点此切换';
                            }(),
                            trailing: const SettingsChevron(),
                            onTap: () => _pickEntryForBinding(context, b),
                          ),
                      ],
                    ),
                  ],
                ),
        ),
        const SettingsSectionLabel('添加到桌面 · 4 款时光主题'),
      ],
    );
  }

  /// 按索引构建单张时光主题预览卡，供 `SliverList.builder` 懒加载调用。
  Widget buildThemeCard(BuildContext context, int index) {
    final t = context.tokens;
    final pooperMap = {for (final p in allPoopers) p.id: p};
    final item = _items[index];
    final sample = _sampleForTemplate(item.$1);
    final defaultSkin = item.$1 == 'love'
        ? 'rose'
        : (item.$1 == 'ticket' ? 'ticket_modern' : 'paper');
    final parsed = TimeWidgetStyle.parse(
      sample.widgetStyleJson,
      defaultTemplate: item.$1,
    );
    // 仅当事件本身就是按当前模板装扮时，才沿用其皮肤与原图背景；
    // 若只是借用用户事件的标题/日期展示其他模板预览，强制切回当前模板清晰默认皮肤，
    // 避免把相恋卡的手绘原图串味套到里程碑/倒数卡上导致文字压人脸看不清。
    final isMatchingTemplate =
        !sample.id.startsWith('sample_') && parsed.template == item.$1;
    final rawPreviewStyle = isMatchingTemplate
        ? parsed
        : parsed.copyWith(
            template: item.$1,
            skinId: defaultSkin,
            clearBgMedia: true,
          );
    final previewStyle = normalizeTimeWidgetStyle(
      kind: sample.kind,
      style: rawPreviewStyle,
      memberCount: decodeMemberIds(sample.memberIdsJson).length,
    );
    final linked = decodeMemberIds(sample.memberIdsJson)
        .map((id) => pooperMap[id])
        .whereType<Pooper>()
        .toList();
    final isWide = item.$1 != 'journal';
    final bgHash = previewStyle.bgMediaHash;
    final bgFile = (bgHash != null && bgHash.isNotEmpty)
        ? mediaFiles[bgHash]
        : null;
    // 拍立得同样支持载入自定义背景图，需等待媒体文件就绪后再发起原生渲染
    final bgReadyForCard = (previewStyle.skinId != 'photo' &&
            previewStyle.skinId != 'journal_polaroid') ||
        bgHash == null ||
        bgHash.isEmpty ||
        mediaReady;

    final card = NativeTimeWidgetPreview(
      slotKey: 'gallery_time_${item.$1}',
      entry: sample,
      style: previewStyle,
      linkedPoopers: linked,
      bgFile: bgFile,
      isWide: isWide,
      // 宽卡严格对齐原生 316:152 比例，消除 ~1px 阴影细缝
      width: isWide ? 304 : 162,
      height: isWide ? 146 : 162,
      showConfigButton: globalShowConfigBtn,
      readyToRender: bgReadyForCard,
    );
    final needsBackdrop =
        previewStyle.skinId == 'glass' || item.$1 == 'ticket';

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.$2, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: t.ink)),
                    const SizedBox(height: 2),
                    Text(item.$3, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: t.brandInk)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: t.paperDeep,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '效果预览',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: t.ink3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    backgroundColor: t.brandSoft,
                    foregroundColor: t.brandInk,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: const Size(0, 32),
                  ),
                  onPressed: () => onPinTemplate(item.$5),
                  child: const Text('添加 4×2 宽卡', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: t.brandInk,
                    side: BorderSide(color: t.brand.withValues(alpha: 0.45)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: const Size(0, 32),
                  ),
                  onPressed: () => onPinTemplate(item.$6),
                  child: const Text('添加 2×2 方卡', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!needsBackdrop)
            Center(child: card)
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: LinearGradient(
                  colors: t.isDark
                      ? const [Color(0xFF1F2B38), Color(0xFF2D2433), Color(0xFF1B2E2B)]
                      : const [Color(0xFFCDE0F0), Color(0xFFEBD9D3), Color(0xFFD2E5DC)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Center(child: card),
            ),
          const SizedBox(height: 10),
          Text(item.$4, style: TextStyle(fontSize: 11.5, color: t.ink3, height: 1.4)),
        ],
      ),
    );
  }

  Future<void> _pickEntryForBinding(
    BuildContext context,
    Map<String, dynamic> binding,
  ) async {
    final widgetId = (binding['widgetId'] as num?)?.toInt();
    if (widgetId == null) return;
    // 支持用户随时切换组件风格（相恋 / 倒数 / 进度 / 票根）
    var slotTemplate = (binding['template'] as String?) ?? 'journal';
    var selectedEntryId = (binding['entryId'] as String?) ?? '';
    var selectedSkin = (binding['skinId'] as String?) ?? '';
    var selectedFormat = (binding['displayFormat'] as String?) ?? '';
    var selectedTargetDays = ((binding['targetDays'] as num?)?.toInt() ?? 0).clamp(0, 365000);
    var selectedConfigBtnMode = (binding['configBtnMode'] as String?) ?? 'follow';
    if (selectedConfigBtnMode != 'show' && selectedConfigBtnMode != 'hide') {
      selectedConfigBtnMode = 'follow';
    }
    final customTargetCtrl = TextEditingController(
      text: selectedTargetDays > 0 ? '$selectedTargetDays' : '',
    );

    const configBtnModeOptions = [
      ('follow', '跟随系统'),
      ('show', '始终显示'),
      ('hide', '隐藏'),
    ];

    const templateOptions = [
      ('love', '相恋'),
      ('journal', '倒数'),
      ('milestone', '进度'),
      ('ticket', '票根'),
    ];
    const formats = [
      ('', '跟随事件'),
      ('days', '纯天数'),
      ('ymd', '年·月·天'),
      ('dh', '天+小时'),
    ];
    const targetPresets = [
      (0, '跟随事件'),
      (520, '520天'),
      (1000, '1000天'),
      (1314, '1314天'),
      (10000, '10000天'),
      (30000, '30000天'),
    ];

    String labelOfTpl(String tpl) => switch (tpl) {
          'love' => '相恋时光卡',
          'milestone' => '里程碑进度卡',
          'ticket' => '见面票根卡',
          _ => '手帐倒数卡',
        };

    // 打开弹窗前一次性预计算哪些条目拥有真实存在的原图，避免 StatefulBuilder 每次重建都做同步 existsSync IO
    final photoReadyEntryIds = <String>{
      for (final e in timeEntries)
        () {
          final hash = TimeWidgetStyle.parse(e.widgetStyleJson).bgMediaHash;
          if (hash == null || hash.isEmpty) return '';
          final f = mediaFiles[hash];
          if (f != null && f.existsSync()) return e.id;
          return '';
        }(),
    }..remove('');
    var savingBinding = false;

    try {
      await showPoopSheet<void>(
        context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setSheetState) {
            final t = ctx.tokens;
            final allowedKinds = allowedKindsForTemplate(slotTemplate);
            final eligibleEntries =
                timeEntries.where((e) => allowedKinds.contains(e.kind)).toList();
            final allowedSkins = ['', ...allowedSkinsForTemplate(slotTemplate)];
            final supportsFormat = supportsDisplayFormatForTemplate(slotTemplate);
            final supportsTargetDays =
                supportsTargetDaysOverrideForTemplate(slotTemplate);

            bool entryHasPhoto(String entryId) =>
                entryId.isNotEmpty && photoReadyEntryIds.contains(entryId);

            if (selectedEntryId.isNotEmpty &&
                !eligibleEntries.any((e) => e.id == selectedEntryId)) {
              selectedEntryId =
                  eligibleEntries.isNotEmpty ? eligibleEntries.first.id : '';
            }
            if (!allowedSkins.contains(selectedSkin)) selectedSkin = '';
            if (selectedSkin == 'photo' && !entryHasPhoto(selectedEntryId)) {
              selectedSkin = '';
            }

            return SheetShell(
              title: '定制${labelOfTpl(slotTemplate)} #$widgetId',
              scrollable: true,
              bottomBar: FilledButton(
                style: FilledButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: t.brandFill,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: savingBinding
                    ? null
                    : () async {
                        if (savingBinding) return;
                        setSheetState(() => savingBinding = true);
                        final safeSkin = (selectedSkin == 'photo' &&
                                !entryHasPhoto(selectedEntryId))
                            ? ''
                            : selectedSkin;
                        final ok = await onUpdateTimeBinding(
                          widgetId,
                          slotTemplate,
                          selectedEntryId,
                          safeSkin,
                          supportsFormat ? selectedFormat : '',
                          supportsTargetDays ? selectedTargetDays : null,
                          selectedConfigBtnMode,
                        );
                        if (!ctx.mounted) return;
                        if (ok) {
                          Navigator.of(ctx).pop();
                        } else {
                          setSheetState(() => savingBinding = false);
                        }
                      },
                child: const Text(
                  '保存并应用到桌面',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('组件风格（随时可切换）', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.ink2)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final opt in templateOptions)
                          ChoiceChip(
                            label: Text(opt.$2),
                            selected: slotTemplate == opt.$1,
                            selectedColor: t.brandSoft,
                            onSelected: (_) => setSheetState(() {
                              slotTemplate = opt.$1;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('氛围皮肤（仅展示当前模板可用主题）', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.ink2)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final sk in allowedSkins)
                          () {
                            final missingPhoto =
                                sk == 'photo' && !entryHasPhoto(selectedEntryId);
                            return ChoiceChip(
                              label: Text(missingPhoto ? '原图(未设)' : _skinName(sk)),
                              selected: selectedSkin == sk,
                              selectedColor: t.brandSoft,
                              onSelected: (_) {
                                if (missingPhoto) {
                                  final target = eligibleEntries
                                      .where((e) => e.id == selectedEntryId)
                                      .firstOrNull;
                                  showPoopConfirmDialog(
                                    ctx,
                                    title: '尚未设置原图背景',
                                    content:
                                        '该日子还未设置原图背景，需先进入装扮台挑选并裁剪 4×2 / 2×2 原图，桌面才会生效。',
                                    confirmLabel: '去设置原图',
                                    confirmEnabled: target != null,
                                  ).then((go) {
                                    if (go != true || target == null) return;
                                    if (!ctx.mounted) return;
                                    Navigator.of(ctx).pop();
                                    if (!context.mounted) return;
                                    Navigator.of(context).push(
                                      smoothPageRoute(
                                        WidgetStudioPage(
                                          entry: target,
                                          autoPickPhoto: true,
                                          sourceWidgetId: widgetId,
                                        ),
                                      ),
                                    );
                                  });
                                  return;
                                }
                                setSheetState(() => selectedSkin = sk);
                              },
                            );
                          }(),
                      ],
                    ),
                    if (supportsFormat) ...[
                      const SizedBox(height: 12),
                      Text('展示格式', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.ink2)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final fm in formats)
                            ChoiceChip(
                              label: Text(fm.$2),
                              selected: selectedFormat == fm.$1,
                              selectedColor: t.brandSoft,
                              onSelected: (_) => setSheetState(() => selectedFormat = fm.$1),
                            ),
                        ],
                      ),
                    ],
                    if (supportsTargetDays) ...[
                      const SizedBox(height: 12),
                      Text('目标天数（小组件独立视角）', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.ink2)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final preset in targetPresets)
                            ChoiceChip(
                              label: Text(preset.$2),
                              selected: selectedTargetDays == preset.$1,
                              selectedColor: t.brandSoft,
                              onSelected: (_) => setSheetState(() {
                                selectedTargetDays = preset.$1;
                                customTargetCtrl.text = preset.$1 > 0 ? '${preset.$1}' : '';
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: customTargetCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        onChanged: (raw) => setSheetState(() {
                          final parsed = int.tryParse(raw.trim());
                          selectedTargetDays = (parsed != null && parsed > 0)
                              ? parsed.clamp(1, 365000)
                              : 0;
                        }),
                        decoration: InputDecoration(
                          hintText: '或输入自定义天数（留空跟随事件）',
                          suffixText: '天',
                          isDense: true,
                          filled: true,
                          fillColor: t.surface,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: t.line),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: t.line),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: t.brandFill, width: 1.4),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      '角落编辑按钮（当前系统默认：${globalShowConfigBtn ? '显示' : '隐藏'}）',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.ink2),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final opt in configBtnModeOptions)
                          ChoiceChip(
                            label: Text(opt.$2),
                            selected: selectedConfigBtnMode == opt.$1,
                            selectedColor: t.brandSoft,
                            onSelected: (_) => setSheetState(() => selectedConfigBtnMode = opt.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('展示事件（仅列出匹配该组件的日子）', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.ink2)),
                    const SizedBox(height: 6),
                    if (eligibleEntries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          slotTemplate == 'ticket'
                              ? '还没有「见面记录」，请先去「时光手帐」添加一个。'
                              : (slotTemplate == 'milestone'
                                  ? '还没有「重要日子」或「第N天目标」，请先去「时光手帐」添加一个。'
                                  : '还没有匹配的日子，请先去「时光手帐」添加一个。'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: t.ink3),
                        ),
                      )
                    else
                      for (final e in eligibleEntries)
                        ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                          title: Text(e.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(
                            slotTemplate == 'milestone'
                                ? '基准 ${e.anchorDate}${(e.targetDays ?? 0) > 0 ? ' · ${e.targetDays}天目标' : ' · 自动里程碑'}'
                                : e.anchorDate,
                          ),
                          trailing: selectedEntryId == e.id
                              ? Icon(LucideIcons.check, color: t.brandInk)
                              : null,
                          onTap: () => setSheetState(() {
                            selectedEntryId = e.id;
                            if (selectedSkin == 'photo' && !entryHasPhoto(e.id)) {
                              selectedSkin = '';
                            }
                          }),
                        ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    } finally {
      customTargetCtrl.dispose();
    }
  }
}
