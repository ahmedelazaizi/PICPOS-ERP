// إجراءاتُ قائمة «ملف» في المحرّر: حفظٌ باسم · إعادةُ تسمية · تصدير · استيراد.
//
// ── قاعدةُ السلامة: لا يضيع تعديلٌ بصمت ──────────────────────────────────
//  · «حفظ باسم» يكتب مستندَ المحرّر الحاليَّ (بما لم يُحفظ) في قالبٍ جديد،
//    ثمّ يفتحه؛ والأصلُ يبقى كما حُفظ آخرَ مرّة.
//  · «تصدير» يقرأ من القاعدة، فإن كانت هناك تعديلاتٌ سُئل المستخدمُ: حفظٌ ثم
//    تصدير، أو إلغاء.
//  · «استيراد» ينشئ قالباً جديداً ولا يستبدل المفتوح؛ وفتحُه اختيار، وإن كانت
//    هناك تعديلاتٌ فالفتحُ «حفظ ثم فتح».

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/template_editor_providers.dart';
import '../../../data/providers/template_io_providers.dart';
import '../../../data/providers/template_library_providers.dart';
import '../../template_io_picpos/template_io_flows.dart';
import '../../template_io_picpos/template_name_dialog.dart';

/// يحفظ المستندَ الحاليَّ في قالبٍ جديدٍ باسمٍ يختاره المستخدم ثم يفتحه.
Future<void> editorSaveAs(BuildContext context, WidgetRef ref) async {
  final s = ref.read(templateEditorProvider);
  if (s == null) return;
  final io = ref.read(templateIoServiceProvider);
  final suggestion = await io.suggestName(s.name);
  if (!context.mounted) return;
  final name = await showTemplateNameDialog(
    context,
    title: tr('حفظ باسم…'),
    initial: suggestion,
    confirmLabel: tr('حفظ باسم'),
    validate: io.validateName,
  );
  if (name == null) return;
  try {
    final id = await io.saveAs(
      sourceId: s.templateId,
      document: s.document,
      newName: name,
    );
    ref.read(templateLibraryRefreshProvider.notifier).bump();
    ref.read(selectedTemplateIdProvider.notifier).set(id);
    // فتحُ الجديد: `editorInitialStateProvider` يعيد القراءة ويبذر الحالة.
    ref.read(editorTemplateIdProvider.notifier).set(id);
    if (context.mounted) {
      AppToast.show(
        context,
        tr('حُفظ باسم «{p0}» — وفُتح القالبُ الجديد', {'p0': name}),
        type: ToastType.success,
      );
    }
  } catch (e) {
    if (context.mounted) {
      AppToast.show(
        context,
        tr('تعذّر الحفظ باسم: {e}', {'e': e}),
        type: ToastType.error,
      );
    }
  }
}

/// إعادةُ التسمية تُحفظ فوراً (لا تنتظر «حفظ») وتُحدّث العنوان.
Future<void> editorRename(BuildContext context, WidgetRef ref) async {
  final s = ref.read(templateEditorProvider);
  if (s == null) return;
  final name = await renameTemplateFlow(
    context,
    ref,
    id: s.templateId,
    currentName: s.name,
  );
  if (name != null) ref.read(templateEditorProvider.notifier).setName(name);
}

/// يصدّر **الحالةَ الحاليّةَ**: يعرض الحفظَ أوّلاً إن كانت هناك تعديلات.
Future<void> editorExport(
  BuildContext context,
  WidgetRef ref, {
  required Future<void> Function() onSave,
}) async {
  final s = ref.read(templateEditorProvider);
  if (s == null) return;
  if (s.isDirty) {
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(tr('تعديلات غير محفوظة')),
          content: Text(
            tr('يُصدَّر القالبُ كما حُفظ. احفظ تعديلاتك أولاً ليشملها الملف.'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('إلغاء')),
            ),
            FilledButton(
              key: const Key('editor-export-save-first'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('حفظ وتصدير')),
            ),
          ],
        ),
      ),
    );
    if (save != true) return;
    await onSave();
    if (ref.read(templateEditorProvider)?.isDirty ?? true) return; // فشل الحفظ
  }
  if (!context.mounted) return;
  await exportTemplateFlow(context, ref, id: s.templateId, name: s.name);
}

/// يستورد ملفّاً كقالبٍ جديدٍ ويعرض فتحَه — لا يستبدل المفتوحَ بصمت.
Future<void> editorImport(
  BuildContext context,
  WidgetRef ref, {
  required Future<void> Function() onSave,
}) async {
  final report = await importTemplatesFlow(context, ref);
  if (report == null || !context.mounted) return;
  // الملصقُ يُفتح بقماشه من المكتبة لا من محرّر النطاقات.
  final openable = report.imported.where((t) => t.category != 'barcode');
  if (openable.isEmpty) return;
  final target = openable.first;
  final dirty = ref.read(templateEditorProvider)?.isDirty ?? false;

  final open = await showDialog<bool>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(tr('فتح القالب المستورد؟')),
        content: Text(
          dirty
              ? tr(
                  'استُورد «{p0}» كقالبٍ جديد. لديك تعديلاتٌ غير محفوظة في القالب الحالي — سيُحفظ أولاً ثم يُفتح الجديد.',
                  {'p0': target.name},
                )
              : tr('استُورد «{p0}» كقالبٍ جديد.', {'p0': target.name}),
        ),
        actions: [
          TextButton(
            key: const Key('editor-import-stay'),
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('البقاء هنا')),
          ),
          FilledButton(
            key: const Key('editor-import-open'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(dirty ? tr('حفظ وفتحه') : tr('فتحه')),
          ),
        ],
      ),
    ),
  );
  if (open != true) return;
  if (dirty) {
    await onSave();
    if (ref.read(templateEditorProvider)?.isDirty ?? true) return; // فشل الحفظ
  }
  ref.read(editorTemplateIdProvider.notifier).set(target.id);
}
