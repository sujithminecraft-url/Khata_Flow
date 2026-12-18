# AI BUILD SPECIFICATION: My Personal Kathabook App

> **INSTRUCTION FOR AI CODING TOOLS:** Build a **true cross-platform native desktop & mobile application** (compiling to standalone **Windows `.exe`/`.msix`** and **Android `.apk`/`.aab`** binaries using **Flutter + Dart** or **.NET MAUI + C#**—do **not** build a website or browser-only wrapper). Implement every data schema, business rule, duplicate-prevention check, role-based PIN restriction, offline SQLite storage layer, and sync/export workflow specified below without omitting edge cases.

---

## 1. Application Identity & Target Domain

* **App Name:** My Personal Kathabook App
* **Domain:** Heavy-Duty Automotive Spare Parts Shop (10-Wheeler, 12-Wheeler, and 14-Wheeler Commercial Trucks)
* **Target Platforms:** Native **Windows** Desktop & Native **Android** Mobile (single shared codebase)
* **Primary Users:** Shop Owner(s) & Counter Staff

---

## 2. Database Schema & Storage Architecture (Offline-First SQLite + Cloud Sync)

### 2.1 Storage & Code Separation Rules
1. **Local-First Embedded SQLite:** All operational reads and writes execute against an on-device **SQLite** database (`schemaVersion = 1`) stored in the OS private application data directory (`AppData` on Windows, internal app storage on Android). The app must operate at full speed with zero internet connectivity.
2. **Non-Destructive Schema Migrations:** All future database updates must increment `schemaVersion` and use non-destructive `ALTER TABLE` / default-value migration scripts—never `DROP TABLE`—so existing shop data survives binary updates from GitHub.
3. **Gmail-Linked Cloud Sync:** Sync local SQLite records with a cloud database (e.g., Firebase Firestore) authenticated via **Google Sign-In** locked to the owner's authorized Gmail address.
4. **Idempotent Outbox Sync Queue:** Every record includes a globally unique `id` (UUID v4), `updated_at` UTC timestamp, `device_id`, and `sync_status` (`PENDING` | `SYNCED`). Triggering **Sync Now** or automatic background sync must upsert by `id` so repeated syncs never duplicate invoices or double-increment stock.

### 2.2 Core SQLite Tables

#### Table: `shop_profile`
| Column | Type | Constraints / Rules |
| :--- | :--- | :--- |
| `id` | `TEXT PRIMARY KEY` | Singleton ID (`"SHOP_MAIN"`) |
| `shop_name` | `TEXT NOT NULL` | Required on first setup / first bill |
| `owner_names` | `TEXT NOT NULL` | Comma-separated or JSON array of owner names |
| `phone_primary` | `TEXT NOT NULL` | Primary shop contact number |
| `phone_alternate` | `TEXT` | Optional secondary shop contact number |
| `gmail` | `TEXT NOT NULL` | Authorized owner Gmail address |
| `address` | `TEXT` | Optional shop address for PDF headers |
| `gstin` | `TEXT` | Optional GSTIN for tax invoices |
| `theme_mode` | `TEXT NOT NULL` | `'LIGHT'` \| `'DARK'` \| `'SYSTEM'` (default `'SYSTEM'`) |
| `owner_pin_hash` | `TEXT NOT NULL` | Hashed Owner PIN |
| `staff_pin_hash` | `TEXT NOT NULL` | Hashed Staff PIN |
| `default_credit_limit` | `REAL DEFAULT 0` | Default customer credit limit |
| `updated_at` | `TEXT NOT NULL` | ISO-8601 timestamp |

#### Table: `brands` & `sub_category_tags`
* **`brands`:** `id (TEXT PK)`, `name (TEXT UNIQUE NOT NULL)` — Manually managed spare parts brands (e.g., *Fleetguard, WABCO, Tata Genuine, Ashok Leyland, Meritor, SKF*).
* **`sub_category_tags`:** `id (TEXT PK)`, `brand_id (TEXT FK -> brands.id)`, `tag_name (TEXT NOT NULL)` — Nested tags under brands plus wheel/axle configurations (`10W`, `12W`, `14W`, `Front Axle`, `Rear Tandem`, `Trailer`, `Brake`, `Filter`, `Engine`, etc.).

#### Table: `inventory_items`
| Column | Type | Constraints / Rules |
| :--- | :--- | :--- |
| `id` | `TEXT PRIMARY KEY` | UUID v4 |
| `part_number_normalized` | `TEXT UNIQUE NOT NULL` | **Strict Unique Key:** `UPPERCASE`, stripped of spaces, hyphens, and special characters |
| `part_number_display` | `TEXT NOT NULL` | Formatted Part Number shown in UI and PDFs |
| `part_name` | `TEXT NOT NULL` | Product / Spare Part Name |
| `part_name_normalized` | `TEXT NOT NULL` | Lowercase trimmed name used for duplicate/similarity conflict detection |
| `unit` | `TEXT NOT NULL` | Unit of measurement (`NOS`, `SET`, `LTR`, `KG`, `MTR`, etc.) |
| `mrp` | `REAL NOT NULL` | Maximum Retail Price ($\ge 0$) |
| `purchase_price` | `REAL NOT NULL` | Cost price (**Hidden when logged in with Staff PIN**) |
| `discount_percent` | `REAL NOT NULL` | Default selling discount % ($0$ to $100$) |
| `selling_price` | `REAL NOT NULL` | Auto-calculated: $\text{MRP} \times (1 - \frac{\text{Discount \%}}{100})$ |
| `current_stock` | `REAL NOT NULL` | Live available quantity |
| `low_stock_threshold` | `REAL NOT NULL` | Threshold triggering Low Stock Alert |
| `hsn_gst_sac_code` | `TEXT` | HSN / GST / SAC code |
| `gst_rate_percent` | `REAL DEFAULT 18` | Applicable GST percentage |
| `brand_id` | `TEXT FK` | Links to `brands.id` |
| `tags_json` | `TEXT` | JSON array of assigned sub-category tag IDs/names |
| `as_of_date` | `TEXT NOT NULL` | ISO-8601 date of stock entry/restock |
| `last_sold_date` | `TEXT` | Updated on every finalized sale; used for Slow-Moving / Dead-Stock alerts |
| `sync_status` | `TEXT NOT NULL` | `'PENDING'` \| `'SYNCED'` |
| `updated_at` | `TEXT NOT NULL` | ISO-8601 timestamp |

#### Table: `customers`
| Column | Type | Constraints / Rules |
| :--- | :--- | :--- |
| `id` | `TEXT PRIMARY KEY` | UUID v4 |
| `name` | `TEXT NOT NULL` | Customer / Fleet Owner Name |
| `phone` | `TEXT NOT NULL` | Customer Phone Number (indexed for lookup & WhatsApp reminders) |
| `credit_limit` | `REAL NOT NULL` | Maximum allowed unpaid balance |
| `total_unpaid_balance` | `REAL DEFAULT 0` | Aggregated sum of unpaid/partial balances across all invoices |
| `sync_status` | `TEXT NOT NULL` | `'PENDING'` \| `'SYNCED'` |
| `updated_at` | `TEXT NOT NULL` | ISO-8601 timestamp |

#### Table: `invoices` & `invoice_items`
* **`invoices`:**
  * `id (TEXT PK)`, `invoice_number (TEXT UNIQUE NOT NULL)`, `invoice_date (TEXT NOT NULL)`
  * `customer_id (TEXT FK -> customers.id)`, `customer_name (TEXT NOT NULL)`, `customer_phone (TEXT NOT NULL)`, `vehicle_number (TEXT)` *(optional truck registration number)*
  * `shop_snapshot_json (TEXT NOT NULL)` *(Saved shop header details applied via "Use Saved Shop Details")*
  * `status (TEXT NOT NULL)` — `'DRAFT'` | `'FINALIZED'`
  * `payment_mode (TEXT NOT NULL)` — `'UNPAID'` | `'PAID_OFFLINE'` | `'PAID_ONLINE'` | `'PARTIAL'`
  * `subtotal_mrp (REAL)`, `total_discount_saved (REAL)`, `total_gst (REAL)`, `grand_total (REAL NOT NULL)`
  * `amount_paid (REAL DEFAULT 0)`, `balance_due (REAL DEFAULT 0)`
  * `commitment_due_date (TEXT)` *(Required when `balance_due > 0`; drives Due-Date Alarms)*
  * `last_reminder_sent_at (TEXT)` *(Logs timestamp of WhatsApp credit reminder)*
  * `edit_audit_log_json (TEXT)` *(Logs post-finalization edits, Owner PIN authorization, and mandatory reason)*
  * `sync_status (TEXT NOT NULL)`, `updated_at (TEXT NOT NULL)`
* **`invoice_items`:**
  * `id (TEXT PK)`, `invoice_id (TEXT FK -> invoices.id)`, `item_id (TEXT FK -> inventory_items.id)`
  * `part_number_display (TEXT)`, `part_name (TEXT)`, `hsn_code (TEXT)`, `unit (TEXT)`
  * `qty (REAL NOT NULL)`, `mrp (REAL NOT NULL)`, `discount_percent (REAL NOT NULL)`, `selling_price (REAL NOT NULL)`, `gst_percent (REAL)`, `line_total (REAL NOT NULL)`
  * `line_status (TEXT NOT NULL)` — `'SOLD'` | `'RETURNED'` | `'EXCHANGED'`

---

## 3. Functional Workflows & Mandatory Business Logic

### 3.1 First-Launch Onboarding, Theme & Dual-PIN Security
1. **Theme Switcher:** Support **Light**, **Dark**, and **Default (System)** themes globally.
2. **First-Launch / First-Bill Shop Profile Prompt:** If `shop_profile` is incomplete when the app launches or when creating the first bill, prompt for: **Shop Name**, **Owner Name(s)**, **Phone Number**, **Alternative Phone Number**, and **Gmail**. Persist to SQLite and allow editing in **Settings**.
3. **Interactive Onboarding & Help:**
   * Provide a first-launch **Quick-Start Walkthrough** covering duplicate-free item entry, Part-Number-first billing, credit alarms, and syncing.
   * Include a **Help & Troubleshooting** screen and a **Customer Care** panel in Settings.
4. **Gmail & Dual-PIN Lock:**
   * Authenticate owner cloud sync via **Google Sign-In** restricted to the configured Gmail.
   * Require PIN entry on app launch/role switch:
     * **Owner PIN:** Full visibility and permissions (sees `purchase_price`, profit margins, credit limit overrides, post-final invoice edits, and full data exports).
     * **Staff PIN:** Can create bills, check stock, restock items, and print PDFs; **`purchase_price` and profit margin fields must be completely hidden/masked**, and post-final invoice edits/credit limit overrides are blocked.

### 3.2 Duplicate-Safe Inventory & Restock Engine
1. **Strict Part Number Normalization & Redirect:**
   * Normalize every entered Part Number via `part_number.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '')`.
   * Query `inventory_items.part_number_normalized`. If an exact match exists, **block new item creation** and immediately open the **Restock Existing Item** dialog pre-loaded with that item.
2. **Part Name Conflict Detection:**
   * If the Part Number is new, check `part_name_normalized` for exact or high-similarity matches.
   * If a name match is found, display a conflict modal listing all matching items (showing **Part Number**, **Brand**, **Sub-Category Tags**, and **Current Stock**) with three actions: **Restock Existing**, **Create New Anyway** (for genuine cross-model/brand variants), or **Cancel**.
3. **Auto-Price Calculation & Margin Guard:**
   * Automatically compute `selling_price = mrp * (1 - discount_percent / 100)` whenever `mrp` or `discount_percent` changes.
   * Display a visible warning if `selling_price < purchase_price`.
4. **Inventory Search, Filters & Alerts:**
   * Filter by **Part Number**, **Part Name**, **Brand**, **Sub-Category Tags** (`10W`, `12W`, `14W`, etc.), and **Stock Status** (`All`, `Available`, `Low Stock`, `Out of Stock`).
   * **Low Stock Alert:** Highlight items where `current_stock <= low_stock_threshold`.
   * **Slow-Moving / Dead-Stock Alert:** Filter items with `0` sales in the last `30`, `60`, or `90` days based on `last_sold_date` (or `as_of_date` if never sold).

### 3.3 Counter Billing, Drafts, Final Lock & Returns
1. **Saved Shop Header Reuse:** Display a prominent **Use Saved Shop Details** button on the billing screen that populates the shop's saved name, owner names, phones, Gmail, and address onto the invoice header in one click.
2. **Customer & Vehicle Lookup:**
   * Enter **Customer Name**, **Phone Number**, and optional **Vehicle Number**.
   * Auto-lookup existing customer records by phone or vehicle number and display a live banner showing their **Existing Unpaid Balance** and **Credit Limit**.
3. **Part-Number-First Item Selection:**
   * Primary search bar queries `part_number_normalized` first (with fallback to `part_name` and Brand/Tag filters) and supports sorting by Part Number, Name, Price, Discount, or Stock.
   * Display a **Recent Items** quick-tap strip for fast counter billing.
   * Auto-save active bills as `'DRAFT'` in SQLite so progress is never lost before finalization.
4. **Pre-Final Edits & Returns vs. Final Bill Lock:**
   * While `status == 'DRAFT'`, allow editing quantities, adjusting discounts, removing items, or marking lines as `'RETURNED'` / `'EXCHANGED'`.
   * Clicking **Final Bill** validates stock, deducts sold quantities (and adds returned quantities), updates `last_sold_date`, updates customer unpaid balances, and sets `status = 'FINALIZED'`.
   * **Post-Finalization Lock:** Once `'FINALIZED'`, fields are read-only. Clicking **Edit Finalized Bill** triggers a mandatory **Warning Dialog**, requires **Owner PIN** verification and a non-empty **Reason**, appends the change to `edit_audit_log_json`, and reconciles inventory stock and customer balances atomically.

### 3.4 3-Way Payment Split, Credit Alarms & Fleet Ledgers
1. **Payment Modes & Sales Reporting:**
   * Categorize finalized bills into **Unpaid**, **Paid Offline**, or **Paid Online** (with partial payment logging that records cash vs. online splits and remaining `balance_due`).
   * Provide **Monthly** and **Yearly** sales summary views with filtering by payment category.
2. **Customer & Truck-Wise Multi-Bill Ledger:**
   * Track each unpaid invoice individually (Invoice No., Date, Vehicle No., Balance Due, Commitment Due Date) while aggregating a combined **Total Unpaid Balance** per Customer and per **Vehicle Number**.
3. **Credit Limit Warning:**
   * Before finalizing an unpaid/partial bill, check if `customer.total_unpaid_balance + new_balance_due > customer.credit_limit`. Display a clear **Credit Limit Exceeded Warning** requiring confirmation (or Owner PIN override if configured).
4. **Commitment Due-Date Alarm & 1-Click WhatsApp Reminders:**
   * Require a commitment due date/days on unpaid balances.
   * Surface a **Due Today & Overdue** alert queue sorted by overdue days and balance amount, backed by local OS notifications.
   * Provide a **Send WhatsApp Reminder** button launching `https://wa.me/<phone>?text=<encoded_message>` pre-filled with Customer Name, Vehicle Number (if present), Pending Amount, Invoice No., and Due Date, and log `last_reminder_sent_at`.

### 3.5 Native PDF Invoices & Excel / CSV Exports
1. **Offline PDF Invoice Generation (`Download PDF`):**
   * Generate a print-ready A4 or thermal GST invoice PDF directly to the local filesystem (Android Downloads / Windows Documents) containing Shop Header, Invoice No., Date, Customer & Vehicle details, Itemized Table (Part No., Part Name, HSN/GST, Unit, Qty, MRP, Discount, Selling Price, Line Total), Tax Summary, Grand Total, Discount Saved, Payment Mode, and Due Date.
2. **On-Demand Excel / CSV Export & Download:**
   * Provide **Export to Excel / CSV** buttons across all modules that save `.xlsx` or `.csv` files directly to local storage:
     1. **Inventory & Stock Valuation Report** *(Omits `purchase_price` and valuation cost when active session is Staff PIN)*
     2. **Billing & Sales Register** *(Supports Monthly, Yearly, and Payment Mode filters)*
     3. **Customer & Truck-Wise Credit Ledger**
     4. **Low-Stock & Slow-Moving / Dead-Stock Reports**
     5. **Full Shop Data Backup Export**

---

## 4. UI Navigation & Screen Map

1. **Dashboard / Home:** Sync status badge (`Synced` / `Offline` / `Syncing...`) + **Sync Now** button, active PIN role indicator (Owner/Staff), Today's Sales (3-way split), **Due Today & Overdue** credit alarm banner, **Low Stock** & **Slow-Moving** alert counters, and quick shortcuts.
2. **Counter Billing:** **Use Saved Shop Details** button, Customer & Vehicle Number bar with live credit balance indicator, Part-Number-first search + Brand/Tag filters + Recent Items bar, Draft line-item table (with Return/Exchange toggles), 3-way payment selector, **Final Bill** lock button, **Download PDF**, and **WhatsApp Reminder**.
3. **Inventory & Stock:** Add/Restock Part form (with strict Part Number redirect & Part Name conflict modal), Brand & Sub-Category Tag manager, Availability search & filters, Low-Stock & Slow-Moving tabs, and **Export Excel/CSV**.
4. **Sales Register & Reports:** Monthly & Yearly sales breakdowns, 3-way payment filter (`Unpaid` / `Paid Offline` / `Paid Online`), finalized invoice viewer (with Owner-PIN post-final edit warning flow), PDF re-download, and **Export Excel/CSV**.
5. **Credit Ledger & Alarms:** Customer-wise and Truck/Vehicle-wise unpaid balance rollup, Credit Limit manager, **Due Today & Overdue** escalation queue, partial payment recorder, **1-Click WhatsApp Reminder**, and **Export Excel/CSV**.
6. **Settings, Security & Help:** Shop Profile editor, **Light / Dark / System** theme toggle, Gmail account link & **Sync Now**, Owner/Staff PIN management, **Full Shop Backup Export**, **Quick-Start Guide**, **Help & Troubleshooting**, and **Customer Care**.