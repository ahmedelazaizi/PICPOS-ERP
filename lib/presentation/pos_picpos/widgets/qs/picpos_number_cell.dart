// خليّةُ الأرقام في جدول السلّة (منقولةٌ من `picpos_items_table.dart` لسقف
// الحجم)، وزرّا + و− حول خانة الكمية.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/i18n/tr.dart';
import '../../../../core/utils/number_utils.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../picpos_numeric_keypad_dialog.dart';
import '../picpos_pos_text.dart';

/// خطوةُ زرَّي + و− (وحدةُ بيعٍ واحدة، والوزنُ 1.000).
const double kPicPosQtyStep = 1.0;

/// الكمية بعد ضغطة، أو `null` إن كانت ستنزل إلى الصفر فأقلّ (الحذفُ بزرّه).
double? picposSteppedQuantity(double current, int direction) {
  final next = NumberUtils.roundCurrency(current + direction * kPicPosQtyStep);
  return next > 0 ? next : null;
}

/// «−  [الكمية]  +» من اليسار إلى اليمين في اللغتين (+ على اليمين كما في
/// التصميم) — الزرّان يمرّان بفحص صلاحية الخانة نفسِه في المنادي.
class PicPosQtyStepper extends StatelessWidget {
  const PicPosQtyStepper({
    super.key,
    required this.index,
    required this.quantity,
    required this.scale,
    required this.onStep,
    required this.child,
  });

  final int index;
  final double quantity;
  final double scale;

  /// `+1` أو `-1`.
  final ValueChanged<int> onStep;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final side = (box.maxWidth * 0.22).clamp(14.0, 30.0);
        Widget button(int direction) => SizedBox(
              width: side,
              height: double.infinity,
              child: Tooltip(
                message: direction > 0
                    ? tr('زيادة {p0}', {'p0': kPicPosQtyStep.toInt()})
                    : tr('إنقاص {p0}', {'p0': kPicPosQtyStep.toInt()}),
                child: InkWell(
                  key: ValueKey(
                      '${direction > 0 ? 'qty-plus' : 'qty-minus'}-$index'),
                  canRequestFocus: false,
                  onTap: picposSteppedQuantity(quantity, direction) == null
                      ? null
                      : () => onStep(direction),
                  child: Icon(
                    direction > 0
                        ? PhosphorIconsBold.plus
                        : PhosphorIconsBold.minus,
                    size: 13 * scale,
                    color: picposSteppedQuantity(quantity, direction) == null
                        ? context.picposHairline
                        : context.picposText,
                  ),
                ),
              ),
            );
        return Row(
          textDirection: TextDirection.ltr,
          children: [
            button(-1),
            Expanded(child: child),
            button(1),
          ],
        );
      },
    );
  }
}

/// An inline numeric cell. Commits on submit or on losing focus; reverts to
/// the model value if the text can't be parsed, so a half-typed entry can
/// never write a garbage number into the cart.
///
/// **الضغط عليها بيفتح كيبورد رقمي** ([PicPosNumericKeypadDialog]) في الوضعين
/// اللمسي والعادي — والتحرير السطري بالكيبورد الفيزيائي (Tab ثم كتابة) يفضل
/// شغال زي ما هو، فالكاشير على ديسكتوب ما بيخسرش سرعته.
class PicPosNumberCell extends StatefulWidget {
  final double value;
  final int decimals;
  final bool trim;
  final double scale;
  final ValueChanged<double> onSubmitted;

  /// عنوان الكيبورد — يعرّف الكاشير خانة إيه اللي بيعدّلها بعد ما الديالوج
  /// يغطي الصف.
  final String label;

  /// نطاق التحقّق داخل الكيبورد. لازم يطابق شرط [onSubmitted].
  final double? min;
  final double? max;
  final String? suffix;

  /// بعد قفل الكيبورد بقيمة مؤكَّدة — الشاشة بترجّع الفوكس للباركود.
  final VoidCallback? onEditComplete;

  /// هل يملك المستخدمُ صلاحيةَ تعديل هذه الخانة؟
  ///
  /// `false` ⇒ الخانةُ معطَّلةٌ بصرياً ولا تُكتَب مباشرةً، واللمسُ يستأذن
  /// **قبل** فتح الكيبورد. وهذا طلبُ المالك الصريح: «إظهارٌ وإخفاء، لا رفضٌ
  /// بعد الجهد».
  final bool canEdit;

  /// يُستدعى عند لمس خانةٍ معطَّلة — يطلب موافقةَ مسؤولٍ ويعيد نتيجتَها.
  final Future<bool> Function() requestAccess;

