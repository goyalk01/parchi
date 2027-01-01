# Decisions log

`IMPLEMENTATION_PLAN.md` (v1.1) is frozen while building. Changes go here as short entries and get folded into the plan after the first real-shop test. Where an entry conflicts with the plan, **this file wins**.

## 2026-12-11 — v0.1 scope: one phone, no release work

Target: a build for one shopkeeper's Android phone (installed directly), not a public release.

**Skipped for v0.1:** Play Store packaging, target API 36 and 16 KB alignment checks, multi-OEM testing, privacy policy, PIN lock, ARB/two-language UI (write labels in the language the shopkeeper reads fastest), Google Drive OAuth, custom Kotlin WhatsApp channel.

**Kept as written:** Flutter + Drift, integer paise, 6-table ledger, triggers, minimal item-name + amount entry, cash-by-default checkout, manual UPI "Confirm Paid", two-pass FIFO khata.

Install: `flutter build apk --release` (universal APK), send via WhatsApp, allow "install unknown apps" once.

## D-01 — Add a Bills tab (supersedes plan 10.1)

Bill Detail was only reachable through Customers, so walk-in cash bills could never be re-shared or voided. Add a **Bills** tab: newest first, search by number or customer, "show void" toggle, tap opens Bill Detail (Share, Duplicate as new bill, Void). Backed by the `recentBills` query in `schema.drift`.

Navigation becomes: Billing · Bills · Customers · Reports · Settings.

## D-02 — Receipts are rendered as PNG images, not PDFs (supersedes plan 9.5 and fixes-ledger #18 for v0.1)

Dart's `pdf` package does not shape complex scripts on its own (a separate package exists just to fix Hindi shaping), so Devanagari conjuncts and matras are at risk. Flutter's own text engine shapes Hindi correctly. So:

- Build the receipt as a normal Flutter widget (fixed width, white background), capture it to PNG offscreen (for example with the `screenshot` package's `captureFromLongWidget`, or a `RepaintBoundary` in an `OverlayEntry`), use a pixel ratio of about 3.
- Bundle Noto Sans and Noto Sans Devanagari as Flutter fonts so the look is identical on every phone.
- Share with `share_plus` (`XFile(path, mimeType: 'image/png')`). WhatsApp previews the image inline.
- QR inside the receipt uses `qr_flutter`. Also print the plain UPI ID text under it (a customer cannot scan a QR on their own screen with the same phone).
- Same rules as before: hide blank fields, 2-column table when all qty = 1, QR only when balance due and UPI ID set, "Balance as on <date>", VOID banner, never persist images (temp cache, purge after 1 hour).
- The PDF generator is optional later (formal or printable bills).

## D-03 — Shop logo stored as `logo_bytes` BLOB (supersedes `logo_path`)

A file path is not included when the SQLite file is backed up or restored. Store the resized logo (max 256x256, at most 64 KB, enforced by a CHECK) in `shop_profile.logo_bytes`.

## D-04 — Backup for v0.1: "Share DB backup" button, Drive later

Settings gets one button: run `VACUUM INTO '<cache>/shopbill_backup.db'` (outside a transaction), gzip it, share the `.gz` through the share sheet to a WhatsApp chat you own. Do **not** copy the live `.db` file (WAL data may be missing). Show "Last backup: <date>" on the Billing tab, amber after 3 days, red after 7.

When Drive is added later: keep the newest **7** backups (instead of 2), allow mobile data, and follow `google_sign_in` v7 (separate `authorizeScopes` for `drive.appdata`; check the package README for the Android `serverClientId` requirement).

## D-05 — Drift setup uses `drift_flutter` (supersedes plan 5.1 SQLite row)

Current Drift docs open databases with `drift_flutter`'s `driftDatabase(name: ...)`, which brings in SQLite itself. Do not add `sqlite3_flutter_libs` directly. When release work starts, verify 16 KB alignment on the real build (`zipalign -v -c -P 16 4`).

## D-06 — Trigger T5: bills are immutable

`trg_bills_immutable` blocks changes to numbers, amounts, customer and date; only `active -> void` (plus note and overrides) is allowed. Matches plan decision ADR-011.

## D-07 — Schema discipline before the first real bill

Run the app on your own phone with fake data until the billing and khata flows feel right. From the first real bill on the shopkeeper's phone, treat every schema change as a migration (`schemaVersion` bump plus `onUpgrade` step plus a test).


## Stage 6A — App identity, signing, permissions, and fonts

- **Package ID:** Final Android `applicationId` and `namespace` are `com.goyalk01.shopbill` (matching `MainActivity.kt`).
- **App name & icon:** Launcher label is `Parchi`, with an adaptive vector receipt icon on `#1F6F5C` (plus monochrome themed variant and legacy `mipmap-*dpi` PNG fallback).
- **Release signing:** `android/app/build.gradle.kts` reads `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` from the environment (decoded from GitHub secrets in CI) and falls back to the `debug` signing config when no keystore is provided.
- **Storage permissions:** Legacy plugin-added `WRITE_EXTERNAL_STORAGE` is capped at `maxSdkVersion="28"` and `READ_EXTERNAL_STORAGE` at `maxSdkVersion="32"` via `tools:node="replace"`.
- **Network permission:** `android.permission.INTERNET` is removed from the merged release manifest via `tools:node="remove"` until Drive backup is added (debug/profile overlays retain it for tooling).
- **Bundled fonts:** Registered `NotoSans` and `NotoSansDevanagari` (weights 400 and 700) from `assets/fonts/`, set `NotoSansDevanagari` as the app theme `fontFamilyFallback`, and applied both families across `ReceiptWidget` text styles for consistent Devanagari rendering.

## Stage 6B-1 — Authoritative CI builds and signing-mode labels

- GitHub Actions (`--build-number=${{ github.run_number }}`) is the single authoritative release APK builder; never install a local default `+1` build over a CI-installed APK.
- CI exports `SIGNING_MODE=release` when `ANDROID_KEYSTORE_BASE64` is configured and `SIGNING_MODE=debug` with a workflow warning otherwise, labeling artifacts `parchi-release-apk` or `parchi-debug-signed-apk` so a debug-signed APK cannot be mistaken for a release build.
