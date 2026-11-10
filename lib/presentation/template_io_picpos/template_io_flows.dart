// تدفّقاتُ إعادة التسمية والتصدير والاستيراد — مشتركةٌ بين المكتبة والمحرّر.
//
// كلُّ تدفّقٍ: حوارٌ ⇐ خدمةٌ ⇐ إبطالُ ذاكرة المكتبة ⇐ إشعارٌ بالنتيجة.
// والإخفاقُ يُقال ولا يُبتلع.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/tr.dart';
import '../../core/widgets/app_toast.dart';
import '../../data/providers/template_io_providers.dart';
import '../../data/providers/template_library_providers.dart';
import '../../domain/models/picpos_template_card.dart';
import '../../services/template_io/template_io_service.dart';
import 'template_name_dialog.dart';

/// يسأل عن اسمٍ جديدٍ ويحفظه فوراً. يُرجع الاسمَ الجديدَ أو `null`.
Future<String?> renameTemplateFlow(
  BuildContext context,
  WidgetRef ref, {
  required int id,
  required String currentName,
}) async {
  final io = ref.read(templateIoServiceProvider);
  final name = await showTemplateNameDialog(
    context,
    title: tr('إعادة تسمية القالب'),
    initial: currentName,
    confirmLabel: tr('إعادة تسمية'),
    validate: (raw) => io.validateName(raw, exceptId: id),
  );
  if (name == null) return null;
  try {
    final saved = await io.rename(id, name);
    ref.read(templateLibraryRefreshProvider.notifier).bump();
    if (context.mounted) {
      AppToast.show(
        context,
        tr('أُعيدت تسميةُ القالب إلى «{p0}»', {'p0': saved}),
        type: ToastType.success,
      );
    }
    return saved;
  } catch (e) {
    if (context.mounted) {
      AppToast.show(
        context,
        tr('تعذّرت إعادةُ التسمية: {e}', {'e': e}),
        type: ToastType.error,
      );
    }
    return null;
  }
}

/// يصدّر القالبَ المحفوظَ إلى ملف `.json`. `true` حين كُتب الملف.
Future<bool> exportTemplateFlow(
  BuildContext context,
  WidgetRef ref, {
  required int id,
  required String name,
}) async {
  try {
    final done = await ref
        .read(templateIoServiceProvider)
        .exportToFile(
          ref.read(templateFileServiceProvider),
          id: id,
          name: name,
          dialogTitle: tr('تصدير القالب'),
        );
    if (done && context.mounted) {
      AppToast.show(
        context,
        tr('صُدِّر «{p0}» بنجاح', {'p0': name}),
        type: ToastType.success,
      );
    }
    return done;
  } catch (e) {
    if (context.mounted) {
      AppToast.show(
        context,
        tr('تعذّر التصدير: {e}', {'e': e}),
        type: ToastType.error,
      );
    }
    return false;
  }
}

/// يختار ملفّاتٍ ويستوردها **قوالبَ جديدة**. يُرجع التقريرَ، أو `null` عند الإلغاء.
///
/// الأوّلُ المستوردُ يُحدَّد في المكتبة (وتُضبط المرشِّحةُ ليظهر: الملصقاتُ
/// لا تظهر في «الكل»).
Future<TemplateImportReport?> importTemplatesFlow(
  BuildContext context,
  WidgetRef ref,
) async {
  final TemplateImportReport report;
  try {
    final files = await ref
        .read(templateFileServiceProvider)
        .pickJsonFiles(dialogTitle: tr('استيراد قالب'));
    if (files.isEmpty) return null;
    report = await ref.read(templateIoServiceProvider).importFiles(files);
  } catch (e) {
    if (context.mounted) {
      AppToast.show(
        context,
        tr('تعذّر الاستيراد: {e}', {'e': e}),
        type: ToastType.error,
      );
    }
    return null;
  }

  if (report.imported.isNotEmpty) {
    final first = report.imported.first;
    ref.read(templateLibraryRefreshProvider.notifier).bump();
    ref.read(selectedTemplateIdProvider.notifier).set(first.id);
    ref
        .read(templateFilterProvider.notifier)
        .set(
          first.category == 'barcode'
              ? TemplateFilter.barcode
              : TemplateFilter.all,
        );
  }
  if (!context.mounted) return report;

  final ok = report.imported.length;
  final failed = report.errors.length;
  AppToast.show(
    context,
    ok > 0
        ? (failed == 0
              ? tr('تم استيراد {p0} قالب', {'p0': ok})
              : tr('تم استيراد {p0} قالب وتعذّر {p1}', {
                  'p0': ok,
                  'p1': failed,
                }))
        : tr('تعذّر الاستيراد: {p0}', {'p0': report.errors.first}),
    type: ok == 0
        ? ToastType.error
        : (failed == 0 ? ToastType.success : ToastType.warning),
  );
  if (failed > 0 && ok > 0) await _showErrors(context, report.errors);
  return report;
}

Future<void> _showErrors(BuildContext context, List<String> errors) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(tr('تعذّر استيراد بعض الملفات')),
          content: SizedBox(
            width: 420,
            child: ListView(
              shrinkWrap: true,
              children: [for (final e in errors) Text('• $e')],
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(tr('حسناً')),
            ),
          ],
        ),
      ),
    );
