# ShopBill — Implementation Plan

> Working title: **ShopBill** (placeholder). Plan version 1.1 · Last updated 2026-12-11 (see Appendix F for revision history)
> Repo location: `docs/IMPLEMENTATION_PLAN.md`
> Audience: the developer (solo build), plus any reviewer or shopkeeper tester.

---

## Table of contents

0. How to use this document
1. Product vision and principles
2. Scope and release milestones
3. Functional requirements (with acceptance criteria)
4. Non-functional requirements
5. Tech stack and decision log
6. Architecture and project structure
7. Data model (final schema, triggers, indexes, invariants)
8. Business rules (payments, udhaar, void, FIFO, numbering)
9. Feature specifications (module by module)
10. Screens, navigation and UX rules
11. Services (UPI, PDF, WhatsApp, Backup)
12. Android platform setup
13. Google Drive backup and restore (full procedure)
14. Security and privacy
15. Testing strategy
16. Phased roadmap (tasks, estimates, definition of done)
17. Release and distribution
18. Risk register
19. Open decisions and assumptions
20. Backlog (v1.1 and v2)
21. Fixes ledger (everything found in design review)
22. Appendix (conventions, commands, checklists)

---

## 0. How to use this document

- **Source of truth order:** `lib/db/schema.drift` (schema) > this document > chat notes.
- Every requirement has an ID (`FR-xx`, `NFR-xx`). Reference these IDs in commits and tests, for example `feat: FR-13 UPI confirm sheet`.
- Section 21 lists every bug and edge case already found during design review. Do not re-introduce them. Re-read it before touching the data layer.
- Estimates assume one developer working part-time (about 15 to 20 hours per week).
- **Freeze rule:** this plan is frozen for M0 and M1. Do not edit it while building. Log new decisions as one-line entries in `docs/DECISIONS.md` and fold them back in after the M1 field test. The plan exists to ship code, not to be polished.

---

## 1. Product vision and principles

**Problem.** Small Indian shops (kirana, stationery, hardware, medical, tailors) bill on paper or in WhatsApp chats and track udhaar (credit) in a notebook. Paid apps are heavy, need accounts, and keep data on someone else's server.

**Vision.** A free, offline-first Android app where a shopkeeper can cut a bill in three taps, send it to the customer on WhatsApp, collect by UPI QR, and always know who owes what.

**Principles (use these to settle any design argument):**

| # | Principle | Practical meaning |
|---|---|---|
| P1 | Free to run forever | No servers, no paid APIs, no payment gateway. Infra cost is ₹0. |
| P2 | Local-first | SQLite on the phone is the single source of truth. Works with no internet. |
| P3 | Minimal input | Only **item name** and **amount** are mandatory to cut a bill. Everything else is optional. |
| P4 | Tiny storage | Never store PDFs. Store rows. 10,000 bills should be a few MB. |
| P5 | Money correctness | Integer paise, a payments ledger, DB-level constraints and triggers. |
| P6 | Counter speed | A cash walk-in bill is: type item, type price, tap Save. |
| P7 | Never lose data | Void instead of delete, Drive backup, safe restore. |
| P8 | Honest limits | UPI needs manual "Confirm Paid". WhatsApp needs one tap on Send. Say so in the UI. |

---

## 2. Scope and release milestones

### 2.1 Milestones

| Milestone | Contents | Goal |
|---|---|---|
| **M0** | Project setup, CI-less local build, schema, tests green | Foundation |
| **M1 (field-test build)** | Setup screen, billing screen, cash/UPI/udhaar checkout, PDF, UPI QR, WhatsApp send, success sheet | Put on a real shopkeeper's phone |
| **M2** | Customers, khata, FIFO badges, receive payment, reminders, void | Udhaar management |
| **M3** | Drive backup and restore, daily summary | Data safety and closing report |
| **M4** | PIN/biometric lock, Hindi/English, polish, performance pass | Release candidate |
| **v1.0** | M4 plus field-test fixes, signed APK | Public release |
| **v1.1** | CSV export, date-range reports, scheduled backup, customer merge | Quality of life |
| **v2** | Barcode scan, thermal printing, GST invoice, stock | Growth |

### 2.2 Explicit non-goals for v1

- No online payment gateway or automatic payment confirmation.
- No multi-device live sync (one main phone per shop).
- No cloud server, no user accounts, no analytics SDKs.
- No inventory or stock counts.
- No iOS build (code stays cross-platform, but only Android is tested and shipped).
- No editing of saved bills (correct by void and re-create, see 8.7).

---

## 3. Functional requirements

### 3.1 Setup and catalog

| ID | Requirement | Acceptance criteria |
|---|---|---|
| FR-01 | First launch needs only **shop name** | "Start Billing" enabled when trimmed name is non-empty; lands on billing screen |
| FR-02 | Optional shop fields | Owner name, phone, address, UPI ID, GSTIN, logo (auto-resized, ≤ 50 KB), bill prefix (default `INV-`); all editable in Settings |
| FR-03 | Optional catalog | Add, edit, deactivate items (name, default price, unit). App is fully usable with an empty catalog. Deactivate never breaks old bills |

### 3.2 Billing

| ID | Requirement | Acceptance criteria |
|---|---|---|
| FR-04 | Minimal mandatory input | Bill saves with ≥ 1 line having non-blank name and price ≥ 0. Nothing else required (except where FR-14/FR-15 apply) |
| FR-05 | Quantity optional | Default 1, badge hidden when 1, fractional allowed (0.5 kg, 1.25 kg) |
| FR-06 | Auto-suggest | Typing in item name shows up to 8 chips: catalog first, then past manual items with last price. Tap fills name and price |
| FR-07 | Discount | Flat ₹ or %; always clamped to subtotal; stored as paise |
| FR-08 | Optional customer | Bottom sheet: search by name or phone, quick-create (name or 10-digit phone), contact picker |
| FR-09 | Optional note and overrides | Note, shop-name override and owner-phone override under the overflow menu |
| FR-10 | Save to catalog | Manual items show a one-tap "Save to catalog" chip |

### 3.3 Payments and checkout

| ID | Requirement | Acceptance criteria |
|---|---|---|
| FR-11 | Cash-full default | Zero extra taps. Bill total is recorded as one cash payment |
| FR-12 | Change vs advance | Cash received above total shows "Return ₹X change". "Keep ₹X as advance" appears only for a named customer with cash. Walk-ins never get advances |
| FR-13 | UPI flow | QR for exact payable amount. Payment row is written **only** after "Confirm Paid". Alternatives: "Save as Udhaar", "Back to draft" |
| FR-14 | Part pay | Requires a customer. One payment row for the paid part, remainder is udhaar |
| FR-15 | Full udhaar | Requires a customer. No payment row. Banner: "Add customer to save udhaar" |
| FR-16 | Cash short | If cash-full and typed cash < total, Save is disabled with "Short by ₹X — Switch to Part Pay" |

### 3.4 Output and sharing

| ID | Requirement | Acceptance criteria |
|---|---|---|
| FR-17 | PDF on demand | Generated in memory and written to temp cache only when sharing. Empty optional fields are hidden. Two columns (Item, Amount) when every line has qty 1 and no unit |
| FR-18 | QR on PDF | Embedded only when balance due > 0 and a UPI ID exists. Labelled "Balance as on <date>" |
| FR-19 | WhatsApp send | Checkbox appears only when the customer has a valid phone. Ticked: after save, opens that chat with the PDF attached. Falls back to the share sheet on failure. Default **off**, remembered after first use |
| FR-20 | Success sheet | Send on WhatsApp (if phone), Share, Download, New Bill. Shows change-to-return when relevant |

### 3.5 Customers, khata, reports

| ID | Requirement | Acceptance criteria |
|---|---|---|
| FR-21 | Customer list | Sorted by pending udhaar desc then last visit. Search. Filter "not visited in 30+ days". Shows visit count |
| FR-22 | Customer detail | Bills with Paid / Partial / Unpaid badges (two-pass FIFO), payment history, pending or advance balance |
| FR-23 | Receive payment | Lump-sum payment sheet with cash/UPI/bank/other, quick chips (Full, Half), UPI QR with Confirm Paid |
| FR-24 | Void payment | A wrongly entered khata payment can be voided with confirmation. Never hard-deleted |
| FR-25 | WhatsApp reminder | One tap opens chat with pending amount and UPI ID text. Name-only customers fall back to the share sheet |
| FR-26 | Void bill | Preview shows payments reversed and advance kept (an optional checkbox voids the advance too). Bill number is preserved. Void payments disappear from reports |
| FR-27 | Daily summary | Sales, bill count, collected by mode, new udhaar. Sales and collected are different numbers by design |

### 3.6 Platform features

| ID | Requirement | Acceptance criteria |
|---|---|---|
| FR-28 | Drive backup and restore | Gzipped DB in `drive.appdata`, rolling previous copy, restore preview, local safety copy |
| FR-29 | App lock | 4-digit PIN (hashed) plus optional biometric, auto-lock after 30 s in background |
| FR-30 | Language | English and Hindi UI; Hindi item and customer names render in PDFs |
| FR-31 | CSV export (v1.1) | Bills, items and payments exported via share sheet |

---

## 4. Non-functional requirements

