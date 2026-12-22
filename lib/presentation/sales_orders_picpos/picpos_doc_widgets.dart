// لبناتُ الإدخال المشتركةُ لشاشتَي طلب البيع وعرض السعر (PicPos).
//
// لا منطقَ ماليّاً ولا قراءةَ قاعدة: مقاساتُها كلُّها من
// `PicPosInvoiceDensity` المعتمدة للفاتورة (خطّ ١٣ وارتفاع ٣٦ ومضاعفة الارتفاع
// مع مقياس الخط) وألوانُها من `PicPosSurface` — فلا نسخةَ موازية للكثافة.
import 'package:flutter/material.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/theme/app_colors.dart';
import '../invoice_form_picpos/picpos_invoice_density.dart';
import '../picpos_shell/picpos_surface.dart';

/// مبلغٌ للعرض بفاصل الآلاف: `1,235.400`. الحسابُ بثلاث خاناتٍ دائماً؛ و[digits]
/// للعرض فقط (دقّةُ العملة إن قلّت عن ثلاث — قرار المالك س-6).
String picposDocMoney(double v, {int digits = 3}) {
  final d = digits.clamp(0, 3);
  final fixed = v.abs().toStringAsFixed(d);
  final dot = fixed.indexOf('.');
  final whole = dot < 0 ? fixed : fixed.substring(0, dot);
  final frac = dot < 0 ? '' : fixed.substring(dot);
  final b = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) b.write(',');
    b.write(whole[i]);
  }
  final nonZero = fixed.replaceAll(RegExp(r'[0.]'), '').isNotEmpty;
  return '${v < 0 && nonZero ? '-' : ''}$b$frac';
}

/// مبلغٌ بلا فاصل آلاف — لحقول الإدخال القابلة للتحرير.
String picposDocMoneyPlain(double v) => v.toStringAsFixed(3);

/// الكميةُ بلا أصفارٍ زائدة: `20` و`1.333`.
String picposDocQty(double v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  var s = v.toStringAsFixed(3);
  while (s.endsWith('0')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

String picposDocDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}'
    '-${d.day.toString().padLeft(2, '0')}';

double picposDocTextScale(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1);

/// يمتدّ على [cols] عموداً داخل [PicPosDocGrid] (حقلُ الطرف يحتاج عرضاً أوسع
/// من خانةٍ عاديّة كي يتّسع رقمُ الهاتف ومؤشّرُ الائتمان).
class PicPosDocSpan extends StatelessWidget {
  const PicPosDocSpan({super.key, required this.cols, required this.child});
  final int cols;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// شبكةُ حقولٍ عددُ أعمدتها يتبع **عرضَ الحاوية** (لا النافذة) ومقياسَ الخط.
class PicPosDocGrid extends StatelessWidget {
  const PicPosDocGrid({
    super.key,
    required this.children,
    this.maxCols = 3,
    this.minColWidth = 220,
  });

  final List<Widget> children;
  final int maxCols;

  /// أدنى عرضٍ للعمود (قبل مقياس الخط).
  final double minColWidth;

  @override
  Widget build(BuildContext context) {
    final scale = picposDocTextScale(context);
    return LayoutBuilder(builder: (context, c) {
      const gap = 10.0;
      final cols = ((c.maxWidth + gap) / (minColWidth * scale + gap))
          .floor()
          .clamp(1, maxCols);
      final cw = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: 8,
        children: [
          for (final k in children)
            if (k is PicPosDocSpan)
              SizedBox(
                width: cw * (k.cols < cols ? k.cols : cols) +
                    gap * ((k.cols < cols ? k.cols : cols) - 1),
                child: k.child,
              )
            else
              SizedBox(width: cw, child: k),
        ],
      );
    });
  }
}

/// بطاقةٌ بعنوان.
class PicPosDocCard extends StatelessWidget {
  const PicPosDocCard({
    super.key,
    required this.title,
    required this.child,
    required this.density,
    this.trailing,
  });

  final String title;
  final Widget child;
  final Widget? trailing;
  final PicPosInvoiceDensity density;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: EdgeInsets.all(density.cellPad + 6),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: density.fieldText + 1,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          SizedBox(height: density.gap + 2),
          child,
        ],
      ),
    );
  }
}

/// خانةٌ بتسميةٍ فوقها. [child] هو المحتوى داخل الصندوق ذي الارتفاع الثابت.
class PicPosDocField extends StatelessWidget {
  const PicPosDocField({
    super.key,
    required this.label,
    required this.child,
    required this.density,
    this.isRequired = false,
    this.readOnly = false,
    this.note,
  });

  /// رسالةُ التحقق **تحت الحقل** (نصٌّ مع أيقونة، لا لونٌ وحده).
  final Widget? note;

  final String label;
  final Widget child;
  final PicPosInvoiceDensity density;
  final bool isRequired;

