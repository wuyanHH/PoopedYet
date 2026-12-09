import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// 全局默认确定性随机种子（ASCII "Poop" = 0x506F6F70），支持通过
/// `--dart-define=PROP_SEED=...` 在本地或 CI 中复现任意特定种子。
const int kDefaultPropertySeed = int.fromEnvironment(
  'PROP_SEED',
  defaultValue: 0x506F6F70,
);

/// 确定性伪随机数生成器（基于 SplitMix64 / XorShift32 混洗，保证跨平台完全可复现）。
class SeededRng {
  SeededRng(int seed) : _state = (seed ^ 0x9E3779B9) & 0x7FFFFFFF {
    if (_state == 0) _state = 0x6D2B79F5;
  }

  int _state;

  /// 生成 0 ~ 0x7FFFFFFF 的非负 31 位整数。
  int nextUint31() {
    var x = _state;
    x ^= (x << 13) & 0x7FFFFFFF;
    x ^= x >> 17;
    x ^= (x << 5) & 0x7FFFFFFF;
    _state = x == 0 ? 0x6D2B79F5 : x;
    return _state;
  }

  /// 生成 `[min, max]` 闭区间内的整数。
  int nextInt(int min, int max) {
    if (max <= min) return min;
    final span = max - min + 1;
    return min + (nextUint31() % span);
  }

  /// 生成 `[0.0, 1.0)` 的浮点数。
  double nextDouble() => nextUint31() / 0x80000000;

  /// 生成布尔值，可指定 `true` 的概率（默认 0.5）。
  bool nextBool([double trueProbability = 0.5]) =>
      nextDouble() < trueProbability;

  /// 从非空列表中随机选取一个元素。
  T pick<T>(List<T> items) => items[nextInt(0, items.length - 1)];
}

/// 生成的样本及其可选的自动缩减序列（Shrinking）。
class Sample<T> {
  const Sample(this.value, [Iterable<Sample<T>> Function()? shrinkFn])
      : _shrinkFn = shrinkFn;

  final T value;
  final Iterable<Sample<T>> Function()? _shrinkFn;

  Iterable<Sample<T>> shrink() =>
      _shrinkFn == null ? const Iterable.empty() : _shrinkFn();
}

/// 不可变属性测试生成器 `Gen<T>`。
class Gen<T> {
  const Gen(this._generate);

  final Sample<T> Function(SeededRng rng) _generate;

  Sample<T> sample(SeededRng rng) => _generate(rng);

  /// 映射变换，并自动沿用原生成器的缩减路径。
  Gen<R> map<R>(R Function(T value) transform) {
    Sample<R> wrap(Sample<T> s) => Sample<R>(
          transform(s.value),
          () => s.shrink().map(wrap),
        );
    return Gen<R>((rng) => wrap(_generate(rng)));
  }

  /// 扁平映射（注意：依赖动态分支的 flatMap 仅保留外层缩减或重新映射）。
  Gen<R> flatMap<R>(Gen<R> Function(T value) next) {
    return Gen<R>((rng) {
      final outer = _generate(rng);
      return next(outer.value).sample(rng);
    });
  }
}

/// 基础生成器与常用领域组合子集合。
abstract final class Gens {
  static Gen<T> constant<T>(T value) => Gen<T>((_) => Sample<T>(value));

  /// `[min, max]` 闭区间整数生成器，支持向 `0` 或 `min` 方向二分缩减。
  static Gen<int> intRange(int min, int max) {
    Sample<int> build(int v) {
      return Sample<int>(v, () sync* {
        final target = (min <= 0 && max >= 0) ? 0 : min;
        if (v == target) return;
        yield build(target);
        var step = v - target;
        while (step.abs() > 1) {
          step = step ~/ 2;
          final candidate = v - step;
          if (candidate >= min && candidate <= max && candidate != v) {
            yield build(candidate);
          }
        }
      });
    }

    return Gen<int>((rng) => build(rng.nextInt(min, max)));
  }

  /// `[min, max]` 闭区间双精度浮点数生成器。
  static Gen<double> doubleRange(double min, double max) {
    return Gen<double>((rng) {
      final v = min + rng.nextDouble() * (max - min);
      return Sample<double>(v, () sync* {
        if (v != min) yield Sample<double>(min);
        final mid = (min + v) / 2;
        if (mid != v && mid >= min) yield Sample<double>(mid);
      });
    });
  }

  static Gen<bool> boolGen([double trueProbability = 0.5]) =>
      Gen<bool>((rng) => Sample<bool>(rng.nextBool(trueProbability), () sync* {
            // 默认优先向 false 缩减
          }));

