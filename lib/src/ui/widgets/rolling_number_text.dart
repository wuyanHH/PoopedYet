import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// 机械翻页数字滚轮组件（Odometer Counter 质感，全应用单一来源）。
///
/// 复用自日历标题滚轮动效，同时服务于日历月/周标题与统计页核心指标/百分比/频次：
/// - 仅变化的数位垂直同步滚入/滚出，未变化数位、小数点与单位后缀静态锚定；
/// - 传入 [numericValue] 且未显式指定 [direction] 时，自动根据新旧数值大小决定上翻或下翻；
/// - 遇到占位符（如 `'--'`）或与纯数值态互切时，使用柔和淡入淡出过渡，避免生硬跳变；
/// - 外层包裹 [Semantics]，保证读屏与自动化测试均可直接读取完整文案。
class RollingNumberText extends StatefulWidget {
  const RollingNumberText({
    super.key,
    this.prefix,
    required this.value,
    this.suffix,
    this.numericValue,
    this.direction,
    required this.style,
    this.prefixStyle,
    this.suffixStyle,
    this.digitWidthFactor = 0.62,
  });

  /// 可选静态前缀（如 `'共 '`），前缀锚定不动，仅数字位滚动。
  final String? prefix;

  /// 要展示的数值文本（如 `'12'`、`'12.0'`、`'100'`、`'--'`）。
  final String value;

  /// 可选静态单位后缀（如 `' 次'`、`' 天'`、`' 分钟'`、`'%'`）。
  final String? suffix;

  /// 可选真实数值，用于自动推导翻页方向（增大上翻 `1`，减小下翻 `-1`）。
  final num? numericValue;

  /// 可选显式翻页方向（`> 0` 向上翻入，`< 0` 向下翻入）；传入时优先级高于 [numericValue]。
  final int? direction;

  /// 数字主样式。
  final TextStyle style;

  /// 可选前缀样式，默认沿用 [style]。
  final TextStyle? prefixStyle;

  /// 可选后缀样式，默认沿用 [style]。
  final TextStyle? suffixStyle;

  /// 单数字等宽槽位宽度系数（相对于缩放后字号），默认 `0.62`。
  final double digitWidthFactor;

  @override
  State<RollingNumberText> createState() => _RollingNumberTextState();
}

class _RollingNumberTextState extends State<RollingNumberText> {
  static final RegExp _numericPattern = RegExp(r'^\d+(\.\d+)?$');

  int _resolvedDir = 1;

  @override
  void initState() {
    super.initState();
    _resolvedDir = (widget.direction == null || widget.direction == 0)
        ? 1
        : widget.direction!;
  }

  @override
  void didUpdateWidget(covariant RollingNumberText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.direction != null && widget.direction != 0) {
      _resolvedDir = widget.direction!;
      return;
    }
    final oldNum = oldWidget.numericValue;
    final newNum = widget.numericValue;
    if (oldNum != null && newNum != null && oldNum != newNum) {
      _resolvedDir = newNum > oldNum ? 1 : -1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final fullLabel = '${widget.prefix ?? ''}${widget.value}${widget.suffix ?? ''}';
    final isNumeric = _numericPattern.hasMatch(widget.value);
    final dir = _resolvedDir == 0 ? 1 : _resolvedDir;

    final fontSize = widget.style.fontSize ?? 16.0;
    final scaledSize = MediaQuery.textScalerOf(context).scale(fontSize);
    final digitWidth = scaledSize * widget.digitWidthFactor;

    final Widget numericRow;
    if (isNumeric) {
      final parts = widget.value.split('.');
      final intPart = parts[0];
      final fracPart = parts.length > 1 ? parts[1] : null;
      numericRow = Row(
        key: const ValueKey('rolling_mode_numeric'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (widget.prefix != null && widget.prefix!.isNotEmpty)
            Text(
              widget.prefix!,
              style: widget.prefixStyle ?? widget.style,
            ),
          for (var i = 0; i < intPart.length; i++)
            _RollingDigitSlot(
              key: ValueKey('int_pos_${intPart.length - 1 - i}'),
              char: intPart[i],
              direction: dir,
              width: digitWidth,
              style: widget.style,
            ),
          if (fracPart != null) ...[
            Text('.', style: widget.style),
            for (var i = 0; i < fracPart.length; i++)
              _RollingDigitSlot(
                key: ValueKey('frac_pos_$i'),
                char: fracPart[i],
                direction: dir,
                width: digitWidth,
                style: widget.style,
              ),
          ],
          if (widget.suffix != null && widget.suffix!.isNotEmpty)
            Text(
              widget.suffix!,
              style: widget.suffixStyle ?? widget.style,
            ),
        ],
      );
    } else {
      numericRow = Text(
        fullLabel,
        key: ValueKey('rolling_mode_text_$fullLabel'),
        style: widget.style,
      );
    }

    return Semantics(
      label: fullLabel,
      excludeSemantics: true,
      child: AnimatedSwitcher(
        duration: PoopMotions.colorDuration,
        switchInCurve: PoopMotions.colorCurve,
        switchOutCurve: PoopMotions.colorCurve,
        layoutBuilder: (currentChild, previousChildren) => Stack(
          alignment: Alignment.centerLeft,
          children: [
            ...previousChildren,
            ?currentChild,
          ],
        ),
        child: numericRow,
      ),
    );
  }
}

/// 单个数位独立垂直翻页槽位：使用单一正向 [AnimationController] 同步驱动新旧字符，
/// 消除 [AnimatedSwitcher] 反向曲线不对称带来的跳变与闪动。
class _RollingDigitSlot extends StatefulWidget {
  const _RollingDigitSlot({
    super.key,
    required this.char,
    required this.direction,
    required this.width,
    required this.style,
  });

  final String char;
  final int direction;
  final double width;
  final TextStyle style;

  @override
  State<_RollingDigitSlot> createState() => _RollingDigitSlotState();
}

class _RollingDigitSlotState extends State<_RollingDigitSlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );
  late final Animation<double> _curved = CurvedAnimation(
    parent: _controller,
    curve: const Cubic(0.22, 1.0, 0.36, 1.0),
  );

  late String _currentChar;
  String? _previousChar;
  int _animDir = 1;

  @override
  void initState() {
    super.initState();
    _currentChar = widget.char;
    _animDir = widget.direction;
    _controller.value = 1.0;
  }

  @override
  void didUpdateWidget(covariant _RollingDigitSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.char != _currentChar) {
      _previousChar = _currentChar;
      _currentChar = widget.char;
      _animDir = widget.direction == 0 ? 1 : widget.direction;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: SizedBox(
        width: widget.width,
        child: AnimatedBuilder(
          animation: _curved,
          builder: (context, _) {
            final t = _curved.value;
            final showPrev = _previousChar != null && t < 0.999;

            return Stack(
              alignment: Alignment.center,
              children: [
                if (showPrev)
                  FractionalTranslation(
                    translation: Offset(0, -_animDir * t),
                    child: Opacity(
                      opacity: (1.0 - t * 1.15).clamp(0.0, 1.0),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          _previousChar!,
                          style: widget.style,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                FractionalTranslation(
                  translation: Offset(0, _animDir * (1.0 - t)),
                  child: Opacity(
                    opacity: showPrev ? (t * 1.25).clamp(0.0, 1.0) : 1.0,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        _currentChar,
                        style: widget.style,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
