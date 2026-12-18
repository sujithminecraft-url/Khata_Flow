import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:khata_flow/data/app_database.dart';
import 'package:khata_flow/data/inventory_repository.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('rejects normalized duplicate and preserves original display part number',
      () async {
    final directory = await Directory.systemTemp.createTemp('khata-flow-inventory-');
    final databasePath = path.join(directory.path, 'inventory.sqlite');
    try {
      final database = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(
          version: AppDatabase.schemaVersion,
          onCreate: AppDatabase.createSchemaV1,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        ),
      );
      try {
        final repository = InventoryRepository(database);
        final itemId = await repository.create(_draft(' ab-123 /c '));

        await expectLater(
          repository.create(_draft('AB123-C')),
          throwsA(
            isA<DuplicatePartNumberException>()
                .having((error) => error.existingItemId, 'existing item ID', itemId)
                .having(
                  (error) => error.normalizedPartNumber,
                  'normalized part number',
                  'AB123C',
                ),
          ),
        );

        final rows = await database.query('inventory_items');
        expect(rows, hasLength(1));
        expect(rows.single['part_number_normalized'], 'AB123C');
        expect(rows.single['part_number_display'], 'ab-123 /c');
      } finally {
        await database.close();
      }
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('rejects an empty part name without inserting an item', () async {
    final directory = await Directory.systemTemp.createTemp('khata-flow-inventory-');
    final databasePath = path.join(directory.path, 'inventory.sqlite');
    try {
      final database = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(
          version: AppDatabase.schemaVersion,
          onCreate: AppDatabase.createSchemaV1,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        ),
      );
      try {
        final repository = InventoryRepository(database);
        await expectLater(
          repository.create(_draft('AB-123', partName: '  ')),
          throwsA(isA<FormatException>()),
        );
        expect(await database.query('inventory_items'), isEmpty);
      } finally {
        await database.close();
      }
    } finally {
      await directory.delete(recursive: true);
    }
  });
}

InventoryItemDraft _draft(String partNumber, {String partName = 'Brake Filter'}) =>
    InventoryItemDraft(
      partNumber: partNumber,
      partName: partName,
      unit: 'NOS',
      mrp: 100,
      purchasePrice: 60,
      discountPercent: 0,
      sellingPrice: 100,
      currentStock: 5,
      lowStockThreshold: 1,
      asOfDate: '2026-12-18',
    );
