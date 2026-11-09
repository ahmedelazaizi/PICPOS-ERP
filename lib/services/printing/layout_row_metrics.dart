/// Row-height measurement for `style.autoRowHeight` (plan item G4).
///
/// Pure arithmetic, no `package:pdf`: the layout engine must know a row's
/// height *before* the painter draws it, and the `pdf` package silently drops
/// text lines that do not fit their box. So the estimate errs on the generous
/// side: a little spare room beats a lost word on paper.
library;

import 'dart:math' as math;

const double _ptPerMm = 2.8346;
const double _mmPerPt = 0.3528;

/// Line pitch of the printed font as a multiple of the font size. Measured on
/// the real renderer (Noto Naskh Arabic, 9 pt: consecutive wrapped lines are
/// 15.3 pt apart = 1.70 x) plus ~3% spare.
const double kPrintedLineHeightFactor = 1.75;

// Average advance per glyph, in em. Measured Arabic text on paper averages
// ~0.40 em per character; the figures below keep ~12-15% spare so wrapping is
// never under-estimated (a missing line is silently dropped by `pdf`).
const double _arabicEm = .46;
const double _latinUpperEm = .68;
const double _latinLowerEm = .56;
const double _digitEm = .58;
const double _spaceEm = .26;
const double _otherEm = .6;

/// A name box that must never truncate (rune budget used by narrow rows).
const int kNoRuneLimit = 1 << 30;

bool _isArabic(int r) =>
    (r >= 0x0600 && r <= 0x06FF) ||
    (r >= 0x0750 && r <= 0x077F) ||
    (r >= 0xFB50 && r <= 0xFDFF) ||
    (r >= 0xFE70 && r <= 0xFEFF);

double _glyphEm(int r) {
  if (r == 0x20 || r == 0xA0) return _spaceEm;
  if (_isArabic(r)) return _arabicEm;
  if (r >= 0x30 && r <= 0x39) return _digitEm;
  if (r >= 0x41 && r <= 0x5A) return _latinUpperEm;
  if (r >= 0x61 && r <= 0x7A) return _latinLowerEm;
  return _otherEm;
}

double _wordWidthPt(String word, double fontSizePt) {
  var em = 0.0;
  for (final r in word.runes) {
    em += _glyphEm(r);
  }
  return em * fontSizePt;
}

/// Number of printed lines [text] needs inside [widthMm] at [fontSizePt].
///
/// Greedy word wrap; a single word wider than the box is split across lines.
/// Explicit `\n` starts a new line (item notes are appended that way).
int estimateWrappedLines(String text, double widthMm, double fontSizePt) {
  final maxPt = math.max(widthMm * _ptPerMm, fontSizePt);
  var lines = 0;
  for (final paragraph in text.split('\n')) {
    var count = 1;
    var used = 0.0;
    for (final word in paragraph.split(' ')) {
      if (word.isEmpty) continue;
      final w = _wordWidthPt(word, fontSizePt);
      final gap = used == 0 ? 0.0 : _spaceEm * fontSizePt;
      if (used + gap + w <= maxPt) {
        used += gap + w;
      } else if (w <= maxPt) {
        count++;
        used = w;
      } else {
        // Over-long token: it fills whole lines and leaves a remainder.
        final fresh = used == 0 ? 0 : 1;
        count += fresh + (w / maxPt).ceil() - 1;
        used = w % maxPt;
      }
    }
    lines += count;
  }
  return math.max(1, lines);
}

/// Height in mm of a text box holding [text] wrapped at [widthMm]
/// (padding included), never below [minHeightMm].
double wrappedTextHeightMm({
  required String text,
  required double widthMm,
  required double fontSizePt,
  required double paddingMm,
  required double minHeightMm,
}) {
  final lines = estimateWrappedLines(text, widthMm - paddingMm * 2, fontSizePt);
  final needed =
      lines * fontSizePt * _mmPerPt * kPrintedLineHeightFactor + paddingMm * 2;
  return math.max(minHeightMm, needed);
}

/// Height of a one-line-per-cell table row whose cells may wrap: the tallest
/// cell decides, [minHeightMm] stays the floor.
double autoRowHeightMm({
  required List<String> texts,
  required List<double> widthsMm,
  required double fontSizePt,
  required double paddingMm,
  required double minHeightMm,
}) {
  var height = minHeightMm;
  for (var i = 0; i < texts.length && i < widthsMm.length; i++) {
    height = math.max(
      height,
      wrappedTextHeightMm(
        text: texts[i],
        widthMm: widthsMm[i],
        fontSizePt: fontSizePt,
        paddingMm: paddingMm,
        minHeightMm: minHeightMm,
      ),
    );
  }
  return height;
}
