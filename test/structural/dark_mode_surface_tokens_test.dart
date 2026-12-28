// حارسٌ بنيويٌّ ضدّ ألوانِ الأسطحِ الفاتحةِ المثبَّتةِ في الشاشاتِ العشر.
//
// ═══ العقدُ المكسور ═══
//
// `AppColors.card` و`.surface` و`.border` و`.background` ثوابتُ **الوضع
// الفاتح وحدَه**. ولها نظائرُ داكنةٌ (`cardDark` · `borderDark` …) يربطها
// `AppTheme` بـ`ThemeData`، لكنّ أيَّ ودجتٍ تكتب الثابتَ الفاتحَ مباشرةً
// تبقى بيضاءَ في الوضع الغامق. وهذا سببُ أنّ الغامقَ «لا يتعمّم»: الشريطُ
// الجانبيُّ يتبع الثيمَ والمحتوى لا يتبعه.
//
// بلاغُ المالك 2026-08-24 بعد نشرِ `93467145`: عشرُ شاشاتٍ ما زالت فاتحة.
//
// ═══ لماذا هذه الثوابتُ الأربعةُ وحدَها ═══
//
// لأنها **أسطحٌ لا مقدّمات**: لا يصحُّ أن يكون أيٌّ منها لونَ نصٍّ أو
// أيقونة، فكلُّ موضعٍ لها مخالفةٌ بلا استثناء. ولهذا يخلو هذا الحارسُ من
// الإيجابيّات الكاذبة.
//
// وعمداً **لا يفحص `Colors.white`**: أبيضُ نصٍّ أو أيقونةٍ على سطحٍ ملوَّنٍ
// صحيحٌ ويجب أن يبقى. وقد قِيس في `treasury_metrics_panel_picpos.dart` أنّ
// أبيضَه كلَّه مقدّمةٌ على تدرُّجٍ داكن — فأيُّ حارسٍ سطريٍّ يفحص الأبيضَ
// يقع عليه كاذباً. الأبيضُ يُراجَع بالعين وبحارسِ لمعانٍ يقيس السطحَ نفسَه.
//
// ═══ الإصلاح ═══
//
// المُلحقُ `picpos_shell/picpos_surface.dart`: `context.picposCard` ·
// `picposField` · `picposHairline` · `picposText` · `picposMuted`.
// والوضعُ الفاتحُ يبقى **مطابقاً بايتاً ببايت** (القيمُ الفاتحةُ هي هي)،
// فالإصلاحُ يفيد العلامتَين ولا يحتاج تسييجاً.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// الشاشاتُ العشرُ كما عدّدها المالك — ملفّاً ومجلّداً.
const _scope = <String>[
  'lib/presentation/screens/stock_movements_screen.dart',
  'lib/presentation/screens/purchase_orders_screen.dart',
  'lib/presentation/screens/purchase_orders_screen_sections.dart',
  'lib/presentation/screens/purchase_orders_form.dart',
  'lib/presentation/screens/fiscal_year_screen.dart',
  'lib/presentation/screens/sales_orders_screen.dart',
  'lib/presentation/screens/hr_screen.dart',
  'lib/presentation/screens/hr',
  'lib/presentation/screens/operational_expenses_screen.dart',
  'lib/presentation/screens/inventory/stock_requisitions_screen.dart',
  'lib/presentation/screens/inventory/stock_requisition_create_screen.dart',
  'lib/presentation/treasury_picpos',
  'lib/presentation/pos_picpos',
  // ── ودجتاتٌ مشتركةٌ **ترسمها** هاتان الشاشتان ──────────────────────────
  //
  // ⚠️ النطاقُ يُقاس بالاعتماديات لا بالمجلّد. `treasury_picpos_screen.dart`
  // فيه **صفرُ** ألوانٍ صريحةٍ وكان لا يأخذ الغامق، لأنّ العطبَ في ودجتاته.
  // فمَن يصلح مجلّدَ الشاشةِ وحدَه يترك بقعاً فاتحة.
  //
  // وهذه مشتركةٌ مع UralCash، وتعديلُها هنا آمنٌ لأنّ قيمَ المُلحقِ الفاتحةَ
  // **هي عينُ** ثوابتِ `AppColors` المستبدَلة — فالفاتحُ لا يتبدّل بايتاً.
  'lib/presentation/treasury/screens/treasury_closing_screen.dart',
  'lib/presentation/treasury/widgets/daily_closing_dialog.dart',
  'lib/presentation/treasury/widgets/payment_voucher_dialog.dart',
  'lib/presentation/treasury/widgets/payment_voucher_dialog_sections.dart',
  'lib/presentation/treasury/widgets/receipt_voucher_dialog.dart',
  'lib/presentation/treasury/widgets/receipt_voucher_dialog_sections.dart',
  'lib/presentation/treasury/widgets/safe_management_dialog.dart',
  'lib/presentation/treasury/widgets/safe_management_dialog_sections.dart',
  'lib/presentation/widgets/searchable_dropdown.dart',
  'lib/presentation/pos/widgets/modifier_selection_dialog.dart',
  // ── ما تفتحه شاشةُ الإعدادات — بلاغُ المالك 2026-08-24 بالصور ──────────
  //
  // الحوارُ يملأ الشاشةَ ساعةَ فتحِه، فبياضُه أظهرُ من بياضِ أيِّ لوحة.
  // وهذه خارجَ الشاشات العشر، فلم يرَها الحارسُ في جولته الأولى — ونطاقُ
  // الوضع الغامق يُقاس بما **يُفتَح** من الشاشة لا بمجلّدها.
  'lib/presentation/widgets/settings/hardware_settings_widget.dart',
  'lib/presentation/widgets/settings/kds_settings_widget.dart',
  'lib/presentation/widgets/settings/activation_dialog.dart',
  'lib/presentation/widgets/settings/branch_scope_admin_dialog.dart',
  'lib/presentation/settings_picpos/screens/cfd_settings_card_picpos.dart',
  'lib/presentation/settings_picpos/screens/cfd_settings_card_picpos_sections.dart',
  // مصمّمُ الفواتير — واجهةُ المحرّر تتبع الوضعَ، والورقةُ لا. الفصلُ
  // بوسم `ورقٌ مطبوع` في السطر لا باستثناء الملفّ (انظر [_paperMark]).
  'lib/presentation/screens/invoice_designer',
  'lib/presentation/screens/printers_screen.dart',
  // ── نصفُ التصفّح في «البيع السريع» — بلاغُ المالك 2026-08-29 ────────────
  //
  // ⚠️ `lib/presentation/pos_picpos` كان في النطاق **منذ الجولة الأولى**
  // ومرّ أخضرَ، ومع ذلك بقيت الشاشةُ فاتحةً. لأنّ نصفَها الأيسرَ ليس فيها:
  // `picpos_pos_screen.dart:400` يضخُّ `PosProductSelectionPanel` وهي تحت
  // `lib/presentation/pos/` — فالشاشةُ نظيفةٌ والمرسومُ فاتح. وهو **عينُ**
  // درسِ الخزينة المكتوبِ أعلاه، تكرَّر لأنّ النطاقَ لم يُشتقّ من الشجرة.
  //
  // وهذه السبعةُ هي ما ترسمه تلك اللوحةُ فعلاً — قِيست من `build` لا حُزرت.
  'lib/presentation/pos/widgets/pos_product_selection_panel.dart',
  'lib/presentation/pos/widgets/product_grid.dart',
  'lib/presentation/pos/widgets/pos_barcode_input.dart',
  'lib/presentation/pos/widgets/pos_product_search_field.dart',
  'lib/presentation/pos/widgets/pos_scale_input.dart',
  'lib/presentation/pos/widgets/product_pricing_inquiry.dart',
  // شريطُ التصنيفات نفسُه — `EnhancedCategoryFilter` مضخوخةٌ من
  // `product_grid.dart:480` وحدَها في المستودع كلِّه.
  'lib/presentation/widgets/enhanced_components.dart',
];

