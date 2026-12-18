import 'package:sqflite/sqflite.dart';

class ShopProfile {
  const ShopProfile({
    required this.shopName,
    required this.ownerNames,
    required this.phonePrimary,
    this.phoneAlternate,
    required this.gmail,
    this.address,
    this.gstin,
    this.themeMode = 'SYSTEM',
    required this.ownerPinHash,
    required this.staffPinHash,
    this.defaultCreditLimit = 0,
    this.updatedAt,
  });

  final String shopName;
  final String ownerNames;
  final String phonePrimary;
  final String? phoneAlternate;
  final String gmail;
  final String? address;
  final String? gstin;
  final String themeMode;
  final String ownerPinHash;
  final String staffPinHash;
  final double defaultCreditLimit;
  final String? updatedAt;

  factory ShopProfile.fromMap(Map<String, Object?> map) => ShopProfile(
        shopName: map['shop_name']! as String,
        ownerNames: map['owner_names']! as String,
        phonePrimary: map['phone_primary']! as String,
        phoneAlternate: map['phone_alternate'] as String?,
        gmail: map['gmail']! as String,
        address: map['address'] as String?,
        gstin: map['gstin'] as String?,
        themeMode: map['theme_mode']! as String,
        ownerPinHash: map['owner_pin_hash']! as String,
        staffPinHash: map['staff_pin_hash']! as String,
        defaultCreditLimit: (map['default_credit_limit'] as num).toDouble(),
        updatedAt: map['updated_at'] as String?,
      );

  Map<String, Object?> toMap() => {
        'id': 'SHOP_MAIN',
        'shop_name': shopName.trim(),
        'owner_names': ownerNames.trim(),
        'phone_primary': phonePrimary.trim(),
        'phone_alternate': _nullable(phoneAlternate),
        'gmail': gmail.trim(),
        'address': _nullable(address),
        'gstin': _nullable(gstin),
        'theme_mode': themeMode,
        'owner_pin_hash': ownerPinHash,
        'staff_pin_hash': staffPinHash,
        'default_credit_limit': defaultCreditLimit,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  ShopProfile copyWith({
    String? shopName,
    String? ownerNames,
    String? phonePrimary,
    String? phoneAlternate,
    String? gmail,
    String? address,
    String? gstin,
    String? themeMode,
    String? ownerPinHash,
    String? staffPinHash,
  }) =>
      ShopProfile(
        shopName: shopName ?? this.shopName,
        ownerNames: ownerNames ?? this.ownerNames,
        phonePrimary: phonePrimary ?? this.phonePrimary,
        phoneAlternate: phoneAlternate ?? this.phoneAlternate,
        gmail: gmail ?? this.gmail,
        address: address ?? this.address,
        gstin: gstin ?? this.gstin,
        themeMode: themeMode ?? this.themeMode,
        ownerPinHash: ownerPinHash ?? this.ownerPinHash,
        staffPinHash: staffPinHash ?? this.staffPinHash,
        defaultCreditLimit: defaultCreditLimit,
        updatedAt: updatedAt,
      );

  static String? _nullable(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}

class ShopProfileRepository {
  ShopProfileRepository(this.database);

  final Database database;

  Future<ShopProfile?> load() async {
    final rows = await database.query(
      'shop_profile',
      where: 'id = ?',
      whereArgs: ['SHOP_MAIN'],
      limit: 1,
    );
    return rows.isEmpty ? null : ShopProfile.fromMap(rows.single);
  }

  Future<void> save(ShopProfile profile) async {
    final values = profile.toMap();
    await database.transaction((txn) async {
      final updated = await txn.update(
        'shop_profile',
        values,
        where: 'id = ?',
        whereArgs: ['SHOP_MAIN'],
      );
      if (updated == 0) await txn.insert('shop_profile', values);
    });
  }
}
