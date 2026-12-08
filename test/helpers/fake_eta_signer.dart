// مُوقِّعٌ وهميٌّ **للاختبارات وحدَها**.
//
// لا يُنتج CAdES-BES حقيقيّاً: يُرجع Base64 لنصٍّ مُعلَن أنّه وهميّ ويحمل SHA-256
// للبايتات التي استلمها، فيُثبت الاختبارُ أيَّ بايتاتٍ وُقِّعت. ولا يُستورَد من
// `lib` أبداً — فلا طريقَ لتوقيعٍ مزيَّفٍ في الإنتاج.
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:picpos_erp/services/e_invoicing/eta_signer.dart';

class FakeEtaSigner implements EtaSigner {
  FakeEtaSigner({this.failWith});

  /// إن لم يكن `null` يرمي هذا الاستثناءَ بدل التوقيع.
  final Object? failWith;

  /// كلُّ ما وُقِّع، بالترتيب.
  final List<Uint8List> signed = <Uint8List>[];

  @override
  Future<String> signCanonical(Uint8List canonicalUtf8Bytes) async {
    if (failWith != null) throw failWith!;
    signed.add(canonicalUtf8Bytes);
    final hash = crypto.sha256.convert(canonicalUtf8Bytes).toString();
    return base64.encode(utf8.encode('FAKE-CADES-BES:$hash'));
  }
}
