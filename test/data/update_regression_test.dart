import 'package:flutter_test/flutter_test.dart';
import 'package:pooped_yet/src/data/update/apk_downloader.dart';
import 'package:pooped_yet/src/data/update/update_model.dart';

void main() {
  group('UpdateReleaseInfo.compareSemVer (SemVer 2.0)', () {
    test('核心版本号比较与 v/V 前缀、+build 元数据忽略', () {
      expect(UpdateReleaseInfo.compareSemVer('1.2.1', '1.2.1'), 0);
      expect(UpdateReleaseInfo.compareSemVer('v1.2.1', 'V1.2.1+120100'), 0);
      expect(UpdateReleaseInfo.compareSemVer('1.2.1+build.1', '1.2.1+build.2'), 0);
      expect(UpdateReleaseInfo.compareSemVer('1.2.2', '1.2.1'), greaterThan(0));
      expect(UpdateReleaseInfo.compareSemVer('1.10.0', '1.2.9'), greaterThan(0));
      expect(UpdateReleaseInfo.compareSemVer('1.2', '1.2.0'), 0);
    });

    test('预发布后缀低于正式版且预发布段按 SemVer 2.0 规则比较', () {
      expect(
        UpdateReleaseInfo.compareSemVer('1.2.1', '1.2.1-beta.1'),
        greaterThan(0),
      );
      expect(
        UpdateReleaseInfo.compareSemVer('1.2.1-rc.1', '1.2.1'),
        lessThan(0),
      );
      expect(
        UpdateReleaseInfo.compareSemVer('1.2.1-alpha.1', '1.2.1-alpha.2'),
        lessThan(0),
      );
      expect(
        UpdateReleaseInfo.compareSemVer('1.2.1-alpha.2', '1.2.1-alpha.10'),
        lessThan(0),
      );
      expect(
        UpdateReleaseInfo.compareSemVer('1.2.1-alpha.1', '1.2.1-beta.1'),
        lessThan(0),
      );
      // SemVer 2.0：纯数字预发布标识符优先级低于字母/混合标识符
      expect(
        UpdateReleaseInfo.compareSemVer('1.0.0-1', '1.0.0-alpha'),
        lessThan(0),
      );
      // 非法或空版本号不抛异常，保持确定比较
      expect(UpdateReleaseInfo.compareSemVer('', ''), 0);
      expect(UpdateReleaseInfo.compareSemVer('1.2.0', 'invalid'), greaterThan(0));
    });
  });

  group('formatBytes 零值语义与单位进位', () {
    test('支持默认 zeroLabel 与自定义 0 B 语义', () {
      expect(formatBytes(0), '大小未知');
      expect(formatBytes(-10), '大小未知');
      expect(formatBytes(0, zeroLabel: '0 B'), '0 B');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(2048), '2.0 KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
      expect(formatBytes(2 * 1024 * 1024 * 1024), '2.00 GB');
    });
  });

  group('DownloadSpeedMeter 滑动窗口测速器', () {
    const mb = 1024 * 1024;

    test('微秒/毫秒级 TCP 突发 chunk 场景下速度贴近真实均值', () {
      var now = 0;
      final meter = DownloadSpeedMeter(nowMs: () => now);
      meter.reset(0);

      var total = 0;
      var lastSpeed = 0.0;
      // 每 200ms 突发连续到达 4 个 100KB chunk（突发内间隔 0ms），持续 2 秒共 4 MB
      for (var step = 1; step <= 10; step++) {
        now = step * 200;
        for (var i = 0; i < 4; i++) {
          total += 100 * 1024;
          lastSpeed = meter.sample(total);
        }
      }

      // 真实均速为 2000 KB/s，允许 15% 误差，绝不会飙升到几十/几百 MB/s
      const expected = 2000 * 1024;
      expect(lastSpeed, greaterThan(expected * 0.85));
      expect(lastSpeed, lessThan(expected * 1.15));
    });

    test('恒定速率下载稳定输出真实字节/秒', () {
      var now = 0;
      final meter = DownloadSpeedMeter(nowMs: () => now);
      meter.reset(0);

      var speed = 0.0;
      for (var sec = 1; sec <= 3; sec++) {
        now = sec * 1000;
        speed = meter.sample(sec * mb);
      }
      expect(speed, closeTo(mb.toDouble(), mb * 0.05));
    });

    test('断点续传 reset 后不会把历史已下载字节算进速度', () {
      var now = 0;
      final meter = DownloadSpeedMeter(nowMs: () => now);
      meter.reset(5 * mb);

      now = 1000;
      final speed = meter.sample(6 * mb);
      expect(speed, closeTo(mb.toDouble(), mb * 0.05));
    });

    test('高速下载后网络停滞，超窗后速度自然回落归零', () {
      var now = 0;
      final meter = DownloadSpeedMeter(
        windowMs: 2500,
        nowMs: () => now,
      );
      meter.reset(0);

      var total = 0;
      for (var step = 1; step <= 8; step++) {
        now = step * 250;
        total += 512 * 1024;
        meter.sample(total);
      }
      expect(meter.sample(total), greaterThan(mb));

      // 停滞超过窗口时长（3 秒不再有新字节到达）
      now += 3000;
      expect(meter.sample(total), 0);
    });
  });

  group('UpdateDownloadState.formattedRemaining 剩余时间格式', () {
    test('覆盖秒、分、小时三档格式化', () {
      const secState = UpdateDownloadState(
        phase: UpdateDownloadPhase.downloading,
        receivedBytes: 50,
        totalBytes: 100,
        speedBytesPerSec: 2,
      );
      expect(secState.formattedRemaining, '25 秒');

      const minState = UpdateDownloadState(
        phase: UpdateDownloadPhase.downloading,
        receivedBytes: 0,
        totalBytes: 125,
        speedBytesPerSec: 1,
      );
      expect(minState.formattedRemaining, '2 分 5 秒');

      const hourState = UpdateDownloadState(
        phase: UpdateDownloadPhase.downloading,
        receivedBytes: 0,
        totalBytes: 3720,
        speedBytesPerSec: 1,
      );
      expect(hourState.formattedRemaining, '1 小时 2 分');
    });
  });
}
