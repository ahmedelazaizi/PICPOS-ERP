// ملاحظاتُ العمود الجانبيّ لكلّ خطوةٍ ومسار: نصوصٌ عربيّةٌ قائمةٌ في الخطوات
// ودليل الإعداد (`first_run_guide_dialog.dart`) تُجمع هنا ليعرضها الإطارُ
// بجانب النموذج (≥ 1440px) أو تحته. لا نصَّ جديداً: كلُّ حرفيّةٍ لها مفتاحُها
// في الفهرس.
//
// ⚠️ مؤقتاً تبقى بعضُ هذه الملاحظات ظاهرةً أيضاً داخل الخطوة نفسها (callouts)
// حتى تنقلها T6 وتحذفها من الخطوات.
//
// ⚠️ `switch` تعبيريّ كي يحسب حارسُ `i18n_runtime_safety_test` النداءَ `tr()`
// واجهةً لا بياناتٍ.
library;

import 'package:flutter/material.dart';

import '../../../core/i18n/tr.dart';
import '../../../domain/models/first_run/first_run_path.dart';
import '../../../domain/models/first_run/first_run_steps.dart';
import 'widgets/first_run_callout.dart';

/// ملاحظةٌ في العمود الجانبيّ.
class FirstRunNote {
  const FirstRunNote({
    required this.title,
    this.body,
    this.icon,
    this.tone = FirstRunTone.info,
  });

  final String title;
  final String? body;
  final IconData? icon;
  final FirstRunTone tone;
}

