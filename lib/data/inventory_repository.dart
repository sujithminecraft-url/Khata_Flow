import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'part_number_normalizer.dart';

class InventoryItemDraft {
  const InventoryItemDraft({
    required this.partNumber,
    required this.partName,
    required this.unit,
    required this.mrp,
    required this.purchasePrice,
    required this.discountPercent,
    required this.sellingPrice,
    required this.currentStock,
    required this.lowStockThreshold,
    required this.asOfDate,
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
  final double purchasePrice;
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

class InventoryRepository {
  InventoryRepository(this.database, {Uuid uuid = const Uuid()}) : _uuid = uuid;

  final Database database;
  final Uuid _uuid;

  Future<String> create(InventoryItemDraft item) async {
    final normalizedPartNumber = normalizePartNumber(item.partNumber);
    final displayPartNumber = item.partNumber.trim();
    final itemName = item.partName.trim();
    if (itemName.isEmpty) {
      throw const FormatException('Part name is required.');
    }

    final itemId = _uuid.v4();
    final updatedAt = DateTime.now().toUtc().toIso8601String();

    return database.transaction((transaction) async {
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
          'unit': item.unit,
          'mrp': item.mrp,
          'purchase_price': item.purchasePrice,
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

  Future<Map<String, Object?>?> _findByNormalizedPartNumber(
    DatabaseExecutor executor,
    String normalizedPartNumber,
  ) async {
    final rows = await executor.query(
      'inventory_items',
      columns: ['id', 'part_number_display'],
      where: 'part_number_normalized = ?',
      whereArgs: [normalizedPartNumber],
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
}
