import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'part_number_normalizer.dart';

class InventoryItemDraft {
  const InventoryItemDraft({
    required this.partNumber,
    required this.partName,
    required this.unit,
    required this.mrp,
    required this.discountPercent,
    required this.sellingPrice,
    required this.currentStock,
    required this.lowStockThreshold,
    required this.asOfDate,
    this.purchasePrice,
    this.hsnGstSacCode,
    this.gstRatePercent = 18,
    this.brandId,
    this.tagsJson,
    this.lastSoldDate,
  });

  final String partNumber;
  final String partName;
  final String unit;
  final double mrp;
  final double? purchasePrice;
  final double discountPercent;
  final double sellingPrice;
  final double currentStock;
  final double lowStockThreshold;
  final String asOfDate;
  final String? hsnGstSacCode;
  final double gstRatePercent;
  final String? brandId;
  final String? tagsJson;
  final String? lastSoldDate;
}

class InventoryItem {
  const InventoryItem({
    required this.id,
    required this.partNumberNormalized,
    required this.partNumberDisplay,
    required this.partName,
    required this.unit,
    required this.mrp,
    required this.purchasePrice,
    required this.purchasePricePending,
    required this.discountPercent,
    required this.sellingPrice,
    required this.currentStock,
    required this.lowStockThreshold,
    required this.asOfDate,
    required this.hsnGstSacCode,
  });

  final String id;
  final String partNumberNormalized;
  final String partNumberDisplay;
  final String partName;
  final String unit;
  final double mrp;
  final double? purchasePrice;
  final bool purchasePricePending;
  final double discountPercent;
  final double sellingPrice;
  final double currentStock;
  final double lowStockThreshold;
  final String asOfDate;
  final String? hsnGstSacCode;
}

class DuplicatePartNumberException implements Exception {
  const DuplicatePartNumberException({
    required this.enteredPartNumber,
    required this.normalizedPartNumber,
    required this.existingItemId,
    required this.existingDisplayPartNumber,
  });

  final String enteredPartNumber;
  final String normalizedPartNumber;
  final String existingItemId;
  final String existingDisplayPartNumber;

  @override
  String toString() =>
      'Part number "$enteredPartNumber" matches existing item '
      '"$existingDisplayPartNumber" ($existingItemId).';
}

class OwnerAuthorizationRequiredException implements Exception {
  const OwnerAuthorizationRequiredException(
    this.message, {
    this.existingItemId,
  });

  final String message;
  final String? existingItemId;

  @override
  String toString() => message;
}

class InventoryRepository {
  static const double _pendingCostSentinel = 0;

  InventoryRepository(
    this.database, {
    required bool Function() isOwner,
    Uuid uuid = const Uuid(),
  })  : _isOwner = isOwner,
        _uuid = uuid;

  final Database database;
  final bool Function() _isOwner;
  final Uuid _uuid;

  bool get _ownerAccess => _isOwner();

  Future<List<InventoryItem>> list({
    String searchTerm = '',
    bool pendingCostReviewOnly = false,
  }) async {
    final includeCost = _ownerAccess;
    if (pendingCostReviewOnly && !includeCost) {
      throw const OwnerAuthorizationRequiredException(
        'Only the Owner can view pending cost reviews.',
      );
    }

    final columns = [
      'id',
      'part_number_normalized',
      'part_number_display',
      'part_name',
      'unit',
      'mrp',
      if (includeCost) 'purchase_price',
      'discount_percent',
      'selling_price',
      'current_stock',
      'low_stock_threshold',
      'as_of_date',
      'hsn_gst_sac_code',
    ];
    final where = <String>[];
    final whereArgs = <Object?>[];
    final trimmedSearch = searchTerm.trim();
    if (trimmedSearch.isNotEmpty) {
      String? normalizedSearch;
      try {
        normalizedSearch = normalizePartNumber(trimmedSearch);
      } on FormatException {
        normalizedSearch = null;
      }

      if (normalizedSearch != null) {
        where.add(
          '(part_number_normalized LIKE ? OR part_name_normalized LIKE ?)',
        );
        whereArgs
          ..add('%$normalizedSearch%')
          ..add('%${trimmedSearch.toLowerCase()}%');
      } else {
        where.add('part_name_normalized LIKE ?');
        whereArgs.add('%${trimmedSearch.toLowerCase()}%');
      }
    }
    if (pendingCostReviewOnly) {
      where.add('purchase_price = ?');
      whereArgs.add(_pendingCostSentinel);
    }

    final rows = await database.query(
      'inventory_items',
      columns: columns,
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: whereArgs.isEmpty ? null : whereArgs,
      orderBy: 'part_number_normalized COLLATE NOCASE',
    );
    if (pendingCostReviewOnly && !_ownerAccess) {
      throw const OwnerAuthorizationRequiredException(
        'Only the Owner can view pending cost reviews.',
      );
    }
    return rows
        .map(
          (row) => _itemFromRow(
            row,
            includeCost: includeCost && _ownerAccess,
          ),
        )
        .toList();
  }

