# QR pairing — all phone apps (before / after)

## Before

| App | Desktop entry | Payload / endpoint | Phone stores | QR scan? | Manual |
|---|---|---|---|---|---|
| Cashier `mobile_pos` | Settings › Linked apps › PicPos كاشير › «إقران كاشير» (`issueLanPairingCode(kind: pos, branch)`) | LAN v2 `{v:2,kind:pos,url,code,exp,fp,branchId}` → `POST /api/pair` on the desktop, TLS pinned to `fp` | device token + pinned fp + branch/terminal | yes (camera) | address + code + fp |
| Warehouse `mobile_warehouse` | Linked apps › PicPos مخازن › «إقران هاتف مخازن» (kind `warehouse`, branch, TLS required) | LAN v2 kind `warehouse` | same | yes (camera) | address + code + fp |
| Admin `mobile_admin` | Linked apps › PicPos إدارة › «ربط جوال» | **CLOUD** v1 `{v:1,cloudUrl,cloudCode,desktopSigningKey}` → cloud `/manage/pair`; pins the desktop Ed25519 signing key | cloud URL, device token, pinned signing key | **no** — only a pasted-JSON field | cloud URL + code (key fingerprint confirmed by the user) |
| Van/Rep `mobile` | HR › employee › «إصدار رمز اقتران» (and Linked apps › PicPos Van) — code only, **no QR** | **CLOUD** `POST /mobile/pair {code,deviceId,deviceName}` | cloud URL, device token | **no** | cloud URL + code |

Key finding: Admin and Van never talk to the desktop LAN server; they pair with the company cloud
(public-CA https). A LAN `van` kind would give a code the Van app cannot use (no LAN client, no
route policy to scope), so none was added. `LanDeviceRoutePolicy` is untouched.

## After

- New shared, pure-Dart parser in `picpos_api_client`: `CloudPairingQr` (`kind: admin|rep`,
  `{v:1,kind,cloudUrl,cloudCode,exp,desktopSigningKey?}`; old Admin QR without `kind`/`exp` still parses),
  `PairingPayload.requireFor(kind, now)` (wrong kind / expired), `CameraUnavailableException`.
  A cloud QR read by a LAN app (and a LAN QR read by Admin/Van) is refused as "wrong kind".
- Desktop: Admin dialog QR now carries `kind`+`exp` and a countdown; Rep («إصدار رمز اقتران») dialog now shows a
  rep QR (cloud URL + code + expiry + countdown) via `RepPairingQrCard`; the generic `LanPairingDialog`
  (kind chooser flow: client / pos / mirror / admin) now renders the QR of the issued payload and scrolls.
  Cashier and Warehouse dialogs unchanged (already QR). Shared `PairingQrImage` widget.
- Apps: every app has camera QR scan (QR only) + manual fallback + refusals (not-a-QR, other app's QR,
  expired, no TLS) with Arabic+English strings; camera denied / missing shows an explanation and keeps manual
  entry (new `enterManually` button on the scan page).
  Admin: new `lib/scan/camera_scan_view.dart`, `mobile_scanner ^7.4.2` added to `mobile_admin/pubspec.yaml`
  (already in pub cache; lock gained only that package). Van: new `lib/screens/pairing_scan_view.dart`
  (`mobile_scanner` already a dependency).

## Not done / limits
- Fingerprint pinning exists only for the LAN apps (Cashier, Warehouse). Admin pins the desktop signing key
  (carried in the QR); Van has nothing to pin (public-CA cloud).
- Manual entry for Admin/Van still accepts `http://` cloud URLs (labs/emulator `http://10.0.2.2`); only the QR path refuses no-TLS.
- «Open settings» button: no settings/permission plugin is in any app's lockfile (`url_launcher` is only in the
  pub cache, not resolved) — the message explains the Settings path instead.
- Desktop dialog titles were not renamed to «ربط تطبيق …».
- No real camera / phone / pairing round trip was exercised.
