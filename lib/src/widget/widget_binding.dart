import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 一键添加桌面小组件（`requestPinAppWidget`）的结构化结果。
@immutable
class WidgetPinRequestResult {
  const WidgetPinRequestResult({
    required this.supported,
    required this.requested,
    this.manufacturer = '',
    this.launcherPackage = '',
    this.brand = 'other',
    this.isVivoOriginOs = false,
    this.mayNeedShortcutPermission = false,
  });

  factory WidgetPinRequestResult.fromRaw(Object? raw) {
    if (raw is bool) {
      return WidgetPinRequestResult(supported: raw, requested: raw);
    }
    if (raw is Map) {
      return WidgetPinRequestResult(
        supported: raw['supported'] as bool? ?? false,
        requested: raw['requested'] as bool? ?? false,
        manufacturer: raw['manufacturer'] as String? ?? '',
        launcherPackage: raw['launcherPackage'] as String? ?? '',
        brand: raw['brand'] as String? ??
            ((raw['isVivoOriginOs'] as bool? ?? false) ? 'vivo' : 'other'),
        isVivoOriginOs: raw['isVivoOriginOs'] as bool? ?? false,
        mayNeedShortcutPermission:
            raw['mayNeedShortcutPermission'] as bool? ?? false,
      );
    }
    return const WidgetPinRequestResult(supported: false, requested: false);
  }

  /// 系统版本及当前桌面是否声明支持 `requestPinAppWidget`。
  final bool supported;

  /// 是否已成功向系统桌面发起添加请求（注意：部分国产 ROM 会返回 true 但静默拦截弹窗）。
  final bool requested;

  /// 设备厂商名（如 vivo / Xiaomi / OPPO）。
  final String manufacturer;

  /// 当前默认桌面包名。
  final String launcherPackage;

  /// 归一化品牌：vivo / xiaomi / oppo / huawei / honor / meizu / samsung / other。
  /// 原生侧同时参考厂商名、品牌名与桌面包名识别（iQOO、Redmi、一加、realme 等归入母品牌）。
  final String brand;

  /// 是否为 vivo / iQOO（OriginOS），其系统策略仅允许原子组件库认证应用直添，与快捷方式权限无关。
  final bool isVivoOriginOs;

  /// 是否属于常见限制「桌面快捷方式」权限的国产 ROM（不含 vivo）。
  final bool mayNeedShortcutPermission;
}

/// 桌面上一个已放置的小组件实例的成员绑定。
///
/// 每个实例各自绑定一位屙屎人：同一个「2×2 撕历」放两个，
/// 一个看我、一个看咪咪，互不干扰。
/// 设备原生能力快照，用于隐藏当前系统版本不支持的皮肤（例如 Android 12 以下隐藏动态取色）。
@immutable
class WidgetDeviceCaps {
  const WidgetDeviceCaps({
    required this.sdkInt,
    required this.supportsMaterialYou,
  });

  final int sdkInt;
  final bool supportsMaterialYou;

  static const fallback = WidgetDeviceCaps(
    sdkInt: 0,
    supportsMaterialYou: false,
  );
}

@immutable
class WidgetBinding {
  const WidgetBinding({
    required this.widgetId,
    required this.type,
    required this.typeLabel,
    this.pooperId,
    required this.pooperName,
    required this.isFollowingDefault,
    this.skinId = 'classic',
  });

  factory WidgetBinding.fromJson(Map<String, dynamic> json) {
    final rawPooperId = json['pooperId'];
    return WidgetBinding(
      widgetId: (json['widgetId'] as num?)?.toInt() ?? 0,
      type: json['type'] as String? ?? 'small',
      typeLabel: json['typeLabel'] as String? ?? '桌面小组件',
      pooperId: rawPooperId is String && rawPooperId.isNotEmpty
          ? rawPooperId
          : null,
      pooperName: json['pooperName'] as String? ?? '我',
      isFollowingDefault: json['isFollowingDefault'] as bool? ?? true,
      skinId: (json['skinId'] as String?)?.isNotEmpty == true
          ? json['skinId'] as String
          : 'classic',
    );
  }

  /// Android 分配给这个小组件实例的 ID。
  final int widgetId;

  /// `small` / `medium` / `large`。
  final String type;

  /// 尺寸的中文说明，如「撕历打卡 (2×2)」。
  final String typeLabel;

  /// 绑定的人；`null` 表示「跟随默认成员」。
  final String? pooperId;

  /// 实际生效的人名（已解析过「跟随默认成员」的回退）。
  final String pooperName;

  final bool isFollowingDefault;

  /// 当前实例使用的打卡小组件皮肤 ID（默认 `classic`）。
  final String skinId;
}