  Future<InventoryItem?> getById(String id) async {
    final includeCost = _ownerAccess;
    final rows = await database.query(
      'inventory_items',
      columns: [
        'id',
        'part_number_normalized',
        'part_number_display',
        'part_name',
        'unit',
        'mrp',
        if (includeCost) 'purchase_price',
        'discount_percent',
        'selling_price',
        'current_stock',
        'low_stock_threshold',
        'as_of_date',
        'hsn_gst_sac_code',
      ],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    final canIncludeCost = includeCost && _ownerAccess;
    return rows.isEmpty
        ? null
        : _itemFromRow(rows.single, includeCost: canIncludeCost);
  }

  Future<String> create(InventoryItemDraft item) async {
    final normalizedPartNumber = normalizePartNumber(item.partNumber);
    final displayPartNumber = item.partNumber.trim();
    final itemName = item.partName.trim();
    if (itemName.isEmpty) {
      throw const FormatException('Part name is required.');
    }
    _validatePurchasePrice(item.purchasePrice);
    if (!_ownerAccess && item.purchasePrice != null) {
      throw const OwnerAuthorizationRequiredException(
        'Owner PIN is required to create an item with a purchase price.',
      );
    }

    final itemId = _uuid.v4();
    final updatedAt = DateTime.now().toUtc().toIso8601String();

    return database.transaction((transaction) async {
      if (item.purchasePrice != null && !_ownerAccess) {
        throw const OwnerAuthorizationRequiredException(
          'Owner PIN is required to create an item with a purchase price.',
        );
      }
      final existing = await _findByNormalizedPartNumber(
        transaction,
        normalizedPartNumber,
      );
      if (existing != null) {
        throw _duplicateException(
          item.partNumber,
          normalizedPartNumber,
          existing,
        );
      }

      try {
        await transaction.insert('inventory_items', {
          'id': itemId,
          'part_number_normalized': normalizedPartNumber,
          'part_number_display': displayPartNumber,
          'part_name': itemName,
          'part_name_normalized': itemName.toLowerCase(),
          'unit': item.unit.trim(),
          'mrp': item.mrp,
          'purchase_price': item.purchasePrice ?? _pendingCostSentinel,
          'discount_percent': item.discountPercent,
          'selling_price': item.sellingPrice,
          'current_stock': item.currentStock,
          'low_stock_threshold': item.lowStockThreshold,
          'hsn_gst_sac_code': item.hsnGstSacCode,
          'gst_rate_percent': item.gstRatePercent,
          'brand_id': item.brandId,
          'tags_json': item.tagsJson,
          'as_of_date': item.asOfDate,
          'last_sold_date': item.lastSoldDate,
          'sync_status': 'PENDING',
          'updated_at': updatedAt,
        });
      } on DatabaseException {
        final conflictingItem = await _findByNormalizedPartNumber(
          transaction,
          normalizedPartNumber,
        );
        if (conflictingItem != null) {
          throw _duplicateException(
            item.partNumber,
            normalizedPartNumber,
            conflictingItem,
          );
        }
        rethrow;
      }

      return itemId;
    });
  }

  Future<void> update(String id, InventoryItemDraft item) async {
    _requireOwner('Only the Owner can edit inventory items.');
    final normalizedPartNumber = normalizePartNumber(item.partNumber);
    final itemName = item.partName.trim();
    if (itemName.isEmpty) {
      throw const FormatException('Part name is required.');
    }
    _validatePurchasePrice(item.purchasePrice);

    await database.transaction((transaction) async {
      _requireOwner('Only the Owner can edit inventory items.');
      final current = await transaction.query(
        'inventory_items',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (current.isEmpty) throw StateError('Inventory item was not found.');

      final existing = await _findByNormalizedPartNumber(
        transaction,
        normalizedPartNumber,
        excludingId: id,
      );
      if (existing != null) {
        throw _duplicateException(
          item.partNumber,
          normalizedPartNumber,
          existing,
        );
      }

      await transaction.update(
        'inventory_items',
        {
          'part_number_normalized': normalizedPartNumber,
          'part_number_display': item.partNumber.trim(),
          'part_name': itemName,
          'part_name_normalized': itemName.toLowerCase(),
          'unit': item.unit.trim(),
          'mrp': item.mrp,
          'purchase_price': item.purchasePrice ?? _pendingCostSentinel,
          'discount_percent': item.discountPercent,
          'selling_price': item.sellingPrice,
          'current_stock': item.currentStock,
          'low_stock_threshold': item.lowStockThreshold,
          'hsn_gst_sac_code': item.hsnGstSacCode,
          'as_of_date': item.asOfDate,
          'sync_status': 'PENDING',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  Future<void> delete(String id) async {
    _requireOwner('Only the Owner can delete inventory items.');
    await database.delete(
      'inventory_items',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> restock(String id, double quantity) async {
    if (!quantity.isFinite || quantity <= 0) {
      throw const FormatException('Restock quantity must be greater than zero.');
    }
    final now = DateTime.now();
    final updated = await database.rawUpdate(
      '''
      UPDATE inventory_items
      SET current_stock = current_stock + ?,
          as_of_date = ?,
          sync_status = 'PENDING',
          updated_at = ?
      WHERE id = ?
      ''',
      [
        quantity,
        now.toIso8601String().substring(0, 10),
        now.toUtc().toIso8601String(),
        id,
      ],
    );
    if (updated == 0) throw StateError('Inventory item was not found.');
  }

  void _requireOwner(String message) {
    if (!_ownerAccess) {
      throw OwnerAuthorizationRequiredException(message);
    }
  }

  void _validatePurchasePrice(double? purchasePrice) {
    if (purchasePrice != null &&
        (!purchasePrice.isFinite || purchasePrice <= 0)) {
      throw const FormatException(
        'Enter a purchase price greater than zero, or leave it pending Owner review.',
      );
    }
  }

  Future<Map<String, Object?>?> _findByNormalizedPartNumber(
    DatabaseExecutor executor,
    String normalizedPartNumber, {
    String? excludingId,
  }) async {
    final rows = await executor.query(
      'inventory_items',
      columns: ['id', 'part_number_display'],
      where: excludingId == null
          ? 'part_number_normalized = ?'
          : 'part_number_normalized = ? AND id != ?',
      whereArgs: excludingId == null
          ? [normalizedPartNumber]
          : [normalizedPartNumber, excludingId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single;
  }

  DuplicatePartNumberException _duplicateException(
    String enteredPartNumber,
    String normalizedPartNumber,
    Map<String, Object?> existing,
  ) =>
      DuplicatePartNumberException(
        enteredPartNumber: enteredPartNumber,
        normalizedPartNumber: normalizedPartNumber,
        existingItemId: existing['id']! as String,
        existingDisplayPartNumber: existing['part_number_display']! as String,
      );

  InventoryItem _itemFromRow(
    Map<String, Object?> row, {
    required bool includeCost,
  }) {
    final purchasePrice =
        includeCost ? (row['purchase_price'] as num).toDouble() : null;
    return InventoryItem(
      id: row['id']! as String,
      partNumberNormalized: row['part_number_normalized']! as String,
      partNumberDisplay: row['part_number_display']! as String,
      partName: row['part_name']! as String,
      unit: row['unit']! as String,
      mrp: (row['mrp'] as num).toDouble(),
      purchasePrice:
          purchasePrice == _pendingCostSentinel ? null : purchasePrice,
      purchasePricePending:
          includeCost && purchasePrice == _pendingCostSentinel,
      discountPercent: (row['discount_percent'] as num).toDouble(),
      sellingPrice: (row['selling_price'] as num).toDouble(),
      currentStock: (row['current_stock'] as num).toDouble(),
      lowStockThreshold: (row['low_stock_threshold'] as num).toDouble(),
      asOfDate: row['as_of_date']! as String,
      hsnGstSacCode: row['hsn_gst_sac_code'] as String?,
    );
  }
}
