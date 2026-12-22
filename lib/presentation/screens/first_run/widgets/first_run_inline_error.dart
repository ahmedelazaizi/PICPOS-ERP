// سطرُ خطأٍ ملتصقٌ بعنصرٍ ليس حقلَ نصّ (بطاقتا العملة · مدّةُ الأوفلاين): أيقونةٌ
// ونصٌّ بلون الخطأ كما يظهر تحت `FirstRunField`، يُعلَن لقارئ الشاشة.
// الرسالةُ تأتي من `FirstRunFieldErrorScope` بمفتاح العنصر المسؤول.
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../first_run_issue_fields.dart';

/// رسالةُ الخطأ لعنصرٍ مفتاحُه [fieldKey] في النطاق الحاليّ، أو `null`.
String? firstRunInlineErrorFor(BuildContext context, String fieldKey) =>
    FirstRunFieldErrorScope.messageFor(context, ValueKey<String>(fieldKey));

class FirstRunInlineError extends StatelessWidget {
  const FirstRunInlineError({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final color = context.picposIsDark ? AppColors.error : AppColors.errorDark;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Semantics(
        liveRegion: true,
        label: message,
        excludeSemantics: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(Icons.error_outline, size: 16, color: color),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  height: 1.5,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
