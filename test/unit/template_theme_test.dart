// Theme roles (`@accent`, `@accentText`, `@accentSoft`): role resolution, the
// contrast rules, and the guarantee that a design's default theme renders
// byte-for-byte what the literal colours rendered before the roles existed.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/ready_gallery.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/domain/printing/template_theme_palette.dart';
import 'package:picpos_erp/domain/printing/template_theme_resolver.dart';

import '../helpers/ready_theme_harness.dart';

const _plain = '#94A3B8';

TemplateElement _el(
  String id, {
  String? ink,
  String? fill,
  String? border,
  ElementKind kind = ElementKind.text,
}) => TemplateElement(
  id: id,
  contentKey: '',
  xMm: 0,
  yMm: 0,
  wMm: 10,
  hMm: 5,
  labelAr: id,
  colorHex: ink,
  kind: kind,
  boxStyle: ElementBoxStyle(fillHex: fill, borderHex: border, borderWidth: 0.4),
);

TableSpec _table({String? header, String? text, String? zebra, String? line}) =>
    TableSpec(
      columns: const [TableColumn(key: 'name', labelAr: 'الصنف')],
      headerBackgroundHex: header,
      headerTextHex: text,
      alternateRowHex: zebra,
      lineColorHex: line,
    );

TemplateDocument _doc(
  List<TemplateElement> elements, {
  TableSpec? table,
  TemplateTheme? theme,
}) => TemplateDocument(
  paper: const PaperSpec(
    widthMm: 210,
    heightMm: 297,
    margins: MarginsMm.all(5),
  ),
  bands: [TemplateBand(id: BandId.header, heightMm: 20, elements: elements)],
  table: table,
  theme: theme,
);

TemplateElement _first(TemplateDocument d, String id) =>
    d.bands.single.elements.firstWhere((e) => e.id == id);

