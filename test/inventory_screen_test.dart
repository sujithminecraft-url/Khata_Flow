import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khata_flow/data/app_database.dart';
import 'package:khata_flow/data/inventory_repository.dart';
import 'package:khata_flow/data/shop_profile_repository.dart';
import 'package:khata_flow/screens/inventory/inventory_screen.dart';
import 'package:khata_flow/security/pin_service.dart';
import 'package:khata_flow/state/session_controller.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  const settleTimeout = Duration(seconds: 5);

  testWidgets(
      'Staff sees neither purchase price nor margin and can add pending items',
      (tester) async {
    final fixture = await _InventoryFixture.create();
    SessionController? session;
    addTearDown(() async {
      session?.dispose();
      await tester.runAsync(fixture.dispose);
    });

    await _withCleanWidgetTree(tester, () async {
      final ownerRepository = InventoryRepository(
        fixture.database,
        isOwner: () => true,
      );
      await ownerRepository.create(_draft('AB-123'));
      final staffSession = await fixture.authenticate('2222');
      session = staffSession;
      final staffRepository = InventoryRepository(
        fixture.database,
        isOwner: () => staffSession.canViewSensitiveFinancials,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: InventoryScreen(
            repository: staffRepository,
            session: staffSession,
            profile: fixture.profile,
          ),
        ),
      );
      await _pumpUi(tester);

      expect(find.textContaining('Purchase:'), findsNothing);
      expect(find.textContaining('Unit margin:'), findsNothing);
      expect(find.text('60.00'), findsNothing);

      await tester.tap(find.byTooltip('Add item'));
      await _pumpUi(tester);
      expect(find.textContaining('Purchase Price'), findsNothing);
      expect(
        find.text('Purchase cost will be marked pending for Owner review.'),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextFormField).at(0), 'NEW-456');
      await tester.enterText(find.byType(TextFormField).at(1), 'New Filter');
      await tester.enterText(find.byType(TextFormField).at(3), '200');
      await tester.enterText(find.byType(TextFormField).at(6), '2');
      await tester.enterText(find.byType(TextFormField).at(7), '1');
      await tester.tap(find.text('Save Item'));
      await _waitForRepositoryState(
        tester,
        () async {
          final rows = await fixture.database.query(
            'inventory_items',
            columns: ['purchase_price'],
            where: 'part_number_normalized = ?',
            whereArgs: ['NEW456'],
          );
          return rows.length == 1 && rows.single['purchase_price'] == 0;
        },
        reason: 'the pending-cost item to be saved',
        timeout: settleTimeout,
      );
      await _pumpUntil(
        tester,
        () => find.textContaining('NEW-456').evaluate().isNotEmpty,
        reason: 'the inventory list to show NEW-456',
      );

      expect(find.textContaining('NEW-456'), findsOneWidget);
      expect(
        (await fixture.database.query(
          'inventory_items',
          columns: ['purchase_price'],
          where: 'part_number_normalized = ?',
          whereArgs: ['NEW456'],
        ))
            .single['purchase_price'],
        0,
      );

      await tester.tap(find.byTooltip('Add item'));
      await _pumpUi(tester);
      await tester.enterText(find.byType(TextFormField).at(0), 'AB 123');
      await tester.enterText(
          find.byType(TextFormField).at(1), 'Duplicate Filter');
      await tester.enterText(find.byType(TextFormField).at(3), '200');
      await tester.enterText(find.byType(TextFormField).at(6), '2');
      await tester.enterText(find.byType(TextFormField).at(7), '1');
      await tester.tap(find.text('Save Item'));
      await _pumpUntil(
        tester,
        () => find.text('Part number already exists').evaluate().isNotEmpty,
        reason: 'the duplicate part-number dialog to appear',
      );

      expect(find.text('Part number already exists'), findsOneWidget);
      await tester.tap(find.text('Restock existing'));
      await _pumpUntil(
        tester,
        () => find.text('Quantity to add').evaluate().isNotEmpty,
        reason: 'the restock quantity dialog to appear',
      );
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'Quantity to add',
        ),
        '2',
      );
      await tester.tap(find.text('Add stock'));
      await _waitForRepositoryState(
        tester,
        () async {
          final rows = await fixture.database.query(
            'inventory_items',
            columns: ['current_stock'],
            where: 'part_number_normalized = ?',
            whereArgs: ['AB123'],
          );
          return rows.length == 1 && rows.single['current_stock'] == 7;
        },
        reason: 'the restock quantity to be saved',
        timeout: settleTimeout,
      );
      await _pumpUntil(
        tester,
        () =>
            find.text('Inventory & Stock').evaluate().isNotEmpty &&
            find.text('Quantity to add').evaluate().isEmpty,
        reason: 'the restock flow to return to the inventory list',
      );
      expect(
        (await fixture.database.query(
          'inventory_items',
          columns: ['current_stock'],
          where: 'part_number_normalized = ?',
          whereArgs: ['AB123'],
        ))
            .single['current_stock'],
        7,
      );
    });
  });

  testWidgets('Owner sees pending cost review badge and financial details',
      (tester) async {
    final fixture = await _InventoryFixture.create();
    SessionController? session;
    addTearDown(() async {
      session?.dispose();
      await tester.runAsync(fixture.dispose);
    });

    await _withCleanWidgetTree(tester, () async {
      final pendingRepository = InventoryRepository(
        fixture.database,
        isOwner: () => false,
      );
      await pendingRepository.create(_draft('PENDING-1', purchasePrice: null));
      final ownerRepository = InventoryRepository(
        fixture.database,
        isOwner: () => true,
      );
      await ownerRepository.create(_draft('AB-123'));
      final ownerSession = await fixture.authenticate('1111');
      session = ownerSession;
      final sessionRepository = InventoryRepository(
        fixture.database,
        isOwner: () => ownerSession.canViewSensitiveFinancials,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: InventoryScreen(
            repository: sessionRepository,
            session: ownerSession,
            profile: fixture.profile,
          ),
        ),
      );
      await _pumpUi(tester);

      expect(find.text('Pending cost review'), findsNWidgets(2));
      expect(find.textContaining('Purchase: 60.00'), findsOneWidget);
      expect(find.textContaining('Unit margin: 40.00'), findsOneWidget);

      await tester.tap(find.byType(FilterChip));
      await _pumpUi(tester);
      expect(find.text('AB-123 · Brake Filter'), findsNothing);
      expect(find.textContaining('PENDING-1'), findsOneWidget);
    });
  });
}

