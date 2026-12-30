import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/foreign_restore_provider.dart';
import '../../picpos_shell/picpos_dialog.dart';

/// ع-8: نسخةٌ لا يفتحها هذا الجهاز. يسأل عن رمز استردادها (أو كلمة مرور النسخة
/// المحمولة) ويجدولها. `null` = ألغى المستخدم.
Future<RestoreAttempt?> restoreForeignBackup(
    BuildContext context, WidgetRef ref, String backupPath) async {
  final restore = ref.read(restoreForeignBackupProvider);
  final first = await restore(backupPath);
  if (!first.needsSecret || !context.mounted) return first;
  return showDialog<RestoreAttempt>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _RestoreSecretDialog(
      byPassword: first == RestoreAttempt.needsPassword,
      submit: (secret) => restore(backupPath, secret: secret),
    ),
  );
}

/// ما بعد التجهيز، أو سببُ الرفض. حوارٌ لا إشعار: النصُّ خطواتٌ تُقرأ. ولا شيء
/// حين تكون [result] `null` (ألغى المستخدم).
Future<void> showForeignRestoreResult(
    BuildContext context, RestoreAttempt? result) async {
  final lines = switch (result) {
    RestoreAttempt.scheduled => [
        tr('تم تجهيز الاستعادة. أغلق البرنامج وأعد تشغيله لتطبيقها.'),
        tr('بعد التشغيل ادخل بمستخدمي النسخة وكلمات مرورهم.'),
        tr('مفتاح التفعيل مربوط بالجهاز. اطلب من الدعم الفني مفتاحاً جديداً لهذا الجهاز من الإعدادات ← عن البرنامج.'),
        tr('لهذا الجهاز رمز استرداد خاص به، ورمز الجهاز القديم لا يفتح نسخه الجديدة. احفظه من شاشة النسخ الاحتياطي.'),
      ],
    RestoreAttempt.noKeyInfo => [
        tr('أُخذت هذه النسخة على جهاز آخر، وملف مفتاحها ليس بجانبها.'),
        tr('انسخ معها الملف الذي ينتهي اسمه بـ .keyinfo.json من المجلد نفسه ثم أعد المحاولة. إن لم يوجد فهي لا تُستعاد إلا على جهازها.'),
      ],
    RestoreAttempt.deviceBound => [
        tr('هذه النسخة مشفّرة بمفتاح الجهاز الذي أُخذت عليه، ولا تُستعاد إلا عليه.'),
      ],
    RestoreAttempt.newerVersion => [
        tr('هذه النسخة من إصدار أحدث من البرنامج. حدّث البرنامج ثم أعد المحاولة.'),
      ],
    RestoreAttempt.damaged => [
        tr('ملف النسخة تالف أو ليس نسخة من هذا البرنامج. جرّب نسخة أخرى.'),
      ],
    _ => const <String>[],
  };
  if (lines.isEmpty) return;
  final ready = result == RestoreAttempt.scheduled;
  if (!ready) lines.add(tr('البيانات الحالية لم تتغيّر.'));
  final tint = ready ? AppColors.success : AppColors.error;
  await showDialog<void>(
    context: context,
    builder: (ctx) => PicPosDialog(
      key: const Key('foreign_restore_result'),
      icon: ready ? PhosphorIconsBold.checkCircle : PhosphorIconsBold.warning,
      accent: tint,
      title: ready ? tr('نسخة من جهاز آخر') : tr('لم تُستعد النسخة'),
      width: 560,
      primaryAction: PicPosDialogAction(
        label: tr('حسناً'),
        color: tint,
        onPressed: () => Navigator.pop(ctx),
      ),
      body: [
        for (final line in lines)
          Text(line, style: const TextStyle(height: 1.6)),
      ],
    ),
  );
}

class _RestoreSecretDialog extends StatefulWidget {
  const _RestoreSecretDialog({required this.byPassword, required this.submit});

  final bool byPassword;
  final Future<RestoreAttempt> Function(String secret) submit;

  @override
  State<_RestoreSecretDialog> createState() => _RestoreSecretDialogState();
}

class _RestoreSecretDialogState extends State<_RestoreSecretDialog> {
  final _secret = TextEditingController();
  bool _busy = false;
  bool _wrong = false;

  @override
  void dispose() {
    _secret.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    // كلمةُ المرور كما كُتبت: المسافةُ جزءٌ منها. والرمزُ يُطبَّع عند فكّه.
    if (_busy || _secret.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _wrong = false;
    });
    final result = await widget.submit(_secret.text);
    if (!mounted) return;
    if (result == RestoreAttempt.wrongSecret) {
      setState(() {
        _busy = false;
        _wrong = true;
      });
      return;
    }
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final byPassword = widget.byPassword;
    return PopScope(
      canPop: !_busy,
      child: PicPosDialog(
        key: const Key('foreign_restore_dialog'),
        icon: PhosphorIconsBold.key,
        accent: AppColors.warning,
        title: tr('نسخة من جهاز آخر'),
        width: 560,
        onCancel: _busy ? null : () => Navigator.pop(context),
        primaryAction: PicPosDialogAction(
          label: tr('استعادة النسخة'),
          color: AppColors.warning,
          busy: _busy,
          onPressed: _busy || _secret.text.trim().isEmpty ? null : _submit,
        ),
        body: [
          Text(
            byPassword
                ? tr('هذه نسخة محمولة. اكتب كلمة المرور التي صُدّرت بها.')
                : tr('هذه النسخة مشفّرة بمفتاح جهاز آخر. اكتب رمز الاسترداد الذي عرضه البرنامج على ذلك الجهاز.'),
            style: const TextStyle(height: 1.6),
          ),
          TextField(
            key: const Key('foreign_restore_secret'),
            controller: _secret,
            enabled: !_busy,
            autofocus: true,
            obscureText: byPassword,
            textDirection: TextDirection.ltr,
            onChanged: (_) => setState(() => _wrong = false),
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: byPassword ? tr('كلمة المرور') : tr('رمز الاسترداد'),
              hintText: byPassword
                  ? null
                  : List.filled(8, 'XXXX').join('-'),
              errorMaxLines: 3,
              errorText: !_wrong
                  ? null
                  : byPassword
                      ? tr('كلمة المرور لا تفتح هذه النسخة. لم يتغيّر شيء في بياناتك.')
                      : tr('رمز الاسترداد لا يفتح هذه النسخة. تأكد أنه رمز الجهاز الذي أُخذت عليه. لم يتغيّر شيء في بياناتك.'),
            ),
          ),
          Text(
            tr('مفتاح التفعيل لا ينتقل مع النسخة: يحتاج هذا الجهاز مفتاحاً جديداً من الدعم الفني.'),
            style: const TextStyle(fontSize: FontScale.caption, height: 1.6),
          ),
        ],
      ),
    );
  }
}
