// lib/core/permissions/permission_retired_codes.dart
//
// أكواد صلاحيات الحجوزات المتقاعدة: الحجوزات (مواعيد الخدمة + حجز الطاولات)
// أُلغيت نهائياً (قرار المالك 2026-11)، وحُذفت شاشاتها وكل موضع إنفاذٍ لها
// (`.agents/qa/bookings_removal_status.md`). فلا إنفاذَ لها في `lib/` ولن يُبنى.
//
// تُسجَّل ضمن `PermissionEnforcementRegistry.knownUnenforced` (لا `nonToggleable`:
// فلا يتغيّر ظهورُها في شاشة الصلاحيات) إلى أن يحذفها مخطّط 201 P1 من
// `permission_codes` و`masterList` والبذر وأدوار المستخدمين
// (`.agents/qa/schema_201_spec.md` §8). عندها يُحذف هذا الملف ومدخله في السجل
// وفي القائمة المثبَّتة بـ`permission_nontoggleable_registry_test.dart`.
//
// ⚠️ لا تُضَف هنا أكوادٌ جديدة، والسجلّ يبقى صارماً: اختبارا التغطية والتدقيق
// يفشلان لأي كودٍ جديدٍ بلا إنفاذ. وليست هنا: `bookings_view` و
// `bookings_services_manage` و`bookings_resources_manage` (منفَّذة بمواضعَ
// أخرى)، و`bookings_edit` (في السجل).
const Set<String> kRetiredBookingsPermissionCodes = {
  // الحجوزات أُلغيت نهائياً (قرار المالك 2026-11): كان مفروضاً على زر «حجز
  // مسبق» في pos_header.dart (UralCash) وحُذف الزر (2026-11-22) فلا إنفاذَ له.
  // يبقى في permission_codes وmasterList والبذر والأدوار حتى مخطّط 201 P1
  // (`.agents/qa/schema_201_spec.md` §8).
  'pos_booking',
  'tables_reserve',
  'bookings_add',
  'bookings_cancel',
  'bookings_status',
  'bookings_assign',
  'bookings_deposit',
  'bookings_reports',
  'bookings_settings',
};