  static Gen<T> oneOf<T>(List<T> items) {
    assert(items.isNotEmpty, 'oneOf 列表不能为空');
    return Gen<T>((rng) {
      final idx = rng.nextInt(0, items.length - 1);
      return Sample<T>(items[idx], () sync* {
        if (idx > 0) yield Sample<T>(items[0]);
      });
    });
  }

  static Gen<T> choice<T>(List<Gen<T>> generators) {
    assert(generators.isNotEmpty, 'choice 生成器列表不能为空');
    return Gen<T>((rng) => rng.pick(generators).sample(rng));
  }

  static Gen<T?> nullable<T>(Gen<T> inner, {double nullProbability = 0.25}) {
    return Gen<T?>((rng) {
      if (rng.nextBool(nullProbability)) {
        return const Sample<Never?>(null);
      }
      final s = inner.sample(rng);
      Sample<T?> wrap(Sample<T> x) => Sample<T?>(
            x.value,
            () => [const Sample<Never?>(null), ...x.shrink().map(wrap)],
          );
      return wrap(s);
    });
  }

  /// 列表生成器，支持从长度减半到逐元素删除的缩减策略。
  static Gen<List<T>> listOf<T>(
    Gen<T> elementGen, {
    int minLength = 0,
    int maxLength = 20,
  }) {
    Sample<List<T>> build(List<T> list) {
      return Sample<List<T>>(list, () sync* {
        if (list.length <= minLength) return;
        if (minLength == 0 && list.isNotEmpty) {
          yield build(const []);
        }
        final half = list.length ~/ 2;
        if (half >= minLength && half < list.length) {
          yield build(list.sublist(0, half));
        }
        for (var i = 0; i < list.length; i++) {
          if (list.length - 1 >= minLength) {
            final next = [...list]..removeAt(i);
            yield build(next);
          }
        }
      });
    }

    return Gen<List<T>>((rng) {
      final len = rng.nextInt(minLength, maxLength);
      final items = <T>[
        for (var i = 0; i < len; i++) elementGen.sample(rng).value,
      ];
      return build(items);
    });
  }

  /// 包含 ASCII、中文、SQL LIKE 通配符（`%` `_` `\`）、换行与 Emoji 边界的字符串生成器。
  static Gen<String> cjkAndSpecialString({
    int minLength = 0,
    int maxLength = 24,
  }) {
    const alphabet = [
      'a', 'b', 'Z', '0', '9', ' ', '-', '_', '%', r'\', '/', ':', '#', "'",
      '"', '\n', '我', '阿', '狗', '拉', '肚', '子', '顺', '畅', '火', '龙', '果',
      '💩', '🎉',
    ];
    return listOf(oneOf(alphabet), minLength: minLength, maxLength: maxLength)
        .map((chars) => chars.join());
  }

  /// 生成指定年份范围内的本地时间（覆盖平闰年、月末、跨年与零点边界）。
  static Gen<DateTime> dateTimeRange({
    int minYear = 1900,
    int maxYear = 2100,
    bool withTime = true,
  }) {
    return Gen<DateTime>((rng) {
      final year = rng.nextInt(minYear, maxYear);
      final month = rng.nextInt(1, 12);
      final maxDay = DateTime(year, month + 1, 0).day;
      final day = rng.nextInt(1, maxDay);
      final hour = withTime ? rng.nextInt(0, 23) : 0;
      final minute = withTime ? rng.nextInt(0, 59) : 0;
      final second = withTime ? rng.nextInt(0, 59) : 0;
      return Sample<DateTime>(
        DateTime(year, month, day, hour, minute, second),
      );
    });
  }

  /// 组合两个生成器。
  static Gen<(A, B)> tuple2<A, B>(Gen<A> a, Gen<B> b) {
    Sample<(A, B)> build(Sample<A> sa, Sample<B> sb) => Sample<(A, B)>(
          (sa.value, sb.value),
          () sync* {
            for (final s in sa.shrink()) {
              yield build(s, sb);
            }
            for (final s in sb.shrink()) {
              yield build(sa, s);
            }
          },
        );
    return Gen<(A, B)>((rng) => build(a.sample(rng), b.sample(rng)));
  }

  /// 组合三个生成器。
  static Gen<(A, B, C)> tuple3<A, B, C>(Gen<A> a, Gen<B> b, Gen<C> c) {
    Sample<(A, B, C)> build(Sample<A> sa, Sample<B> sb, Sample<C> sc) =>
        Sample<(A, B, C)>(
          (sa.value, sb.value, sc.value),
          () sync* {
            for (final s in sa.shrink()) {
              yield build(s, sb, sc);
            }
            for (final s in sb.shrink()) {
              yield build(sa, s, sc);
            }
            for (final s in sc.shrink()) {
              yield build(sa, sb, s);
            }
          },
        );
    return Gen<(A, B, C)>(
      (rng) => build(a.sample(rng), b.sample(rng), c.sample(rng)),
    );
  }
}

