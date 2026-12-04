// حارسُ «محفوظٌ ولا يُقرأ» لأزرار نقطة البيع.
//
// ═══ فئةُ العطب ═══
//
// مفتاحُ إعدادٍ يُكتَب من شاشة الإعدادات ولا يقرؤه أيُّ زرٍّ في الشاشة:
// المستخدمُ يُطفئه ويبقى الزرُّ ظاهراً. وقع هذا فعلاً لثلاثة مفاتيح
// (`show_delivery_button`، `pos_show_adhoc_customer` في PicPos،
// `show_work_order_button` بلا زرٍّ أصلاً).
//
// ═══ ما يفعله هذا الملفّ ═══
//
// يقرأ **الشيفرة المصدريّة** (لا السلوك — السلوكُ في اختبارات الودجت):
//   ١) لكلِّ زرٍّ في السجلّ مزوِّدٌ، ويُقرأ هذا المزوِّد في واجهة كلِّ
//      Layout يُدّعى أنّه يعرضه.
//   ٢) لا مفتاحَ `show_*`/`pos_show_*` يُكتَب من أيّ إعدادات بلا قارئٍ
//      في الشاشة (يشمل مفاتيحَ العرض غيرَ المسجَّلة).
//   ٣) حوارُ «إعدادات الأجهزة» لا يكتب مفاتيحَ الظهور إطلاقاً (كان يعيد كتابة
//      ١٩ مفتاحاً بقيمٍ قديمة)، وحوارُ البيع السريع لا يكتب مفاتيحَ السجلّ
//      (محرِّرها الوحيد شاشةُ «أزرار نقطة البيع»).
//   ٤) كلُّ اختصارٍ مرتبطٍ بزرٍّ يمرُّ على `isShortcutEnabled` في الشاشتين.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/pos_button_visibility.dart';
import 'package:picpos_erp/presentation/pos/services/pos_shortcut_visibility.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_pos_shortcuts.dart';

String _read(String path) => File(path).readAsStringSync();

List<File> _dartFiles(String dir) => Directory(dir)
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'))
    .toList();

/// نصُّ المصادر تحت [paths] (مجلّدات أو ملفّات).
String _sources(Iterable<String> paths) => [
  for (final p in paths)
    if (FileSystemEntity.isFileSync(p))
      File(p).readAsStringSync()
    else
      for (final f in _dartFiles(p)) f.readAsStringSync(),
].join('\n');

/// معرّف الزرّ → اسم المزوّد، مستخرَجاً من `settings_providers.dart` نفسه.
Map<PosButton, String> _providerNames() {
  final src = _read('lib/data/providers/settings_providers.dart');
  final re = RegExp(
    r'final (\w+) = FutureProvider<bool>\(\s*\(ref\) => _readPosButtonVisible\(ref, PosButton\.(\w+)\),?\s*\);',
  );
  return {
    for (final m in re.allMatches(src))
      PosButton.values.byName(m.group(2)!): m.group(1)!,
  };
}

/// أزرارٌ كان قارئُها في الواجهة الكلاسيكيّة وحده `pos/widgets/pos_header.dart`
/// (شريطُ شاشة البيع القديمة) — حُذف في ع-3/B2. فمفتاحُها ما زال يُكتَب من
/// شاشة «أزرار نقطة البيع» (واجهة classic) بلا قارئ: **DEFECT-195**. الإعفاءُ
/// مسمّىً بالاسم ويُلزِم الاختبارُ الأخير بزواله يومَ يعود قارئٌ أو يُنظَّف
/// السجلّ (ع-3/B7)، فلا يتّسع صامتاً.
const _classicReaderRetired = <PosButton>{
  PosButton.delivery,
  PosButton.hold,
  PosButton.offers,
  PosButton.keyboard,
};

