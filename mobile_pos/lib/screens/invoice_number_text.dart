import 'package:flutter/widgets.dart';

/// Wraps an invoice number (`الف-T1-POS-1`: Arabic branch prefix + Latin parts)
/// in a left-to-right isolate so a sentence around it cannot reorder it.
/// DISPLAY only: copy, print payloads and the API keep the raw number.
/// A number with no right-to-left letter reads the same either way: unchanged.
String isolateInvoiceNumber(String number) =>
    _rtlLetter.hasMatch(number) ? '\u2066$number\u2069' : number;

final _rtlLetter = RegExp(r'[\u0590-\u08FF]');

/// An invoice number shown in its written order under an RTL page.
class InvoiceNumberText extends StatelessWidget {
  const InvoiceNumberText(this.number, {super.key, this.style});
  final String number;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    widthFactor: 1,
    heightFactor: 1,
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Text(number, style: style),
    ),
  );
}
