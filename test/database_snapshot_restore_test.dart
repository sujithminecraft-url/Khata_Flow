import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:khata_flow/data/app_database.dart';
import 'package:khata_flow/data/inventory_repository.dart';
import 'package:khata_flow/data/invoice_repository.dart';
import 'package:khata_flow/data/shop_profile_repository.dart';
import 'package:khata_flow/security/pin_service.dart';
import 'package:khata_flow/services/database_snapshot_service.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('snapshot restore preserves payments, stock, and finalized locks',
      () async {
    final temporaryDirectory =
        await Directory.systemTemp.createTemp('khata-flow-snapshot-');
    final databasePath =
        path.join(temporaryDirectory.path, 'data', 'khata_flow.sqlite');
    final documentsDirectory =
        Directory(path.join(temporaryDirectory.path, 'documents'));
    final openDatabases = <Database>[];

    Future<Database> openVersionedDatabase(String filePath) async {
      final database = await databaseFactoryFfi.openDatabase(
        filePath,
        options: OpenDatabaseOptions(
          version: AppDatabase.schemaVersion,
          singleInstance: false,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
          onCreate: AppDatabase.createSchemaV1,
        ),
      );
      openDatabases.add(database);
      return database;
    }

    Future<void> closeDatabase(Database database) async {
      await database.close();
      openDatabases.remove(database);
    }

    var timestamp = 20261218170000;
    final service = DatabaseSnapshotService(
      databasePath: databasePath,
      databaseFactory: databaseFactoryFfi,
      directoryProvider: () async => documentsDirectory,
      timestampProvider: () => timestamp++,
    );

    try {
      await Directory(path.dirname(databasePath)).create(recursive: true);
      var database = await openVersionedDatabase(databasePath);
      const profile = ShopProfile(
        shopName: 'KhataFlow Test Shop',
        ownerNames: 'Test Owner',
        phonePrimary: '5550100',
        gmail: 'shop@example.test',
        ownerPinHash: 'test-owner-hash',
        staffPinHash: 'test-staff-hash',
        defaultCreditLimit: 1000,
      );
      await ShopProfileRepository(database).save(profile);

      final inventory = InventoryRepository(
        database,
        isOwner: () => true,
      );
      final itemId = await inventory.create(
        const InventoryItemDraft(
          partNumber: 'BRK-100',
          partName: 'Brake Pad',
          unit: 'SET',
          mrp: 120,
          purchasePrice: 60,
          discountPercent: 10,
          sellingPrice: 108,
          currentStock: 10,
          lowStockThreshold: 1,
          asOfDate: '2026-12-18',
          hsnGstSacCode: '8708',
          gstRatePercent: 18,
        ),
      );

      final invoiceDraft = InvoiceDraftData(
        customerName: 'Ada Buyer',
        customerPhone: '5550101',
        vehicleNumber: 'TEST-123',
        shopSnapshotJson: '{}',
        paymentMode: InvoiceRepository.offlineMode,
        amountPaid: 100,
        commitmentDueDate: '2026-12-31',
        lines: [
          InvoiceLineDraft(
            itemId: itemId,
            partNumber: 'BRK-100',
            partName: 'Brake Pad',
            hsnCode: '8708',
            unit: 'SET',
            quantity: 2,
            mrp: 120,
            discountPercent: 10,
            gstRatePercent: 18,
          ),
        ],
      );
      final invoices = InvoiceRepository(
        database,
        isOwner: () => true,
        pinService: PinService(),
      );
      final invoiceId = await invoices.createDraft();
      await invoices.saveDraft(invoiceId, invoiceDraft);
      await invoices.finalizeDraft(invoiceId, profile: profile);

      final originalInvoice = (await invoices.loadInvoice(invoiceId))!;
      expect(originalInvoice.status, 'FINALIZED');
      expect(originalInvoice.amountPaid, 100);
      expect(originalInvoice.balanceDue, closeTo(154.88, 0.001));
      expect((await inventory.getById(itemId))!.currentStock, 8);

      final journalMode = await database.rawQuery('PRAGMA journal_mode = WAL');
      expect(journalMode.single.values.single.toString().toLowerCase(), 'wal');
      await database.update(
        'shop_profile',
        {'updated_at': '2026-12-18T17:00:00.000Z'},
        where: 'id = ?',
        whereArgs: ['SHOP_MAIN'],
      );
      await closeDatabase(database);
      final snapshot = await service.createSnapshot();
      expect(
        snapshot.path,
        contains(path.join('KhataFlow', 'backups')),
      );
      expect(
        await Directory(
                path.join(documentsDirectory.path, 'KhataFlow', 'exports'))
            .exists(),
        isFalse,
      );

      database = await openVersionedDatabase(databasePath);
      await database.update(
        'invoices',
        {'amount_paid': 0, 'balance_due': originalInvoice.grandTotal},
        where: 'id = ?',
        whereArgs: [invoiceId],
      );
      await database.update(
        'inventory_items',
        {'current_stock': 10},
        where: 'id = ?',
        whereArgs: [itemId],
      );
      final deleteJournalMode =
          await database.rawQuery('PRAGMA journal_mode = DELETE');
      expect(
        deleteJournalMode.single.values.single.toString().toLowerCase(),
        'delete',
      );
      await closeDatabase(database);

      const staleWal = [7, 8, 9];
      final liveWal = File('$databasePath-wal');
      await liveWal.writeAsBytes(staleWal);
      expect(liveWal.existsSync(), isTrue);
      final activeBytesBeforeRejects = await File(databasePath).readAsBytes();

      final emptyCandidate = File(
        path.join(temporaryDirectory.path, 'empty.sqlite'),
      );
      await emptyCandidate.writeAsBytes([]);
      final truncatedCandidate = File(
        path.join(temporaryDirectory.path, 'truncated.sqlite'),
      );
      await truncatedCandidate.writeAsBytes(
        [83, 81, 76, 105, 116, 101, 32, 102, 111, 114, 109, 97, 116, 32, 51, 0],
      );
      final badHeaderCandidate = File(
        path.join(temporaryDirectory.path, 'bad-header.sqlite'),
      );
      await badHeaderCandidate.writeAsBytes(List<int>.filled(512, 0));
      final badIntegrityCandidate = File(
        path.join(temporaryDirectory.path, 'bad-integrity.sqlite'),
      );
      await snapshot.copy(badIntegrityCandidate.path);
      final corruptedBytes = await badIntegrityCandidate.readAsBytes();
      corruptedBytes[100] = 0;
      await badIntegrityCandidate.writeAsBytes(corruptedBytes, flush: true);

      final wrongVersionCandidate = File(
        path.join(temporaryDirectory.path, 'wrong-version.sqlite'),
      );
      await snapshot.copy(wrongVersionCandidate.path);
      final wrongVersionDatabase = await databaseFactoryFfi.openDatabase(
        wrongVersionCandidate.path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await wrongVersionDatabase.execute('PRAGMA user_version = 2');
      } finally {
        await wrongVersionDatabase.close();
      }

      final rejectedCandidates = <File>[
        File(path.join(temporaryDirectory.path, 'missing.sqlite')),
        emptyCandidate,
        truncatedCandidate,
        badHeaderCandidate,
        wrongVersionCandidate,
        badIntegrityCandidate,
      ];
      for (final candidate in rejectedCandidates) {
        await expectLater(
          service.restoreSnapshot(candidate),
          throwsA(isA<DatabaseSnapshotException>()),
          reason: 'Rejected candidate: ${candidate.path}',
        );
        expect(
            await File(databasePath).readAsBytes(), activeBytesBeforeRejects);
        expect(liveWal.existsSync(), isTrue);
        expect(liveWal.readAsBytesSync(), staleWal);
      }

      final restoreResult = await service.restoreSnapshot(snapshot);
      expect(restoreResult.databaseFile.path, databasePath);
      final rollback = restoreResult.rollbackDirectory!;
      final rollbackMain = File(path.join(rollback.path, 'khata_flow.sqlite'));
      expect(rollbackMain.existsSync(), isTrue);
      expect(rollbackMain.lengthSync(), greaterThan(0));
      final rollbackWal = File('${rollbackMain.path}-wal');
      expect(rollbackWal.existsSync(), isTrue);
      expect(rollbackWal.readAsBytesSync(), staleWal);
      expect(liveWal.existsSync(), isFalse);

      const staleShm = [1, 2, 3];
      const staleJournal = [4, 5, 6];
      final liveShm = File('$databasePath-shm');
      final liveJournal = File('$databasePath-journal');
      await liveShm.writeAsBytes(staleShm);
      await liveJournal.writeAsBytes(staleJournal);
      final secondRestore = await service.restoreSnapshot(snapshot);
      final secondRollback = secondRestore.rollbackDirectory!;
      final rollbackShm = File(
        path.join(secondRollback.path, 'khata_flow.sqlite-shm'),
      );
      final rollbackJournal = File(
        path.join(secondRollback.path, 'khata_flow.sqlite-journal'),
      );
      if (rollbackShm.existsSync()) {
        expect(rollbackShm.readAsBytesSync(), staleShm);
      }
      if (rollbackJournal.existsSync()) {
        expect(rollbackJournal.readAsBytesSync(), staleJournal);
      }
      expect(liveShm.existsSync(), isFalse);
      expect(liveJournal.existsSync(), isFalse);

      database = await openVersionedDatabase(databasePath);
      final restoredInvoices = InvoiceRepository(
        database,
        isOwner: () => true,
        pinService: PinService(),
      );
      final restoredInventory = InventoryRepository(
        database,
        isOwner: () => true,
      );
      final restoredInvoice = (await restoredInvoices.loadInvoice(invoiceId))!;
      expect(restoredInvoice.status, 'FINALIZED');
      expect(restoredInvoice.amountPaid, 100);
      expect(restoredInvoice.balanceDue, closeTo(154.88, 0.001));
      expect((await restoredInventory.getById(itemId))!.currentStock, 8);
      expect(
        (await database.rawQuery('PRAGMA user_version')).single.values.single,
        AppDatabase.schemaVersion,
      );
      expect(
        (await database.rawQuery('PRAGMA integrity_check'))
            .single
            .values
            .single,
        'ok',
      );
      expect(
        (await database.rawQuery('PRAGMA journal_mode'))
            .single
            .values
            .single
            .toString()
            .toLowerCase(),
        'delete',
      );

      final staffInvoices = InvoiceRepository(
        database,
        isOwner: () => false,
        pinService: PinService(),
      );
      await expectLater(
        staffInvoices.editFinalizedInvoice(
          invoiceId,
          invoiceDraft,
          ownerPin: '1111',
          reason: 'Staff edit attempt',
          profile: profile,
        ),
        throwsA(isA<OwnerAuthorizationRequiredException>()),
      );

      final unchangedInvoice = (await restoredInvoices.loadInvoice(invoiceId))!;
      expect(unchangedInvoice.status, 'FINALIZED');
      expect(unchangedInvoice.amountPaid, 100);
      expect(unchangedInvoice.balanceDue, closeTo(154.88, 0.001));
      expect((await restoredInventory.getById(itemId))!.currentStock, 8);
    } finally {
      try {
        for (final database in openDatabases.toList().reversed) {
          await database.close();
        }
      } finally {
        if (await temporaryDirectory.exists()) {
          await temporaryDirectory.delete(recursive: true);
        }
      }
    }
  });
}
