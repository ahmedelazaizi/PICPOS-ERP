import 'kit.dart';

/// Height of the signature cells on A4 / A5.
const signatureHeight = 17.0;

/// The document's signature lines side by side inside a card: a rule with the
/// signer under it. Used where a document has no payment details to show.
void signatureBlock(
  InvoiceKit kit, {
  required double x,
  required double y,
  required double width,
}) {
  final labels = kit.profile.signatures;
  const gap = 4.0;
  final cell = (width - gap * (labels.length - 1)) / labels.length;
  for (var i = 0; i < labels.length; i++) {
    final cellX = x + i * (cell + gap);
    kit.field(
      '',
      'totals',
      [cellX, y + signatureHeight - 6, cell, 0.3],
      kind: 'line',
      ink: '#94A3B8',
    );
    kit.field(
      '',
      'totals',
      [cellX, y + signatureHeight - 5.5, cell, 5],
      text: labels[i],
      font: 8,
      align: 'center',
      ink: '#64748B',
    );
  }
}

/// Signature rows for the rolls: one stacked row per signer, a rule after the
/// label. Returns the height used.
double rollSignatures(InvoiceKit kit, double y) {
  final labels = kit.profile.signatures;
  var top = y;
  for (final label in labels) {
    kit.field(
      '',
      'totals',
      [1.5, top, kit.width - 3, 7],
      text: '$label: ..............',
      font: 8,
      stack: 'financial',
    );
    top += 7;
  }
  return top - y;
}
