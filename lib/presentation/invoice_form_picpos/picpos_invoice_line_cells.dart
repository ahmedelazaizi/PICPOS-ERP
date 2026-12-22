// ودجتاتُ خلايا سطر الفاتورة (حقلُ الكمّيّة وحبّةُ الضريبة) — نُقلت من
// picpos_invoice_lines.dart (سقفُ حجم الملف). لا تغييرَ في سلوكها إلّا
// ocusTicket في _QtyField (انتقالُ التركيز إلى كمّيّة آخر صنفٍ أُضيف).
part of 'picpos_invoice_form.dart';

/// حقلُ الكمّيّة — يُكتب ويُنقَر.
///
/// ── بلاغُ المالك (2026-08-23) ─────────────────────────────────────────────
/// «الكمّيّةُ لا تُكتب في فاتورة جديدة» — كانت `Text` بين زرَّي `+`/`−`،
/// فإدخالُ ٥٠ يعني ٤٩ نقرة.
///
/// ── ولماذا ودجتٌ بحالةٍ لا `TextField` في مكانها ─────────────────────────
/// المتحكّمُ المبنيُّ داخل `build` — كحقلِ السعرِ المجاور — يُعاد إنشاؤه مع
/// كلّ إعادةِ رسم. وتثبيتُ الكمّيّةِ يُعيد رسمَ الصفِّ كلِّه، فالمؤشّرُ يقفز
/// ويضيع نصفُ ما كُتب. فالحالةُ هنا تملك متحكّمَها وتُزامنه من النموذج
/// **حين لا يكون الحقلُ تحت التحرير** وحدَها.
///
/// والتثبيتُ يقع على `done` **وعلى فقدِ التركيز** معاً: من كتب ٥٠ ثمّ نقر
/// خارجَ الحقلِ بلا `Enter` كان يفقد ما كتب — وهو نفسُ البلاغ من بابٍ آخر.
class _QtyField extends StatefulWidget {
  const _QtyField({
    super.key,
    required this.quantity,
    required this.onCommit,
    this.focusTicket = 0,
  });

  final double quantity;
  final ValueChanged<double> onCommit;

  /// يتغيّر (وهو > ٠) فيطلب الحقلُ التركيزَ ويحدّد نصَّه للكتابة فوقه.
  final int focusTicket;

  @override
  State<_QtyField> createState() => _QtyFieldState();
}

class _QtyFieldState extends State<_QtyField> {
  late final TextEditingController _controller;
  late final FocusNode _focus;

  /// صحيحةٌ تُعرَض بلا كسر، وكسريّةٌ تُعرَض بكسرها — الوزنُ `1.25` قائم.
  static String _format(double q) =>
      q == q.roundToDouble() ? q.toInt().toString() : q.toString();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _format(widget.quantity));
    _focus = FocusNode()
      ..addListener(() {
        if (!_focus.hasFocus) _commit();
      });
    if (widget.focusTicket > 0) _requestFocus();
  }

  void _requestFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      _controller.selection =
          TextSelection(baseOffset: 0, extentOffset: _controller.text.length);
    });
  }

  @override
  void didUpdateWidget(covariant _QtyField old) {
    super.didUpdateWidget(old);
    if (widget.focusTicket > 0 && widget.focusTicket != old.focusTicket) {
      // إضافةٌ مكرَّرةٌ زادت الكمّيّةَ: يُعرَض الجديدُ ولو كان الحقلُ مركَّزاً.
      _controller.text = _format(widget.quantity);
      _requestFocus();
    }
    // زرَّا `+`/`−` يغيّران الكمّيّةَ من خارج الحقل، فيُعرَض الجديد. أمّا
    // والمستخدمُ يكتب فلا يُنتزَع منه ما بين يديه.
    if (widget.quantity != old.quantity && !_focus.hasFocus) {
      _controller.text = _format(widget.quantity);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// يقرأ المكتوبَ ويثبّته — أو يُرجع المعروضَ إلى آخرِ قيمةٍ صحيحة.
  ///
  /// والحدُّ محفوظٌ كما كان على زرّ `−`: صفرٌ سطرٌ بلا أثرٍ ماليّ، وسالبٌ
  /// يقلب اتّجاهَ حركةِ المخزون. فما لا يُقرأ رقماً موجباً يُرفَض ويُردّ
  /// المعروضُ — ولا تُكتب قيمةٌ صامتةٌ خلفَ المستخدم.
  ///
  /// والقراءةُ بـ`tryParseLocale` لا `double.parse`: الأرقامُ العربيّةُ
  /// مقبولةٌ، و`parse` كانت ترمي عليها.
  void _commit() {
    final parsed = NumberUtils.tryParseLocale(_controller.text);
    if (parsed == null || parsed <= 0) {
      _controller.text = _format(widget.quantity);
      return;
    }
    _controller.text = _format(parsed);
    if (parsed != widget.quantity) widget.onCommit(parsed);
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      focusNode: _focus,
      textAlign: TextAlign.center,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _commit(),
      onTapOutside: (_) => _focus.unfocus(),
      style: const TextStyle(
        fontSize: FontScale.compat125,
        fontWeight: FontWeight.w800,
        fontFeatures: [ui.FontFeature.tabularFigures()],
      ),
      decoration: const InputDecoration(
        isDense: true,
        border: InputBorder.none,
        contentPadding: EdgeInsets.zero,
      ),
    );
  }
}

/// حبّةُ الضريبة — مشتعلةٌ أو مطفأة، والنسبةُ تُعرض حين تُشتعل.
class _TaxPill extends StatelessWidget {
  const _TaxPill({
    required this.enabled,
    required this.rate,
    required this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
  });

  final bool enabled;
  final double rate;

  /// النقرُ يبدّل التفعيلَ (كما كان).
  final VoidCallback onTap;

  /// النقرُ المطوَّلُ / الزرُّ الأيمنُ يفتح اختيارَ نسبةِ السطر.
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final muted = _fMuted(context);
    final on = enabled && rate > 0;
    final color = on ? AppColors.info : muted;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTap: onSecondaryTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 36, // هدفُ لمسٍ ≥36 (المرحلة 2)
          padding: const EdgeInsets.symmetric(horizontal: 9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color.withValues(alpha: .12),
            border: Border.all(color: color.withValues(alpha: .35)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                on ? PhosphorIconsBold.checkCircle : PhosphorIconsBold.prohibit,
                size: 11,
                color: color,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  // النسبةُ من الصنف أو من إعداد النظام — لا «١٤٪» مطبوعة.
                  on ? '${rate.toStringAsFixed(0)}%' : tr('بلا'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.micro,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
