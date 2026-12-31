import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/update/apk_downloader.dart';
import 'package:pooped_yet/src/data/update/app_version.dart';
import 'package:pooped_yet/src/data/update/update_model.dart';
import 'package:pooped_yet/src/theme/tokens.dart';
import 'package:pooped_yet/src/ui/widgets/sheet_shell.dart';
import 'package:pooped_yet/src/ui/widgets/update_sheet.dart';

/// 用于在测试中固定返回预设下载状态的假控制器。
class _FakeDownloadController extends UpdateDownloadController {
  _FakeDownloadController(this._preset);

  final UpdateDownloadState _preset;

  @override
  UpdateDownloadState build() => _preset;
}

ReleaseAssetInfo _makeAsset({
  required String name,
  required String arch,
  int size = 14 * 1024 * 1024,
}) {
  return ReleaseAssetInfo(
    name: name,
    downloadUrl: 'https://example.com/$name',
    sizeBytes: size,
    archType: arch,
  );
}

UpdateReleaseInfo _makeRelease({
  // 模拟远端更新版本需严格高于当前 kAppVersion（1.4.0），避免与当前版本标签重名
  String version = '1.5.0',
  DateTime? publishedAt,
  String changelog = '## 新增功能\n- 新增手帐主题\n## 优化\n- 优化启动速度\n## 修复\n- 修复偶现闪退',
  List<ReleaseAssetInfo>? assets,
}) {
  final list = assets ??
      [
        _makeAsset(name: 'app-arm64-v8a.apk', arch: 'arm64-v8a'),
        _makeAsset(
          name: 'app-armeabi-v7a.apk',
          arch: 'armeabi-v7a',
          size: 12 * 1024 * 1024,
        ),
        _makeAsset(
          name: 'app-universal.apk',
          arch: 'universal',
          size: 28 * 1024 * 1024,
        ),
      ];
  return UpdateReleaseInfo(
    tagName: 'v$version',
    versionName: version,
    publishedAt: publishedAt ?? DateTime(2026, 12, 30),
    changelog: changelog,
    htmlUrl: 'https://github.com/wuyanHH/PoopedYet/releases/tag/v$version',
    assets: list,
    recommendedAsset: list.isNotEmpty ? list.first : null,
    isNewer: true,
    deviceAbi: 'arm64-v8a',
  );
}

