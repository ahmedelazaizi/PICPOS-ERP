# picpos_erp (issuer shim)

This is NOT the application. It holds copies (same content; line endings normalised to LF) of the pure-Dart
sources that `tool/license/issue_license_support.dart` imports as
`package:picpos_erp/...`; the list is in `COPIED_FILES.txt`.

Why a copy instead of `path: ../../`: depending on the real `picpos_erp` makes
the Windows build pull in every plugin of the main app (audio, sqlcipher, serial
port, ...); in this environment that build fails in `audioplayers_windows`, and
it would bloat a tiny service tool anyway.

Nothing here is edited by hand. `test/shim_sync_test.dart` compares the SHA-256
of every copy (CR bytes ignored) with the file in the main `lib/` and fails if they drift. To
refresh, copy the files again from `lib/` and run the tests.