/// ثوابتُ الأسطحِ الفاتحةِ وحدَها — بلا نظائرِها الداكنة.
///
/// `\b` بعدَ الاسمِ يمنع مطابقةَ `cardDark` و`borderDark` و`backgroundDark`:
/// تلك صحيحةٌ ومقصودةٌ حيث تقع.
///
/// ⚠️ **و`posBackground` و`posCard` منهما** — أُضيفتا 2026-08-29. الاسمُ
/// وحدَه كان يُنجيهما: النمطُ يشترط `AppColors.` متبوعاً مباشرةً بأحدِ
/// الأربعة، و`AppColors.posCard` بعد النقطةِ فيها `pos` فلا تطابق. وهما
/// `#F1F5F9` و`Colors.white` — سطحان فاتحان بلا نظيرٍ داكن، وأحدُهما
/// خلفيّةُ `Scaffold` شاشةِ الكاشير كلِّها (`picpos_pos_screen.dart:229`).
/// أي أنّ أعرضَ سطحٍ في الشاشة كان خارجَ الحارس.
final _lightSurface = RegExp(
  r'AppColors\.(?:card|surface|border|background|posCard|posBackground)\b',
);

/// ألوانُ أسطحٍ فاتحةٍ مكتوبةٌ ستّةَ عشرَ رقماً — نفسُ عطبِ [_lightSurface]
/// بثوبٍ آخر، ولا يمسكها فحصُ `AppColors` لأنها لا تمرُّ به.
///
/// مقيسةٌ في الشاشات العشر 2026-08-24: `#F4F7FC` هي `--field` من التصميم،
/// و`#F8F9FA` خلفيّةُ شاشةِ المصروفات. وليست هذه قائمةَ «كلِّ فاتح»: ألوانُ
/// الدلالة (`#F59E0B` الكهرمانيّ مثلاً) فاتحةٌ أيضاً وهي صحيحةٌ حيث تقع،
/// فالقائمةُ محصورةٌ فيما يُستعمل **سطحاً**.
final _lightSurfaceHex = RegExp(
  r'Color\(0x(?:FFF4F7FC|FFF8F9FA|FFF8FAFC|FFE2E8F0)\)',
  caseSensitive: false,
);