class _InventoryFixture {
  _InventoryFixture(
      this.directory, this.database, this.profile, this.pinService);

  final Directory directory;
  final Database database;
  final ShopProfile profile;
  final PinService pinService;
  Future<void>? _disposeFuture;

  static const _cleanupTimeout = Duration(seconds: 2);

  static Future<_InventoryFixture> create() async {
    final directory =
        await Directory.systemTemp.createTemp('khata-flow-inventory-widget-');
    Database? database;
    try {
      database = await databaseFactoryFfi.openDatabase(
        path.join(directory.path, 'inventory.sqlite'),
        options: OpenDatabaseOptions(
          version: AppDatabase.schemaVersion,
          onCreate: AppDatabase.createSchemaV1,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        ),
      );
      final pinService = PinService();
      final profile = ShopProfile(
        shopName: 'Test Shop',
        ownerNames: 'Test Owner',
        phonePrimary: '9000000000',
        gmail: 'owner@example.com',
        ownerPinHash: await pinService.hashPin('1111'),
        staffPinHash: await pinService.hashPin('2222'),
      );
      return _InventoryFixture(directory, database, profile, pinService);
    } catch (_) {
      if (database != null) await database.close();
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
      rethrow;
    }
  }

  Future<SessionController> authenticate(String pin) async {
    final session = SessionController(pinService);
    if (!await session.authenticate(pin, profile)) {
      session.dispose();
      throw StateError('Test PIN did not authenticate.');
    }
    return session;
  }

  Future<void> dispose() => _disposeFuture ??= _dispose();

  Future<void> _dispose() async {
    try {
      await database.close().timeout(_cleanupTimeout);
    } finally {
      if (await directory.exists()) {
        await directory.delete(recursive: true).timeout(_cleanupTimeout);
      }
    }
  }
}

Future<void> _waitForRepositoryState(
  WidgetTester tester,
  Future<bool> Function() isReady, {
  required String reason,
  required Duration timeout,
}) async {
  final ready = await tester.runAsync(() {
    Future<bool> poll() async {
      final stopwatch = Stopwatch()..start();
      while (stopwatch.elapsed < timeout) {
        if (await isReady()) return true;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      return false;
    }

    return poll().timeout(timeout);
  });
  expect(ready, isTrue, reason: 'Timed out waiting for $reason.');
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() isReady, {
  required String reason,
}) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (isReady()) return;
  }
  expect(isReady(), isTrue, reason: 'Timed out waiting for $reason.');
}

Future<void> _pumpUi(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _withCleanWidgetTree(
  WidgetTester tester,
  Future<void> Function() run,
) async {
  try {
    await run();
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  }
}

InventoryItemDraft _draft(
  String partNumber, {
  double? purchasePrice = 60,
}) =>
    InventoryItemDraft(
      partNumber: partNumber,
      partName: 'Brake Filter',
      unit: 'NOS',
      mrp: 100,
      purchasePrice: purchasePrice,
      discountPercent: 0,
      sellingPrice: 100,
      currentStock: 5,
      lowStockThreshold: 1,
      asOfDate: '2026-12-18',
    );
