import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/tr.dart';
import '../../core/permissions/permission_codes.dart';
import '../../core/widgets/app_toast.dart';
import '../../data/providers/auth_providers.dart' show hasPermissionProvider;
import '../../services/sync/host_epoch_follow.dart';

/// خ-1: الرئيسي استعاد نسخة، فالمزامنة على هذا الجهاز موقوفة. يبقى الشريط حتى
/// يراجع المدير من «إدارة المزامنة»، ولا يُخفى باليد.
class HostRestoredBanner extends StatelessWidget {
  const HostRestoredBanner({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
        valueListenable: HostEpochFollow.instance.pending,
        builder: (context, waiting, _) {
          if (waiting == null) return const SizedBox.shrink();
          final scheme = Theme.of(context).colorScheme;
          return Material(
            color: scheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
              child: Row(children: [
                Icon(Icons.sync_problem, color: scheme.onErrorContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('استُعيدت نسخة احتياطية على الجهاز الرئيسي. البيع هنا مستمر ويُحفظ على هذا الجهاز، وعمليات الطاولات والبيع بنقاط الولاء متوقفة، والمزامنة موقوفة حتى يراجعها المدير من «إدارة المزامنة».'),
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                        color: scheme.onErrorContainer,
                        fontWeight: FontWeight.w600),
                  ),
                ),
              ]),
            ),
          );
        },
      );
}

/// زرّا المراجعة أعلى «إدارة المزامنة». لمن يملك النسخ الاحتياطي والاستعادة.
class HostRestoredPanel extends ConsumerStatefulWidget {
  const HostRestoredPanel({super.key, this.recover});

  /// للاختبار؛ الافتراضي [HostEpochFollow.recover].
  final Future<HostRestoreReport> Function({bool resend})? recover;

  @override
  ConsumerState<HostRestoredPanel> createState() => _HostRestoredPanelState();
}

class _HostRestoredPanelState extends ConsumerState<HostRestoredPanel> {
  bool _working = false;

  Future<void> _run({required bool resend}) async {
    setState(() => _working = true);
    try {
      final recover = widget.recover ?? HostEpochFollow.instance.recover;
      final r = await recover(resend: resend);
      if (!mounted) return;
      AppToast.show(
        context,
        resend
            ? tr('عادت المزامنة. يُعاد إرسال {p0} حركة، و{p1} تنتظر مراجعتك في «الصادر» و«التعارضات».',
                {'p0': r.resent, 'p1': r.toReview})
            : tr('عادت المزامنة دون إعادة إرسال.'),
        type: ToastType.success,
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.show(
        context,
        tr('لم تكتمل المراجعة ولم يتغير شيء: {e}. تأكد أن الجهاز الرئيسي يعمل وأنك مسجل الدخول ثم أعد المحاولة.',
            {'e': e}),
        type: ToastType.error,
      );
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _confirmSkip() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(tr('المتابعة دون إعادة إرسال')),
          content: Text(tr(
              'اختر هذا إن كان الجهاز مربوطاً الآن برئيسي آخر. ما أُرسل من هنا ولا يوجد على الرئيسي لن يُعاد إرساله، ويُسجَّل في «التعارضات».')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('إلغاء'))),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('متابعة'))),
          ],
        ),
      ),
    );
    if (sure == true) await _run(resend: false);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
        valueListenable: HostEpochFollow.instance.pending,
        builder: (context, waiting, _) {
          if (waiting == null) return const SizedBox.shrink();
          final allowed = ref
                  .watch(hasPermissionProvider(PermissionCodes.settingsBackup))
                  .value ??
              false;
          final scheme = Theme.of(context).colorScheme;
          return Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            color: scheme.errorContainer,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('الجهاز الرئيسي يعمل على نسخة احتياطية مستعادة. ما أُرسل من هنا بعد أخذها قد لا يكون فيه. المراجعة تسأله عن كل حركة، وتعيد إرسال الغائب الذي يستطيع منع تكراره، وتضع الباقي أمامك لتقارنه.'),
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
                const SizedBox(height: 8),
                Text(
                  tr('يرفض الرئيسي إعادة ثلاثة أنواع، فتبقى في «الصادر» بسبب رفضها لتُدخل عليه يدوياً: فواتير الطاولات، والبيع الذي احتاج موافقة مدير، وإلغاء فاتورة نفّذه مستخدم غير الذي يراجع الآن.'),
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
                const SizedBox(height: 8),
                if (!allowed)
                  Text(
                    tr('المراجعة لمن يملك صلاحية النسخ الاحتياطي والاستعادة.'),
                    style: TextStyle(
                        color: scheme.onErrorContainer,
                        fontWeight: FontWeight.w600),
                  )
                else
                  Wrap(spacing: 8, children: [
                    FilledButton(
                      onPressed: _working ? null : () => _run(resend: true),
                      child: Text(_working
                          ? tr('جارٍ المراجعة...')
                          : tr('مراجعة وإعادة إرسال الغائب')),
                    ),
                    TextButton(
                      onPressed: _working ? null : _confirmSkip,
                      child: Text(tr('المتابعة دون إعادة إرسال')),
                    ),
                  ]),
              ],
            ),
          );
        },
      );
}