  /// قراءةٌ فقط (مربعٌ معروضٌ ولا يُعدَّل).
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final muted = context.picposMuted;
    final scale = picposDocTextScale(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text.rich(
          TextSpan(
            text: label,
            children: [
              if (isRequired)
                const TextSpan(
                  text: ' *',
                  style: TextStyle(color: AppColors.error),
                ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: density.fieldLabel,
            fontWeight: FontWeight.w700,
            color: muted,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          height: density.fieldHeightAt(scale),
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
          alignment: AlignmentDirectional.centerStart,
          decoration: BoxDecoration(
            color: readOnly
                ? context.picposField.withValues(alpha: .6)
                : context.picposField,
            border: Border.all(color: context.picposHairline),
            borderRadius: BorderRadius.circular(9),
          ),
          child: child,
        ),
        ?note,
      ],
    );
  }
}

/// نصٌّ للقراءة فقط داخل [PicPosDocField].
class PicPosDocValue extends StatelessWidget {
  const PicPosDocValue(this.text, {super.key, required this.density});
  final String text;
  final PicPosInvoiceDensity density;

  @override
  Widget build(BuildContext context) => Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: density.fieldText,
          fontWeight: FontWeight.w700,
        ),
      );
}

/// قائمةٌ منسدلة داخل [PicPosDocField]. `onChanged == null` ⇒ مقفلة.
class PicPosDocDropdown<T> extends StatelessWidget {
  const PicPosDocDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    required this.density,
    this.hint = '',
  });

  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final PicPosInvoiceDensity density;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final has = items.any((i) => i.value == value);
    return DropdownButtonHideUnderline(
      child: DropdownButton<T>(
        isExpanded: true,
        isDense: true,
        value: has ? value : null,
        hint: Text(
          hint,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: density.fieldText,
            color: context.picposMuted,
          ),
        ),
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontSize: density.fieldText,
              fontWeight: FontWeight.w600,
              color: context.picposText,
            ),
        items: items,
        onChanged: onChanged,
      ),
    );
  }
}

/// حقلُ نصٍّ بلا إطار داخل [PicPosDocField].
class PicPosDocTextInput extends StatelessWidget {
  const PicPosDocTextInput({
    super.key,
    required this.controller,
    required this.density,
    this.hint = '',
    this.enabled = true,
    this.onChanged,
    this.maxLength,
  });

  final TextEditingController controller;
  final PicPosInvoiceDensity density;
  final String hint;
  final bool enabled;
  final ValueChanged<String>? onChanged;
  final int? maxLength;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        enabled: enabled,
        onChanged: onChanged,
        maxLength: maxLength,
        style: TextStyle(
          fontSize: density.fieldText,
          fontWeight: FontWeight.w600,
        ),
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          counterText: '',
          contentPadding: EdgeInsets.zero,
          hintText: hint,
          hintStyle: TextStyle(
            fontSize: density.fieldText,
            color: context.picposMuted,
          ),
        ),
      );
}

/// تاريخٌ يُختار بالنقر داخل [PicPosDocField].
class PicPosDocDatePick extends StatelessWidget {
  const PicPosDocDatePick({
    super.key,
    required this.value,
    required this.onPicked,
    required this.density,
    this.firstDate,
    this.lastDate,
  });

  final DateTime? value;
  final ValueChanged<DateTime>? onPicked;
  final PicPosInvoiceDensity density;
  final DateTime? firstDate;
  final DateTime? lastDate;

  @override
  Widget build(BuildContext context) {
    final cb = onPicked;
    return InkWell(
      onTap: cb == null
          ? null
          : () async {
              final now = value ?? DateTime.now();
              final first = firstDate ?? DateTime(now.year - 5);
              final initial = now.isBefore(first) ? first : now;
              var last = lastDate ?? DateTime(now.year + 10);
              if (last.isBefore(initial)) last = DateTime(initial.year + 10);
              final d = await showDatePicker(
                context: context,
                initialDate: initial,
                firstDate: first,
                lastDate: last,
              );
              if (d != null) cb(d);
            },
      child: Row(
        children: [
          Icon(Icons.calendar_today_outlined,
              size: 15, color: context.picposMuted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value == null ? '' : picposDocDate(value!),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: density.fieldText,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// زرٌّ بكثافة الفاتورة (ارتفاع ٣٦/٤٤ مضاعفٌ بمقياس الخط).
class PicPosDocButton extends StatelessWidget {
  const PicPosDocButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.density,
    this.icon,
    this.primary = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final PicPosInvoiceDensity density;
  final IconData? icon;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final h = density.buttonHeightAt(picposDocTextScale(context));
    final style = (primary ? FilledButton.styleFrom : OutlinedButton.styleFrom)(
      minimumSize: Size(0, h),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
          fontSize: density.button, fontWeight: FontWeight.w700),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    );
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    final ic = icon == null ? null : Icon(icon, size: IconScale.small);
    if (primary) {
      return ic == null
          ? FilledButton(onPressed: onPressed, style: style, child: text)
          : FilledButton.icon(
              onPressed: onPressed, style: style, icon: ic, label: text);
    }
    return ic == null
        ? OutlinedButton(onPressed: onPressed, style: style, child: text)
        : OutlinedButton.icon(
            onPressed: onPressed, style: style, icon: ic, label: text);
  }
}
