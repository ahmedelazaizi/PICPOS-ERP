/// Local PIN rules for approving commands from the phone (S2 of the admin
/// security plan). The general app-lock PIN may still be 4–6 digits; a PIN
/// that authorises commands must be 6 digits and not trivial to guess.
library;

const kCommandPinLength = 6;

final _sixDigits = RegExp(r'^\d{6}$');

/// True for PINs a bystander would try first: one repeated digit (000000),
/// straight runs up or down (123456, 654321), and short repeating blocks
/// (121212, 123123).
bool isTrivialPin(String pin) {
  if (pin.isEmpty) return true;
  final digits = pin.codeUnits.map((c) => c - 0x30).toList();
  if (digits.every((d) => d == digits.first)) return true;
  for (final step in const [1, -1]) {
    var run = true;
    for (var i = 1; i < digits.length; i++) {
      if (digits[i] - digits[i - 1] != step) run = false;
    }
    if (run) return true;
  }
  for (final period in const [2, 3]) {
    if (digits.length % period != 0) continue;
    var repeats = true;
    for (var i = period; i < digits.length; i++) {
      if (digits[i] != digits[i - period]) repeats = false;
    }
    if (repeats) return true;
  }
  return false;
}

/// [pin] must already be normalised (ASCII digits).
bool meetsCommandPinPolicy(String pin) =>
    _sixDigits.hasMatch(pin) && !isTrivialPin(pin);

/// Where a PIN typed while it is being created stands against the one rule
/// (6 digits, not repeated, not sequential). Drives the live hint.
enum PinDraft { empty, tooShort, notDigits, trivial, ok }

/// [pin] must already be normalised. Never keeps or logs the value.
PinDraft assessPinDraft(String pin) {
  if (pin.isEmpty) return PinDraft.empty;
  if (!RegExp(r'^\d+$').hasMatch(pin) || pin.length > kCommandPinLength) {
    return PinDraft.notDigits;
  }
  if (pin.length < kCommandPinLength) return PinDraft.tooShort;
  return isTrivialPin(pin) ? PinDraft.trivial : PinDraft.ok;
}