void main() {
  group('role resolution', () {
    final theme = TemplateTheme.fromAccent('#1E3A5F');

    test('roles map to the theme; fills keep the exact accent', () {
      expect(theme.resolve('@accent', fill: true), '#1E3A5F');
      expect(theme.resolve('@accent'), '#1E3A5F'); // dark: already readable
      expect(theme.resolve('@accentText'), '#FFFFFF');
      expect(theme.resolve('@accentSoft'), theme.accentSoft);
      expect(theme.accentSoft, isNot('#1E3A5F'));
    });

    test('literals, null and unknown roles are returned untouched', () {
      expect(theme.resolve('#94A3B8'), '#94A3B8');
      expect(theme.resolve(null), isNull);
      expect(theme.resolve('@nonsense'), '@nonsense');
    });

    test('grayscale: ink black, accent fills light gray, text black', () {
      final gray = theme.copyWith(grayscale: true);
      expect(gray.resolve('@accent'), '#000000');
      expect(gray.resolve('@accent', fill: true), '#E5E7EB');
      expect(gray.resolve('@accentText'), '#000000');
      expect(gray.resolve('@accentSoft'), '#F3F4F6');
    });

    test('hex normalisation accepts 6 digits with or without #', () {
      expect(normalizeHex('abc123'), '#ABC123');
      expect(normalizeHex(' #AbC123 '), '#ABC123');
      for (final bad in ['#12345', 'GGGGGG', '#1234567', '', null, 5]) {
        expect(normalizeHex(bad), isNull, reason: '$bad');
      }
    });

    test('JSON round trip keeps accent, soft, text and grayscale', () {
      final original = TemplateTheme.fromAccent('#9F1239', grayscale: true);
      expect(TemplateTheme.fromJson(original.toJson()), original);
      expect(TemplateTheme.fromJson({'accent': 'nope'}), isNull);
      expect(TemplateTheme.fromJson('x'), isNull);
    });

    test('columnsJson parsing never throws', () {
      expect(
        themeFromColumnsJson('{"columns":[],"theme":${_json(theme)}}'),
        theme,
      );
      expect(themeFromColumnsJson('{"columns":[]}'), isNull);
      expect(themeFromColumnsJson('[{"key":"name"}]'), isNull);
      expect(themeFromColumnsJson('{broken'), isNull);
      expect(themeFromColumnsJson(null), isNull);
    });
  });

  group('contrast', () {
    test('every palette colour carries white text', () {
      for (final c in kThemePalette) {
        final t = TemplateTheme.fromAccent(c.hex);
        expect(t.onAccent, '#FFFFFF', reason: c.name);
        expect(contrastRatio(c.hex, t.onAccent), greaterThanOrEqualTo(4.5));
      }
    });

    test('light accents get dark text, always readable', () {
      for (final light in ['#F5D90A', '#FDE68A', '#FFFF00', '#A3E635']) {
        final t = TemplateTheme.fromAccent(light);
        expect(t.onAccent, isNot('#FFFFFF'), reason: light);
        expect(
          contrastRatio(light, t.onAccent),
          greaterThanOrEqualTo(kMinTextContrast),
          reason: light,
        );
      }
    });

    test('mid tones never fall below AA with the chosen ink', () {
      for (var v = 0; v <= 255; v += 15) {
        for (final hex in [
          '#${_h(v)}${_h(255 - v)}80',
          '#${_h(v)}${_h(v)}${_h(v)}',
          '#80${_h(v)}${_h(255 - v)}',
        ]) {
          expect(
            contrastRatio(hex, contrastingInk(hex)),
            greaterThanOrEqualTo(kMinTextContrast),
            reason: hex,
          );
        }
      }
    });

    test('accent used as ink darkens only when it would be unreadable', () {
      final dark = TemplateTheme.fromAccent('#1E3A5F');
      expect(dark.inkAccent, '#1E3A5F');
      final light = TemplateTheme.fromAccent('#F5D90A');
      expect(light.inkAccent, isNot('#F5D90A'));
      expect(
        contrastRatio(light.inkAccent, '#FFFFFF'),
        greaterThanOrEqualTo(5.0),
      );
      // The fill keeps the exact colour the user picked.
      expect(light.resolve('@accent', fill: true), '#F5D90A');
    });
  });

  group('resolving a document', () {
    final custom = TemplateTheme.fromAccent('#9F1239');

    TemplateDocument tagged({TemplateTheme? theme}) => _doc(
      [
        _el('band', fill: '@accent', ink: '@accentText'),
        _el('chip', fill: '@accentSoft', ink: '@accent'),
        _el('card', fill: '#F8FAFC', border: _plain, ink: '#111827'),
      ],
      table: _table(
        header: '@accent',
        text: '@accentText',
        zebra: '@accentSoft',
        line: '#D1D5DB',
      ),
      theme: theme,
    );

    test('a document with no roles is returned as the same object', () {
      final plain = _doc([_el('card', fill: '#F8FAFC', ink: '#111827')]);
      expect(plain.usesThemeRoles, isFalse);
      expect(plain.isThemable, isFalse);
      expect(identical(plain.resolveTheme(), plain), isTrue);
    });

    test('a custom theme recolours only role-tagged colours', () {
      final resolved = tagged(theme: custom).resolveTheme();

      final band = _first(resolved, 'band');
      expect(band.boxStyle.fillHex, '#9F1239');
      expect(band.colorHex, '#FFFFFF');
      final chip = _first(resolved, 'chip');
      expect(chip.boxStyle.fillHex, custom.accentSoft);
      expect(chip.colorHex, custom.inkAccent);
      final card = _first(resolved, 'card');
      expect(card.boxStyle.fillHex, '#F8FAFC');
      expect(card.boxStyle.borderHex, _plain);
      expect(card.colorHex, '#111827');
      // Box facts other than colour survive the resolution.
      expect(band.boxStyle.borderWidth, 0.4);
      expect(band.wMm, 10);

      final table = resolved.table!;
      expect(table.headerBackgroundHex, '#9F1239');
      expect(table.headerTextHex, '#FFFFFF');
      expect(table.alternateRowHex, custom.accentSoft);
      expect(table.lineColorHex, '#D1D5DB');
    });

    test('light accent: band text is dark and readable', () {
      final light = TemplateTheme.fromAccent('#F5D90A');
      final band = _first(tagged(theme: light).resolveTheme(), 'band');
      expect(band.boxStyle.fillHex, '#F5D90A');
      expect(
        contrastRatio(band.boxStyle.fillHex!, band.colorHex!),
        greaterThanOrEqualTo(kMinTextContrast),
      );
    });

    test('roles without a stored theme use the default design colours', () {
      final resolved = tagged().resolveTheme();
      expect(_first(resolved, 'band').boxStyle.fillHex, '#155E75');
      expect(_first(resolved, 'chip').boxStyle.fillHex, '#ECFEFF');
      expect(resolved.table!.headerTextHex, '#FFFFFF');
    });

    test('grayscale turns the accent fill light and its text black', () {
      final gray = tagged(theme: custom.copyWith(grayscale: true));
      final band = _first(gray.resolveTheme(), 'band');
      expect(band.boxStyle.fillHex, '#E5E7EB');
      expect(band.colorHex, '#000000');
      expect(_first(gray.resolveTheme(), 'chip').colorHex, '#000000');
    });

    test('resolving twice changes nothing more (no tokens left)', () {
      final once = tagged(theme: custom).resolveTheme();
      expect(once.usesThemeRoles, isFalse);
      expect(identical(once.resolveTheme(), once), isTrue);
    });
  });

  group('generated designs', () {
    final entries = readyEntries();

    test('only the modern designs carry roles and a default theme', () {
      for (final e in entries) {
        final text = readyAssetText(e.file);
        final hasRoles = text.contains('"@accent');
        expect(hasRoles, e.style == 'modern', reason: e.id);
        expect(text.contains('"theme"'), e.style == 'modern', reason: e.id);
      }
      expect(entries.where((e) => e.style == 'modern'), hasLength(14));
    });

    test('the default theme renders exactly the literal colours of before', () {
      for (final e in entries.where((e) => e.style == 'modern')) {
        final asset = readyAssetText(e.file);
        final theme = TemplateTheme.fromJson(
          (layoutReadyDesign(asset).document.theme ??
                  (throw StateError('no theme: ${e.id}')))
              .toJson(),
        )!;
        final literal = asset
            .replaceAll('"@accentText"', '"${theme.onAccent}"')
            .replaceAll('"@accentSoft"', '"${theme.accentSoft}"')
            .replaceAll('"@accent"', '"${theme.accent}"');
        expect(literal.contains('"@'), isFalse, reason: e.id);

        final tagged = layoutReadyDesign(asset);
        final before = layoutReadyDesign(literal);
        expect(opsOf(tagged.pages), opsOf(before.pages), reason: e.id);
        expect(geometryOf(tagged.pages), geometryOf(before.pages));
      }
    });

    test('a custom accent changes only role-tagged ops, never geometry', () {
      for (final e in entries.where((e) => e.style == 'modern')) {
        final asset = readyAssetText(e.file);
        final base = layoutReadyDesign(asset);
        final themed = layoutReadyDesign(
          asset,
          choice: const ReadyThemeChoice(accent: '#9F1239'),
        );
        expect(geometryOf(themed.pages), geometryOf(base.pages), reason: e.id);
        final a = opsOf(base.pages);
        final b = opsOf(themed.pages);
        expect(b, hasLength(a.length), reason: e.id);
        expect(b, isNot(a), reason: '${e.id}: the accent did not apply');
        final defaults = base.document.theme!;
        for (var i = 0; i < a.length; i++) {
          if (a[i] == b[i]) continue;
          // A changed op was one of the accent roles by default.
          final colours = {
            defaults.accent,
            defaults.accentSoft,
            defaults.onAccent,
          };
          expect(
            colours.any(a[i].contains),
            isTrue,
            reason: '${e.id}: op $i changed but was not accent-coloured',
          );
        }
      }
    });
  });
}

String _json(TemplateTheme t) =>
    '{"accent":"${t.accent}","accentSoft":"${t.accentSoft}"'
    ',"accentText":"${t.accentText}"}';

String _h(int v) => v.toRadixString(16).padLeft(2, '0');
