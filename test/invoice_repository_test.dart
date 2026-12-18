import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:khata_flow/data/app_database.dart';
import 'package:khata_flow/data/customer_repository.dart';
import 'package:khata_flow/data/inventory_repository.dart';
import 'package:khata_flow/data/invoice_repository.dart';
import 'package:khata_flow/data/shop_profile_repository.dart';
import 'package:khata_flow/security/pin_service.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late String _ownerPinHash;
late String _staffPinHash;

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    final pinService = PinService();
    _ownerPinHash = await pinService.hashPin('1234');
    _staffPinHash = await pinService.hashPin('4321');
  });

  test('finalizes a paid invoice and reconciles tax, stock, and balance',
      () async {
    await _withDatabase((database) async {
      final profile = _profile(creditLimit: 1000);
      await ShopProfileRepository(database).save(profile);
      final inventory = InventoryRepository(database, isOwner: () => true);
      final itemId = await inventory.create(_itemDraft(stock: 10));
      final invoices = _invoiceRepository(database, isOwner: true);

      final id = await invoices.createDraft();
      await invoices.saveDraft(
        id,
        _draftData(
          customerName: 'Ada Buyer',
          customerPhone: '5550100',
          mode: InvoiceRepository.offlineMode,
          amountPaid: 100,
          dueDate: '2026-12-31',
          lines: [_line(itemId: itemId)],
        ),
      );
      final invoiceNumber = await invoices.finalizeDraft(
        id,
        profile: profile,
      );

      expect(invoiceNumber, matches(RegExp(r'^KF-\d{4}-\d{6}$')));
      final record = (await invoices.loadInvoice(id))!;
      expect(record.status, 'FINALIZED');
      expect(record.subtotalMrp, 240);
      expect(record.totalDiscountSaved, 24);
      expect(record.totalGst, 38.88);
      expect(record.grandTotal, 254.88);
      expect(record.balanceDue, 154.88);
      expect(record.lines.single.cgstAmount, 19.44);
      expect(record.lines.single.sgstAmount, 19.44);
      expect((await inventory.getById(itemId))!.currentStock, 8);

      final customers = await database.query('customers');
      expect(customers, hasLength(1));
      expect(customers.single['total_unpaid_balance'], 154.88);

      final secondId = await invoices.createDraft();
      await invoices.saveDraft(
        secondId,
        _draftData(
          customerName: 'Another Buyer',
          customerPhone: '5550101',
          mode: InvoiceRepository.onlineMode,
          amountPaid: 50,
          dueDate: '2026-12-31',
          lines: [_line(itemId: itemId, quantity: 1)],
        ),
      );
      final secondNumber = await invoices.finalizeDraft(
        secondId,
        profile: profile,
      );
      expect(secondNumber, isNot(invoiceNumber));

      final now = DateTime.now();
      final monthly = await invoices.salesForRange(
        start: DateTime(now.year, now.month),
        endExclusive: DateTime(now.year, now.month + 1),
      );
      final yearly = await invoices.salesForRange(
        start: DateTime(now.year),
        endExclusive: DateTime(now.year + 1),
      );
      expect(monthly.entries, hasLength(2));
      expect(yearly.entries, hasLength(2));
    });
  });

  test('credit limit requires confirmation and rolls back failed finalization',
      () async {
    await _withDatabase((database) async {
      final profile = _profile();
      final inventory = InventoryRepository(database, isOwner: () => true);
      final itemId = await inventory.create(_itemDraft());
      final invoices = _invoiceRepository(database, isOwner: true);
      final id = await invoices.createDraft();
      await invoices.saveDraft(
        id,
        _draftData(
          customerName: 'Credit Buyer',
          customerPhone: '5550200',
          mode: InvoiceRepository.unpaidMode,
          amountPaid: 0,
          dueDate: '2026-12-31',
          lines: [_line(itemId: itemId, quantity: 1)],
        ),
      );

      await expectLater(
        invoices.finalizeDraft(id, profile: profile),
        throwsA(isA<CreditLimitExceededException>()),
      );
      expect(await database.query('customers'), isEmpty);
      expect((await inventory.getById(itemId))!.currentStock, 5);

      await invoices.finalizeDraft(
        id,
        profile: profile,
        confirmCreditLimitExceeded: true,
      );
      expect((await database.query('customers')).single['total_unpaid_balance'],
          127.44);
      expect((await inventory.getById(itemId))!.currentStock, 4);
    });
  });

  test('returned and exchanged lines reconcile stock and invoice totals',
      () async {
    await _withDatabase((database) async {
      final profile = _profile(creditLimit: 1000);
      final inventory = InventoryRepository(database, isOwner: () => true);
      final itemId = await inventory.create(_itemDraft(stock: 10));
      final invoices = _invoiceRepository(database, isOwner: true);
      final id = await invoices.createDraft();
      await invoices.saveDraft(
        id,
        _draftData(
          customerName: 'Exchange Buyer',
          customerPhone: '5550250',
          mode: InvoiceRepository.unpaidMode,
          amountPaid: 0,
          dueDate: '2026-12-31',
          lines: [
            _line(itemId: itemId, quantity: 3),
            _line(itemId: itemId, quantity: 1)
                .copyWith(status: InvoiceLineStatus.returned),
            _line(itemId: itemId, quantity: 1)
                .copyWith(status: InvoiceLineStatus.exchanged),
          ],
        ),
      );
      await invoices.finalizeDraft(id, profile: profile);

      final record = (await invoices.loadInvoice(id))!;
      expect(record.grandTotal, 127.44);
      expect(record.totalGst, 19.44);
      expect((await inventory.getById(itemId))!.currentStock, 9);
    });
  });

  test('Owner edit reverses and reapplies stock and balances atomically',
      () async {
    await _withDatabase((database) async {
      final profile = _profile(creditLimit: 5000);
      await ShopProfileRepository(database).save(profile);
      final inventory = InventoryRepository(database, isOwner: () => true);
      final itemId = await inventory.create(_itemDraft(stock: 10));
      final ownerInvoices = _invoiceRepository(database, isOwner: true);
      final id = await ownerInvoices.createDraft();
      await ownerInvoices.saveDraft(
        id,
        _draftData(
          customerName: 'Edit Buyer',
          customerPhone: '5550300',
          mode: InvoiceRepository.offlineMode,
          amountPaid: 100,
          dueDate: '2026-12-31',
          lines: [_line(itemId: itemId)],
        ),
      );
      await ownerInvoices.finalizeDraft(id, profile: profile);

      const legacyAudit = 'legacy audit text that is not JSON';
      await database.update(
        'invoices',
        {'edit_audit_log_json': legacyAudit},
        where: 'id = ?',
        whereArgs: [id],
      );
      await ownerInvoices.editFinalizedInvoice(
        id,
        _draftData(
          customerId: (await ownerInvoices.loadInvoice(id))!.customerId,
          customerName: 'Edit Buyer',
          customerPhone: '5550300',
          mode: InvoiceRepository.offlineMode,
          amountPaid: 100,
          dueDate: '2026-12-31',
          lines: [
            _line(itemId: itemId, quantity: 3, discountPercent: 20),
          ],
        ),
        ownerPin: '1234',
        reason: 'Corrected quantity and discount',
        profile: profile,
      );

      final record = (await ownerInvoices.loadInvoice(id))!;
      expect(record.latestEditReason, 'Corrected quantity and discount');
      expect(record.grandTotal, 339.84);
      expect(record.balanceDue, 239.84);
      expect((await inventory.getById(itemId))!.currentStock, 7);
      expect(
        (await database.query('customers')).single['total_unpaid_balance'],
        239.84,
      );

      final audit = jsonDecode(
        (await database.query(
          'invoices',
          columns: ['edit_audit_log_json'],
          where: 'id = ?',
          whereArgs: [id],
        ))
            .single['edit_audit_log_json']! as String,
      ) as Map<String, dynamic>;
      final envelope = audit['_khataflow_invoice_edits'] as Map;
      expect(envelope['previousAuditJson'], legacyAudit);

      final staffInvoices = _invoiceRepository(database, isOwner: false);
      expect(
        (await staffInvoices.loadInvoice(id))!.latestEditReason,
        isNull,
      );
      await expectLater(
        staffInvoices.editFinalizedInvoice(
          id,
          _draftData(
            customerName: 'Edit Buyer',
            customerPhone: '5550300',
            mode: InvoiceRepository.offlineMode,
            amountPaid: 100,
            dueDate: '2026-12-31',
            lines: [_line(itemId: itemId)],
          ),
          ownerPin: '1234',
          reason: 'Staff must not edit',
          profile: profile,
        ),
        throwsA(isA<OwnerAuthorizationRequiredException>()),
      );

      final customer = await CustomerRepository(database)
          .findByPhoneOrVehicle(phone: '5550300');
      expect(customer!.totalUnpaidBalance, 239.84);
    });
  });
}

