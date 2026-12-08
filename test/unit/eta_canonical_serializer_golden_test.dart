// التسلسلُ القانونيُّ الرسميّ — اختباراتٌ ذهبيّةٌ **بالبايت** على أمثلة ETA.
//
// الأمثلةُ في `test/fixtures/eta/` (روابطُها في README هناك). المُسلسِلُ يجب أن
// يُنتج بايتاتِ `one-doc-serialized.json.txt` الرسميّ بالضبط، وSHA-256 لها.
// وقيمةُ الهشّ المرجعيّة محسوبةٌ **خارج الكود** (Get-FileHash) لا من مُسلسِلنا.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/e_invoicing/eta_canonical_serializer.dart';
import 'package:picpos_erp/services/e_invoicing/eta_decimal.dart';
import 'package:picpos_erp/services/e_invoicing/eta_json.dart';

const _dir = 'test/fixtures/eta';

/// SHA-256 لبايتات `one-doc-serialized.json.txt` — من PowerShell `Get-FileHash`.
const _officialSha256 =
    'd43fae25b02b7e466fa5aa39e5fa45c7d92661e5b0a0e7964e04783bff3c2651';

void main() {
  final unsigned = File('$_dir/one-doc.json').readAsStringSync();
  final signedDoc = File('$_dir/one-doc-I.json').readAsStringSync();
  final expectedBytes = File('$_dir/one-doc-serialized.json.txt').readAsBytesSync();

  group('مثال المصلحة الرسميّ بالبايت', () {
    test('🔴 المُسلسِلُ يعطي النصَّ الرسميَّ بالبايت (UTF-8)', () {
      final tree = EtaJson.parse(unsigned) as Map<String, Object?>;
      final bytes = EtaCanonicalSerializer.canonicalBytes(tree);

      expect(bytes.length, expectedBytes.length);
      expect(bytes, orderedEquals(expectedBytes),
          reason: 'أيُّ فرقٍ بايتٍ واحدٍ يُبطل كلَّ توقيع');
    });

    test('🔴 وSHA-256 للبايتات = الهشُّ المرجعيُّ المحسوبُ خارجَ الكود', () {
      final tree = EtaJson.parse(unsigned) as Map<String, Object?>;
      final bytes = EtaCanonicalSerializer.canonicalBytes(tree);

      expect(EtaCanonicalSerializer.sha256Hex(bytes), _officialSha256);
      expect(EtaCanonicalSerializer.sha256Hex(expectedBytes), _officialSha256,
          reason: 'مرساة: الهشُّ المرجعيّ صحيحٌ للملفّ الرسميّ نفسه');
      expect(EtaCanonicalSerializer.sha256Hex(bytes).length, 64); // 32 بايت
    });

    test('المسلسَلُ من نصِّ JSON مباشرةً يطابق أيضاً', () {
      expect(
          utf8.encode(EtaCanonicalSerializer.serializeJsonText(unsigned)),
          orderedEquals(expectedBytes));
    });

    test('🔴 المستندُ بعد التوقيع (`one-doc-I.json`) يُسلسَل إلى النصِّ نفسِه — '
        'فـ`signatures` لا تدخل التوقيع', () {
      final bytes = utf8.encode(
          EtaCanonicalSerializer.serializeJsonText(signedDoc));
      expect(bytes, orderedEquals(expectedBytes));

      final withSig = EtaCanonicalSerializer.serializeJsonText(signedDoc,
          excludeSignatures: false);
      expect(withSig.contains('"SIGNATURES"'), isTrue);
      expect(withSig.length, greaterThan(expectedBytes.length),
          reason: 'مرساة: التضمينُ يغيّر النصَّ — فالاستثناءُ فعليّ');
    });

    // 🔴 الدليلُ الأقوى: توقيعُ المصلحة الرسميُّ نفسُه (`one-doc-I.json`) هو بنيةُ
    // CMS تحمل سمةَ messageDigest (OID 1.2.840.113549.1.9.4) = SHA-256 للنصّ
    // المسلسَل. فهشُّنا هو **الهشُّ الذي وقّعتْه المصلحةُ فعلاً** لهذا المستند.
    // (بحثٌ بايتيٌّ عن `06 09 2A864886F70D010904 31 22 04 20 <hash>` — بلا مكتبة CMS.)
    test('🔴 سمةُ messageDigest داخل CMS الرسميّ = SHA-256 لبايتاتنا المسلسَلة',
        () {
      final cms = base64.decode(
          ((EtaJson.parse(signedDoc) as Map)['signatures'] as List)
              .cast<Map>()
              .single['value'] as String);
      final cmsHex =
          cms.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

      final tree = EtaJson.parse(unsigned) as Map<String, Object?>;
      final ourHash = EtaCanonicalSerializer.sha256Hex(
          EtaCanonicalSerializer.canonicalBytes(tree));

      const messageDigestAttr = '06092a864886f70d010904'; // OID messageDigest
      expect(cmsHex, contains('${messageDigestAttr}31220420$ourHash'),
          reason: 'لو اختلف بايتٌ واحدٌ في المسلسِل لاختلف الهشّ عمّا وقّعتْه ETA');
    });

    test('نصُّ الأرقام يُحفَظ حرفياً: 10.50 لا 10.5 و0.00 لا 0', () {
      final text = utf8.decode(expectedBytes);
      expect(text, contains('"GROSSWEIGHT""10.50"'));
      expect(text, contains('"RATE""0.00"'));
      final tree = EtaJson.parse(unsigned) as Map<String, Object?>;
      final out = EtaCanonicalSerializer.serialize(tree);
      expect(out, contains('"GROSSWEIGHT""10.50"'));
    });

    test('قراءةٌ ثمّ كتابةٌ ثمّ قراءةٌ تحفظ التسلسلَ نفسَه (لا إعادةَ ترميز)', () {
      final tree = EtaJson.parse(unsigned) as Map<String, Object?>;
      final rewritten = EtaJson.encode(tree);
      expect(
          utf8.encode(EtaCanonicalSerializer.serializeJsonText(rewritten)),
          orderedEquals(expectedBytes));
    });
  });

  group('قواعدُ الخوارزميّة (وحدات)', () {
    String ser(String json) => EtaCanonicalSerializer.serializeJsonText(json);

    test('أسماءُ الحقول بحروفٍ كبيرة ومحاطةٌ بتنصيص والقيمُ البسيطةُ كذلك', () {
      expect(ser('{"internalID":"a-1","documentType":"i"}'),
          '"INTERNALID""a-1""DOCUMENTTYPE""i"');
    });

    test('المصفوفة: اسمُها مرّةً ثمّ كلُّ عنصرٍ يُسبَق باسمها', () {
      expect(
          ser('{"taxableItems":[{"taxType":"T1"},{"taxType":"T2"}]}'),
          '"TAXABLEITEMS""TAXABLEITEMS""TAXTYPE""T1"'
          '"TAXABLEITEMS""TAXTYPE""T2"');
      expect(ser('{"references":["u1","u2"]}'),
          '"REFERENCES""REFERENCES""u1""REFERENCES""u2"');
      expect(ser('{"a":[]}'), '"A"');
    });

    test('لا ترتيبَ للمفاتيح: الترتيبُ كما في المستند', () {
      expect(ser('{"b":"1","a":"2"}'), '"B""1""A""2"');
    });

    test('الكائنُ المتداخل: اسمُه ثمّ محتواه بلا تنصيصٍ حول الكائن', () {
      expect(ser('{"issuer":{"id":"1"}}'), '"ISSUER""ID""1"');
    });

    test('`signatures` تُسقَط من الجذر فقط لا من الأعماق', () {
      expect(ser('{"a":"1","signatures":[{"signatureType":"I","value":"x"}]}'),
          '"A""1"');
      expect(ser('{"n":{"signatures":"keep"}}'), '"N""SIGNATURES""keep"');
    });

    test('UTF-8 للعربيّ: البايتاتُ بترميز UTF-8 لا UTF-16', () {
      final b = EtaCanonicalSerializer.canonicalBytes(
          <String, Object?>{'name': 'شركة'});
      expect(b, orderedEquals(utf8.encode('"NAME""شركة"')));
    });

    test('الأرقامُ تدخل بنصِّها الحرفيّ، و`double` مرفوضٌ صراحةً', () {
      expect(
          EtaCanonicalSerializer.serialize(
              <String, Object?>{'a': const EtaRawNumber('0.0')}),
          '"A""0.0"');
      expect(
          EtaCanonicalSerializer.serialize(
              <String, Object?>{'a': EtaDecimal.parse('114.500')}),
          '"A""114.5"');
      expect(
          () => EtaCanonicalSerializer.serialize(<String, Object?>{'a': 1.5}),
          throwsArgumentError,
          reason: 'double يُفقد النصَّ ويُدخل خطأ التمثيل');
    });

    test('نتيجةُ canonicalBytes من نوع Uint8List (ما يُمرَّر للمُوقِّع)', () {
      expect(EtaCanonicalSerializer.canonicalBytes(<String, Object?>{'a': 'b'}),
          isA<Uint8List>());
    });
  });

  group('EtaDecimal — خمسُ خانات وتقريبٌ موثَّق', () {
    test('نصفٌ بعيداً عن الصفر عند الخانة السادسة', () {
      expect(EtaDecimal.parse('0.000015').literal, '0.00002');
      expect(EtaDecimal.parse('-0.000015').literal, '-0.00002');
      expect(EtaDecimal.parse('0.000014').literal, '0.00001');
      expect(EtaDecimal.parse('1.234565').literal, '1.23457');
    });

    test('ضجيجُ double يُسقَط: 0.1+0.2 = 0.3 و114.00000000000001 = 114', () {
      expect(EtaDecimal.fromDouble(0.1 + 0.2).literal, '0.3');
      expect(EtaDecimal.fromDouble(114.00000000000001).literal, '114');
      expect(EtaDecimal.fromDouble(1.005).literal, '1.005');
    });

    test('الجمعُ دقيقٌ بلا انجراف: عشرُ مرّاتٍ 0.1 = 1 تماماً', () {
      var s = EtaDecimal.zero;
      for (var i = 0; i < 10; i++) {
        s += EtaDecimal.parse('0.1');
      }
      expect(s.literal, '1');
      expect(s == EtaDecimal.fromInt(1), isTrue);
    });

    test('الضربُ والنسبةُ بتقريبٍ واحد', () {
      expect((EtaDecimal.parse('4.44444') * EtaDecimal.parse('3')).literal,
          '13.33332');
      expect(EtaDecimal.parse('26.5').percent(EtaDecimal.parse('14')).literal,
          '3.71');
      expect(EtaDecimal.parse('0.5').literal, '0.5');
      expect(EtaDecimal.parse('-3.5').literal, '-3.5');
    });
  });
}