/// 请求 Android 原生渲染引擎离屏生成时光小组件预览图的参数快照。
@immutable
class TimeWidgetPreviewRequest {
  const TimeWidgetPreviewRequest({
    required this.slotKey,
    required this.entryJson,
    required this.styleJson,
    required this.sizeMode,
    this.bgLocalPath,
    this.targetDaysOverride = 0,
    this.showConfigButton = true,
    this.scale = 2.0,
    this.familyMembersJson,
    this.appThemeJson,
  });

  /// 预览槽位唯一标识，原生端按槽位合并淘汰过期渲染请求。
  final String slotKey;
  final String entryJson;
  final String styleJson;

  /// 规格标识：`sq`（2×2）/ `wide`（4×2）/ `lg`（4×4）。
  final String sizeMode;
  final String? bgLocalPath;
  final int targetDaysOverride;
  final bool showConfigButton;
  final double scale;
  final String? familyMembersJson;
  final String? appThemeJson;

  Map<String, Object?> toArguments() => {
        'slotKey': slotKey,
        'entryJson': entryJson,
        'styleJson': styleJson,
        'sizeMode': sizeMode,
        if (bgLocalPath != null) 'bgLocalPath': bgLocalPath,
        'targetDaysOverride': targetDaysOverride,
        'showConfigButton': showConfigButton,
        'scale': scale,
        if (familyMembersJson != null) 'familyMembersJson': familyMembersJson,
        if (appThemeJson != null) 'appThemeJson': appThemeJson,
      };
}

/// 与 Android 原生小组件的桥接层。
///
/// 负责读取/改写小组件绑定，以及调用原生真实渲染引擎纯内存生成预览图。
class WidgetBindingService {
  const WidgetBindingService();

  static const _channel = MethodChannel('com.poopedyet.app/widget');

  /// 列出桌面上所有已放置的小组件实例。
  ///
  /// 非 Android 平台或原生侧异常时返回空列表：管理页据此显示引导态，
  /// 而不是把异常抛到 UI 上。
  Future<List<WidgetBinding>> listBindings() async {
    try {
      final raw = await _channel.invokeMethod<String>('listWidgetBindings');
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(WidgetBinding.fromJson)
          .toList(growable: false);
    } catch (e) {
      if (kDebugMode) debugPrint('[WIDGET-BINDING] 读取小组件绑定失败（可忽略）: $e');
      return const [];
    }
  }

  /// 改写某个小组件绑定的屙屎人。
  ///
  /// [pooperId] 传 `null` 表示「跟随默认成员」。原生侧会立刻重绘桌面上
  /// 对应的小组件，不需要重启 App 或重新添加组件。
  Future<bool> setBinding({required int widgetId, String? pooperId}) async {
    try {
      await _channel.invokeMethod('setWidgetPooper', {
        'widgetId': widgetId,
        'pooperId': pooperId,
      });
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('[WIDGET-BINDING] 写入小组件绑定失败: $e');
      return false;
    }
  }

  /// 设置指定打卡小组件实例的皮肤（`classic` / `follow_app` / `material_you` 等）。
  Future<bool> setWidgetSkin({
    required int widgetId,
    required String skinId,
  }) async {
    try {
      await _channel.invokeMethod('setWidgetSkin', {
        'widgetId': widgetId,
        'skinId': skinId,
      });
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('[WIDGET-BINDING] 设置小组件皮肤失败: $e');
      return false;
    }
  }

