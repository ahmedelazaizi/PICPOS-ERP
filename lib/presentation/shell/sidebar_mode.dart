import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/providers/auth_providers.dart' show authProvider;
import '../widgets/permission_guard.dart' show hasPermissionWithAdminBypass;

/// وضعُ القائمة الجانبية — قرار المالك 2026-11-20: طيٌّ وإخفاءٌ وإظهارٌ
/// أفعالٌ **مستقلّة**، لكلٍّ صلاحيتُها.
enum SidebarMode {
  /// 200 بكسل بالتسميات الكاملة.
  expanded,

  /// 56 بكسل أيقوناتٌ فقط.
  collapsed,

  /// صفر — يمتدّ المحتوى كاملاً ويظهر زرُّ ☰ لمن يملك «الإظهار».
  hidden,
}

const double kSidebarExpandedWidth = 200;
const double kSidebarCollapsedWidth = 56;

double sidebarWidthFor(SidebarMode mode) => switch (mode) {
      SidebarMode.expanded => kSidebarExpandedWidth,
      SidebarMode.collapsed => kSidebarCollapsedWidth,
      SidebarMode.hidden => 0,
    };

/// ما يحقّ للمستخدم فعلُه بالقائمة.
class SidebarCapabilities {
  final bool canCollapse;
  final bool canHide;
  final bool canShow;

  const SidebarCapabilities({
    required this.canCollapse,
    required this.canHide,
    required this.canShow,
  });

  static const none = SidebarCapabilities(
    canCollapse: false,
    canHide: false,
    canShow: false,
  );
}

/// الصلاحيات ← القدرات.
///
/// ⚠️ **المدير العام (مدير النظام الأصليّ) يملك الثلاثَ دائماً** ولو خلت قائمةُ
/// صلاحياته — هو آليةُ الإنقاذ: زرُّ «تسجيل الخروج» يعيش داخل القائمة، فلا
/// يجوز أن يُحبس مديرٌ عام خارجَها.
SidebarCapabilities sidebarCapabilitiesFor({
  required List<String> permissions,
  required bool isOriginallyAdmin,
}) {
  bool has(String code) =>
      isOriginallyAdmin || hasPermissionWithAdminBypass(permissions, code);
  return SidebarCapabilities(
    canCollapse: has(PermissionCodes.systemSidebarCollapse),
    canHide: has(PermissionCodes.systemSidebarHide),
    canShow: has(PermissionCodes.systemSidebarShow),
  );
}

/// مفتاحُ التفضيل: لكلّ مستخدمٍ على هذا الجهاز (SharedPreferences محلّيّة).
String sidebarModePrefsKey(int? userId) =>
    'sidebar_mode_v1_${userId == null ? 'anon' : 'u$userId'}';

SidebarMode? _parse(String? raw) {
  for (final m in SidebarMode.values) {
    if (m.name == raw) return m;
  }
  return null;
}

/// يُسقط الوضعَ المحفوظ إلى المفتوح إن لم يعد صاحبُه يملك الفعلَ الذي
/// أنتجه — فلا يُحبس مستخدمٌ بتفضيلٍ قديم.
SidebarMode sanitizeSidebarMode(SidebarMode saved, SidebarCapabilities caps) {
  if (saved == SidebarMode.hidden && !caps.canHide) return SidebarMode.expanded;
  if (saved == SidebarMode.collapsed && !caps.canCollapse) {
    return SidebarMode.expanded;
  }
  return saved;
}

class SidebarModeNotifier extends Notifier<SidebarMode> {
  String _key = sidebarModePrefsKey(null);

  /// القيمةُ الافتراضية: ظاهرةٌ ومفتوحة — إلا للكاشير غيرِ المرفوع: مخفيّةٌ
  /// منذ أوّل إطارٍ (#12) بلا وميض «مفتوحة ← مخفيّة» عند كلّ دخول.
  @override
  SidebarMode build() {
    final auth = ref.read(authProvider);
    return auth.isCashier && !auth.isElevated
        ? SidebarMode.hidden
        : SidebarMode.expanded;
  }

  /// يقرأ تفضيلَ [userId] ويطبّقه عند الإقلاع/تبدّل المستخدم.
  Future<void> restore({
    required int? userId,
    required SidebarCapabilities capabilities,
  }) async {
    _key = sidebarModePrefsKey(userId);
    final prefs = await SharedPreferences.getInstance();
    final saved = _parse(prefs.getString(_key)) ?? SidebarMode.expanded;
    state = sanitizeSidebarMode(saved, capabilities);
  }

  /// يضبط الوضعَ **ويحفظه** (فعلُ مستخدمٍ صريح).
  Future<void> setMode(SidebarMode mode) async {
    state = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mode == SidebarMode.expanded) {
        await prefs.remove(_key); // الافتراضيّ لا يُخزَّن.
      } else {
        await prefs.setString(_key, mode.name);
      }
    } catch (_) {
      // فشلُ الحفظ لا يتراجع عن الواجهة: الوضعُ يبقى للجلسة.
    }
  }

  /// يضبط الوضعَ **بلا حفظ** — للإخفاء القسريّ للكاشير ولمسار الإنقاذ بكلمة
  /// المرور: لا يجوز أن يطمس تفضيلَ المستخدم المحفوظ.
  void setTransient(SidebarMode mode) => state = mode;
}

final sidebarModeProvider =
    NotifierProvider<SidebarModeNotifier, SidebarMode>(SidebarModeNotifier.new);