| ID | Requirement | Target |
|---|---|---|
| NFR-01 | APK size | ≤ 25 MB per-ABI release APK. The universal APK (all ABIs) will be larger, plausibly 35 to 45 MB (measure it); that is acceptable for direct WhatsApp field-test sharing |
| NFR-02 | Cold start | ≤ 2 s on a 2 GB RAM budget Android phone |
| NFR-03 | Bill save latency | ≤ 300 ms for a 10-line bill |
| NFR-04 | Query latency | Khata list and daily summary ≤ 50 ms at 50,000 bills |
| NFR-05 | Storage | 10,000 bills ≈ 3 MB DB, < 1 MB gzipped backup. No PDFs persisted |
| NFR-06 | Offline | All features except Drive backup and WhatsApp send work with no network |
| NFR-07 | Min Android | API 24 (Android 7.0) unless a pinned plugin requires higher |
| NFR-08 | Touch targets | ≥ 48 dp; numeric keyboards for amounts and phones |
| NFR-09 | Accessibility | Respects system font scale up to 1.3x without clipping the billing screen |
| NFR-10 | Reliability | No data loss on crash or kill mid-save (single transaction per bill) |
| NFR-11 | Privacy | No analytics, no ads, no third-party network calls except Google Drive when the user backs up |

---

## 5. Tech stack and decision log

### 5.1 Stack

| Concern | Choice | Notes |
|---|---|---|
| Framework | Flutter (stable) + Dart | Android first |
| Database | SQLite through **Drift** | `.drift` files for partial indexes and triggers |
| SQLite binary | `sqlite3_flutter_libs` | Bundles modern SQLite; do not rely on the phone's system SQLite. Use **0.5.25 or newer** (first release with 16 KB page-size support). The sqlite3/Drift native setup has been changing, so re-check the current Drift install docs for your pinned versions |
| State management | `flutter_riverpod` | Draft billing state plus Drift streams |
| PDF | `pdf` (`pw.TableHelper` needs a recent version) | Plus bundled Noto Sans, Noto Sans Devanagari |
| QR | `qr_flutter` (screen), `pw.BarcodeWidget` (PDF) | Vector QR in PDFs |
| Share | `share_plus` v11+ (`SharePlus.instance.share`) | |
| WhatsApp deep links | `url_launcher` plus a small Kotlin MethodChannel | See section 12 |
| Save to Downloads | `file_saver` | Verify the `saveAs` signature for the pinned version |
| Google sign-in and Drive | `google_sign_in` **v7 or newer**, `googleapis`, an auth-client bridge package | v7 splits authentication from authorization (see 13.1). Do not follow v6 tutorials |
| Local prefs | `shared_preferences` | Non-sensitive flags (default WhatsApp tick, language) |
| Secrets | `flutter_secure_storage` | PIN hash and salt |
| Biometrics | `local_auth` | |
| Contacts picker | `flutter_contacts` (or equivalent) | Request permission only when the button is tapped |
| Images | `image_picker` plus `image` (resize) | Logo only |
| Localization | `flutter_localizations` and `intl` (ARB files) | `en`, `hi` |
| Testing | `flutter_test`, in-memory Drift (`NativeDatabase.memory()`) | |

Pin exact versions in `pubspec.yaml`, commit `pubspec.lock`, and re-check each package's changelog when upgrading.

### 5.2 Decision log

| ADR | Decision | Reason | Alternative rejected |
|---|---|---|---|
| 001 | Native-style Flutter app, not a PWA | Browser storage can be evicted (especially iOS). No reliable background work, Bluetooth printing, or contacts. A real SQLite file is safer for money records | PWA (faster to prototype, weaker durability) |
| 002 | Drift over sqflite | Bundled SQLite version, type-safe queries, triggers and partial indexes in `.drift` | sqflite (system SQLite can be old) |
| 003 | PDFs generated on demand, never stored | 10,000 PDFs would be 500 MB to 1 GB; rows are about 3 MB | Persist PDFs |
| 004 | Money as integer paise | No float bugs | double rupees |
| 005 | Payments as a ledger | Partial pay, udhaar, settlement, advance and void all use the same table | Paid-amount column on bills |
| 006 | Void, never delete | Keeps bill numbers contiguous and reports auditable | Hard delete |
| 007 | UPI via `upi://pay` deep link and QR | Free, no gateway fees | Razorpay and similar (fees, KYC, server) |
| 008 | Manual "Confirm Paid" for UPI | Without a gateway there is no payment callback | Auto-confirm (impossible for free) |
| 009 | Drive `drive.appdata` scope | Free, private, non-sensitive scope | Full Drive scope (verification burden) |
| 010 | WhatsApp send through `jid` extra with share-sheet fallback | Opens the right chat with the PDF attached, one tap to send | WhatsApp Business Cloud API (server, Meta approval, fees) |
| 011 | Bills immutable after save | Simpler audit and ledger consistency | Editable bills |
| 012 | Foreground auto-backup in v1, scheduled WorkManager in v1.1 | Background Google auth refresh is fragile on budget phones | Nightly background backup in v1 |

---

## 6. Architecture and project structure

### 6.1 Layers

```
UI (screens, widgets)
  -> Controllers / Notifiers (Riverpod)      # draft bill state, UI logic
    -> Domain helpers (pure Dart)            # CheckoutPaymentPlan, FIFO, UPI URI, phone parsing
      -> Data (Drift AppDatabase, DAOs)      # transactions, triggers, queries
      -> Services (PDF, WhatsApp, Backup)    # platform and IO
```

Rules:
- Pure domain code (`CheckoutPaymentPlan`, `computeCustomerFifo`, `formatRupees`, `buildUpiPaymentUri`, `parseOptionalPhone`) has **no Flutter or DB imports** so it is trivially unit-testable.
- All writes that touch more than one row run inside **one** `db.transaction`.
- UI never builds SQL. Reactive screens use Drift `watch()` streams.

### 6.2 Folder layout

```
shopbill/
├── docs/
│   ├── IMPLEMENTATION_PLAN.md        # this file
│   ├── DECISIONS.md                  # optional: append new ADRs here
│   └── FIELD_TEST_NOTES.md           # created during M1 testing
├── android/                          # manifest, Kotlin MethodChannel, FileProvider
├── assets/
│   └── fonts/                        # NotoSans-Regular/Bold, NotoSansDevanagari-Regular
├── lib/
│   ├── main.dart
│   ├── app.dart                      # MaterialApp, theme, locale, lock gate
│   ├── db/
│   │   ├── schema.drift              # tables, indexes, triggers, named queries
│   │   ├── app_database.dart         # AppDatabase, migrations, transactions
│   │   └── checkout_payments.dart    # CheckoutPaymentPlan, recordCheckoutPayments
│   ├── domain/
│   │   ├── money.dart                # formatRupees, parseRupeesToPaise
│   │   ├── phone.dart                # parseOptionalPhone
│   │   └── fifo_allocation.dart      # computeCustomerFifo
│   ├── services/
│   │   ├── upi_uri.dart
│   │   ├── receipt_pdf_service.dart
│   │   ├── whatsapp_bill_sender.dart
│   │   ├── whatsapp_reminder.dart
│   │   ├── backup_service.dart
│   │   └── app_lock_service.dart
│   ├── features/
│   │   ├── setup/
│   │   ├── billing/                  # billing screen, draft state, success sheet
│   │   ├── catalog/
│   │   ├── customers/                # list, detail, khata, receive payment sheet
│   │   ├── reports/                  # daily summary
│   │   └── settings/                 # shop profile, backup, lock, language
│   └── l10n/                         # app_en.arb, app_hi.arb
├── test/
│   ├── domain/                       # pure unit tests
│   ├── db/                           # in-memory Drift tests (triggers, transactions)
│   └── widget/                       # billing screen widget tests
└── pubspec.yaml
```

### 6.3 State management conventions

- `BillingDraftNotifier` (Riverpod `Notifier`) owns `BillingDraftState`. It is **in-memory only**; an unsaved draft is lost on app kill (acceptable for v1; optional draft persistence in v1.1).
- Derived values (`subtotalPaise`, `effectiveDiscountPaise`, `totalPaise`, `paymentPlan`, `nextSaveAction`) are getters on the state, never stored.
- Anything that changes the customer, mode or total resets `keepExcessAsAdvance` to false.
- Database access goes through a single `appDatabaseProvider`. Tests override it with an in-memory instance.

---
## 7. Data model

`lib/db/schema.drift` is the source of truth. This section explains the intent and records the final shape after all review fixes.

### 7.1 Conventions

