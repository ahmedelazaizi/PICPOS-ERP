// شريطُ الخطوات: عمودٌ جانبيّ بأرقامٍ/علامات ✓ — الخطواتُ بعد `maxStep` معطّلة
// والضغطُ يرجع إلى أيّ خطوةٍ منجزة. تحت كلّ خطوةٍ صفحاتُها الفرعيّة (`subPages`)
// حين يزيد عددُها على واحدة؛ والقائمةُ الفرعيّةُ الفارغةُ تعني صفحةً واحدةً بلا
// عناصرَ فرعيّة. تحت 900px يتحوّل إلى سطرٍ مضغوطٍ يعرض الخطوةَ النشطةَ فقط.
import 'package:flutter/material.dart';

import '../../../../core/i18n/tr.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../picpos_shell/picpos_surface.dart';
import 'first_run_contrast.dart';

class FirstRunStepper extends StatelessWidget {
  const FirstRunStepper({
    super.key,
    required this.titles,
    required this.current,
    required this.maxStep,
    required this.onSelect,
    this.compact = false,
    this.subPages = const [],
    this.subIndex = 0,
  });

  final List<String> titles;
  final int current;
  final int maxStep;
  final ValueChanged<int> onSelect;
  final bool compact;

  /// عناوينُ الصفحات الفرعيّة لكلّ خطوة (بنفس ترتيب [titles])؛ قصيرةٌ أو فارغةٌ
  /// ⇒ لا صفحاتٍ فرعيّة. عنصرٌ بطول ≤ 1 لا يُعرض.
  final List<List<String>> subPages;

  /// الصفحةُ الفرعيّةُ النشطةُ في الخطوة الحاليّة.
  final int subIndex;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(
          tr('الخطوة {p0} من {p1} — {p2}', {
            'p0': current + 1,
            'p1': titles.length,
            'p2': titles[current],
          }),
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: context.picposText,
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < titles.length; i++) ...[
          _Item(
            index: i,
            title: titles[i],
            active: i == current,
            done: i < maxStep,
            enabled: i <= maxStep,
            onTap: () => onSelect(i),
          ),
          if (i < subPages.length && subPages[i].length > 1)
            for (var j = 0; j < subPages[i].length; j++)
              _SubItem(
                key: Key('first_run_step_${i}_sub_$j'),
                title: subPages[i][j],
                active: i == current && j == subIndex,
                done: i < current || (i == current && j < subIndex),
              ),
        ],
      ],
    );
  }
}

class _SubItem extends StatelessWidget {
  const _SubItem({
    super.key,
    required this.title,
    required this.active,
    required this.done,
  });

  final String title;
  final bool active;
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: active,
      label: title,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 46, end: 10, top: 2, bottom: 2),
        child: Row(
          children: [
            Icon(
              done ? Icons.check : Icons.circle,
              size: done ? 13 : 7,
              color: active
                  ? AppColors.primary
                  : done
                      ? AppColors.success
                      : context.picposMuted,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  color: active ? context.picposBrandInk : context.picposMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
class _Item extends StatelessWidget {
  const _Item({
    required this.index,
    required this.title,
    required this.active,
    required this.done,
    required this.enabled,
    required this.onTap,
  });

  final int index;
  final String title;
  final bool active;
  final bool done;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = context.picposBrandInk;
    final badgeColor = active
        ? AppColors.primary
        : done
            ? AppColors.success
            : context.picposHairline;
    final onBadge = firstRunOnFill(
        context, badgeColor, Theme.of(context).colorScheme.onPrimary);
    return Semantics(
      button: true,
      enabled: enabled,
      selected: active,
      label: title,
      child: InkWell(
        key: Key('first_run_step_$index'),
        borderRadius: BorderRadius.circular(10),
        onTap: enabled ? onTap : null,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: active ? AppColors.primary.withValues(alpha: 0.09) : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: badgeColor.withValues(alpha: active || done ? 1 : 0.5),
                ),
                child: done && !active
                    ? Icon(Icons.check, size: 15, color: onBadge)
                    : Text(
                        '${index + 1}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: active ? onBadge : context.picposMuted,
                        ),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                    color: !enabled
                        ? context.picposMuted
                        : active
                            ? ink
                            : context.picposText,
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
