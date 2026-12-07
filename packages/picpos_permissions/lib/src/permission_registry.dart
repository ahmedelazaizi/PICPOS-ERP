import 'data/permission_category_names.dart';
import 'data/permission_entries.dart';
import 'permission_entry.dart';

/// Central permission registry: the source of truth for the code constants.
/// The entries under `data/` are edited by hand; `tool/gen_permission_codes.dart`
/// writes `PermissionCodes` (and the master-list entry file) from them.
abstract final class PermissionRegistry {
  static const List<PermissionEntry> all = kAllPermissionEntries;

  static final Map<String, PermissionEntry> _byKey = {
    for (final e in all) e.key: e,
  };
  static final Map<String, PermissionEntry> _byLegacy = {
    for (final e in all) e.legacyCode: e,
  };

  /// Look up by matrix number or `UNMAPPED.<n>`.
  static PermissionEntry? byKey(String key) => _byKey[key];

  /// Look up by the code used in the code base today.
  static PermissionEntry? byLegacyCode(String code) => _byLegacy[code];

  static Set<String> get keys => _byKey.keys.toSet();
  static Set<String> get legacyCodes => _byLegacy.keys.toSet();

  static Iterable<PermissionEntry> get mapped =>
      all.where((e) => e.isMapped);
  static Iterable<PermissionEntry> get unmapped =>
      all.where((e) => !e.isMapped);

  /// Entries in `masterList` order.
  static List<PermissionEntry> get masterOrdered =>
      List.of(all)..sort((a, b) => a.masterOrder.compareTo(b.masterOrder));

  /// Non-toggleable entries in their display order.
  static List<PermissionEntry> get nonToggleableOrdered =>
      all.where((e) => e.nonToggleableOrder != null).toList()
        ..sort((a, b) => a.nonToggleableOrder!.compareTo(b.nonToggleableOrder!));

  /// Critical financial entries in `masterList` order.
  static List<PermissionEntry> get criticalOrdered =>
      masterOrdered.where((e) => e.critical).toList();

  /// Category key -> Arabic name, in display order.
  static const Map<String, String> categoryNames = kPermissionCategoryNames;
}