/// ملفّاتٌ تُعرِّف الرمزَ نفسَه، فتحمل القيمةَ الفاتحةَ **داخلَ شرطِ وضعٍ**.
///
/// إضافةُ ملفٍّ هنا ليست إعفاءً: هي تعهّدٌ بأن القيمةَ الفاتحةَ فيه مقترنةٌ
/// بنظيرةٍ داكنةٍ يختار بينهما الوضعُ. راجعه بعينك قبل أن تضيفه.
const _definesBothModes = <String>{
  'lib/presentation/treasury_picpos/widgets/treasury_picpos_tokens.dart',
  // `_fieldOf` — نفسُ رمزِ `--field` بقيمته الفاتحةِ داخلَ شرطِ وضع.
  'lib/presentation/pos_picpos/widgets/picpos_payment_panel.dart',
};

/// سطرٌ يختار بين قيمتَين **بحسب الوضع** — فالقيمةُ الفاتحةُ فيه أحدُ فرعَي
/// الشرط، لا لونٌ مثبَّت.
///
/// ═══ لماذا قاعدةٌ لا استثناءُ ملفّ ═══
///
/// `enhanced_components.dart` يخلط الأمرَين: `EnhancedCategoryFilter` كانت
/// تُثبّت الفاتحَ (‏١٤٥ · ١٤٩ · ١٩٥ · ٢٠٣)، بينما `EnhancedCard` في نفس
/// الملفّ تكتب `isDark ? AppColors.cardDark : Colors.white` وهي **صحيحة**.
/// فوضعُه في [_definesBothModes] كان سيُعمي الحارسَ عن أربعِ مخالفاتٍ
/// حقيقيّةٍ لأجل ثلاثِ إيجابيّاتٍ كاذبة — وهو عينُ ما يحذّر منه [_paperMark].
///
/// والقاعدةُ أضيقُ من الاستثناء: لا تُعفي الملفَّ ولا السطرَ اعتباطاً، بل
/// تقرأ أنّ اللونَ الفاتحَ مقترنٌ بنظيرٍ داكنٍ يختار بينهما الوضعُ — وهو
/// نفسُ تعريفِ [_definesBothModes] مطبَّقاً سطراً سطراً.
final _modeConditional = RegExp(r'(?:isDark|IsDark|Brightness\.\w+)[^\n]*\?');

