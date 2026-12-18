import 'package:flutter/foundation.dart';

import '../data/shop_profile_repository.dart';
import '../security/pin_service.dart';

enum UserRole { owner, staff }

class SessionController extends ChangeNotifier {
  SessionController(this._pinService);

  final PinService _pinService;
  UserRole? _role;
  bool get isAuthenticated => _role != null;
  UserRole? get role => _role;
  bool get canViewSensitiveFinancials => _role == UserRole.owner;

  Future<bool> authenticate(String pin, ShopProfile profile) async {
    if (await _pinService.verifyPin(pin, profile.ownerPinHash)) {
      _role = UserRole.owner;
      notifyListeners();
      return true;
    }
    if (await _pinService.verifyPin(pin, profile.staffPinHash)) {
      _role = UserRole.staff;
      notifyListeners();
      return true;
    }
    return false;
  }

  void lock() {
    _role = null;
    notifyListeners();
  }
}
