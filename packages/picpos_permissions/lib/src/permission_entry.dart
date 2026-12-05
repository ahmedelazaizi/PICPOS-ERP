/// How well a legacy code matches a number in the company matrix (M01-M32).
enum MappingConfidence {
  /// The matrix number is certain; it is the registry key.
  exact,

  /// A candidate exists but a human decision is needed; the key stays
  /// `UNMAPPED.<n>` and the candidate is in [PermissionEntry.suggestedRef].
  near,

  /// No counterpart in the matrix.
  none,
}

/// The three display states of the matrix (enabled / disabled / hidden).
enum PermissionState { enabled, disabled, hidden }

/// One permission. [key] is the matrix number or a temporary `UNMAPPED.<n>`;
/// the code in use today is the [legacyCode] field.
class PermissionEntry {
  const PermissionEntry({
    required this.key,
    required this.legacyCode,
    required this.ownerClass,
    required this.dartName,
    required this.module,
    required this.screen,
    required this.screenNameAr,
    required this.actionNameAr,
    required this.nameAr,
    required this.nameEn,
    required this.category,
    required this.inMasterList,
    required this.confidence,
    required this.suggestedRef,
    this.allowedStates = PermissionEntry.allStates,
  });

  static const Set<PermissionState> allStates = {
    PermissionState.enabled,
    PermissionState.disabled,
    PermissionState.hidden,
  };

  /// `M09.01.03` or `UNMAPPED.<n>`.
  final String key;

  /// The text the code base uses today (`pos_discount`).
  final String legacyCode;

  /// Class holding the Dart constant (`PermissionCodes`), or null when the
  /// code is only a string literal in the master list.
  final String? ownerClass;

  /// Constant name inside [ownerClass] (`posDiscount`).
  final String? dartName;

  /// `M09`; null while unmapped.
  final String? module;

  /// `M09.01`; null while unmapped.
  final String? screen;
  final String? screenNameAr;
  final String? actionNameAr;
  final String nameAr;
  final String nameEn;

  /// The `masterList` category key (`pos`, `sales`, ...).
  final String category;

  /// False for a constant that exists in `PermissionCodes` but has no
  /// `masterList` row.
  final bool inMasterList;
  final MappingConfidence confidence;

  /// Matrix number proposed for a near match; needs a human decision.
  final String? suggestedRef;
  final Set<PermissionState> allowedStates;

  bool get isMapped => !key.startsWith(PermissionEntry.unmappedPrefix);

  static const String unmappedPrefix = 'UNMAPPED.';
}