/// `Colors.white` **مباشرةً** أرضيّةً لـ`BoxDecoration`.
///
/// ═══ لماذا هذا الشكلُ وحدَه من الأبيض ═══
///
/// لأنّ أرضيّةَ `BoxDecoration` سطحٌ دائماً — لا تكون نصّاً ولا أيقونةً أبداً،
/// فلا إيجابيّةَ كاذبةَ فيها. أمّا بقيّةُ الأبيض فملتبسٌ، وقد قِيس في نطاق
/// الشاشات العشر 2026-08-24: من **٢٧** موضعاً يبدو خلفيّةً بفحصٍ سطريّ،
/// **١٧ ليست عطباً** — ١٣ مقدّمةٌ داخلَ `Icon(`/`TextStyle(` تمتدُّ سطرَين،
/// و٤ أزرارٌ مقلوبةٌ (`backgroundColor: Colors.white` مع
/// `foregroundColor: AppColors.primary`) على ترويسةٍ ملوّنة. أي أنّ الفحصَ
/// السطريَّ يخطئ في **٦٣٪** من الحالات — ولو صُدِّق لقلب سبعةَ عشرَ موضعاً
/// صحيحاً إلى داكنٍ على داكن.
///
/// و`Colors.white.withValues(alpha: …)` مستثناةٌ عمداً: تلك طبقةٌ شفّافةٌ فوق
/// سطحٍ ملوَّنٍ (‏ترويسةُ الخزينة مثلاً) وهي صحيحةٌ في الوضعَين.
/// ⚠️ **الشرطيُّ يُمسَك كالمباشر.** أوّلُ صياغةٍ اشترطت
/// `color: Colors.white,` مباشرةً، فنجا منها
/// `color: x.isExpanded ? tint : Colors.white` — وهو **عينُ** الموضعِ الذي
/// بلّغ عنه المالكُ بالصورة (بطاقاتُ أقسام مصمّم الفواتير). وقد مرّ
/// الحارسُ عليه أخضرَ في اختبارِ العضّ، فوُسِّع.
///
/// و`Colors.white` غيرُ المتبوعةِ بنقطة: يُخرج `Colors.white70` و
/// `Colors.white.withValues(alpha:)` — تلك طبقاتٌ شفّافةٌ فوق سطحٍ ملوَّنٍ
/// وهي صحيحةٌ في الوضعَين.
final _whiteBoxDecoration = RegExp(
  r'BoxDecoration\(\s*(?://[^\n]*\n\s*)*color:[^\n]*\bColors\.white\b(?!\.)',
  multiLine: true,
);

/// وسمُ الاستثناء — يُكتب تعليقاً **داخلَ** `BoxDecoration` فوقَ سطر اللون.
///
/// ═══ لماذا وسمٌ في السطر لا استثناءُ ملفّ ═══
///
/// لأنّ مصمّمَ الفواتير يخلط الأمرَين في الملفّ الواحد: `_buildLivePreview`
/// يرسم **ورقةً مطبوعة** (‏`paperWidthPx` وصفوفَ جدولٍ مخطَّطة) وهي بيضاءُ
/// في الوضعَين لأنها تحاكي المطبوع، بينما رأسُ المحرّر وبطاقاتُ الأقسام
/// أسطحُ واجهةٍ تتبع الوضع. فاستثناءُ الملفّ كلِّه يُعمي الحارسَ عن نصفِه.
///
/// ⚠️ وكتابةُ الوسم تعهّدٌ لا إعفاء: معناها أنّ هذا البياضَ **يُطبَع** أو
/// يقع على مطبوع. راجعه بعينك قبل أن تكتبه.
const _paperMark = 'ورقٌ مطبوع';

Iterable<File> _dartFilesUnder(String path) sync* {
  final dir = Directory(path);
  if (dir.existsSync()) {
    for (final e in dir.listSync(recursive: true)) {
      if (e is File && e.path.endsWith('.dart')) yield e;
    }
    return;
  }
  final file = File(path);
  if (file.existsSync()) yield file;
}

