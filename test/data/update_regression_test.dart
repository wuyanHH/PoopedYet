import 'package:flutter_test/flutter_test.dart';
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
}
