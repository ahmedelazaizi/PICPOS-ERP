// بطاقةُ اختيارٍ بأيقونةٍ وراديو — `Semantics(selected:)` بدل aria-pressed.
// ألوانٌ من tokens PicPos (بطاقة/حدّ رفيع/حبر العلامة) تتبع الفاتح والداكن.
//
// جديدٌ اختياريٌّ (الافتراضيُّ يعيد المظهرَ القديم حرفاً):
//   • [meta]: سطرٌ صغيرٌ تحت الوصف (مثل «محلٌّ أو مطعمٌ بجهازٍ واحد»).
//   • [checkIndicator]: مؤشّرُ المحدَّد دائرةٌ مملوءةٌ بعلامة تحقّق، وحدٌّ 1.5
//     وتعبئةٌ خفيفةٌ، كما في نموذج «إعداد البدء» بدل أيقونة الراديو.
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../picpos_shell/picpos_surface.dart';

class FirstRunChoiceCard extends StatelessWidget {
  const FirstRunChoiceCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.enabled = true,
    this.meta,
    this.checkIndicator = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback? onTap;
  final bool enabled;

  /// سطرٌ إضافيٌّ اختياريٌّ تحت [subtitle]؛ `null` أو فارغٌ ⇒ لا سطر.
  final String? meta;

  /// `true` ⇒ مؤشّرُ التحقّق (نموذج A) بدل أيقونة الراديو القديمة.
  final bool checkIndicator;

  bool get _hasMeta => (meta ?? '').isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final ink = context.picposBrandInk;
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: title,
      hint: _hasMeta ? meta : null,
      child: Material(
        color: selected
            ? AppColors.primary.withValues(alpha: checkIndicator ? 0.06 : 0.08)
            : context.picposCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? ink : context.picposHairline,
            width: selected ? (checkIndicator ? 1.5 : 1.6) : (checkIndicator ? 1.5 : 1),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 24, color: selected ? ink : context.picposMuted),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: context.picposText,
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: context.picposMuted,
                          ),
                        ),
                      ],
                      if (_hasMeta) ...[
                        const SizedBox(height: 6),
                        Text(
                          meta!,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: context.picposMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (checkIndicator)
                  _CheckDot(selected: selected)
                else
                  Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 20,
                    color: selected ? ink : context.picposMuted,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// دائرةُ 22: مملوءةٌ بحبر العلامة مع ✓ عند التحديد، وإلا حلقةٌ فارغة.
class _CheckDot extends StatelessWidget {
  const _CheckDot({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? AppColors.primary : null,
        border: selected
            ? null
            : Border.all(color: context.picposMuted.withValues(alpha: 0.6), width: 1.5),
      ),
      child: selected
          ? const Icon(Icons.check, size: 14, color: AppColors.textOnPrimary)
          : null,
    );
  }
}