/// ملاحظاتُ [step] لمسار [path]، بالترتيب. فارغةٌ ⇒ لا عمودَ ملاحظات.
List<FirstRunNote> firstRunStepNotes(FirstRunStep step, FirstRunPath path) =>
    switch (step) {
      FirstRunStep.mode => [
          FirstRunNote(
            title: tr('طريقة التشغيل'),
            body: tr(
                'مستقلة: كل البيانات على هذا الجهاز. رئيسي: يستقبل الفروع. فرع: يتبع رئيسيًا ويعمل أونلاين وأوفلاين.'),
          ),
          if (path == FirstRunPath.branch)
            FirstRunNote(
              title: tr('اختيار «فرع تابع» لا يمنح صلاحية مدير.'),
              body: tr('حساب الموظف وصلاحياته يُحددان من الإدارة الرئيسية.'),
              tone: FirstRunTone.warning,
              icon: Icons.warning_amber_rounded,
            ),
          _autosaveNote(),
        ],
      FirstRunStep.company => [
          FirstRunNote(
            title: tr('الباقة تضبط الأقسام الظاهرة، ويمكن تعديلها لاحقًا من الإعدادات.'),
          ),
          FirstRunNote(
            title: tr('العملة'),
            body: tr(
                'تُختار مرة واحدة ولا تتغير بعد أول فاتورة. الدينار الأردني والجنيه المصري فقط.'),
            tone: FirstRunTone.warning,
            icon: Icons.warning_amber_rounded,
          ),
        ],
      FirstRunStep.link => [
          FirstRunNote(
            title: path == FirstRunPath.mirror
                ? tr('المرآة تعرض بيانات المقر وتعمل بحساب مدير.')
                : tr('التهيئة الأولى تحتاج اتصالًا بالسيرفر الرئيسي.'),
            body: path == FirstRunPath.mirror
                ? tr('يصدر رمز المرآة من الإعدادات › الشبكة على السيرفر الرئيسي، ويُفعَّل الوضع عند إنهاء الإعداد.')
                : tr('يصدر رمز الإقران من الإعدادات › الشبكة على السيرفر الرئيسي.'),
          ),
        ],
      FirstRunStep.storage => switch (path) {
          FirstRunPath.hq => [
              FirstRunNote(
                title: tr('التهيئة آمنة للإعادة: لا تُحذف بيانات موجودة.'),
                body: tr(
                    'تُنشأ الجداول وتُزرع الأدوار والحسابات الأساسية، ولا تُغلق التطبيق أثناءها.'),
              ),
            ],
          FirstRunPath.branch => [
              FirstRunNote(
                title: tr('لا يُنشأ خادم فرع ولا قاعدة مشتركة.'),
                body: tr(
                    'يتصل هذا الجهاز بالسيرفر الرئيسي مباشرة ويُسجَّل برمز طرفية مستقل.'),
              ),
              _localStorageNote(),
            ],
          _ => [_localStorageNote()],
        },
      FirstRunStep.users => switch (path) {
          FirstRunPath.hq => [
              _adminNote(),
              FirstRunNote(
                title: tr('بعد انتهاء المدة يُطلب اتصال بالرئيسي لتجديد التحقق.'),
                body: tr('تُستعمل آخر صلاحيات متزامنة ضمن المدة المعتمدة.'),
                icon: Icons.schedule_outlined,
              ),
            ],
          _ => [
              _adminNote(),
              FirstRunNote(
                title: tr('تُخزَّن كلمات المرور مُجزَّأة (hash) ولا تُحفظ نصًّا.'),
                body: tr('إن أُغلق التطبيق قبل الإنهاء ستُطلب منك مجدداً.'),
                icon: Icons.lock_outline,
              ),
            ],
        },
      FirstRunStep.firstSync => [
          FirstRunNote(
            title: tr('المزامنة الأولى إلزامية قبل بدء التشغيل.'),
            body: tr('لا تُعاد المعاملات نفسها مرتين: لكل حركة معرّف فريد.'),
          ),
          FirstRunNote(
            title: tr('إلغاء مستخدم في الرئيسي لا يصل فورًا إلى فرع منقطع.'),
            body: tr('يصل التعطيل بالمزامنة التالية عند عودة الاتصال.'),
            tone: FirstRunTone.warning,
          ),
        ],
      FirstRunStep.prep => [
          FirstRunNote(
            title: tr('الطابعة والمطبخ يُجهَّزان بعد البدء.'),
            body: tr('من الإعدادات › الطابعات. لا حاجة لهما لإكمال الإعداد.'),
            icon: Icons.print_outlined,
          ),
        ],
      FirstRunStep.account => [
          FirstRunNote(
            title: tr('مستخدمو الفرع من الإدارة الرئيسية.'),
            body: tr(
                'أدخل حسابًا أنشأه المسؤول لهذا الفرع. لا يُنشأ مستخدم محلي هنا.'),
            icon: Icons.admin_panel_settings_outlined,
          ),
          FirstRunNote(
            title: tr('دون اتصال تُستخدم آخر صلاحيات متزامنة ضمن المدة المعتمدة.'),
            body: tr(
                'تحدد الإدارة الرئيسية مدة السماح، وبعدها يلزم الاتصال لتجديد التحقق.'),
            icon: Icons.schedule_outlined,
          ),
        ],
      FirstRunStep.review => [_autosaveNote()],
      FirstRunStep.success => const <FirstRunNote>[],
    };

FirstRunNote _autosaveNote() => FirstRunNote(
      title: tr('إن أُغلق التطبيق'),
      body: tr('يُحفظ تقدّمك (بدون كلمات المرور) وتُكمل من حيث توقفت.'),
    );

FirstRunNote _adminNote() => FirstRunNote(
      title: tr('المسؤول'),
      body: tr('اسم الدخول admin. اختر كلمة مرور من 8 أحرف على الأقل واحتفظ بها.'),
    );

FirstRunNote _localStorageNote() => FirstRunNote(
      title: tr('البيانات مشفّرة ومحفوظة على هذا الجهاز فقط.'),
      body: tr('تُحفظ النسخ الاحتياطية المحلية بجوارها، ويمكن ضبط النسخ عن بُعد لاحقًا.'),
    );
