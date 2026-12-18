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
    await _withDatabase((database) async {
      final repository = InventoryRepository(database, isOwner: () => true);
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
    });
  });

  test('rejects an empty part name without inserting an item', () async {
    await _withDatabase((database) async {
      final repository = InventoryRepository(database, isOwner: () => true);
      await expectLater(
        repository.create(_draft('AB-123', partName: '  ')),
        throwsA(isA<FormatException>()),
      );
      expect(await database.query('inventory_items'), isEmpty);
    });
  });

  test('searches normalized part numbers and part names', () async {
    await _withDatabase((database) async {
      final repository = InventoryRepository(database, isOwner: () => true);
      await repository.create(_draft('AB-123'));
      await repository.create(
        _draft('CD-456', partName: 'Oil Filter'),
      );

      expect(
        (await repository.list(searchTerm: ' ab 123 ')).single.partName,
        'Brake Filter',
      );
      expect(
        (await repository.list(searchTerm: 'oil fil')).single.partNumberDisplay,
        'CD-456',
      );
    });
  });

  test('Staff can create pending-cost items but repository omits cost data',
      () async {
    await _withDatabase((database) async {
      final staffRepository = InventoryRepository(
        database,
        isOwner: () => false,
      );
      await staffRepository.create(_draft('AB-123', purchasePrice: null));

      final staffItems = await staffRepository.list();
      expect(staffItems, hasLength(1));
      expect(staffItems.single.purchasePrice, isNull);
      expect(staffItems.single.purchasePricePending, isFalse);

      final ownerRepository = InventoryRepository(
        database,
        isOwner: () => true,
      );
      final pendingItems = await ownerRepository.list(
        pendingCostReviewOnly: true,
      );
      expect(pendingItems, hasLength(1));
      expect(pendingItems.single.purchasePrice, isNull);
      expect(pendingItems.single.purchasePricePending, isTrue);
      expect(
        (await database.query('inventory_items')).single['purchase_price'],
        0,
      );
    });
  });

  test('Staff cannot set cost, edit, or delete, but can restock existing items',
      () async {
    await _withDatabase((database) async {
      final ownerRepository = InventoryRepository(
        database,
        isOwner: () => true,
      );
      final itemId = await ownerRepository.create(_draft('AB-123'));
      final staffRepository = InventoryRepository(
        database,
        isOwner: () => false,
      );

      await expectLater(
        staffRepository.create(_draft('CD-456')),
        throwsA(isA<OwnerAuthorizationRequiredException>()),
      );
      await expectLater(
        staffRepository.update(itemId, _draft('AB-123')),
        throwsA(isA<OwnerAuthorizationRequiredException>()),
      );
      await expectLater(
        staffRepository.delete(itemId),
        throwsA(isA<OwnerAuthorizationRequiredException>()),
      );

      await staffRepository.restock(itemId, 3);
      final staffItem = (await staffRepository.getById(itemId))!;
      expect(staffItem.currentStock, 8);
      expect(staffItem.purchasePrice, isNull);
      expect(staffItem.purchasePricePending, isFalse);
    });
  });

  test('pending cost filter is Owner-only', () async {
    await _withDatabase((database) async {
      final staffRepository = InventoryRepository(
        database,
        isOwner: () => false,
      );
      await expectLater(
        staffRepository.list(pendingCostReviewOnly: true),
        throwsA(isA<OwnerAuthorizationRequiredException>()),
      );
    });
  });

  test('Owner can update and delete inventory items', () async {
    await _withDatabase((database) async {
      final repository = InventoryRepository(database, isOwner: () => true);
      final itemId = await repository.create(_draft('AB-123'));
      await repository.update(
        itemId,
        _draft('AB-123', partName: 'Updated Brake Filter'),
      );

      expect((await repository.getById(itemId))?.partName, 'Updated Brake Filter');
      await repository.delete(itemId);
      expect(await repository.getById(itemId), isNull);
    });
  });

  test('Owner can complete a pending purchase-cost review', () async {
    await _withDatabase((database) async {
      final staffRepository = InventoryRepository(
        database,
        isOwner: () => false,
      );
      final itemId = await staffRepository.create(
        _draft('PENDING-1', purchasePrice: null),
      );
      final ownerRepository = InventoryRepository(
        database,
        isOwner: () => true,
      );
      await ownerRepository.update(
        itemId,
        _draft('PENDING-1', purchasePrice: 42),
      );

      final item = (await ownerRepository.getById(itemId))!;
      expect(item.purchasePricePending, isFalse);
      expect(item.purchasePrice, 42);
    });
  });
}

Future<void> _withDatabase(Future<void> Function(Database) run) async {
  final directory =
      await Directory.systemTemp.createTemp('khata-flow-inventory-');
  final databasePath = path.join(directory.path, 'inventory.sqlite');
  final database = await databaseFactoryFfi.openDatabase(
    databasePath,
    options: OpenDatabaseOptions(
      version: AppDatabase.schemaVersion,
      onCreate: AppDatabase.createSchemaV1,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    ),
  );
  try {
    await run(database);
  } finally {
    await database.close();
    await directory.delete(recursive: true);
  }
}

InventoryItemDraft _draft(
  String partNumber, {
  String partName = 'Brake Filter',
  double? purchasePrice = 60,
}) =>
    InventoryItemDraft(
      partNumber: partNumber,
      partName: partName,
      unit: 'NOS',
      mrp: 100,
      purchasePrice: purchasePrice,
      discountPercent: 0,
      sellingPrice: 100,
      currentStock: 5,
      lowStockThreshold: 1,
      asOfDate: '2026-12-18',
    );