Future<void> _withDatabase(Future<void> Function(Database) run) async {
  final directory =
      await Directory.systemTemp.createTemp('khata-flow-invoice-');
  final databasePath = path.join(directory.path, 'invoice.sqlite');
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
    try {
      await database.close();
    } finally {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    }
  }
}

ShopProfile _profile({double creditLimit = 0}) => ShopProfile(
      shopName: 'KhataFlow Test Shop',
      ownerNames: 'Test Owner',
      phonePrimary: '5550000',
      gmail: 'shop@example.test',
      ownerPinHash: _ownerPinHash,
      staffPinHash: _staffPinHash,
      defaultCreditLimit: creditLimit,
    );

InvoiceRepository _invoiceRepository(
  Database database, {
  required bool isOwner,
}) =>
    InvoiceRepository(
      database,
      isOwner: () => isOwner,
      pinService: PinService(),
    );

InventoryItemDraft _itemDraft({double stock = 5}) => InventoryItemDraft(
      partNumber: 'BRK-100',
      partName: 'Brake Pad',
      unit: 'SET',
      mrp: 120,
      purchasePrice: 60,
      discountPercent: 10,
      sellingPrice: 108,
      currentStock: stock,
      lowStockThreshold: 1,
      hsnGstSacCode: '8708',
      gstRatePercent: 18,
      asOfDate: '2026-12-18',
    );

InvoiceLineDraft _line({
  required String itemId,
  double quantity = 2,
  double discountPercent = 10,
}) =>
    InvoiceLineDraft(
      itemId: itemId,
      partNumber: 'BRK-100',
      partName: 'Brake Pad',
      hsnCode: '8708',
      unit: 'SET',
      quantity: quantity,
      mrp: 120,
      discountPercent: discountPercent,
      gstRatePercent: 18,
    );

InvoiceDraftData _draftData({
  String? customerId,
  required String customerName,
  required String customerPhone,
  required String mode,
  required double amountPaid,
  required String dueDate,
  required List<InvoiceLineDraft> lines,
}) =>
    InvoiceDraftData(
      customerId: customerId,
      customerName: customerName,
      customerPhone: customerPhone,
      vehicleNumber: 'TEST-123',
      shopSnapshotJson: '{}',
      paymentMode: mode,
      amountPaid: amountPaid,
      commitmentDueDate: dueDate,
      lines: lines,
    );
