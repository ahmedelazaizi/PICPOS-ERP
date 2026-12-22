// قسمُ «المساعد الذكي» في إعدادات PicPos — لمدير النظام وحدَه.
//
// ثلاثةُ مفاتيح (إعداداتٌ محلّيّة بنمط `einvoice_master`):
//   • المساعد الذكي (رئيسيّ على مستوى الشركة) — الافتراضيُّ مفعَّلٌ محلّياً.
//   • الصياغة السحابيّة — الافتراضيُّ مطفأ؛ موافقةٌ صريحة.
//   • تسجيل الأسئلة — الافتراضيُّ مطفأ؛ مع شرح لمن يُسجَّل ومن يراه.
//
// ⚠️ **لا حراسةَ هنا بل في الخدمة**: القسمُ يُخفى عن غير المدير عند الاستدعاء
// (المنشئ في الإعدادات)، لكنّ `AssistantSettingsService` يعيد فحصَ الدور عند
// كلّ كتابة ويرفض بنصٍّ يُعرَض كما هو. ولا تكتب الواجهةُ مفتاحاً بنفسها.
//
// ⚠️ **جهازُ العميل**: المفاتيحُ إعداداتُ إصدارٍ تُكتب على المضيف وتهبط؛ فعلى
// جهاز الفرع الأزرارُ معطّلةٌ ويُشرح السبب (نفسُ مسار الفوترة).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/config/assistant_gate.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../data/providers/assistant_providers.dart';
import '../../../data/providers/auth_providers.dart' show authProvider;
import '../../../services/assistant/assistant_settings_service.dart'
    show AssistantSettingsDenied;
import '../../../services/network_service.dart';
import 'settings_blocks.dart';

class AssistantSettingsBlock extends ConsumerStatefulWidget {
  const AssistantSettingsBlock({super.key});

  @override
  ConsumerState<AssistantSettingsBlock> createState() =>
      _AssistantSettingsBlockState();
}

class _AssistantSettingsBlockState
    extends ConsumerState<AssistantSettingsBlock> {
  bool _busy = false;
  String? _result;
  bool _resultOk = false;

  /// وضعُ العميل/المرآة: الإعداداتُ تُدار على المضيف.
  bool get _isClientDevice => NetworkService.instance.isBranchScopedDevice;

  Future<void> _set(String key, bool value) async {
    final actor = ref.read(authProvider).effectiveUser?.id;
    setState(() => _busy = true);
    var ok = false;
    String msg;
    try {
      if (actor == null) {
        throw const AssistantSettingsDenied(
            'not_system_admin', 'إعدادات المساعد الذكي لمدير النظام وحده');
      }
      await ref
          .read(assistantSettingsServiceProvider)
          .setFlag(actorUserId: actor, key: key, value: value);
      msg = tr('تم حفظ الإعداد.');
      ok = true;
    } on AssistantSettingsDenied catch (e) {
      msg = e.message;
    } catch (e) {
      msg = tr('تعذّر الحفظ: {p0}', {'p0': '$e'});
    }
    if (!mounted) return;
    ref.invalidate(assistantSettingsProvider);
    setState(() {
      _busy = false;
      _result = msg;
      _resultOk = ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hint = Theme.of(context).hintColor;
    final s = ref.watch(assistantSettingsProvider).value;
    if (s == null) {
      return const LinearProgressIndicator(
          key: Key('assistant_settings_block'));
    }
    final client = _isClientDevice;
    final canEdit = !client && !_busy;

    return Column(
      key: const Key('assistant_settings_block'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsRowsBody(
          children: [
            SettingsSwitchRow(
              first: true,
              icon: PhosphorIconsBold.sparkle,
              title: tr('المساعد الذكي'),
              sub: tr(
                  'مفتاح رئيسي على مستوى الشركة: عند إطفائه يختفي الزر واللوحة لكل المستخدمين بمن فيهم مدير النظام. يعمل محلياً بلا بيانات شركة ولا إنترنت.'),
              value: s.enabled,
              onChanged: canEdit
                  ? (v) => _set(kAssistantEnabledSettingKey, v)
                  : null,
            ),
            SettingsSwitchRow(
              icon: PhosphorIconsBold.cloud,
              title: tr('الصياغة السحابية'),
              sub: tr(
                  'مطفأة حتى توافق. عند التفعيل يُرسَل السؤال المقنَّع واسم الشاشة فقط؛ لا بيانات الشركة ولا الأرقام ولا أسماء العملاء أبداً.'),
              value: s.cloudEnabled,
              onChanged: canEdit && s.enabled
                  ? (v) => _set(kAssistantCloudEnabledSettingKey, v)
                  : null,
            ),
            SettingsSwitchRow(
              icon: PhosphorIconsBold.listMagnifyingGlass,
              title: tr('تسجيل الأسئلة'),
              sub: tr(
                  'مطفأ افتراضياً. عند التفعيل يُحفَظ على هذا الجهاز: وقت السؤال والمستخدم والشاشة والسؤال بعد إخفاء الأرقام والأسماء، دون نص الجواب. يراه مدير النظام فقط، ويُستعمل لتحسين المساعد.'),
              value: s.logEnabled,
              onChanged: canEdit && s.enabled
                  ? (v) => _set(kAssistantLogEnabledSettingKey, v)
                  : null,
            ),
          ],
        ),
        if (client)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              tr('هذا الجهاز في وضع العميل: إعدادات المساعد تُضبط من المضيف/الخادم.'),
              key: const Key('assistant_client_note'),
              style: TextStyle(fontSize: FontScale.caption, color: scheme.error),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            tr('المرحلة الأولى: إرشاد فقط — المساعد يشرح أين وكيف، ولا ينفّذ ولا يقرأ بياناتك، ولا يُغني عن مراجعة المحاسب.'),
            style: TextStyle(fontSize: FontScale.caption, color: hint),
          ),
        ),
        if (_result != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _result!,
              key: const Key('assistant_settings_result'),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                height: 1.5,
                color: _resultOk ? scheme.primary : scheme.error,
              ),
            ),
          ),
      ],
    );
  }
}
