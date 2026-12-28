// أجزاءُ جسم الحوار: الحقلُ والاختيارُ والتنبيهُ والملخّصُ والصفّ.
//
// فُصلت عن `picpos_dialog.dart` بسقف حجم الملفّات، ويُعاد تصديرُها منه فلا يتغيّر
// استيرادُ أحد.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/picpos_metrics.dart';
import '../../core/theme/picpos_theme.dart';
import 'b/picpos_b_tokens.dart';
import 'picpos_surface.dart';
/// لونُ النصِّ الخافت — `--muted` في الوضعين.
Color picposDialogMuted(BuildContext context) => context.picposMuted;

/// لونُ الحقل — `--field` في الوضعين.
Color picposDialogField(BuildContext context) =>
    Theme.of(context).inputDecorationTheme.fillColor ??
    (Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF18243A)
        : PicPosTheme.lightFieldFill);

/// حقلٌ معنوَنٌ على نمط الحوار — عنوانٌ خافتٌ ثمّ صندوقُ الحقل.
class PicPosDialogField extends StatelessWidget {
  const PicPosDialogField({
    super.key,
    required this.label,
    required this.child,
    this.required = false,
    this.boxed = true,
    this.height,
  });

  final String label;
  final Widget child;

  /// نجمةٌ حمراءُ بجانب العنوان — كما في التصميم.
  final bool required;

  /// `false` حين يرسم الابنُ إطارَه بنفسه (‏`DropdownButtonFormField` مثلاً).
  final bool boxed;

  /// `null` ⇒ ارتفاعُ حقل التصميم: ٣٦ في B و٤٢ في القديم.
  final double? height;

  @override
  Widget build(BuildContext context) {
    final metrics = PicPosMetrics.of(context);
    final muted = picposDialogMuted(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: metrics.dialogLabelSize,
                  fontWeight: FontWeight.w700,
                  color: muted,
                ),
              ),
            ),
            if (required)
              Text(
                ' *',
                style: TextStyle(
                  fontSize: metrics.dialogLabelSize,
                  fontWeight: FontWeight.w700,
                  color: AppColors.error,
                ),
              ),
          ],
        ),
        const SizedBox(height: 5),
        if (boxed)
          Container(
            height: height ?? metrics.dialogFieldHeight,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            decoration: BoxDecoration(
              color: picposDialogField(context),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: AlignmentDirectional.centerStart,
            child: child,
          )
        else
          child,
      ],
    );
  }
}

/// بلاطةُ اختيارٍ — طريقةُ الدفع في التصميم، وأيُّ اختيارٍ متبادلٍ غيرِها.
class PicPosDialogChoice extends StatelessWidget {
  const PicPosDialogChoice({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.accent = AppColors.primary,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = picposDialogMuted(context);
    return Material(
      color: selected ? accent.withValues(alpha: .10) : Colors.transparent,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          height: 44,
          decoration: BoxDecoration(
            border: Border.all(
              color: selected ? accent : theme.dividerColor,
              width: 1.5,
            ),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: selected ? accent : muted),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.bodySmall,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                    color: selected
                        ? accent
                        : theme.textTheme.bodyMedium?.color,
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

/// شريطُ تنبيهٍ ملوّنٌ بمعناه — أعلى جسمِ الحوار.
class PicPosDialogBanner extends StatelessWidget {
  const PicPosDialogBanner({
    super.key,
    required this.icon,
    required this.text,
    required this.color,
  });

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        border: Border.all(color: color.withValues(alpha: .35)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 19, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: FontScale.compat125,
                fontWeight: FontWeight.w800,
                color: color,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// صندوقُ ملخّصٍ — أسطرُ «مفتاح ← قيمة» بإطارٍ واحد.
class PicPosDialogSummary extends StatelessWidget {
  const PicPosDialogSummary({super.key, required this.rows});

  /// القيمةُ تحمل لونَها: أحمرُ لمتبقٍّ، أخضرُ لمسدَّد، وهكذا.
  final List<({String label, String value, Color? color})> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = picposDialogMuted(context);
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(11),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < rows.length; i++)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                border: i == rows.length - 1
                    ? null
                    : Border(bottom: BorderSide(color: theme.dividerColor)),
              ),
              // قيمةٌ لا يسعها السطرُ (بيانُ قيدٍ طويل) تنزل تحت مفتاحها.
              child: Wrap(
                spacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    rows[i].label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: FontScale.micro,
                      fontWeight: FontWeight.w600,
                      color: muted,
                    ),
                  ),
                  Text(
                    rows[i].value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: FontScale.compat125,
                      fontWeight: FontWeight.w800,
                      color: rows[i].color ?? theme.textTheme.bodyLarge?.color,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// صفٌّ من حقولٍ متساويةِ الحصص — `grid-template-columns` في التصميم.
///
/// ينكسر رأسيّاً تحت [breakpoint] بدل أن يسحق الحقولَ إلى عرضٍ لا يُقرأ.
class PicPosDialogRow extends StatelessWidget {
  const PicPosDialogRow({
    super.key,
    required this.children,
    this.flex = const [],
    this.gap = 12,
    this.breakpoint = 520,
  });

  final List<Widget> children;

  /// حصصٌ اختياريّة — `[1, 2]` يعني الثاني ضعفَ الأوّل. وفارغةٌ ⇒ التساوي.
  final List<int> flex;

  final double gap;
  final double breakpoint;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth < breakpoint) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) SizedBox(height: gap),
                children[i],
              ],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) SizedBox(width: gap),
              Expanded(flex: i < flex.length ? flex[i] : 1, child: children[i]),
            ],
          ],
        );
      },
    );
  }
}

/// سؤالٌ في مكان التذييل (`.dlg-ask`): يُمرَّر إلى `PicPosDialog.ask` فيحلّ محلَّ
/// الأزرار، بدل حوارٍ ثانٍ فوق الحوار.
class PicPosDialogAsk extends StatelessWidget {
  const PicPosDialogAsk({
    super.key,
    required this.title,
    required this.actions,
    this.message,
  });

  final String title;
  final String? message;

  /// التراجعُ أوّلاً ثمّ المنفِّذ.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
    decoration: BoxDecoration(
      color: context.picposToneFill(PicPosTone.warn),
      border: Border(
        top: BorderSide(color: context.picposToneBorder(PicPosTone.warn)),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: FontScale.compat135,
            fontWeight: FontWeight.w800,
            color: context.picposText,
          ),
        ),
        if (message != null)
          Text(
            message!,
            style: TextStyle(
              fontSize: FontScale.compat125,
              height: 1.5,
              fontWeight: FontWeight.w600,
              color: context.picposText,
            ),
          ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Wrap(spacing: 8, runSpacing: 8, children: actions),
        ),
      ],
    ),
  );
}