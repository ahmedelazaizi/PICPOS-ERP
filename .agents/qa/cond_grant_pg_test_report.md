# Conditional-grant PostgreSQL test: permanent test replaces three empty skipped tests

## What changed
- New `server/test/cond_grant_pg_test.dart` (tag `postgres`, 3 tests). It is the external probe, ported to the shared `support/harness.dart`.
  - Each test gets its own schema in the test database and drops it afterwards. This is the existing harness pattern. It does not create a separate database.
  - The existing PG tests have no automatic skip. They carry only the `postgres` tag. Because the task required an automatic skip, the new test checks the `TEST_DB_HOST`/`TEST_DB_PORT` socket first and skips the whole group with a clear reason when PostgreSQL is unreachable.
- `server/test/cond_grant_semantics_test.dart`: removed the two empty `skip` tests. A comment now points to the new test.
- `server/test/cond_grant_mitigations_test.dart`: removed the one empty `skip` test and updated the header comment to point to the new test.
- No other test was removed. No production code changed. No `pubspec.yaml` change.

## Results
- With PG (container on 55432 only): new test 3/3 passed.
- Mutation: I changed `AdminUser.canExecute` to `has(code)`. The "conditional grant => 403 approval_required" test failed (expected 403, got 202 queued). I restored the file and the SHA-256 matches the original (FF3231CC...19D2).
- Without PG (`TEST_DB_PORT=59999`): the 3 new tests are skipped with "PostgreSQL is not reachable at 127.0.0.1:59999 ...". The three cond_grant files exit 0.
- Full `dart test` in `server/` with PG: 202 passed, 0 skipped, 0 failed. Before the change it was 199 passed and 3 skipped.
- `dart analyze` in `server/`: No issues found.
- `verify_delivery.ps1` without `-Fix`: FAIL=0, WARN=1. The warning is only about dart/flutter processes still running.

## Not verified
- `run_full_gate.ps1 -Target test/structural` exited 1. The error is `SQLCipher DLL not found: build\windows\x64\plugins\sqlcipher_flutter_libs\Release\sqlite3.dll`. The lane has no Windows build output, and `D:\PICPOS-ERP\build` does not have the DLL either. Nothing here points at the change. The structural gate needs that Windows build before it can pass, and I have not seen it pass. Re-run it once the build finishes.
- No commit or push.
