// مفاتيحُ المساعد الذكي الثلاثةُ — إعداداتٌ محلّيّةٌ بنمط `einvoice_master`.
//
// ═══ القرار (المالك 8-12 · توصية م-7) ═══
//
// * `assistant_enabled`       المفتاح الرئيسيّ على مستوى الشركة. **الافتراضيُّ
//   مفعَّلٌ محلّياً**: لا بيانات شركة تُقرأ ولا شبكةَ في المرحلة 1.
// * `assistant_cloud_enabled` الصياغةُ السحابيّة. **الافتراضيُّ مطفأ** حتى
//   يوافق المدير صراحةً. لا يُرسَل إلا السؤالُ المقنَّع واسمُ الشاشة.
// * `assistant_log_enabled`   تسجيلُ الأسئلة (بعد التقنيع) محلّياً. **الافتراضيُّ
//   مطفأ.**
//
// ⚠️ هذا الملفُّ **خالصٌ**: لا قاعدةَ ولا شبكة. القراءةُ تأخذ دالّةَ قراءةٍ
// يحقنها المستدعي، والفشلُ **يُقفِل** (المساعدُ مطفأ) ولا يرمي.
// الكتابةُ من واجهة الإعدادات عبر `services/assistant/assistant_settings_service.dart`.
library;

const String kAssistantEnabledSettingKey = 'assistant_enabled';
const String kAssistantCloudEnabledSettingKey = 'assistant_cloud_enabled';
const String kAssistantLogEnabledSettingKey = 'assistant_log_enabled';

/// مفاتيحُ المساعد: **إعداداتُ إصدارٍ** يكتبها مديرُ النظام محلّياً وتهبط ولا
/// تصعد عبر `POST /api/settings` (انظر `isEditionConfigSettingKey`).
const List<String> kAssistantSettingKeys = <String>[
  kAssistantEnabledSettingKey,
  kAssistantCloudEnabledSettingKey,
  kAssistantLogEnabledSettingKey,
];

bool isAssistantSettingKey(String key) => kAssistantSettingKeys.contains(key);

/// حكمُ المفاتيح الثلاثة.
class AssistantSettings {
  const AssistantSettings({
    required this.enabled,
    required this.cloudEnabled,
    required this.logEnabled,
  });

  /// الافتراضيُّ عند غياب القيم: مفعَّلٌ محلّياً، السحابيُّ والتسجيلُ مطفآن.
  static const AssistantSettings defaults = AssistantSettings(
    enabled: true,
    cloudEnabled: false,
    logEnabled: false,
  );

  /// الفشلُ (خطأُ قراءة): مطفأٌ كلُّه.
  static const AssistantSettings off = AssistantSettings(
    enabled: false,
    cloudEnabled: false,
    logEnabled: false,
  );

  final bool enabled;
  final bool cloudEnabled;
  final bool logEnabled;

  /// السحابيُّ لا يعمل إلا والمساعدُ كلُّه مفعَّل.
  bool get cloudEffective => enabled && cloudEnabled;

  /// التسجيلُ لا يعمل إلا والمساعدُ كلُّه مفعَّل.
  bool get logEffective => enabled && logEnabled;

  AssistantSettings copyWith({bool? enabled, bool? cloudEnabled, bool? logEnabled}) =>
      AssistantSettings(
        enabled: enabled ?? this.enabled,
        cloudEnabled: cloudEnabled ?? this.cloudEnabled,
        logEnabled: logEnabled ?? this.logEnabled,
      );

  @override
  bool operator ==(Object other) =>
      other is AssistantSettings &&
      other.enabled == enabled &&
      other.cloudEnabled == cloudEnabled &&
      other.logEnabled == logEnabled;

  @override
  int get hashCode => Object.hash(enabled, cloudEnabled, logEnabled);
}

/// قيمةٌ خامّ → منطقيّ. الغيابُ ⇒ [absent]؛ وقيمةٌ غيرُ معروفة ⇒ `false`
/// (مقفِل) لا [absent] ولا استثناء.
bool parseAssistantFlag(String? raw, {required bool absent}) {
  if (raw == null) return absent;
  switch (raw.trim().toLowerCase()) {
    case '':
      return absent;
    case 'true':
    case 'on':
    case '1':
      return true;
    default:
      return false;
  }
}

/// يقرأ المفاتيحَ الثلاثة. لا يرمي: أيُّ فشلٍ في [read] ⇒ [AssistantSettings.off].
Future<AssistantSettings> readAssistantSettings(
  Future<String?> Function(String key) read,
) async {
  try {
    final enabled = await read(kAssistantEnabledSettingKey);
    final cloud = await read(kAssistantCloudEnabledSettingKey);
    final log = await read(kAssistantLogEnabledSettingKey);
    return AssistantSettings(
      enabled: parseAssistantFlag(enabled, absent: true),
      cloudEnabled: parseAssistantFlag(cloud, absent: false),
      logEnabled: parseAssistantFlag(log, absent: false),
    );
  } catch (_) {
    return AssistantSettings.off;
  }
}

/// القيمةُ المخزَّنة عند الكتابة.
String assistantFlagStorage(bool on) => on ? 'true' : 'false';
