// SOURCE OF TRUTH: aggregates the entry parts (keep their order).
import '../permission_entry.dart';
import 'permission_entries_1.dart';
import 'permission_entries_2.dart';
import 'permission_entries_3.dart';
import 'permission_entries_4.dart';
import 'permission_entries_5.dart';
import 'permission_entries_6.dart';
import 'permission_entries_7.dart';

const List<PermissionEntry> kAllPermissionEntries = [
  ...kPermissionEntriesPart1,
  ...kPermissionEntriesPart2,
  ...kPermissionEntriesPart3,
  ...kPermissionEntriesPart4,
  ...kPermissionEntriesPart5,
  ...kPermissionEntriesPart6,
  ...kPermissionEntriesPart7,
];
