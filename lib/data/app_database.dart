import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class AppDatabase {
  AppDatabase._(this.database);

  static const int schemaVersion = 1;
  final Database database;

  static Future<AppDatabase> open() async {
    final DatabaseFactory factory;
    final String databasePath;

    if (!kIsWeb && Platform.isWindows) {
      sqfliteFfiInit();
      factory = databaseFactoryFfi;
      final directory = await getApplicationSupportDirectory();
      databasePath = path.join(directory.path, 'khata_flow.sqlite');
    } else {
      factory = databaseFactory;
      databasePath = path.join(await getDatabasesPath(), 'khata_flow.sqlite');
    }

    final db = await factory.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: createSchemaV1,
        onUpgrade: _migrate,
      ),
    );
    return AppDatabase._(db);
  }

  static Future<void> _migrate(
      Database db, int oldVersion, int newVersion) async {
    if (newVersion > schemaVersion) {
      throw StateError('Database schema $newVersion is newer than this app.');
    }

    for (var version = oldVersion + 1; version <= newVersion; version++) {
      switch (version) {
        case 1:
          await createSchemaV1(db, version);
        default:
          throw StateError('No migration is defined for schema $version.');
      }
    }
    // Future migration cases must use additive ALTER TABLE statements with safe defaults.
  }

  static Future<void> createSchemaV1(Database db, int version) async {
    await db.execute('''
      CREATE TABLE shop_profile (
        id TEXT PRIMARY KEY,
        shop_name TEXT NOT NULL,
        owner_names TEXT NOT NULL,
        phone_primary TEXT NOT NULL,
        phone_alternate TEXT,
        gmail TEXT NOT NULL,
        address TEXT,
        gstin TEXT,
        theme_mode TEXT NOT NULL DEFAULT 'SYSTEM'
          CHECK (theme_mode IN ('LIGHT', 'DARK', 'SYSTEM')),
        owner_pin_hash TEXT NOT NULL,
        staff_pin_hash TEXT NOT NULL,
        default_credit_limit REAL NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE brands (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL UNIQUE
      )
    ''');
    await db.execute('''
      CREATE TABLE sub_category_tags (
        id TEXT PRIMARY KEY,
        brand_id TEXT NOT NULL REFERENCES brands(id),
        tag_name TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE inventory_items (
        id TEXT PRIMARY KEY,
        part_number_normalized TEXT NOT NULL UNIQUE,
        part_number_display TEXT NOT NULL,
        part_name TEXT NOT NULL,
        part_name_normalized TEXT NOT NULL,
        unit TEXT NOT NULL,
        mrp REAL NOT NULL,
        purchase_price REAL NOT NULL,
        discount_percent REAL NOT NULL,
        selling_price REAL NOT NULL,
        current_stock REAL NOT NULL,
        low_stock_threshold REAL NOT NULL,
        hsn_gst_sac_code TEXT,
        gst_rate_percent REAL NOT NULL DEFAULT 18,
        brand_id TEXT REFERENCES brands(id),
        tags_json TEXT,
        as_of_date TEXT NOT NULL,
        last_sold_date TEXT,
        sync_status TEXT NOT NULL CHECK (sync_status IN ('PENDING', 'SYNCED')),
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE customers (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT NOT NULL,
        credit_limit REAL NOT NULL,
        total_unpaid_balance REAL NOT NULL DEFAULT 0,
        sync_status TEXT NOT NULL CHECK (sync_status IN ('PENDING', 'SYNCED')),
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE invoices (
        id TEXT PRIMARY KEY,
        invoice_number TEXT NOT NULL UNIQUE,
        invoice_date TEXT NOT NULL,
        customer_id TEXT REFERENCES customers(id),
        customer_name TEXT NOT NULL,
        customer_phone TEXT NOT NULL,
        vehicle_number TEXT,
        shop_snapshot_json TEXT NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('DRAFT', 'FINALIZED')),
        payment_mode TEXT NOT NULL
          CHECK (payment_mode IN ('UNPAID', 'PAID_OFFLINE', 'PAID_ONLINE', 'PARTIAL')),
        subtotal_mrp REAL,
        total_discount_saved REAL,
        total_gst REAL,
        grand_total REAL NOT NULL,
        amount_paid REAL NOT NULL DEFAULT 0,
        balance_due REAL NOT NULL DEFAULT 0,
        commitment_due_date TEXT,
        last_reminder_sent_at TEXT,
        edit_audit_log_json TEXT,
        sync_status TEXT NOT NULL CHECK (sync_status IN ('PENDING', 'SYNCED')),
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE invoice_items (
        id TEXT PRIMARY KEY,
        invoice_id TEXT NOT NULL REFERENCES invoices(id),
        item_id TEXT REFERENCES inventory_items(id),
        part_number_display TEXT,
        part_name TEXT,
        hsn_code TEXT,
        unit TEXT,
        qty REAL NOT NULL,
        mrp REAL NOT NULL,
        discount_percent REAL NOT NULL,
        selling_price REAL NOT NULL,
        gst_percent REAL,
        line_total REAL NOT NULL,
        line_status TEXT NOT NULL
          CHECK (line_status IN ('SOLD', 'RETURNED', 'EXCHANGED'))
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_inventory_part_name ON inventory_items(part_name_normalized)',
    );
    await db.execute('CREATE INDEX idx_customers_phone ON customers(phone)');
    await db.execute(
        'CREATE INDEX idx_invoice_items_invoice ON invoice_items(invoice_id)');
  }

  Future<void> close() => database.close();
}