  /// 读取原生设备能力（如 Android 12+ 动态取色支持状态）。
  Future<WidgetDeviceCaps> getDeviceCaps() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('getDeviceCaps');
      if (raw is Map) {
        return WidgetDeviceCaps(
          sdkInt: (raw['sdkInt'] as num?)?.toInt() ?? 0,
          supportsMaterialYou: raw['supportsMaterialYou'] as bool? ?? false,
        );
      }
      return WidgetDeviceCaps.fallback;
    } catch (_) {
      return WidgetDeviceCaps.fallback;
    }
  }

  /// 请求把某一款小组件钉到桌面（`AppWidgetManager.requestPinAppWidget`）。
  ///
  /// 返回结构化结果，便于上层区分「系统不支持」「发起成功但被 ROM 静默拦截」等场景，
  /// 并在必要时引导用户手动添加或前往系统权限页开启「桌面快捷方式」。
  ///
  /// [type] 取值：`small` / `medium` / `large`（打卡组件）与
  /// `time_love` / `time_journal` / `time_milestone` / `time_ticket`（时光主题组件）。
  Future<WidgetPinRequestResult> requestPin(String type, {String? entryId}) async {
    try {
      final raw = await _channel.invokeMethod<Object?>(
        'requestPinWidget',
        {'type': type, 'entryId': ?entryId},
      );
      return WidgetPinRequestResult.fromRaw(raw);
    } catch (e) {
      if (kDebugMode) debugPrint('[WIDGET-BINDING] 请求固定小组件失败: $e');
      return const WidgetPinRequestResult(supported: false, requested: false);
    }
  }

  /// 桌面上「所有」已放置小组件的实例 ID（打卡组件 + 时光主题组件）。
  ///
  /// 一键添加前后各取一次做差集，即可精确判断桌面是否真的新增了组件，
  /// 用来识别「requestPinAppWidget 返回 true 却被 ROM 静默吞掉」的情况。
  Future<Set<int>> listAllWidgetIds() async {
    final ids = <int>{
      for (final b in await listBindings()) b.widgetId,
    };
    try {
      final raw = await _channel.invokeMethod<String>('listTimeWidgetBindings');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final m in decoded.whereType<Map>()) {
            final id = (m['widgetId'] as num?)?.toInt();
            if (id != null) ids.add(id);
          }
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('[WIDGET-BINDING] 读取时光小组件列表失败（可忽略）: $e');
    }
    return ids;
  }

  /// 打开本应用的系统应用详情页（用于引导用户开启「桌面快捷方式」等权限）。
  Future<bool> openAppDetailsSettings() async {
    try {
      final opened = await _channel.invokeMethod<bool>('openAppDetailsSettings');
      return opened ?? false;
    } catch (e) {
      if (kDebugMode) debugPrint('[WIDGET-BINDING] 打开应用详情设置失败: $e');
      return false;
    }
  }

  /// 直接切回手机系统桌面，方便用户双指捏合 / 长按添加小组件。
  Future<bool> goToHomeScreen() async {
    try {
      final opened = await _channel.invokeMethod<bool>('goToHomeScreen');
      return opened ?? false;
    } catch (e) {
      if (kDebugMode) debugPrint('[WIDGET-BINDING] 切回系统桌面失败: $e');
      return false;
    }
  }

  /// 查询单个已放置时光小组件实例当前生效的配置（供从桌面点进详情页时 100% 同步预览效果）。
  Future<Map<String, dynamic>?> getTimeWidgetConfig(int widgetId) async {
    try {
      final raw = await _channel.invokeMethod<String>(
        'getTimeWidgetConfig',
        {'widgetId': widgetId},
      );
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on MissingPluginException {
      return null;
    } catch (e) {
      if (kDebugMode) debugPrint('[WIDGET-BINDING] 读取单个时光小组件配置失败: $e');
      return null;
    }
  }

  /// 调用 Android 原生真实渲染引擎纯内存生成时光手帐小组件预览字节流（WEBP_LOSSLESS / PNG）。
  ///
  /// 非 Android 环境或测试环境中通道未注册时静默返回 `null`，交由上层平滑降级。
  Future<Uint8List?> renderTimeWidgetPreview(
    TimeWidgetPreviewRequest request,
  ) async {
    try {
      return await _channel.invokeMethod<Uint8List>(
        'renderTimeWidgetPreview',
        request.toArguments(),
      );
    } on MissingPluginException {
      return null;
    } catch (e) {
      if (kDebugMode) debugPrint('[WIDGET-PREVIEW] 原生时光组件预览渲染失败: $e');
      return null;
    }
  }

  /// 调用 Android 原生真实渲染引擎纯内存生成噗噗打卡小组件预览字节流（WEBP_LOSSLESS / PNG）。
  ///
  /// 非 Android 环境或测试环境中通道未注册时静默返回 `null`，交由上层平滑降级。
  Future<Uint8List?> renderPoopWidgetPreview({
    required String type,
    String? pooperId,
    String? skinId,
    required String slotKey,
    double scale = 2.0,
  }) async {
    try {
      return await _channel.invokeMethod<Uint8List>('renderPoopWidgetPreview', {
        'slotKey': slotKey,
        'type': type,
        if (pooperId != null && pooperId.isNotEmpty) 'pooperId': pooperId,
        if (skinId != null && skinId.isNotEmpty) 'skinId': skinId,
        'scale': scale,
      });
    } on MissingPluginException {
      return null;
    } catch (e) {
      if (kDebugMode) debugPrint('[WIDGET-PREVIEW] 原生打卡组件预览渲染失败: $e');
      return null;
    }
  }

  /// 把所有「绑定到某位成员」的小组件改回「跟随默认成员」。
  ///
  /// **归档或彻底删除一个人之后必须调用。** 小组件是按 `pooperId` 绑定的：
  /// 人没了、绑定还留着的话，那个组件会静默回退成显示默认成员 ——
  /// 用户看到的是「头像莫名换成了别人」，而且在任何选择界面里都找不到原因。
  ///
  /// 返回被清理的组件个数。
  Future<int> clearBindingsFor(String pooperId) async {
    if (pooperId.isEmpty) return 0;

    final bindings = await listBindings();
    var cleared = 0;
    for (final binding in bindings) {
      if (binding.pooperId != pooperId) continue;
      // pooperId 传 null 即写回「跟随默认成员」
      if (await setBinding(widgetId: binding.widgetId)) {
        cleared++;
      }
    }
    return cleared;
  }
}

final widgetBindingServiceProvider = Provider<WidgetBindingService>(
  (ref) => const WidgetBindingService(),
);