void main() {
  final names = _providerNames();
  final picposSrc = _sources([
    'lib/presentation/pos_picpos',
    // حوار الفواتير السابقة مشتركٌ بين الواجهتين.
    'lib/presentation/pos/widgets/pos_previous_invoices_dialog.dart',
  ]);
  final classicSrc = _sources(['lib/presentation/pos']);

  group('المرساة — الاستخراج يمسك المزوّدات فعلاً', () {
    test('لكلِّ زرٍّ غيرِ مقفولٍ مزوِّدٌ مُستخرَج من المصدر', () {
      final unlocked = kPosButtons.where((s) => !s.locked).map((s) => s.id);
      // مرساةٌ: لو فشل الـregex لخرجت الخريطةُ فارغةً وأخضرت كلُّ الفحوص.
      expect(names.length, greaterThanOrEqualTo(15));
      expect(names.keys.toSet(), unlocked.toSet());
    });
  });

  group('كلُّ زرٍّ يُقرأ في واجهته', () {
    for (final spec in kPosButtons.where((s) => !s.locked)) {
      for (final layout in spec.layouts) {
        final retired =
            layout == PosLayout.classic && _classicReaderRetired.contains(spec.id);
        test('${spec.id.name} يُقرأ في واجهة ${layout.name}', () {
          final provider = names[spec.id]!;
          final src = layout == PosLayout.picpos ? picposSrc : classicSrc;
          expect(
            src.contains(provider),
            isTrue,
            reason:
                '${spec.settingKey} محفوظٌ من شاشة الإعدادات لكنّ $provider لا '
                'يُقرأ في واجهة ${layout.name} — زرٌّ لا يُخفى.',
          );
        }, skip: retired ? 'قارئُه حُذف مع pos_header.dart (ع-3/B2)، DEFECT-195' : null);
      }
    }

    test('الإعفاءُ الكلاسيكيُّ لا يُخفي قارئاً عاد: كلُّ مُعفىً بلا قارئ فعلاً', () {
      for (final id in _classicReaderRetired) {
        expect(
          classicSrc.contains(names[id]!),
          isFalse,
          reason: '${id.name} له قارئٌ في الكلاسيكيّة الآن — احذفه من '
              '`_classicReaderRetired`.',
        );
      }
    });
  });

  group('لا مفتاحَ ظهورٍ يُكتَب بلا قارئ', () {
    final keyRe = RegExp(r"'((?:pos_)?show_\w+)'");
    final providersSrc = _dartFiles(
      'lib/data/providers',
    ).map((f) => f.readAsStringSync()).join('\n');

    // مفاتيحُ ظهور البيع السريع التي تكتبها الإعدادات: حوارُ البيع السريع،
    // «إعدادات الأجهزة»، وشاشةُ الأزرار (مفاتيحُها في السجلّ).
    // ⚠️ لا نمسح `settings_picpos` كلَّه: فيه `show_eta_einvoice` وأخواتها
    // وهي إعداداتُ إظهارٍ لميزةٍ أخرى لا علاقة لها بشاشة البيع.
    final writers = <File>[
      for (final f in _dartFiles('lib/presentation/widgets/settings'))
        if (f.path.contains('pos_settings_widget') ||
            f.path.contains('hardware_settings_widget'))
          f,
      File('lib/domain/models/pos_button_visibility.dart'),
    ];
    final written = <String>{
      for (final f in writers)
        for (final m in keyRe.allMatches(f.readAsStringSync())) m.group(1)!,
    };

    // الشاشةُ التي يقرؤها الكاشير: كلُّ ما تحت pos وpos_picpos.
    final cashierSrc = _sources([
      'lib/presentation/pos',
      'lib/presentation/pos_picpos',
    ]);

    test('المرساة: المفاتيح المكتوبة تشمل مفاتيحَ معروفةً', () {
      expect(written, containsAll(['pos_show_barcode', 'show_tax_button_pos']));
    });

    for (final key in written) {
      final keySpecs = kPosButtons.where((s) => s.settingKey == key);
      // زرٌّ كلاسيكيٌّ وحدَه قارئُه حُذف (ع-3/B2) — DEFECT-195.
      final retired =
          keySpecs.isNotEmpty &&
          _classicReaderRetired.contains(keySpecs.first.id) &&
          keySpecs.first.layouts.every((l) => l == PosLayout.classic);
      test('$key له مزوِّدٌ يُقرأ في شاشة البيع', skip: retired
          ? 'زرٌّ كلاسيكيٌّ حُذف قارئُه مع pos_header.dart (ع-3/B2)، DEFECT-195'
          : null, () {
        // اسمُ المزوّد = أقربُ `final xProvider =` يسبق قراءة المفتاح.
        final at = providersSrc.indexOf("getSettingValue('$key')");
        final spec = kPosButtons.where((s) => s.settingKey == key);
        String? provider;
        if (spec.isNotEmpty) {
          provider = names[spec.first.id];
        } else if (at >= 0) {
          final before = providersSrc.substring(0, at);
          provider = RegExp(r'final (\w+) =').allMatches(before).last.group(1);
        }
        expect(
          provider,
          isNotNull,
          reason: '$key يُكتَب في الإعدادات ولا مزوِّدَ يقرؤه',
        );
        expect(
          cashierSrc.contains(provider!),
          isTrue,
          reason: '$key محفوظٌ لكنّ $provider لا يُقرأ في شاشة البيع',
        );
      });
    }

    test('show_work_order_button لم يعد يُكتَب (لا زرَّ له)', () {
      expect(written, isNot(contains('show_work_order_button')));
    });
  });

  group('محرِّرٌ واحدٌ لمفاتيح الظهور', () {
    test('«إعدادات الأجهزة» لا تلمس مفاتيح الظهور', () {
      final src = _read(
        'lib/presentation/widgets/settings/hardware_settings_widget.dart',
      );
      expect(src, isNot(contains("'show_")));
      expect(src, isNot(contains("'pos_show_")));
      expect(src, isNot(contains('InPOSProvider')));
    });

    test('حوار البيع السريع لا يكتب مفاتيح السجلّ (المحرّر شاشةُ الأزرار)', () {
      final dialog = [
        'pos_settings_widget.dart',
        'pos_settings_widget_storage.dart',
        'pos_settings_widget_main_section.dart',
      ].map((n) => _read('lib/presentation/widgets/settings/$n')).join('\n');
      for (final s in kPosButtons.where((s) => !s.locked)) {
        expect(
          dialog.contains("'${s.settingKey}'"),
          isFalse,
          reason: '${s.settingKey} له محرّران: الحوار كان يكتب قيمةً قديمة',
        );
      }
      expect(dialog, contains('PosButtonsVisibilitySection'));
    });

    test('شاشة الأزرار تُبنى من السجلّ لا من قائمة مكتوبة يدوياً', () {
      final section = _read(
        'lib/presentation/widgets/settings/pos_buttons_visibility_section.dart',
      );
      expect(section, contains('posButtonsFor('));
      expect(section, isNot(contains("'show_")));
      expect(section, isNot(contains("'pos_show_")));
    });
  });

  group('الاختصارُ المخفيُّ معطَّل', () {
    // ع-3/B2: حُذفت شاشةُ البيع الكلاسيكيّة (`pos_main_screen.dart`) فسقط
    // فحصُها المصدريّ؛ بقي فحصُ شاشة PicPos الحيّة (المصدرُ نفسه الذي يقرؤه
    // الاختبارُ منذ البداية). خريطةُ `classicShortcutButtons` تبقى مقيسةً في
    // الفحص الأخير أدناه وفي `pos_buttons_visibility_widget_test`.
    test('شاشة PicPos تمرّ كلَّ مفتاحٍ على بوّابة الاختصارات', () {
      expect(
        _read('lib/presentation/pos_picpos/screens/picpos_pos_screen.dart'),
        contains('picposShortcutAllowed('),
      );
    });

    test('كلُّ مفتاحٍ في خريطة PicPos معالَجٌ فعلاً في الشاشة', () {
      final picpos = _read(
        'lib/presentation/pos_picpos/screens/picpos_pos_screen.dart',
      );
      for (final key in picposShortcutButtons.keys) {
        final name = key.debugName!.toLowerCase();
        expect(picpos, contains('LogicalKeyboardKey.$name'), reason: name);
      }
    });

    test('الأزرار المرتبطة بالاختصارات معروضةٌ في الواجهة المقابلة', () {
      for (final b in classicShortcutButtons.values) {
        expect(posButtonSpec(b).layouts, contains(PosLayout.classic));
        expect(posButtonSpec(b).locked, isFalse);
      }
      for (final b in picposShortcutButtons.values) {
        expect(posButtonSpec(b).layouts, contains(PosLayout.picpos));
        expect(posButtonSpec(b).locked, isFalse);
      }
    });
  });
}
