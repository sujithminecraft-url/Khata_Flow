import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:khata_flow/data/app_database.dart';
import 'package:khata_flow/data/shop_profile_repository.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('schema version 1 creates all blueprint tables and preserves profile data', () async {
    final directory = await Directory.systemTemp.createTemp('khata-flow-test-');
    final databasePath = path.join(directory.path, 'test.sqlite');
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
        expect(await database.getVersion(), 1);
        final tables = (await database.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table'",
        ))
            .map((row) => row['name'])
            .toSet();
        expect(
          tables,
          containsAll({
            'shop_profile',
            'brands',
            'sub_category_tags',
            'inventory_items',
            'customers',
            'invoices',
            'invoice_items',
          }),
        );
        expect(await database.rawQuery('PRAGMA foreign_key_check'), isEmpty);

        const profile = ShopProfile(
          shopName: 'KhataFlow Parts',
          ownerNames: 'Asha, Ravi',
          phonePrimary: '9000000000',
          gmail: 'owner@example.com',
          ownerPinHash: 'owner-hash',
          staffPinHash: 'staff-hash',
        );
        await ShopProfileRepository(database).save(profile);
        expect((await ShopProfileRepository(database).load())?.shopName, 'KhataFlow Parts');
      } finally {
        await database.close();
      }

      final reopened = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(version: AppDatabase.schemaVersion),
      );
      try {
        expect((await ShopProfileRepository(reopened).load())?.ownerNames, 'Asha, Ravi');
      } finally {
        await reopened.close();
      }
    } finally {
      await directory.delete(recursive: true);
    }
  });
}
