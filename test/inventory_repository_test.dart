import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:khata_flow/data/app_database.dart';
import 'package:khata_flow/data/inventory_repository.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test(
      'rejects normalized duplicate and preserves original display part number',
      () async {
    await _withDatabase((database) async {
      final repository = InventoryRepository(database, isOwner: () => true);
      final itemId = await repository.create(_draft(' ab-123 /c '));

      await expectLater(
        repository.create(_draft('AB123-C')),
        throwsA(
          isA<DuplicatePartNumberException>()
              .having(
                  (error) => error.existingItemId, 'existing item ID', itemId)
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

  test('Owner low-stock filter includes items at or below threshold', () async {
    await _withDatabase((database) async {
      final repository = InventoryRepository(database, isOwner: () => true);
      await repository.create(
        _draft('LOW-1', currentStock: 2, lowStockThreshold: 5),
      );
      await repository.create(
        _draft('LOW-2', currentStock: 5, lowStockThreshold: 5),
      );
      await repository.create(
        _draft('OK-1', currentStock: 5.1, lowStockThreshold: 5),
      );

      final items = await repository.list(lowStockOnly: true);
      expect(
        items.map((item) => item.partNumberDisplay).toSet(),
        {'LOW-1', 'LOW-2'},
      );
    });
  });

  test('Staff cannot view low-stock queue and review filters are exclusive',
      () async {
    await _withDatabase((database) async {
      final staffRepository = InventoryRepository(
        database,
        isOwner: () => false,
      );
      await expectLater(
        staffRepository.list(lowStockOnly: true),
        throwsA(isA<OwnerAuthorizationRequiredException>()),
      );

      final ownerRepository = InventoryRepository(
        database,
        isOwner: () => true,
      );
      await expectLater(
        ownerRepository.list(
          pendingCostReviewOnly: true,
          lowStockOnly: true,
        ),
        throwsA(isA<ArgumentError>()),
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
      await expectLater(
        staffRepository.completePendingCostReview(
          itemId,
          purchasePrice: 42,
        ),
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

      expect(
          (await repository.getById(itemId))?.partName, 'Updated Brake Filter');
      await repository.delete(itemId);
      expect(await repository.getById(itemId), isNull);
    });
  });

  test('Owner completes pending cost and recalculates selling price', () async {
    await _withDatabase((database) async {
      final staffRepository = InventoryRepository(
        database,
        isOwner: () => false,
      );
      final itemId = await staffRepository.create(
        _draft(
          'PENDING-1',
          purchasePrice: null,
          discountPercent: 20,
          sellingPrice: 77,
        ),
      );
      final ownerRepository = InventoryRepository(
        database,
        isOwner: () => true,
      );
      await ownerRepository.completePendingCostReview(
        itemId,
        purchasePrice: 42,
      );

      final item = (await ownerRepository.getById(itemId))!;
      expect(item.purchasePricePending, isFalse);
      expect(item.purchasePrice, 42);
      expect(item.sellingPrice, 80);
      expect(await ownerRepository.list(pendingCostReviewOnly: true), isEmpty);
      expect(
        (await database.query(
          'inventory_items',
          columns: ['purchase_price', 'selling_price'],
          where: 'id = ?',
          whereArgs: [itemId],
        ))
            .single,
        {'purchase_price': 42, 'selling_price': 80},
      );
    });
  });

  test('Owner records zero or negative margin reason and preserves prior tags',
      () async {
    await _withDatabase((database) async {
      const List<String?> legacyValues = [
        null,
        'legacy tags',
        '',
        '["old","tags"]',
        '{"category":"filter"}',
      ];
      final staffRepository = InventoryRepository(
        database,
        isOwner: () => false,
      );
      final ownerRepository = InventoryRepository(
        database,
        isOwner: () => true,
      );

      for (var index = 0; index < legacyValues.length; index++) {
        final legacyTags = legacyValues[index];
        final purchasePrice = index.isEven ? 110.0 : 100.0;
        final expectedMargin = 100 - purchasePrice;
        final itemId = await staffRepository.create(
          _draft(
            'PENDING-$index',
            purchasePrice: null,
            tagsJson: legacyTags,
          ),
        );

        await expectLater(
          ownerRepository.completePendingCostReview(
            itemId,
            purchasePrice: purchasePrice,
          ),
          throwsA(isA<FormatException>()),
        );
        await expectLater(
          ownerRepository.completePendingCostReview(
            itemId,
            purchasePrice: 0,
            reviewReason: 'Must not reuse the pending sentinel.',
          ),
          throwsA(isA<FormatException>()),
        );
        expect((await ownerRepository.getById(itemId))?.purchasePricePending,
            isTrue);

        const reason = 'Approved for a time-limited promotion.';
        await ownerRepository.completePendingCostReview(
          itemId,
          purchasePrice: purchasePrice,
          reviewReason: reason,
        );

        final item = (await ownerRepository.getById(itemId))!;
        expect(item.purchasePrice, purchasePrice);
        expect(item.sellingPrice, 100);
        expect(item.costReviewReason, reason);

        final tagsJson = (await database.query(
          'inventory_items',
          columns: ['tags_json'],
          where: 'id = ?',
          whereArgs: [itemId],
        ))
            .single['tags_json'] as String;
        final metadata = (jsonDecode(tagsJson)
                as Map<String, dynamic>)['_khataflow_cost_review']
            as Map<String, dynamic>;
        expect(metadata['previousTagsJson'], legacyTags);
        final review = (metadata['history'] as List).single as Map;
        expect(review['reason'], reason);
        expect(review['purchasePrice'], purchasePrice);
        expect(review['sellingPrice'], 100);
        expect(review['margin'], expectedMargin);
      }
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
  double mrp = 100,
  double discountPercent = 0,
  double sellingPrice = 100,
  double currentStock = 5,
  double lowStockThreshold = 1,
  String? tagsJson,
}) =>
    InventoryItemDraft(
      partNumber: partNumber,
      partName: partName,
      unit: 'NOS',
      mrp: mrp,
      purchasePrice: purchasePrice,
      discountPercent: discountPercent,
      sellingPrice: sellingPrice,
      currentStock: currentStock,
      lowStockThreshold: lowStockThreshold,
      asOfDate: '2026-12-18',
      tagsJson: tagsJson,
    );
