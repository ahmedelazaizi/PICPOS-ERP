import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/utils/number_utils.dart';

/// حقلٌ رقميٌّ في سطر الفاتورة — السعرُ والكمّيّةُ والخصم.
///
/// متحكّمُه يعيش مع السطر لا مع إطارِ الرسم، فلا يقفز المؤشّرُ ولا يضيع
/// المكتوب. ويُلتزم المكتوبُ عند Enter وعند فقد التركيز (Tab أو نقرةٌ خارجه)
/// وقبل الحفظ بـ[commitFocused] — فـF9 يقع والتركيزُ ما زال في الحقل.
///
/// ومغادرةُ حقلٍ لم يُكتب فيه لا تثبّت شيئاً: المعروضُ مقرَّبٌ، وإعادةُ
/// قراءته كانت ستغيّر القيمةَ المخزَّنة.
class PicPosLineNumberField extends StatefulWidget {
  const PicPosLineNumberField({
    super.key,
    this.fieldKey,
    required this.value,
    required this.format,
    required this.onCommit,
    this.accepts = _nonNegative,
    this.lockedReason,
    this.lockKey,
    this.focusTicket = 0,
    this.textAlign = TextAlign.start,
    this.style,
    this.inputFormatters,
  });

  /// مفتاحُ الـ`TextField` الداخليّ.
  final Key? fieldKey;
  final double value;
  final String Function(double value) format;
  final ValueChanged<double> onCommit;

  /// ما لا يُقبَل (أو لا يُقرأ رقماً) يُرَدّ المعروضُ إلى [value].
  final bool Function(double value) accepts;

  /// غيرُ `null` ⇒ الحقلُ للقراءة، بقفلٍ وتلميحٍ يقول السبب.
  final String? lockedReason;
  final Key? lockKey;

  /// يتغيّر (وهو > ٠) فيطلب الحقلُ التركيزَ ويحدّد نصَّه للكتابة فوقه.
  final int focusTicket;
  final TextAlign textAlign;
  final TextStyle? style;
  final List<TextInputFormatter>? inputFormatters;

  static bool _nonNegative(double v) => v >= 0;

  static _PicPosLineNumberFieldState? _focused() => FocusManager
      .instance.primaryFocus?.context
      ?.findAncestorStateOfType<_PicPosLineNumberFieldState>();

  /// يثبّت ما في الحقل المركَّز الآن — يُنادى قبل قراءة البنود للحفظ.
  static void commitFocused() => _focused()?._commit();

  /// حالةُ «مكتوبٌ لم يُثبَّت» للحقل المركَّز الآن، تُعيدها الدالّةُ المُرجَعة —
  /// فحروفُ الماسح ونزعُها لا تجعل حقلاً لم يُلمَس مكتوباً.
  static VoidCallback? holdDirtyOfFocused() {
    final field = _focused();
    if (field == null) return null;
    final dirty = field._dirty;
    return () => field._dirty = dirty;
  }

  @override
  State<PicPosLineNumberField> createState() => _PicPosLineNumberFieldState();
}

class _PicPosLineNumberFieldState extends State<PicPosLineNumberField> {
  late final _controller =
      TextEditingController(text: widget.format(widget.value));
  late final FocusNode _focus = FocusNode()..addListener(_onFocusChange);
  final _tooltip = GlobalKey<TooltipState>();

  /// كتب المستخدمُ شيئاً لم يُثبَّت بعد.
  bool _dirty = false;

  /// ثُبّتت قيمةٌ للتوّ: يُعرَض ما استقرّ عليه النموذج (قد يحصرها).
  bool _resync = false;

  void _onFocusChange() {
    if (!_focus.hasFocus) _commit();
  }

  @override
  void initState() {
    super.initState();
    if (widget.focusTicket > 0) _requestFocus();
  }

  @override
  void didUpdateWidget(covariant PicPosLineNumberField old) {
    super.didUpdateWidget(old);
    final ticketed =
        widget.focusTicket > 0 && widget.focusTicket != old.focusTicket;
    final changed =
        widget.format(widget.value) != old.format(old.value) || _resync;
    // وما يكتبه المستخدمُ لا يُنتزَع منه بإعادة رسم.
    if (ticketed || (changed && !_dirty)) _show();
    if (ticketed) _requestFocus();
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _requestFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      _controller.selection =
          TextSelection(baseOffset: 0, extentOffset: _controller.text.length);
    });
  }

  void _show() {
    _dirty = false;
    _resync = false;
    final text = widget.format(widget.value);
    if (_controller.text != text) _controller.text = text;
  }

  void _commit() {
    if (!_dirty) return;
    // `tryParseLocale`: الأرقامُ العربيّةُ وفاصلتُها مقبولة.
    final parsed = NumberUtils.tryParseLocale(_controller.text);
    if (parsed == null || !widget.accepts(parsed)) {
      _show();
      return;
    }
    // المكتوبُ يُثبَّت ولو ساوى المعروض: المعروضُ قد يكون محصوراً (خصمٌ أكبرُ
    // من السطر) والمخزَّنُ غيرَه.
    _dirty = false;
    _resync = true;
    _controller.text = widget.format(parsed);
    widget.onCommit(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final locked = widget.lockedReason;
    final field = TextField(
      key: widget.fieldKey,
      controller: _controller,
      focusNode: _focus,
      readOnly: locked != null,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.done,
      inputFormatters: widget.inputFormatters,
      textAlign: widget.textAlign,
      style: widget.style,
      // القفلُ داخلَ زخرفةِ الحقل: لا يغيّر عرضَ الحقل عن نظيره في المبيعات.
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        prefixIconConstraints: const BoxConstraints(),
        prefixIcon: locked == null
            ? null
            : Padding(
                padding: const EdgeInsetsDirectional.only(end: 4),
                child: Icon(PhosphorIconsBold.lockSimple,
                    key: widget.lockKey,
                    size: IconScale.micro,
                    color: Theme.of(context).disabledColor),
              ),
      ),
      onChanged: (_) => _dirty = true,
      onSubmitted: (_) => _commit(),
      onTapOutside: (_) => _focus.unfocus(),
      onTap: locked == null
          ? null
          : () => _tooltip.currentState?.ensureTooltipVisible(),
    );
    if (locked == null) return field;
    return Tooltip(key: _tooltip, message: locked, child: field);
  }
}