void main() {
  test('لا لونَ سطحٍ فاتحٍ مثبَّتٌ في الشاشاتِ العشر', () {
    expect(Directory('lib/presentation').existsSync(), isTrue,
        reason: 'يُشغَّل من جذر المستودع');

    final offenders = <String>[];

    for (final entry in _scope) {
      final found = _dartFilesUnder(entry);
      expect(found, isNotEmpty,
          reason: 'مسارٌ في النطاق لم يُعثر عليه — انتقلت الشاشة؟ : $entry');

      for (final file in found) {
        final rel = file.path.replaceAll(r'\', '/');
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (!_lightSurface.hasMatch(line)) continue;
          // التعليقاتُ التي تشرح القاعدةَ ليست مخالفةً لها.
          final trimmed = line.trimLeft();
          if (trimmed.startsWith('//')) continue;
          // والفاتحُ داخلَ شرطِ وضعٍ ليس مثبَّتاً — انظر [_modeConditional].
          if (_modeConditional.hasMatch(line)) continue;
          offenders.add('$rel:${i + 1}');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason: 'كلُّ موضعٍ هنا لونُ سطحٍ **للوضع الفاتح وحدَه**، فيبقى فاتحاً '
          'في الوضع الغامق ويترك بقعةً بيضاء.\n'
          'الإصلاحُ بمُلحقِ `picpos_shell/picpos_surface.dart`: '
          '`context.picposCard` للبطاقة · `picposField` للحقلِ والصفّ · '
          '`picposHairline` للحدِّ والفاصل.\n'
          'والفاتحُ يبقى مطابقاً بايتاً ببايت، فلا خطرَ على UralCash.\n'
          'المواضع (${offenders.length}):\n  ${offenders.join('\n  ')}',
    );
  });

  test('ولا لونَ سطحٍ فاتحٍ مكتوباً ستّةَ عشرَ رقماً', () {
    final offenders = <String>[];

    for (final entry in _scope) {
      for (final file in _dartFilesUnder(entry)) {
        final rel = file.path.replaceAll(r'\', '/');
        if (_definesBothModes.contains(rel)) continue;

        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (!_lightSurfaceHex.hasMatch(line)) continue;
          final trimmed = line.trimLeft();
          if (trimmed.startsWith('//')) continue;
          offenders.add('$rel:${i + 1}');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason: 'قيمةُ سطحٍ فاتحةٌ مثبَّتةٌ بالرقم — تبقى فاتحةً في الغامق '
          'تماماً كثوابتِ `AppColors` الفاتحة.\n'
          'إن كان الرمزُ يخصُّ ملفَّه فاكتب شرطَ وضعٍ يحفظ القيمةَ الفاتحةَ '
          'كما هي؛ وإن كان عامّاً فاستعمل مُلحقَ `picpos_surface.dart`.\n'
          'المواضع (${offenders.length}):\n  ${offenders.join('\n  ')}',
    );
  });

  test('ولا أبيضَ أرضيّةً لـ BoxDecoration', () {
    final offenders = <String>[];

    for (final entry in _scope) {
      for (final file in _dartFilesUnder(entry)) {
        final rel = file.path.replaceAll(r'\', '/');
        final src = file.readAsStringSync();
        for (final m in _whiteBoxDecoration.allMatches(src)) {
          // الوسمُ يقع بين `BoxDecoration(` و`color:`، فهو داخلَ المطابقة.
          if (m.group(0)!.contains(_paperMark)) continue;
          // وكذلك شرطُ الوضع — انظر [_modeConditional].
          if (_modeConditional.hasMatch(m.group(0)!)) continue;
          // رقمُ السطرِ من عددِ الأسطر قبل الموضع — الملفّاتُ هنا CRLF
          // وLF معاً، فالعدُّ على `\n` وحدَه يصحُّ في الحالتين.
          final line = '\n'.allMatches(src.substring(0, m.start)).length + 1;
          offenders.add('$rel:$line');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason: 'أرضيّةُ `BoxDecoration` سطحٌ دائماً، فأبيضُها يبقى أبيضَ في '
          'الوضع الغامق ويترك كرتاً ناصعاً على خلفيّةٍ داكنة.\n'
          'الإصلاحُ `context.picposCard`.\n'
          'المواضع (${offenders.length}):\n  ${offenders.join('\n  ')}',
    );
  });
}