| Topic | Rule |
|---|---|
| Money | Integer **paise** everywhere (₹149.50 = 14950). Never `double` for money |
| Quantity | `REAL`, default 1.0, must be > 0. Only used to compute `line_total_paise` |
| Time | Unix epoch **seconds** (integer). Day boundaries are computed from **local midnight** in Dart |
| Phone | Normalized 10-digit string or `NULL`. Never an empty string |
| IDs | `INTEGER PRIMARY KEY AUTOINCREMENT` |
| Status | `'active'` or `'void'`. Rows are never hard-deleted (except cascade on a bill's own items, which only happens if a bill row itself is removed, which the app never does) |
| PRAGMAs | `foreign_keys = ON` in `beforeOpen` on **every** launch. `journal_mode = WAL` |

### 7.2 Tables

| Table | Purpose | Key columns |
|---|---|---|
| `shop_profile` | Single row (`id = 1`) | `shop_name` (required, non-blank), owner_name, owner_phone, address, upi_id, gstin, logo_path, `bill_prefix` (default `INV-`), `last_bill_seq`, updated_at |
| `customers` | Optional customers | name, `phone` (UNIQUE, nullable), notes, created_at. CHECK: name or phone present, neither blank |
| `catalog_items` | Optional catalog | name, default_price_paise, unit, `is_active`, created_at |
| `bills` | Bill header | `bill_number` (UNIQUE), `customer_id` (nullable), subtotal_paise, discount_paise, total_paise, `status`, note, shop_name_override, owner_phone_override, created_at |
| `bill_items` | Line items with snapshots | bill_id, catalog_item_id (nullable), item_name, qty, unit, unit_price_paise, line_total_paise |
| `payments` | The ledger | bill_id (nullable), customer_id (nullable), **source_bill_id** (nullable), amount_paise (> 0), mode, status, note, paid_at |

Bill CHECKs: `discount_paise <= subtotal_paise` and `total_paise = subtotal_paise - discount_paise`.
Payments CHECKs: `bill_id IS NOT NULL OR customer_id IS NOT NULL`; `mode IN ('cash','upi','bank','other')`.

### 7.3 Payment row kinds

| Kind | `bill_id` | `customer_id` | `source_bill_id` | When |
|---|---|---|---|---|
| Bill payment (walk-in) | set | NULL | NULL | Cash or UPI bill with no customer |
| Bill payment (customer) | set | **must equal bill's customer_id** | NULL | Checkout with a customer |
| Khata settlement (lump sum) | NULL | set | NULL | "Receive payment" on customer page |
| Advance kept at checkout | NULL | set | set (the bill it came from) | Owner taps "Keep ₹X as advance" |

### 7.4 Final `payments` table and triggers

```sql
CREATE TABLE payments (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    bill_id         INTEGER REFERENCES bills(id) ON DELETE RESTRICT,
    customer_id     INTEGER REFERENCES customers(id) ON DELETE RESTRICT,
    source_bill_id  INTEGER REFERENCES bills(id) ON DELETE RESTRICT,
    amount_paise    INTEGER NOT NULL CHECK (amount_paise > 0),
    mode            TEXT    NOT NULL DEFAULT 'cash' CHECK (mode IN ('cash','upi','bank','other')),
    status          TEXT    NOT NULL DEFAULT 'active' CHECK (status IN ('active','void')),
    note            TEXT,
    paid_at         INTEGER NOT NULL,
    CHECK (bill_id IS NOT NULL OR customer_id IS NOT NULL)
);

-- T1: a bill payment must carry the bill's exact customer_id (NULL for walk-ins)
CREATE TRIGGER trg_payments_match_bill_customer
BEFORE INSERT ON payments
WHEN NEW.bill_id IS NOT NULL
BEGIN
    SELECT RAISE(ABORT, 'Payment customer_id must match bill customer_id')
    WHERE NEW.customer_id IS NOT (SELECT customer_id FROM bills WHERE id = NEW.bill_id);
END;

-- T2: no payment on a void bill, and no overpayment of a bill (replaces the older overpay trigger)
CREATE TRIGGER trg_payments_validate_bill
BEFORE INSERT ON payments
WHEN NEW.bill_id IS NOT NULL AND NEW.status = 'active'
BEGIN
    SELECT RAISE(ABORT, 'Cannot record a payment on a void bill')
    WHERE (SELECT status FROM bills WHERE id = NEW.bill_id) != 'active';

    SELECT RAISE(ABORT, 'Bill payment exceeds bill total')
    WHERE (COALESCE((SELECT SUM(amount_paise) FROM payments
                     WHERE bill_id = NEW.bill_id AND status = 'active'), 0)
           + NEW.amount_paise) > (SELECT total_paise FROM bills WHERE id = NEW.bill_id);
END;

-- T3: an advance's source bill must belong to the same customer and the row must be a lump sum
CREATE TRIGGER trg_payments_match_source_bill_customer
BEFORE INSERT ON payments
WHEN NEW.source_bill_id IS NOT NULL
BEGIN
    SELECT RAISE(ABORT, 'Advance source_bill_id must belong to the same customer')
    WHERE NEW.bill_id IS NOT NULL
       OR NEW.customer_id IS NULL
       OR NEW.customer_id IS NOT (SELECT customer_id FROM bills WHERE id = NEW.source_bill_id);
END;
```

```sql
-- T4: payments are append-only. The only allowed change is active -> void (and the note text)
CREATE TRIGGER trg_payments_immutable
BEFORE UPDATE ON payments
BEGIN
    SELECT RAISE(ABORT, 'Payments are append-only; only active -> void is allowed')
    WHERE NEW.id != OLD.id
       OR NEW.bill_id IS NOT OLD.bill_id
       OR NEW.customer_id IS NOT OLD.customer_id
       OR NEW.source_bill_id IS NOT OLD.source_bill_id
       OR NEW.amount_paise != OLD.amount_paise
       OR NEW.mode != OLD.mode
       OR NEW.paid_at != OLD.paid_at
       OR (OLD.status = 'void' AND NEW.status != 'void');
END;
```

Do **not** keep the old `trg_payments_no_bill_overpay`; T2 replaces it. T1 to T3 guard inserts; T4 guards updates (no editing amounts, no un-voiding).

### 7.5 Indexes (partial indexes keep the DB small and fast)

```
idx_bills_customer_active      bills(customer_id, created_at DESC)  WHERE status='active' AND customer_id IS NOT NULL
idx_bills_created_active       bills(created_at DESC)               WHERE status='active'
idx_bill_items_bill_id         bill_items(bill_id)
idx_bill_items_autosuggest     bill_items(item_name COLLATE NOCASE, id DESC)
idx_payments_customer_active   payments(customer_id)                WHERE status='active' AND customer_id IS NOT NULL
idx_payments_paid_at_active    payments(paid_at DESC)               WHERE status='active'
idx_payments_bill_id           payments(bill_id)                    WHERE bill_id IS NOT NULL
```

### 7.6 Named queries (in `schema.drift`)

| Query | Purpose | Notes |
|---|---|---|
| `customerKhata` | Customer list with visit count, last visit, billed, paid, pending | Aggregate bills and payments in **separate CTEs** to avoid join fan-out |
| `autoSuggestItems(:escapedPrefix)` | Catalog first, then latest manual price per name | `ROW_NUMBER()` for determinism; LIKE wildcards escaped; excludes void bills |
| `dailySummary(:dayStart, :dayEnd)` | Sales, bill count, collected by cash/upi/bank/other, new udhaar | New udhaar is frozen at `:dayEnd` (later payments do not shrink old days) |
| `customerPending(customerId)` | Net balance: billed (active) minus payments (active) | Positive = owes, negative = advance credit |

### 7.7 Invariants (assert these in tests)

1. `bills.total_paise = subtotal_paise - discount_paise` and `discount_paise <= subtotal_paise`.
2. For each active bill, `SUM(active payments with bill_id = bill.id) <= total_paise`.
3. A payment with a `bill_id` has the same `customer_id` as that bill (including NULL).
4. A customer's pending = `SUM(active bill totals) - SUM(all active payments with that customer_id)`.
5. `SUM(per-bill remaining from FIFO) - unallocatedAdvance == customer pending`.
6. `bill_number` values are unique, and a void bill keeps its number.
7. No customer has `phone = ''`; blank phone is `NULL`.

### 7.8 Migrations

- Set `schemaVersion = 1` for the first public build. Until the first APK reaches a shopkeeper, the schema may change freely.
- After that, **every** schema change needs a numbered migration in `MigrationStrategy.onUpgrade`, plus a migration test that upgrades a fixture DB.
- Drift writes the version to `PRAGMA user_version`; backups are compared against it (section 13).

---

## 8. Business rules

### 8.1 Money entry and rounding

- Users type rupees with up to two decimals. Parse **from the string**, not through floating point: split on `.`, pad the fractional part to 2 digits, compute `rupees * 100 + fraction`.
- `line_total_paise = round(qty * unit_price_paise)` computed once in Dart at save and stored.
- Percent discount is stored and computed in **basis points** (550 = 5.5%): `round(subtotal * bp / 10000)`, then clamped to `[0, subtotal]`.
- Display uses Indian digit grouping (`₹1,25,000`) and hides `.00`.

### 8.2 Bill creation algorithm (`createBillWithPayments`)

Validate **before** opening the transaction so a failed validation never burns a bill number.

1. Reject an empty item list.
2. `subtotal = sum(line totals)`; `discount = clamp(discount, 0, subtotal)`; `total = subtotal - discount`.
3. Assert `plan.billPaymentPaise + plan.udhaarPaise == total`.
4. If `plan.udhaarPaise > 0` or `plan.advancePaise > 0`, require a customer.
5. Open **one** transaction:
   1. Read `shop_profile`; `seq = last_bill_seq + 1`; `bill_number = prefix + seq`.
   2. Update `last_bill_seq`.
   3. Insert the bill.
   4. Batch-insert bill items (names trimmed, price snapshot).
   5. Insert the bill payment (if `billPaymentPaise > 0`) with the bill's `customer_id`.
   6. Insert the advance row (if `advancePaise > 0`) with `bill_id = NULL`, `source_bill_id = billId`.
6. Return `CreatedBillResult(billId, billNumber, totalPaise)`.

All inserts use Drift companions (not raw `customInsert`) so `watch()` streams refresh automatically.

### 8.3 Payment plan decision table (`CheckoutPaymentPlan.compute`)

Inputs: `billTotal`, `tendered`, `customerId?`, `mode`, `keepExcessAsAdvance`. The plan carries its own `mode`.

| Selection | Mode | Tendered | Customer | Result |
|---|---|---|---|---|
| Cash full | cash | blank means total | optional | One cash payment of `min(tendered, total)`. Excess is change, or advance if the owner opts in and a customer exists |
| Cash full, short | cash | < total | any | **Blocked** (FR-16); offer "Switch to Part Pay" |
| UPI full | upi | forced = total | optional | QR for total; payment row only after Confirm Paid; no change possible |
| Part pay | cash or upi | typed | **required** | Payment of `tendered` (clamped to total); remainder is udhaar |
| Udhaar | n/a | 0 | **required** | No payment row; whole total is udhaar |

Notes:
- For non-cash modes, tendered is clamped to the total, so UPI and bank never produce change or advance.
- `canOfferAdvance` is true only when: customer present, mode is cash, and excess > 0.
- Change is shown on screen only and is **never written to the DB**.

### 8.4 UPI rules

- URI: `upi://pay?pa=<id>&pn=<shop>&am=<amount 2dp>&cu=INR&tn=<note>` with `Uri.encodeComponent` on values (spaces become `%20`).
- The same builder is used on the checkout sheet, the PDF, and the Receive Payment sheet.
- QR amount: checkout UPI = the amount being paid by UPI; PDF = `duePaise`; settlement = entered amount.
- Return `null` (no QR) if UPI ID is blank or amount ≤ 0.
- No UPI ID in settings: UPI chip still works but shows "Waiting for UPI payment of ₹X" with Confirm Paid.
- Setup helper text recommends a **merchant/business UPI ID**; personal IDs may be limited or blocked for QR payments.
- Payment is recorded only after the owner taps **Confirm Paid** (after seeing a soundbox or bank SMS).

### 8.5 Udhaar rules

- Udhaar always belongs to a customer. A walk-in cannot be saved with a balance due.
- Pending (net) balance may be negative; show it green as "Advance: ₹X".
- Customers may be name-only (for example "Ramesh Chacha"); name-only customers cannot receive WhatsApp reminders but can use the share-sheet fallback.

### 8.6 Khata settlement and FIFO display

- Lump-sum payments have `bill_id = NULL` and need no allocation table.
- Per-bill badges come from **two-pass FIFO** (pure function `computeCustomerFifo`):
  1. **Pass 1:** credit each active bill with its own direct payments (`bill_id = bill.id`).
  2. **Pass 2:** apply the customer's lump-sum pool oldest-first to what remains.
- This prevents the bug where today's cash bill shows "Unpaid" because old udhaar absorbed the cash.
- Badge: Paid (remaining = 0), Partial (allocated > 0), Unpaid (allocated = 0).
- Any pool left after all bills are covered is the **unallocated advance**.

### 8.7 Void and correction policy

- Bills are **immutable**. To fix a mistake: **Void** the bill, then create a new one. Offer "Duplicate as new bill" on the bill detail screen to prefill the draft.
- Void is one transaction: bill `status = 'void'`, then its direct payments `status = 'void'`.
- If the bill created an advance, the void dialog shows an unticked checkbox: **"Also void the ₹X advance from this bill"**. Ticked, the advance rows (`source_bill_id = bill`) are voided in the same transaction (`voidBill(billId, alsoVoidAdvance: true)`). Use it when the owner typed the wrong amount; leave it off when the cash was truly kept as credit.
- Void preview shows (a) payments that will be reversed and (b) advances (`source_bill_id = bill`) that **stay** in khata by default, because that cash may have been kept deliberately.
- Void bills: excluded from totals, daily summary, khata, auto-suggest, and visit counts; included in a "show void" toggle for audit.
- Void payment (khata) sets `status = 'void'`; it is excluded from all totals.
- Trigger T2 blocks any new payment on a void bill.

### 8.8 Bill numbering

- `prefix + sequence` (for example `INV-104`). The sequence increments **inside** the save transaction so a crash never skips or reuses a number.
- Void bills keep their number. Gaps only appear if the user manually edits the prefix mid-year (warn on prefix change).
- Optional zero-padding (`INV-0104`) is a v1.1 setting; do not change numbering format after launch without a migration plan.

### 8.9 Phone handling

- `parseOptionalPhone`: blank returns `null`; strip non-digits; remove leading `91` (12 digits) or `0` (11 digits); require exactly 10 digits, else `FormatException` shown inline.
- A looser override (7 to 15 digits) exists for the shop owner phone on manual bills.
- Matching customers uses the normalized phone so `98765 43210` and `+91 98765 43210` map to one profile.
- WhatsApp JID: prepend `91` to a 10-digit number.

### 8.10 Customers and catalog lifecycle

- Customers can be edited (name, phone, notes). Phone changes must keep uniqueness; show "already used by <name>" with a merge hint (merge is v1.1).
- A customer with bills or payments cannot be deleted (`ON DELETE RESTRICT`); offer "archive" in v1.1.
- Catalog items are soft-deleted (`is_active = 0`). Editing a catalog price never changes past bills (snapshots).
- Visit number on a bill = count of active bills for that customer with `created_at <=` that bill.

### 8.11 Daily summary definitions

| Metric | Definition |
|---|---|
| Total sales | Sum of `total_paise` for active bills created in the day |
| Bill count | Count of those bills |
| Collected (by mode) | Sum of active payments with `paid_at` in the day, split by cash/upi/bank/other. **Includes recovery of old udhaar** |
| New udhaar | For the day's bills: total minus payments made **up to day end**. Frozen, so later payments do not rewrite history |

"Sales" and "Collected" intentionally differ. Show both with a one-line explanation under the card.

### 8.12 Time handling

- `dayStart` and `dayEnd` come from `DateTime(y, m, d)` in local time, not `now - 86400`.
- Ties on `created_at` are broken by `id`.
- If the phone clock is changed backwards, ordering by `id` still reflects entry order; document this in Troubleshooting.
- Back-dated bills are not allowed in v1.

---
## 9. Feature specifications

### 9.1 Setup screen (FR-01, FR-02)

- Single screen, shop name auto-focused. "More shop details (optional)" is collapsed by default.
- Optional fields: owner name, owner phone, merchant UPI ID (helper: "Used for payment QR codes. A business/merchant UPI ID works best"), address, GSTIN, logo, bill prefix.
- Logo: pick, center-crop, resize to max 256x256, encode PNG/WebP, reject output over 50 KB (reduce quality, then size).
- "Start Billing" writes `shop_profile` row `id = 1` and routes to billing. Setup is never shown again; everything is editable in Settings.
- Validation: shop name non-blank; UPI ID loosely validated (`something@something`); do not block save on a questionable UPI ID, just warn.

### 9.2 Catalog (FR-03, FR-10)

- List with search; add/edit sheet (name, price, unit); deactivate toggle.
- "Save to catalog" chip on manual lines creates an item with that name, price and unit.
- Quick import: paste a list `name, price` per line (v1.1).
- Empty-state text: "Catalog is optional. You can bill by typing items."

### 9.3 Billing screen (FR-04 to FR-16)

Layout, top to bottom:

1. **App bar:** shop name, Catalog shortcut, overflow (Override shop name/phone, Settings).
2. **Quick entry (sticky):** `[Item name] [₹ Amount] [+ Add]`. Auto-suggest chips below the name field. "Done" on the amount adds the line and refocuses the name field.
3. **Line list:** compact rows `Sugar · ₹50 · ✕`. Tap to expand: qty stepper (− qty +), unit field, Save-to-catalog chip. Qty badge hidden when 1.
4. **Optional chips:** `+ Customer`, `+ Discount`, `+ Note` (collapsed by default).
5. **Sticky footer:** total; payment chips `Cash · UPI · Part Pay · Udhaar`; primary button.

Footer behaviour by selection:

| Selection | Footer shows | Primary button |
|---|---|---|
| Cash (default) | Optional "Cash received" field; live "Return ₹X change"; "Keep ₹X as advance" chip when allowed | `Save Bill` |
| Cash, short | Banner "Short by ₹X, Switch to Part Pay"; Save disabled | disabled |
| UPI | Locked amount | `Show UPI QR` opens the confirm sheet |
| Part Pay | Amount received, mode (cash/UPI) | `Save Bill` (or QR sheet for UPI) |
| Udhaar | "Pending: ₹total" | `Save Bill`; with no customer opens the customer sheet with "Add customer to save udhaar" |

`SaveAction` resolution order: empty items, cash short, require customer, UPI confirm sheet, save directly.

Rules:
- Keep the keyboard open and the item field focused after each add.
- Large totals (for example above ₹50,000) show a one-time "Are you sure?" confirmation to catch typos.
- If the checkout total is ₹0 (free item or full discount), skip payment UI and save with no payment rows.
- Back navigation with a non-empty draft asks "Discard this bill?".

### 9.4 UPI confirm sheet (FR-13)

- Shows the QR (if UPI ID exists) and the plain UPI ID text underneath.
- Buttons: **Confirm Paid (₹X)**, **Save as Udhaar Instead** (recomputes plan with tendered 0; prompts for a customer if walk-in), **Back to Draft** (writes nothing).
- Nothing is written until Confirm Paid or Save as Udhaar.

### 9.5 PDF receipt (FR-17, FR-18)

- A5 page, generated in memory by `ReceiptPdfService.buildReceiptPdf`.
- Fonts: Noto Sans (Regular, Bold) plus Noto Sans Devanagari as a `fontFallback`. If font assets fail to load, fall back to Helvetica and `Rs.`.
- Hide every blank optional field (address, GSTIN, logo, customer block, note, discount rows).
- Table: `Item | Amount` when all lines have qty 1 and no unit; otherwise `Item | Qty | Rate | Amount`.
- Totals: Subtotal and Discount rows only when discount > 0. Paid line shows the payment mode label. Balance Due in red when > 0.
- QR block only when `duePaise > 0`, bill is active, and UPI ID exists. Caption includes "Balance as on <date>".
- Void bills get a red "VOID / CANCELLED BILL" banner and no QR.
- Visit number ("Visit #7") printed only for customers.

### 9.6 WhatsApp send (FR-19, FR-20)

- Checkbox "Send bill on WhatsApp" appears **only** when the attached customer has a valid phone.
- Default off. After the first time the owner ticks it, store `default_send_whatsapp = true` in `shared_preferences` and pre-tick it for customers with phones. Unticking updates the preference.
- Flow after save: build `ReceiptData`, write PDF to cache **once**, then:
  1. If ticked: call the MethodChannel `sendPdf` (jid, path, text). On `false`, open the normal share sheet with the same file.
  2. Show the success sheet.
- The owner still taps **Send** inside WhatsApp (platform limit; stated in the checkbox helper text).
- A number that is not on WhatsApp still returns success from the intent; WhatsApp shows its own error. The success sheet's Share/Download buttons are the recovery path.

### 9.7 Success sheet (FR-20)

- Header: "Bill INV-104 Saved" plus a one-line subtitle (total, payment status).
- Orange banner "Return change: ₹X" when applicable.
- Buttons: **Send on WhatsApp** (only if phone), **Share**, **Download** (`file_saver.saveAs`, user picks location, no storage permission), **New Bill** (clears the draft).
- Not dismissible by tapping outside; "New Bill" or system back both reset cleanly.
- Home screen keeps a "Last bill" shortcut so the owner can re-share if the app was killed while WhatsApp was open.

### 9.8 Customers and khata (FR-21 to FR-25)

- **List:** name or phone, visit count badge, last visit, pending (red) or advance (green). Search box. Filter chips: All, Owes money, Not visited 30+ days.
- **Detail:** header with pending or advance; WhatsApp reminder button; Receive Payment button; tabs Bills / Payments.
  - Bills tab: newest first; each row shows number, date, total, FIFO badge, remaining due. Tap opens bill detail (Share PDF, Duplicate as new bill, Void with preview and the optional "also void advance" checkbox).
  - Payments tab: all payments including lump sums and advances with mode and note; long-press or menu to **Void payment** with confirmation.
- **Receive Payment sheet:** amount (pre-filled with pending), quick chips (Full, Half), mode selector, note, live "Remaining after payment" or "Advance credit" text. UPI mode shows QR and requires Confirm Paid.
- **WhatsApp reminder:** message `Namaste <name> ji, Gentle reminder from <shop>: your pending balance is ₹X. You can pay via UPI ID: <id>. Thank you!` Phone present: open `wa.me/91<phone>?text=...`. No phone: share sheet with the same text.

### 9.9 Daily summary (FR-27)

- Date picker (defaults to today), cards for Sales, Bills, Collected (with a per-mode breakdown), New udhaar.
- Footnote explains why Sales is not equal to Collected.
- A "Closing time" setting (v1.1) lets shops open past midnight define their day boundary.

### 9.10 Settings

- Shop profile editor, UPI ID, logo, bill prefix (warn on change).
- Backup (status, Back up now, Restore, Sign out of Google).
- App lock (PIN, biometric, timeout).
- Language (English, Hindi).
- About (version, schema version, SQLite version, privacy note).

---

## 10. Screens, navigation and UX rules

### 10.1 Navigation map

```
Setup (first run only)
  └─> Home (bottom navigation)
        ├─ Billing  ──> Customer sheet, Discount sheet, UPI confirm sheet, Success sheet
        ├─ Customers ──> Customer detail ──> Receive payment sheet, Bill detail
        ├─ Reports  ──> Daily summary
        └─ Settings ──> Shop profile, Catalog, Backup, Lock, Language
```

Billing is the default tab. A lock screen gates everything when app lock is on.

### 10.2 UX rules

1. Numeric keyboard for amounts and phone; text keyboard with capitalization for names.
2. Primary action is always one big button in the sticky footer.
3. Destructive actions (void, restore, sign out) always confirm with exact consequences.
4. Show rupee amounts with Indian grouping and `.00` hidden.
5. Empty states explain the next action in one sentence.
6. Errors are inline and specific ("Enter a 10-digit phone number"), never a generic toast.
7. All strings come from ARB files; no hard-coded UI text.
8. Light and dark themes; high-contrast colours for red (due) and green (advance) with an icon or text label so colour is never the only signal.
9. Haptic tick on Add and Save (optional, can be disabled).

---

## 11. Services

| Service | Responsibility | Key API |
|---|---|---|
| `upi_uri.dart` | `formatRupees`, `buildUpiPaymentUri` | Pure functions; shared by checkout, PDF, settlement |
| `ReceiptPdfService` | Build PDF bytes; write to cache; share; clear cache | `buildReceiptPdf`, `writeReceiptToCache`, `shareFile`, `buildSummaryText`, `clearReceiptCache` |
| `WhatsAppBillSender` | Direct chat send via MethodChannel | `sendPdfToChat(phone, pdfPath, text) -> bool` |
| `WhatsAppReminderService` | `wa.me` text reminder | `buildMessage`, `openReminder` |
| `BackupService` | Drive upload, rotation, restore, integrity checks | `backupNow`, `listBackups`, `restoreLatest` |
| `AppLockService` | PIN hash, biometric, auto-lock timer | `setPin`, `verifyPin`, `isLocked` |

Cache hygiene: `clearReceiptCache()` runs once at app start and deletes files in `receipts_cache/` older than **1 hour** (not 5 minutes, because slow share targets may still be reading the file).

---

## 12. Android platform setup

### 12.1 Manifest

```xml
<!-- Top level, outside <application> -->
<queries>
    <package android:name="com.whatsapp" />
    <package android:name="com.whatsapp.w4b" />
</queries>

<!-- Inside <application> -->
<provider
    android:name=".BillingFileProvider"
    android:authorities="${applicationId}.billing_fileprovider"
    android:exported="false"
    android:grantUriPermissions="true">
    <meta-data
        android:name="android.support.FILE_PROVIDER_PATHS"
        android:resource="@xml/billing_file_paths" />
</provider>
```

`res/xml/billing_file_paths.xml`:

```xml
<?xml version="1.0" encoding="utf-8"?>
<paths>
    <cache-path name="receipts_cache" path="receipts_cache/" />
</paths>
```

`BillingFileProvider.kt` (a subclass avoids manifest-merger clashes with plugins such as `image_picker`):

```kotlin
package com.yourapp.billing   // must match your Kotlin package and namespace
import androidx.core.content.FileProvider
class BillingFileProvider : FileProvider()
```

### 12.2 MethodChannel `billing/whatsapp` (in `MainActivity.configureFlutterEngine`)

Required behaviours:
1. Validate `path` and `jid` are non-blank and `File(path).exists()`; otherwise return `false`.
2. Choose the package: **`com.whatsapp.w4b` first, then `com.whatsapp`** (shopkeepers who have both usually bill from Business). Use `PackageInfoFlags` on API 33+.
3. Build `ACTION_SEND`, `type = application/pdf`, `EXTRA_STREAM = uri`, optional `EXTRA_TEXT`, `jid` extra, `setPackage(pkg)`, `FLAG_GRANT_READ_URI_PERMISSION`, **and `clipData = ClipData.newRawUri(...)`** (several MIUI/OneUI/ColorOS builds drop the permission without it).
4. Wrap `startActivity` in `try/catch`; any exception returns `false` so Dart falls back to the share sheet.
5. Authority string in Kotlin (`"$packageName.billing_fileprovider"`) must equal the manifest authority.

Note: the `jid` extra is unofficial WhatsApp behaviour. Treat it as a bonus; the share-sheet fallback is the safety net.

### 12.3 Other Android items

- `minSdk 24`. **`targetSdk 36`** (Android 16): Google Play requires new apps and updates to target API 36 from 31 August 2026, so it is already in force. Direct-APK builds are not bound by Play rules, but target 36 anyway so there is no later migration.
- **16 KB page size:** the app bundles native libraries (Flutter engine plus SQLite). Play requires apps targeting Android 15+ to support 16 KB memory pages on 64-bit devices, and blocks non-compliant **updates from 1 February 2027**. Use a current stable Flutter, `sqlite3_flutter_libs` 0.5.25 or newer, and a current Android Gradle Plugin and NDK. **Verify every release build** with `zipalign -v -c -P 16 4 app-release.apk` (build-tools 35.0.0 or newer; expect "Verification successful") and fix any UNALIGNED library before shipping.
- Permissions: `INTERNET` (Drive only). **No** storage permission (SAF and share sheet cover export). Contacts permission requested at tap time only.
- Release signing: create an upload keystore, store it (and its passwords) in at least two safe places. Losing it blocks updates.
- Enable R8/shrinking; verify the fonts and `sqlite3_flutter_libs` survive shrinking.
- Add an `abiFilters` entry (`armeabi-v7a`, `arm64-v8a`) in `defaultConfig.ndk` to drop the x86 SQLite builds from release APKs (the `sqlite3_flutter_libs` README documents this).
- **Do not assume arm64-only is safe.** Many budget Indian phones (especially Android Go devices) run a 32-bit OS even on 64-bit chips, so an arm64-only APK may refuse to install. For direct field-test sharing send the **universal APK**, or send both split APKs with a note on how to check the phone. Use an **App Bundle (`.aab`)** for Play, which delivers the right ABI automatically.
- Test on at least: one Redmi/Xiaomi (MIUI), one Samsung (One UI), and one near-stock device (Motorola/Pixel/Nokia).

---

## 13. Google Drive backup and restore

### 13.1 One-time Google Cloud setup

1. Create a project in Google Cloud Console; enable the **Google Drive API**.
2. Configure the **OAuth consent screen** (External). Add scope `https://www.googleapis.com/auth/drive.appdata` (a non-sensitive scope).
3. Create an **OAuth client ID** of type Android: package name plus the **SHA-1** of the debug keystore; later add another client for the **release** keystore SHA-1 (and the Play App Signing SHA-1 if you publish on Play).
4. While the consent screen is in **Testing**, only listed test users can sign in and refresh tokens expire after about 7 days. Move the app to **In production** before real shopkeepers use it, and follow whatever verification prompts Google shows.
5. **`google_sign_in` v7 or newer:** authentication and authorization are separate steps. Call `GoogleSignIn.instance.initialize(...)` once at startup, then `authenticate()` (from a user tap). Signing in does **not** grant Drive access: before any Drive call, run `account.authorizationClient.authorizeScopes(['https://www.googleapis.com/auth/drive.appdata'])` (also from a user interaction the first time), then use `authorizationClient.authorizationHeaders(scopes)` to build the Drive HTTP client. If you skip `authorizeScopes`, requests fail with 401/403 or empty headers. On later launches use `authorizationForScopes` to check whether the scope is already granted. Always re-check the package README for your pinned version.

### 13.2 Backup procedure (`BackupService.backupNow`)

Run **outside any database transaction**.

1. Ensure signed in; request the appdata scope.
2. Create a snapshot: `VACUUM INTO '<tmp>/backup_snapshot.db'` (it reads WAL content itself; a prior `wal_checkpoint` is optional).
3. Gzip the snapshot to `backup_latest.db.gz`; delete the plain snapshot immediately.
4. Upload as a **new, timestamped file** `backup_<epoch>.db.gz` into `appDataFolder`, with appProperties `schemaVersion`, `billCount`, `customerCount`, `createdAt`, `appVersion`, `deviceName`. Never rename or overwrite existing backups.
5. Only **after the upload succeeds**: list `appDataFolder` files (handle paging) sorted by `modifiedTime desc`, keep the newest **2**, and delete the rest. Drive identifies files by `fileId`, not name, so duplicate names are possible; never look files up by name.
6. Store `last_backup_at` in preferences; clean temp files.
7. On any failure: existing Drive backups are untouched (nothing is deleted before a successful upload); show a clear message and leave the local DB alone.

### 13.3 When backups run (v1)

- Manual "Back up now" button.
- Foreground auto-backup: on app open if the last backup is older than 24 hours and the device is on Wi-Fi; also after every 50 new bills.
- A visible "Last backup: <date>" on Home; turns amber after 3 days, red after 7.
- Scheduled background backup via WorkManager is v1.1 (background token refresh is the fragile part).

### 13.4 Restore procedure (`BackupService.restoreLatest`)

1. List backups (newest first), let the user pick the newest or the previous one, download it to temp; gunzip to a temp `.db`.
2. Open it **read-only** as a separate connection. Run `PRAGMA integrity_check` (must return `ok`) and read `PRAGMA user_version`.
3. **Refuse** if `user_version` is greater than the app's `schemaVersion` ("This backup is from a newer app version, update the app first"). If lower, allow and run migrations on first open.
4. Show a confirmation with backup timestamp, bill count, customer count, and **the current local counts** for comparison. Warn clearly that local data will be replaced.
5. Make a **local safety copy** of the current DB (`pre_restore_<timestamp>.db.gz`, keep the last 2).
6. **Restore lifecycle** (the live DB has Riverpod providers and Drift `watch()` streams attached, so the swap must not happen under mounted screens):
   1. Navigate to a standalone **Restore screen** outside the main tab shell, so no other screen holds DB watchers. Set a `restoreInProgress` flag that blocks new saves.
   2. Wait for any in-flight write to finish, then `await db.close()` (if Drift runs in a background isolate, make sure the close completes).
   3. Delete the live `-wal` and `-shm` files, write the restored file to a temp path in the DB directory, then **atomically rename** it over the live file.
   4. Call `ref.invalidate(appDatabaseProvider)` (or rebuild the root `ProviderScope` with a new key) so a fresh `AppDatabase` opens and runs any pending migrations. Never reuse the old instance.
   5. Clear `restoreInProgress`, then route to Home.
7. If reopening or an immediate `integrity_check` fails, roll back from the safety copy and show an error.
8. After restore, re-verify the shop profile row exists; if not, route to Setup.

### 13.5 Backup edge cases

- Wrong Google account chosen at restore: the preview counts make this obvious; the safety copy makes it recoverable.
- Two phones with the same Drive account: last backup wins. Show the device name and time in the preview, and document "one main phone" in Settings.
- Drive storage full: surface the Google error text; suggest freeing space (the backup is only a few hundred KB).
- Token revoked: prompt re-sign-in without losing local data.

---
## 14. Security and privacy

| Area | Decision |
|---|---|
| Data location | All data in the app's private SQLite file. The only network use is Google Drive when the user backs up |
| App lock | 4-digit PIN stored as a **salted hash** (not plaintext) in `flutter_secure_storage`; optional biometric through `local_auth`; auto-lock after 30 s in background; 5 wrong attempts adds a delay |
| DB encryption | Not in v1 (the phone's own lock and app sandbox protect it). SQLCipher is a v2 option. Be honest about this in the privacy note |
| Backups | Stored in the user's own Drive `appDataFolder` (hidden, app-only). Developer cannot read them. Include only the DB, no logs |
| Analytics and ads | None. No crash-reporting SDK in v1 (add an opt-in one later if wanted) |
| Permissions | `INTERNET` only; contacts at tap time; no storage permission |
| Logs | Never log phone numbers, amounts with names, or UPI IDs. Debug logs are stripped in release |
| PDFs and cache | Temp cache only, purged after 1 hour and on app start |
| Customer consent | Customer data is the shopkeeper's records; the privacy note says data stays on the shopkeeper's device and their own Drive |
| Privacy policy | Required if you publish on Play or use Google Sign-In branding. One page: what is stored, where, no sharing, how to delete (uninstall plus delete Drive app data) |

---

## 15. Testing strategy

### 15.1 Layers

| Layer | Tools | Scope |
|---|---|---|
| Pure unit | `flutter_test` | `CheckoutPaymentPlan`, `computeCustomerFifo`, `formatRupees`, `parseRupeesToPaise`, `parseOptionalPhone`, `buildUpiPaymentUri`, discount math |
| DB and trigger | In-memory Drift | Transactions, triggers T1 to T3, queries, invariants (7.7), migrations |
| Widget | `flutter_test` | Billing screen: item add flow, footer states, SaveAction resolution, checkbox visibility |
| Manual device | Real phones | Android intents, PDF rendering, WhatsApp, Drive, fonts |
| Field test | One or two real shops | Speed, clarity, errors |

### 15.2 Required automated tests

DB and logic (already designed; keep them green):

1. Walk-in cash bill with change records the bill total only, never an advance.
2. Partial pay without a customer throws; with a customer, pending is correct.
3. Voiding a paid bill reverses payments; a later payment on it is rejected by the trigger.
4. Overpay on a bill is rejected by the trigger.
5. Advance from bill 1 offsets bill 2's udhaar in khata.
6. Daily summary reconciles cash/UPI/bank/other and freezes new udhaar at day end.
7. Void preview reports reversed payment and kept advance separately; pending after void is -advance.
8. Bundled SQLite is at least 3.27 (VACUUM INTO, window functions).

Additions to write:

9. Payment with the wrong `customer_id` for its bill is rejected (T1), including a walk-in bill given a customer id.
10. Advance with another customer's `source_bill_id` is rejected (T3).
11. `parseOptionalPhone`: blank to null; `+91 98765 43210` to `9876543210`; `12345` throws.
12. Discount clamp: discount larger than subtotal stores the subtotal; percent rounding at basis points.
13. FIFO: old Rs500 udhaar plus a new cash bill shows the new bill Paid; Rs300 lump sum over two unpaid bills makes the oldest Partial; large advance leaves `unallocatedAdvance > 0`; invariant 5 holds.
14. Auto-suggest: catalog beats history; latest history price wins; `%` and `_` in input are treated literally; void bills excluded.
15. `formatRupees`: Indian grouping, negatives, `.00` hidden.
16. `buildUpiPaymentUri`: null for blank ID or amount ≤ 0; spaces encode as `%20`; two-decimal amount.
17. Void khata payment is excluded from pending and the daily summary.
18. Bill number sequence: failed validation does not consume a number; void keeps number; two bills in a row are consecutive.
19. Backup round-trip: snapshot, gzip, gunzip, open, counts match; restore refuses a higher `user_version`.
20. Migration test (from first public release onward).
21. T4: updating `amount_paise`, `bill_id`, `customer_id` or `mode` on a payment is rejected; `active -> void` is allowed; `void -> active` is rejected.
22. Void bill with `alsoVoidAdvance: true` voids the bill, its payments and its advance atomically; with `false` the advance stays and pending equals `-advance`.
23. Backup pruning logic (pure function over a list of file metadata): keeps the newest 2 by `modifiedTime`, tolerates duplicate names, deletes nothing when the list has 2 or fewer.
24. Restore guard: refuses a backup with `user_version` greater than the app's; accepts a lower one and migrates.

### 15.3 Manual test matrix (every release candidate)

| Area | Checks |
|---|---|
| Billing | Cash walk-in in 3 taps; qty and unit; discount flat and %; suggestions; manual item then Save to catalog; large-amount confirm |
| Payments | Cash change; advance chip (named customer only); UPI Confirm Paid; UPI Save as Udhaar; part pay cash and UPI; full udhaar with and without customer; cash-short banner |
| PDF | Blank optional fields hidden; Hindi item name and customer name render; ₹ glyph shows; QR appears only with due and UPI ID; void banner; A5 on two different phones' WhatsApp previews |
| WhatsApp | With WhatsApp only, with Business only, with both, with neither (fallback); number not on WhatsApp; MIUI and One UI attachment present |
| Khata | Badges after mixed payments; receive payment full, half, over; void payment; reminder with and without phone |
| Void | Preview numbers correct; reports update; number preserved |
| Backup | Backup, wipe app data, restore, compare counts; wrong-account restore; offline backup attempt; low Drive space message |
| Lock | PIN set, wrong PIN delay, biometric, background timeout |
| Resilience | Kill app mid-checkout; low storage; rotate; font scale 1.3; dark mode; airplane mode |
| Devices | Redmi (MIUI), Samsung (One UI), one near-stock; Android 8, 11, 13, 14+ if available |

### 15.4 Field test script (M1 build, one shopkeeper)

1. Install the APK; hand over the phone with no coaching.
2. Ask them to: complete setup; bill 5 cash items; bill 2 customers with phone numbers and send on WhatsApp; make 1 udhaar bill; receive a part payment; show a UPI QR to a customer.
3. Record: time to first bill, taps per bill, hesitations, wrong taps, questions asked, anything said out loud.
4. Collect: which fields they skipped, which they wished existed, whether Hindi was needed, whether they trusted the totals.
5. Write findings in `docs/FIELD_TEST_NOTES.md`; convert each to a backlog item with a severity.

Exit criteria for M1: a shopkeeper completes a cash bill unaided in under 20 seconds and a WhatsApp-sent bill reaches a customer's phone.

---

## 16. Phased roadmap

Estimates are for a single part-time developer. Each phase ends with a definition of done (DoD).

### Phase 0: Foundation (about 3 to 4 days) — M0

Tasks:
- Create the Flutter project, set package id, `minSdk 24`, app icon placeholder.
- Add dependencies, pin versions, commit `pubspec.lock`.
- Add fonts (Noto Sans Regular/Bold, Noto Sans Devanagari) and register assets.
- Create the folder structure (6.2); set up lint rules and formatting.
- Write `schema.drift` with final tables, triggers T1 to T3, indexes, named queries.
- `AppDatabase` with `beforeOpen` pragmas, `schemaVersion = 1`.
- Run `build_runner`; get the in-memory DB test harness working.

DoD: tests 1 to 8 and 9 to 10 pass; `sqlite_version()` assertion passes; app launches to an empty screen.

### Phase 1: Domain and data layer (about 1 week) — M0

Tasks:
- `money.dart`, `phone.dart`, `upi_uri.dart`, `fifo_allocation.dart` with unit tests (11 to 16).
- `CheckoutPaymentPlan` (with `mode` inside the plan).
- `createBillWithPayments`, `voidBill`, `getVoidPreview` (using `source_bill_id`), `recordKhataPayment`, `voidKhataPayment`, `customerPending`.
- Named queries wired and tested (khata, daily summary, auto-suggest).

DoD: all automated tests 1 to 18 green; invariants 7.7 asserted in tests.

### Phase 2: Setup and billing UI (about 1.5 to 2 weeks) — M1

Tasks:
- Setup screen with logo handling.
- Billing screen: quick entry, suggestions, line list, expandable rows, optional chips, sticky footer.
- `BillingDraftNotifier`, `SaveAction` flow, customer bottom sheet (search, quick-create, contact picker), discount sheet.
- UPI confirm sheet, cash-short banner, advance chip, large-amount confirm.
- Widget tests for the billing screen.

DoD: a cash walk-in bill saves in 3 taps; all payment selections behave per 9.3; draft discard works.

### Phase 3: PDF, QR, WhatsApp, success sheet (about 1 week) — M1

Tasks:
- `ReceiptPdfService` (fonts, fallback, hidden fields, QR, void banner, Indian grouping).
- `writeReceiptToCache`, `shareFile`, `clearReceiptCache` on start.
- Kotlin MethodChannel, FileProvider subclass, manifest `queries`.
- `WhatsAppBillSender`, checkbox with remembered default, success sheet (Share, Download, New Bill), "Last bill" shortcut.

DoD: bill with phone reaches the right WhatsApp chat with the PDF attached on a Redmi and a Samsung; fallback works with WhatsApp disabled; Hindi names render.

**M1 checkpoint: install on a shopkeeper's phone and run the field test (15.4). Stop building new features until findings are triaged.**

### Phase 4: Customers and khata (about 1 week) — M2

Tasks:
- Customer list (search, filters, badges), customer detail (Bills and Payments tabs, FIFO badges).
- Receive Payment sheet with UPI flow; void payment; bill detail screen (Share, Duplicate, Void with preview).
- WhatsApp reminder with share-sheet fallback.

DoD: FIFO invariant holds against the khata total in tests; void flows show correct previews.

### Phase 5: Reports and backup (about 1 to 1.5 weeks) — M3

Tasks:
- Daily summary screen.
- Google Cloud setup (13.1), `BackupService` (backup, rotation, restore with checks and safety copy).
- Foreground auto-backup triggers; "Last backup" status on Home.

DoD: backup, wipe, restore round trip verified on a real phone; refusal on newer `user_version` tested.

### Phase 6: Lock, language, polish (about 1 week) — M4

Tasks:
- PIN and biometric lock with timeout.
- ARB files for `en` and `hi`; Hindi review by a native speaker.
- Empty states, error copy, dark theme pass, font-scale pass, performance pass (cold start, 10k-bill seed test).
- Settings screen complete; About screen with versions.

DoD: NFR-01 to NFR-09 verified; manual matrix (15.3) passes on three phones.

### Phase 7: Release candidate and field test 2 (about 1 to 2 weeks) — v1.0

Tasks:
- Fix field-test findings; second field test in a different kind of shop.
- Release signing, versioning, privacy policy page, store listing assets; target API 36 and 16 KB alignment checks (Appendix C).
- Final regression: all automated tests and the manual matrix.

DoD: signed release APK installed on test phones, zero known data-loss bugs, privacy policy published.

**Total: roughly 8 to 11 weeks part-time.** M1 (first real-shop test) lands around week 4 to 5.

---

## 17. Release and distribution

| Topic | Plan |
|---|---|
| Direct APK | Host on GitHub Releases or your website; share through WhatsApp. Cost ₹0. Users must allow install from unknown sources. Send the **universal APK** (or both ABI splits); do not ship arm64-only, since some budget phones run 32-bit |
| Play Store | One-time developer fee (about US$25). Needs privacy policy, Data safety form, an **App Bundle**, **target API 36** (required for new apps and updates since 31 August 2026), and **16 KB page-size support** (updates blocked from 1 February 2027 without it). New personal developer accounts may have closed-testing requirements; check current Play rules |
| Versioning | `MAJOR.MINOR.PATCH+build`; bump `schemaVersion` only with a migration |
| Updates | Direct APK users update manually; add an "Update available" notice (check a static JSON file on GitHub Pages) in v1.1 |
| Signing | Keep the upload keystore backed up; enable Play App Signing if on Play |
| Release checklist | See Appendix C |

---

## 18. Risk register

| # | Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|---|
| R1 | Shopkeeper loses phone with no backup | Medium | High | Visible backup status, auto-backup, amber/red warnings, restore tested |
| R2 | WhatsApp `jid` intent behaviour changes | Medium | Low | Share-sheet fallback; success sheet buttons; test each release |
| R3 | OEM kills the app while WhatsApp is open | Medium | Low | Bill already saved; "Last bill" shortcut |
| R4 | Google OAuth setup or consent-screen friction | Medium | Medium | Do it early (Phase 5 start); test with a non-developer account; move to production before field use |
| R5 | Personal UPI IDs blocked for QR | High | Medium | Setup helper text recommends merchant ID; plain UPI ID text on screen and PDF |
| R6 | Typing errors (extra zeros) | Medium | Medium | Large-amount confirm, void and duplicate flow, visible totals |
| R7 | Two phones overwrite each other's backups | Low | High | "One main phone" policy text; device name and time in restore preview |
| R8 | Wrong restore (wrong Google account) | Low | High | Preview with counts, local safety copy |
| R9 | Schema change after launch without migration | Medium | High | Rule in 7.8; migration test required |
| R10 | Scope creep (GST, stock, printers) before basics are proven | High | Medium | Backlog (section 20); field-test gate after M1 |
| R11 | Phone clock changed | Low | Medium | Tie-break by id; troubleshooting note |
| R12 | Plugin API churn (google_sign_in, file_saver, share_plus) | Medium | Medium | Pin versions; isolate each behind a service class |
| R13 | Budget phones lag with large lists | Low | Medium | Paginated lists, indexed queries, 10k-bill seed test |
| R14 | Play Store policy or account requirements | Medium | Low | Direct APK is a valid fallback channel |
| R15 | Arm64-only APK fails to install on 32-bit-OS budget phones | Medium | High (silent field-test failure) | Universal APK for field tests; AAB for Play |
| R16 | Play update blocked for non-16-KB-aligned or low-target-SDK builds | Medium | Medium | `zipalign -P 16` check and target 36 in the release checklist |
| R17 | Restore swaps the DB under live streams, causing crashes or stale UI | Medium | High | Restore lifecycle in 13.4 (isolated screen, close, swap, provider invalidation) |

---

## 19. Open decisions and assumptions

| # | Decision | Recommended default | Decide by |
|---|---|---|---|
| D1 | App name and package id | Pick a short Hindi-friendly name; id like `com.<you>.shopbill` | Phase 0 |
| D2 | State management | Riverpod | Phase 0 |
| D3 | GST invoice fields in v1 | Optional GSTIN on receipt only; no tax math | Before Phase 3 |
| D4 | Bill number padding | `INV-` plus plain number; padding in v1.1 | Before first public build |
| D5 | Draft persistence | In-memory only in v1 | Before Phase 2 |
| D6 | Rupee symbol fallback | `Rs.` if font load fails | Phase 3 |
| D7 | Customer visibility of "visit number" on PDF | Show for named customers | Phase 3 |
| D8 | Closing-time boundary | Midnight in v1, setting in v1.1 | Phase 5 |
| D9 | Play Store vs direct APK first | Direct APK for field tests, Play after v1.0 | Phase 7 |

Assumptions: Android-only users; typical device is a budget phone with 2 to 4 GB RAM; shopkeepers have WhatsApp; one main device per shop; shop language is Hindi or English.

---

## 20. Backlog

**v1.1**
- CSV export (bills, items, payments) via share sheet.
- Date-range reports, top items, outstanding aging (0-30, 31-60, 60+ days).
- WorkManager scheduled backup.
- Customer merge, archive customer.
- Closing-time setting; bill-number padding option.
- Catalog bulk import (paste list).
- Update-available notice.
- Draft persistence across app kills.
- Per-customer reminder log ("reminded on <date>").

**v2**
- Barcode scanning (`mobile_scanner`) to add catalog items.
- 58 mm / 80 mm Bluetooth thermal printing (separate template).
- GST invoice mode (HSN, tax split).
- Simple stock counts and low-stock alerts.
- Returns and credit notes.
- Optional DB encryption (SQLCipher).
- Multi-device sync (needs a conflict model; evaluate before committing).
- iOS build.

---

## 21. Fixes ledger (found in design review; do not regress)

| # | Issue found | Resolution |
|---|---|---|
| 1 | Customer's bill payments saved without `customer_id` made khata wrong | Trigger T1; payments always carry the bill's customer_id |
| 2 | Empty-string phone breaks UNIQUE | `parseOptionalPhone` returns null; CHECK rejects blank |
| 3 | Auto-suggest returned arbitrary price; unescaped LIKE | `ROW_NUMBER()` ranking; escape `\`, `%`, `_` |
| 4 | Daily summary misnamed paid column, missed bank/other, drifted over time | `paid_total`; all 4 modes; new udhaar frozen at `:dayEnd` |
| 5 | Partial indexes and pragmas in Drift | `.drift` file; `foreign_keys = ON` in `beforeOpen` |
| 6 | Backup missed WAL data | `VACUUM INTO` outside transactions; `sqlite3_flutter_libs` |
| 7 | Overpayment of a bill | Trigger T2; excess becomes an explicit advance |
| 8 | Payments on void bills | T2 rejects; void flow voids bill payments atomically |
| 9 | Cash change recorded as advance; walk-in crash | Plan separates bill payment, advance and change; advance only for named customer with cash |
| 10 | UPI producing change | Non-cash tendered clamped to total |
| 11 | "Cash full" silently becoming udhaar | Blocked with Switch to Part Pay |
| 12 | UPI recorded before money arrived | Confirm Paid step; Save as Udhaar alternative |
| 13 | Discount above subtotal violates CHECK; % units ambiguous | Clamp; basis points everywhere |
| 14 | Advance found by note text | `source_bill_id` column plus trigger T3 |
| 15 | Mode passed twice, could disagree | Mode stored inside the plan |
| 16 | Raw `customInsert` did not refresh `watch()` streams | Drift companions for all writes |
| 17 | Single-pool FIFO marked today's cash bill unpaid | Two-pass FIFO |
| 18 | PDF issues | Noto Sans plus Devanagari fallback; Indian grouping; "Balance as on" label; 1-hour cache cutoff; clear cache on start |
| 19 | Android attachment and crash issues | ClipData, FileProvider subclass, w4b first, try/catch, `queries` |
| 20 | Wrong khata payment could not be undone | `voidKhataPayment` with confirmation |
| 21 | Restoring an incompatible backup | `user_version` check, integrity check, safety copy |
| 22 | Checkbox defaulting on would launch WhatsApp for every bill | Default off; remember after first use |
| 23 | Receipt cache grew forever after refactor | `clearReceiptCache()` at start |
| 24 | `file_saver` API drift | Verify signature for the pinned version; test Download on device |
| 25 | `plan.mode` label shown for full udhaar | Hide mode label when no payment exists |
| 26 | Phone regex rejecting landlines | Accept any 10 digits; looser override for owner phone |
| 27 | Duplicate overpay triggers | Keep T1, T2, T3 (insert guards) and T4 (update guard) only |
| 28 | Drive rename-based rotation is fragile (files are identified by `fileId`, names can duplicate) | Timestamped uploads; prune to newest 2 only after a successful upload |
| 29 | Restoring the DB file under live Riverpod/Drift streams | Restore lifecycle: isolated screen, close, swap files, invalidate `appDatabaseProvider` |
| 30 | Play requirements: target API 36 and 16 KB page-size alignment | `targetSdk 36`, `sqlite3_flutter_libs` 0.5.25+, `zipalign -P 16` check |
| 31 | `google_sign_in` v7 returns no Drive access until scopes are authorized | `authorizeScopes` before `authorizationHeaders` (13.1) |
| 32 | Payment rows editable with raw UPDATE | Trigger T4 (append-only except active to void) |
| 33 | Wrong-amount bill voided but its advance lingers in khata | Optional "also void the advance" checkbox in the void dialog |
| 34 | Arm64-only APK would not install on some 32-bit budget phones | Universal APK for field tests; AAB for Play; `abiFilters` to drop x86 |

---

## 22. Appendix

### A. Conventions

- **Commits:** Conventional Commits with requirement IDs (`feat(billing): FR-16 cash-short banner`).
- **Branches:** `main` is always buildable; feature branches `feat/<id>-<slug>`.
- **Code style:** `dart format`, strict lints, no `double` for money, no raw SQL in UI code.
- **Strings:** only through ARB; no hard-coded UI text.
- **Time:** never call `DateTime.now()` inside domain logic; pass `nowEpoch` in (testable).
- **Errors:** domain code throws typed exceptions (`StateError` for rule violations, `FormatException` for input); UI maps them to inline messages.

### B. Handy commands

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter test
flutter analyze
flutter run --release                      # performance check on a real phone
flutter build apk --release --split-per-abi
keytool -list -v -keystore <keystore>      # get SHA-1 for Google OAuth
```

### C. Release checklist

- [ ] All automated tests green; `flutter analyze` clean
- [ ] Manual matrix (15.3) passed on three phones
- [ ] `schemaVersion` bumped only with a migration and migration test
- [ ] Backup then restore verified on a real phone with a non-developer Google account
- [ ] Google consent screen in **production**; release SHA-1 added to the OAuth client
- [ ] Release keystore backed up in two places
- [ ] Fonts present in the release build (Hindi item name renders in a shared PDF)
- [ ] WhatsApp send verified with Business, personal, and neither
- [ ] Privacy policy URL live
- [ ] Per-ABI APK size within NFR-01; universal APK size recorded
- [ ] `targetSdk 36` set; build uses a current stable Flutter, AGP and NDK
- [ ] `zipalign -v -c -P 16 4 <apk>` prints "Verification successful" (16 KB alignment)
- [ ] `sqlite3_flutter_libs` is 0.5.25 or newer (or the current equivalent Drift setup)
- [ ] Field-test APK installs on at least one 32-bit-OS phone, or the universal APK is used
- [ ] Restore tested from a screen-less state: no crash, no stale data after `appDatabaseProvider` invalidation
- [ ] Backup pruning verified: after 3 backups only the newest 2 remain
- [ ] Version name and build number updated; changelog written

### D. Glossary

| Term | Meaning |
|---|---|
| Udhaar | Credit given to a customer; an unpaid balance |
| Khata | The customer's running ledger of bills and payments |
| Paise | 1/100 of a rupee; the unit all money is stored in |
| Advance | Money from a customer in excess of what they owe, kept as credit |
| Walk-in | A bill with no customer attached |
| Void | Cancelling a bill while keeping its number and audit trail |
| FIFO | Oldest bills are settled first when applying lump-sum payments |
| JID | WhatsApp's internal chat identifier (`91XXXXXXXXXX@s.whatsapp.net`) |

### E. First seven days (suggested start)

- **Day 1:** Create project, add dependencies and fonts, commit.
- **Day 2:** Write `schema.drift` (tables, triggers, indexes); generate code.
- **Day 3:** In-memory test harness; tests 1 to 10.
- **Day 4:** Domain helpers (money, phone, UPI, FIFO) with unit tests.
- **Day 5:** `CheckoutPaymentPlan` plus `createBillWithPayments`; tests 12, 18.
- **Day 6:** `voidBill`, void preview, khata payment, named queries.
- **Day 7:** Review the fixes ledger against the code; freeze the data layer; start the setup screen.

### F. Revision history

| Version | Date | Changes |
|---|---|---|
| 1.0 | 2026-12-10 | First full plan |
| 1.1 | 2026-12-11 | Design review 2: timestamped Drive backups with pruning; restore lifecycle; `google_sign_in` v7 scope authorization; target API 36 and 16 KB alignment; ABI guidance (universal APK for field tests); trigger T4; void-with-advance option; freeze rule |

---

*End of plan. Update this file when a decision changes, and record the reason in `docs/DECISIONS.md`.*
