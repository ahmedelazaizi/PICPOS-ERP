import 'barcode_normalizer.dart';

/// Timing uses event timestamps, not callback delivery time, so a busy UI does
/// not turn an already-buffered scanner burst into manual typing.
class BarcodeBurstAssembler {
  BarcodeBurstAssembler({this.idleGap = const Duration(milliseconds: 80)});

  final Duration idleGap;
  final StringBuffer _characters = StringBuffer();
  Duration? _lastCharacter;

  bool get hasPendingCharacters => _lastCharacter != null;

  List<String> feed(String characters, Duration timestamp) {
    final completed = <String>[];
    if (_lastCharacter != null && timestamp - _lastCharacter! >= idleGap) {
      completed.addAll(flush(timestamp));
    }
    for (final rune in characters.runes) {
      if (rune == 13 || rune == 10 || rune == 9) {
        final barcode = _finish();
        if (barcode != null) completed.add(barcode);
      } else {
        _characters.writeCharCode(rune);
        _lastCharacter = timestamp;
      }
    }
    return completed;
  }

  List<String> flush(Duration timestamp) {
    if (_lastCharacter == null || timestamp - _lastCharacter! < idleGap) {
      return const [];
    }
    final barcode = _finish();
    return barcode == null ? const [] : [barcode];
  }

  String? _finish() {
    final barcode = normalizeScannedBarcode(_characters.toString());
    final isBurst = barcode.runes.length >= 4;
    reset();
    return isBurst && barcode.isNotEmpty ? barcode : null;
  }

  void reset() {
    _characters.clear();
    _lastCharacter = null;
  }
}
