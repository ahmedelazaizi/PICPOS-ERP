# Security fix notes — owner action required

## Code change

The web client no longer selects or keeps `password_hash`/`password_salt`, and no longer compares a locally calculated password digest. Login is intentionally disabled with an in-app notice until server-side authentication is implemented. The client user projection is explicitly allowlisted. No Supabase policy or function has been applied from this change.

## Actions outside this repository

1. Stop serving/deploying `web_app` and disable any current hosting/deployment pipeline manually. Purge old deployed artifacts and caches; do not resume distribution until the server-side authentication and database access changes below are deployed and reviewed.
2. In Supabase, review access logs and all deployed clients for reads of the `users` table. Treat exposed password digests as compromised: require password resets/credential rotation for affected users.
3. Rotate the Supabase client key used by this web app and update/remove old deployed configurations. Inspect the repository's Supabase project for any accidentally exposed service-role or other privileged keys; rotate them immediately if exposure is confirmed. Never put a service-role key in web assets.
4. Enable and verify RLS on `public.users`; remove `SELECT` privileges/policies for `anon` and `authenticated` that permit direct table reads. Check grants and policies on every environment, not just production.
5. Deploy and test a server-side login RPC or trusted auth service. It must verify credentials on the server, return only public user fields, apply rate limiting/lockout and active-account checks, and issue a session/token that the server validates for subsequent requests. Do not return hashes, salts, or token secrets. The client currently uses a direct user table model, so replacing it with real Supabase Auth is preferable where feasible.
6. Existing hashes are unsalted SHA-256 and are not suitable for long-term password storage. Migrate/reset credentials to a password KDF such as Argon2id or bcrypt before enabling server verification. Do not reuse the old client-side SHA-256 comparison.

## Supabase change proposal (illustrative; not executed)

After migrating stored password credentials to an appropriate server-side KDF, add a tightly scoped function along these lines. Adapt the credential schema, return fields, and session issuance to the deployed system, and have a Supabase administrator/security reviewer validate permissions before applying:

```sql
-- Proposal only: adapt before execution; do not grant direct users-table reads.
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
REVOKE SELECT ON public.users FROM anon, authenticated;

-- Implement a SECURITY DEFINER login function that:
--   * accepts a username and password over TLS;
--   * performs a rate-limited, constant-time KDF verification server-side;
--   * checks is_active;
--   * returns only id, username, role, full_name, is_active (or a scoped session);
--   * has a fixed safe search_path and minimal EXECUTE grants;
--   * never returns password_hash/password_salt or a reusable credential.
-- Avoid a callable function that simply returns user rows or hashes.
```

The example deliberately does not create a working authentication function: the current credential format and session authorization design need a reviewed migration before a safe implementation can be deployed. Verify with an `anon`/`authenticated` test that direct table reads fail and successful login returns no credential columns.
