# تقرير بوابة الإصدار الدنيا (B-2 + B-1أ + B-1ب) — worktree `edition-gate`

الأساس: `64bcdcf9`. لا commit ولا push. لم تُمسّ `D:\PICPOS-ERP` ولا `mobile*/packages/server/` ولا Drift/pubspec.

## الملفات
معدّلة: `lib/services/sync/host_owned_setting_keys.dart`، `lib/services/api/api_data_handler.dart` (import فقط)، `lib/services/api/data/api_data_system.dart`، `lib/services/license_service.dart`، `lib/services/trial_bootstrap.dart`، `tool/license/issue_license.dart`.
جديدة: `lib/core/edition/{license_claims,license_payload,edition_state,license_issue_args}.dart`، `test/security/edition_config_not_writable_test.dart`، `test/unit/{license_claims,edition_state,license_issue_args}_test.dart`، `test/structural/edition_state_writers_test.dart`، وهذا التقرير.

## ما نُفِّذ
- **B-2:** `isEditionConfigSettingKey` (business_profile، `feature.*`، industry_mode) تُطبَّق في `postSettings` وحده، مع تدقيق `critical` باسم `settings_edition_write_blocked`. لم تُضَف إلى `kHostOwnedSettingKeys`؛ حارس يثبت أن المزامنة الهابطة ما زالت تحمل الباقة.
- **B-1أ:** `LicenseVerifier.verifyDetailed`: التوقيع يُفحص أولاً ثم تُحلَّل الادعاءات. `verify()` غلاف عليها. بلا edition = full. الإصدارات المقيَّدة ترفض `editionUnsupported`، وexpiresAt/limits/type≠perpetual ترفض `restrictionUnsupported`.
- **B-1ب:** `EditionState` في الذاكرة فقط، يُضبط في موضع القرار نفسه الذي يضبط `isActivatedCached` (`_applyVerification`)، وفي `trial_bootstrap` لـFULL_BUILD. سطر `[EDITION]` منفصل، و`TrialBuild.logLine()` لم يُمسّ. المُصدِر: `--edition` و`--modules` و`--license-id` مع بقاء الاستعمال الموضعي، ويرفض محلياً ما لا تدعمه RC1. حدود 50/50/50 لم تتغير.

## الأوامر ونتائجها (سجلات في `D:\qa\logs\edition_*.log`)
- أحمر قبل التنفيذ: B-2 بعد إزالة شرط الحجب: 3 فشل (ثلاثة اختبارات) و4 حراس ناجحة. B-1أ: فشل ترجمة (`verifyDetailed` غير موجودة). B-1ب: فشل ترجمة (`parseIssueArgs`).
- أخضر: `test/security/edition_config_not_writable_test.dart` + `host_owned_setting_keys_test` + `admin_kill_switch_not_writable_test`: 16 ناجحاً.
- `license_claims_test` + `license_verifier_test` (بلا تعديل): 18 ناجحاً.
- دفعة المتأثرة (license وtrial_limits وtrial_usage_ui وsettings_nav_rail وsettings_panels والمزامنة وno_tracked_credential_tools…): 134 ناجحاً، 1 متخطّى.
- `flutter test test/structural` (يشمل `edition_state_writers_test` و`file_size_ratchet`): 924 ناجحاً.
- `permission_enforcement_coverage_test` + `api_handler_perm_gate_grep_test` + `license_claims_test`: 27 ناجحاً.
- `flutter analyze lib`: 2 ملاحظتان معروفتان فقط (`use_build_context_synchronously` في purchase/sales_returns_picpos_logic). أصلحت ملاحظة ثالثة كانت من ملفي.

## لم يتحقق
- **`tool/pg/run_http_e2e.ps1` لم يُشغَّل.** فشل التحميل: `not digitally signed` (سياسة CurrentUser=RemoteSigned تحجب هذا الملف في الـworktree، بينما `flutter_serial.ps1` يعمل). لم أتجاوز السياسة. يُشغَّل من جهتك (أو بإذنك بـ`-ExecutionPolicy Bypass` لهذه العملية). لذا j14 وإعدادات `POST /api/settings` على PG غير مفحوصة.
- لم أُجرِ أي تشغيل لـ`issue_license.dart` فعلياً (لا مفتاح خاص؛ منطق الأعلام مُختبَر عبر `parseIssueArgs` فقط). ولم أشغّل `generate_keypair.dart`.
- رسالة سبب الرفض في `activation_dialog` (ق4) لم تُنفَّذ؛ `LicenseService.lastRejection` متاح لها لاحقاً.
- لم أُشغّل `test/qa_e2e/trial_*` كاملة ولا `j14` ولا اختبارات sync الأخرى خارج المذكورة.
- مفتاح `license_key` ما زال يظهر في `GET /api/settings` (ق6، خارج النطاق).

## سجل العيوب
لا عيب جديد في defects_register؛ B-2 يسدّ ثغرة كتابة الباقة عبر الـAPI (بند 1.11 في rc1_gate_status) ويُحدَّث البند بعد دمجك وتشغيل HTTP E2E.