/// 在单次 `test()` 内运行同步属性检查，并在失败时自动缩减到最小反例。
void forAll<T>(
  String description,
  Gen<T> gen,
  void Function(T value) property, {
  int iterations = 200,
  int seed = kDefaultPropertySeed,
  int maxShrinkSteps = 60,
}) {
  test(description, () {
    final rng = SeededRng(seed);
    for (var i = 0; i < iterations; i++) {
      final sample = gen.sample(rng);
      try {
        property(sample.value);
      } catch (err, st) {
        final shrunk = _shrinkSync(sample, property, maxShrinkSteps);
        fail(
          '属性「$description」在第 ${i + 1}/$iterations 次迭代失败 '
          '(seed=0x${seed.toRadixString(16)})\n'
          '原始反例: ${sample.value}\n'
          '缩减后最小反例 (${shrunk.steps} 步): ${shrunk.value}\n'
          '异常: ${shrunk.error}\n$st',
        );
      }
    }
  });
}

/// 在单次 `test()` 内运行异步属性检查，并在失败时自动缩减到最小反例。
void forAllAsync<T>(
  String description,
  Gen<T> gen,
  FutureOr<void> Function(T value) property, {
  int iterations = 100,
  int seed = kDefaultPropertySeed,
  int maxShrinkSteps = 40,
}) {
  test(description, () async {
    final rng = SeededRng(seed);
    for (var i = 0; i < iterations; i++) {
      final sample = gen.sample(rng);
      try {
        await property(sample.value);
      } catch (err, st) {
        final shrunk = await _shrinkAsync(sample, property, maxShrinkSteps);
        fail(
          '异步属性「$description」在第 ${i + 1}/$iterations 次迭代失败 '
          '(seed=0x${seed.toRadixString(16)})\n'
          '原始反例: ${sample.value}\n'
          '缩减后最小反例 (${shrunk.steps} 步): ${shrunk.value}\n'
          '异常: ${shrunk.error}\n$st',
        );
      }
    }
  });
}

void forAll2<A, B>(
  String description,
  Gen<A> genA,
  Gen<B> genB,
  void Function(A a, B b) property, {
  int iterations = 200,
  int seed = kDefaultPropertySeed,
}) {
  forAll<(A, B)>(
    description,
    Gens.tuple2(genA, genB),
    (pair) => property(pair.$1, pair.$2),
    iterations: iterations,
    seed: seed,
  );
}

void forAll3<A, B, C>(
  String description,
  Gen<A> genA,
  Gen<B> genB,
  Gen<C> genC,
  void Function(A a, B b, C c) property, {
  int iterations = 200,
  int seed = kDefaultPropertySeed,
}) {
  forAll<(A, B, C)>(
    description,
    Gens.tuple3(genA, genB, genC),
    (triple) => property(triple.$1, triple.$2, triple.$3),
    iterations: iterations,
    seed: seed,
  );
}

({T value, Object error, int steps}) _shrinkSync<T>(
  Sample<T> initial,
  void Function(T) property,
  int maxSteps,
) {
  var current = initial;
  Object lastError = '未知错误';
  try {
    property(current.value);
  } catch (e) {
    lastError = e;
  }

  var steps = 0;
  while (steps < maxSteps) {
    var improved = false;
    for (final candidate in current.shrink()) {
      try {
        property(candidate.value);
      } catch (e) {
        current = candidate;
        lastError = e;
        steps++;
        improved = true;
        break;
      }
    }
    if (!improved) break;
  }
  return (value: current.value, error: lastError, steps: steps);
}

Future<({T value, Object error, int steps})> _shrinkAsync<T>(
  Sample<T> initial,
  FutureOr<void> Function(T) property,
  int maxSteps,
) async {
  var current = initial;
  Object lastError = '未知错误';
  try {
    await property(current.value);
  } catch (e) {
    lastError = e;
  }

  var steps = 0;
  while (steps < maxSteps) {
    var improved = false;
    for (final candidate in current.shrink()) {
      try {
        await property(candidate.value);
      } catch (e) {
        current = candidate;
        lastError = e;
        steps++;
        improved = true;
        break;
      }
    }
    if (!improved) break;
  }
  return (value: current.value, error: lastError, steps: steps);
}
