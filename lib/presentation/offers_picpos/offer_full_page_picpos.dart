// إطارُ صفحةٍ كاملةٍ لنموذج «الخصومات والعروض» (إنشاءٌ وتعديل).
//
// طلبُ الشركة ص2 رقم 06: «فتح الشاشة بمساحة عرض كاملة بدل نافذة صغيرة».
// كان النموذجُ `PicPosDialog` بسقفِ عرض 700 فيظهر نافذةً صغيرةً وسط الشاشة.
// هنا يملأ كاملَ مساحةِ العرض (`Dialog.fullscreen`) بالهويّة نفسِها:
// رأسٌ بأيقونة، جسمٌ يتمرّر، وتذييلُ أزرار.
//
// ⚠️ واجهتُه تطابق ما يستعمله النموذجُ من `PicPosDialog` (العنوان والجسم
// والإجراء الأساسيّ والإلغاء) كي يبقى منطقُ العروض نفسُه بلا مساس.
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../picpos_shell/picpos_dialog.dart';

class OfferFullPagePicPos extends StatelessWidget {
  const OfferFullPagePicPos({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    required this.onCancel,
    this.subtitle,
    this.primaryAction,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final List<Widget> body;
  final VoidCallback onCancel;
  final PicPosDialogAction? primaryAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = picposDialogMuted(context);
    final action = primaryAction;
    return Directionality(
      textDirection: Directionality.of(context),
      child: Dialog.fullscreen(
        backgroundColor: theme.scaffoldBackgroundColor,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
              decoration: BoxDecoration(
                color: theme.cardColor,
                border: Border(bottom: BorderSide(color: theme.dividerColor)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(icon, size: 19, color: AppColors.primary),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FontScale.title,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: FontScale.micro,
                              fontWeight: FontWeight.w600,
                              color: muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: onCancel,
                    icon: Icon(PhosphorIconsBold.x, size: IconScale.small, color: muted),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < body.length; i++) ...[
                      if (i > 0) const SizedBox(height: 13),
                      body[i],
                    ],
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
              decoration: BoxDecoration(
                color: theme.cardColor,
                border: Border(top: BorderSide(color: theme.dividerColor)),
              ),
              child: Wrap(
                spacing: 9,
                runSpacing: 9,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (action != null)
                    SizedBox(
                      height: 40,
                      child: ElevatedButton.icon(
                        onPressed: action.onPressed,
                        icon: action.busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Icon(action.icon, size: IconScale.small),
                        label: Text(
                          action.label,
                          style: const TextStyle(
                            fontSize: FontScale.compat135,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  TextButton(
                    onPressed: onCancel,
                    child: Text(
                      tr('إلغاء'),
                      style: TextStyle(
                        fontSize: FontScale.compat125,
                        fontWeight: FontWeight.w700,
                        color: muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