Widget _wrapApp(
  Widget child, {
  UpdateDownloadState? presetDownload,
  Size size = const Size(390, 844),
  TextScaler textScaler = TextScaler.noScaling,
}) {
  return ProviderScope(
    overrides: [
      if (presetDownload != null)
        updateDownloadProvider.overrideWith(
          () => _FakeDownloadController(presetDownload),
        ),
    ],
    child: MaterialApp(
      theme: ThemeData(extensions: const [PoopTokens.light]),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: textScaler,
        ),
        child: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  testWidgets('通过 UpdateSheet.show 弹出底部抽屉并完整展示版本与日志信息', (tester) async {
    final release = _makeRelease();

    await tester.pumpWidget(
      _wrapApp(
        Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => UpdateSheet.show(
                context,
                releaseInfo: release,
                deviceAbi: 'arm64-v8a',
              ),
              child: const Text('打开更新'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开更新'));
    await tester.pumpAndSettle();

    expect(find.byType(SheetShell), findsOneWidget);
    expect(find.text('发现新版本'), findsOneWidget);
    expect(find.text('2026年12月30日 · 本机 arm64-v8a'), findsOneWidget);
    expect(find.text('v$kAppVersion'), findsOneWidget);
    expect(find.text('v1.5.0'), findsOneWidget);
    expect(find.text('已智能匹配 arm64-v8a · 14.0 MB'), findsOneWidget);
    expect(find.text('新增手帐主题'), findsOneWidget);
    expect(find.text('发布页'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('不再展示跳过此版本，点击稍后再说可关闭抽屉', (tester) async {
    final release = _makeRelease();

    await tester.pumpWidget(
      _wrapApp(
        Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => UpdateSheet.show(
                context,
                releaseInfo: release,
                deviceAbi: 'arm64-v8a',
              ),
              child: const Text('打开更新'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开更新'));
    await tester.pumpAndSettle();
    expect(find.text('跳过此版本'), findsNothing);
    expect(find.text('稍后再说'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('update-actions-simple-idle')),
      findsOneWidget,
    );

    await tester.tap(find.text('稍后再说'));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSheet), findsNothing);
  });

  testWidgets('320dp 极窄屏 + 1.35x 系统大字号下无布局溢出', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final release = _makeRelease();
      await tester.pumpWidget(
        _wrapApp(
          UpdateSheet(
            releaseInfo: release,
            deviceAbi: 'arm64-v8a',
          ),
          size: const Size(320, 640),
          textScaler: const TextScaler.linear(1.35),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('立即下载 · arm64-v8a'), findsOneWidget);
      expect(find.text('跳过此版本'), findsNothing);
      expect(find.text('稍后再说'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('点击其他架构安装包可展开和收起列表', (tester) async {
    final release = _makeRelease();

    await tester.pumpWidget(
      _wrapApp(
        UpdateSheet(
          releaseInfo: release,
          deviceAbi: 'arm64-v8a',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('其他架构安装包 (2)'), findsOneWidget);
    expect(find.text('armeabi-v7a (12.0 MB)'), findsNothing);

    await tester.tap(find.text('其他架构安装包 (2)'));
    await tester.pumpAndSettle();
    expect(find.text('armeabi-v7a (12.0 MB)'), findsOneWidget);
    expect(find.text('universal (28.0 MB)'), findsOneWidget);

    await tester.tap(find.text('其他架构安装包 (2)'));
    await tester.pumpAndSettle();
    expect(find.text('armeabi-v7a (12.0 MB)'), findsNothing);
  });

  testWidgets('下载中状态面板与底部按钮栏正确切换', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final release = _makeRelease();
      final asset = release.recommendedAsset!;
      await tester.pumpWidget(
        _wrapApp(
          UpdateSheet(
            releaseInfo: release,
            deviceAbi: 'arm64-v8a',
          ),
          presetDownload: UpdateDownloadState(
            phase: UpdateDownloadPhase.downloading,
            release: release,
            asset: asset,
            receivedBytes: 7 * 1024 * 1024,
            totalBytes: 14 * 1024 * 1024,
            speedBytesPerSec: 2 * 1024 * 1024,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('正在下载 arm64-v8a 安装包'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      expect(find.text('取消下载'), findsOneWidget);
      expect(find.text('后台下载'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('update-actions-downloading')),
        findsOneWidget,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('下载起步连接中展示正在连接服务器文案', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final release = _makeRelease();
      final asset = release.recommendedAsset!;
      await tester.pumpWidget(
        _wrapApp(
          UpdateSheet(
            releaseInfo: release,
            deviceAbi: 'arm64-v8a',
          ),
          presetDownload: UpdateDownloadState(
            phase: UpdateDownloadPhase.downloading,
            release: release,
            asset: asset,
            receivedBytes: 0,
            totalBytes: 14 * 1024 * 1024,
            speedBytesPerSec: 0,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('正在连接服务器…'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('已下载完成状态面板与底部按钮栏正确切换', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final release = _makeRelease();
      final asset = release.recommendedAsset!;
      await tester.pumpWidget(
        _wrapApp(
          UpdateSheet(
            releaseInfo: release,
            deviceAbi: 'arm64-v8a',
          ),
          presetDownload: UpdateDownloadState(
            phase: UpdateDownloadPhase.completed,
            release: release,
            asset: asset,
            receivedBytes: 14 * 1024 * 1024,
            totalBytes: 14 * 1024 * 1024,
            filePath: '/tmp/app-arm64-v8a.apk',
          ),
        ),
      );
      await tester.pump();
      expect(find.text('安装包已就绪（14.0 MB），点击下方按钮即可安装'), findsOneWidget);
      expect(find.text('重新下载'), findsOneWidget);
      expect(find.text('立即安装'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('update-actions-completed')),
        findsOneWidget,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('下载失败状态面板与底部按钮栏正确切换', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final release = _makeRelease();
      final asset = release.recommendedAsset!;
      await tester.pumpWidget(
        _wrapApp(
          UpdateSheet(
            releaseInfo: release,
            deviceAbi: 'arm64-v8a',
          ),
          presetDownload: UpdateDownloadState(
            phase: UpdateDownloadPhase.failed,
            release: release,
            asset: asset,
            errorMessage: '网络连接中断，请检查网络后重试',
          ),
        ),
      );
      await tester.pump();
      expect(find.text('网络连接中断，请检查网络后重试'), findsOneWidget);
      expect(find.text('重试下载'), findsOneWidget);
      expect(find.text('跳过此版本'), findsNothing);
      expect(find.text('稍后再说'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('update-actions-simple-failed')),
        findsOneWidget,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