  const PicPosNumberCell({
    super.key,
    required this.value,
    required this.decimals,
    this.trim = true,
    required this.scale,
    required this.onSubmitted,
    required this.label,
    required this.canEdit,
    required this.requestAccess,
    this.min,
    this.max,
    this.suffix,
    this.onEditComplete,
  });

  @override
  State<PicPosNumberCell> createState() => _PicPosNumberCellState();
}

class _PicPosNumberCellState extends State<PicPosNumberCell> {
  late final TextEditingController _controller =
      TextEditingController(text: _format(widget.value));
  late final FocusNode _focus = FocusNode();

  String _format(double v) {
    final s = v.toStringAsFixed(widget.decimals);
    // Trim trailing zeros so "1.00" shows as "1" — a cashier reads the
    // column dozens of times a minute.
    return widget.trim && s.contains('.')
        ? s.replaceFirst(RegExp(r'\.?0+$'), '')
        : s;
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  void _commit() {
    final parsed = NumberUtils.tryParseLocale(_controller.text.trim());
    if (parsed == null) {
      _controller.text = _format(widget.value);
      return;
    }
    if (parsed != widget.value) widget.onSubmitted(parsed);
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// يفتح الكيبورد الرقمي. `unfocus()` الأول مقصود: في الوضع اللمسي الفوكس على
  /// الخانة بيرفع `TouchKeyboardOverlay` العام كمان، فبقى فيه كيبوردين على
  /// الشاشة. بنسيب الفوكس قبل ما نفتح الديالوج فيبقى واحد بس.
  Future<void> _openKeypad() async {
    _focus.unfocus();
    // الاستئذانُ **قبل** الكيبورد: بلا هذا يكتب الكاشيرُ الرقمَ ثم يُرفض.
    if (!widget.canEdit) {
      final granted = await widget.requestAccess();
      if (!mounted) return;
      if (!granted) {
        widget.onEditComplete?.call();
        return;
      }
      // الموافقةُ محفوظةٌ في `ManagerApprovalCache` ويستهلكها `onSubmitted`،
      // فلا يُسأل المسؤولُ مرّتين للتعديل الواحد.
    }
    final v = await PicPosNumericKeypadDialog.show(
      context,
      title: widget.label,
      initialValue: widget.value,
      decimals: widget.decimals,
      min: widget.min,
      max: widget.max,
      suffix: widget.suffix,
    );
    if (!mounted) return;
    if (v != null) {
      _controller.text = _format(v);
      widget.onSubmitted(v);
    }
    // بيتنادى في حالتي التأكيد والإلغاء: الفوكس ضاع مع فتح الديالوج في
    // الحالتين، فالباركود لازم يرجع يشتغل في الحالتين.
    widget.onEditComplete?.call();
  }

  /// الهامشُ الخارجيُّ وهامشُ الحقل وفجوةُ إطاره ومكانُ المؤشّر.
  static const double _insets = 20;

  /// الخطُّ يصغر حتى يظهر الرقمُ كاملاً: `0.950` المقصوصُ يُقرأ `0.95`.
  TextStyle _fitted(TextStyle style, double width) {
    final painter = TextPainter(
      text: TextSpan(
          text: _format(widget.value),
          // الحقلُ يدمج نمطَه في نمط السمة، ومنه عائلةُ الخط.
          style: Theme.of(context).textTheme.bodyLarge?.merge(style) ?? style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final needed = painter.width;
    painter.dispose();
    final room = width - _insets;
    if (needed <= room || room <= 0) return style;
    return style.copyWith(fontSize: style.fontSize! * room / needed);
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, box) => _field(context, box.maxWidth));

  Widget _field(BuildContext context, double width) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        textAlign: TextAlign.center,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩.,٫،]')),
        ],
        style: _fitted(
            PicPosText.v(context, 13 * widget.scale,
                color: widget.canEdit ? null : context.picposMuted),
            width),
        // `readOnly` لا `enabled: false`: المعطَّلُ لا يستقبل `onTap` أصلاً،
        // فيضيع بابُ موافقة المسؤول. والقراءةُ فقط تمنع الكتابةَ المباشرة
        // (‏كيبورد فيزيائيّ) وتُبقي اللمسَ يستأذن.
        readOnly: !widget.canEdit,
        decoration: InputDecoration(
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          border: const OutlineInputBorder(),
          filled: true,
          // أرضيّةُ الحقل — لا نصَّه: القابلُ للتحرير يأخذ سطحَ البطاقة،
          // والمعطَّلُ يأخذ لونَ الحدّ. وكلاهما يتبع الوضعَ الآن.
          fillColor:
              widget.canEdit ? context.picposCard : context.picposHairline,
        ),
        onTap: _openKeypad,
        onSubmitted: (_) => _commit(),
      ),
    );
  }
}
