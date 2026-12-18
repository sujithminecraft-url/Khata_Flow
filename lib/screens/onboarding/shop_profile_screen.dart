import 'package:flutter/material.dart';

import '../../data/shop_profile_repository.dart';
import '../../security/pin_service.dart';

class ShopProfileScreen extends StatefulWidget {
  const ShopProfileScreen({
    super.key,
    required this.onSaved,
    required this.pinService,
  });

  final ValueChanged<ShopProfile> onSaved;
  final PinService pinService;

  @override
  State<ShopProfileScreen> createState() => _ShopProfileScreenState();
}

class _ShopProfileScreenState extends State<ShopProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _shopName = TextEditingController();
  final _ownerNames = TextEditingController();
  final _phone = TextEditingController();
  final _alternatePhone = TextEditingController();
  final _gmail = TextEditingController();
  final _ownerPin = TextEditingController();
  final _staffPin = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _shopName.dispose();
    _ownerNames.dispose();
    _phone.dispose();
    _alternatePhone.dispose();
    _gmail.dispose();
    _ownerPin.dispose();
    _staffPin.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final ownerHash = await widget.pinService.hashPin(_ownerPin.text);
      final staffHash = await widget.pinService.hashPin(_staffPin.text);
      final profile = ShopProfile(
        shopName: _shopName.text.trim(),
        ownerNames: _ownerNames.text.trim(),
        phonePrimary: _phone.text.trim(),
        phoneAlternate: _alternatePhone.text.trim(),
        gmail: _gmail.text.trim(),
        ownerPinHash: ownerHash,
        staffPinHash: staffHash,
      );
      if (!mounted) return;
      widget.onSaved(profile);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Could not save shop profile: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _required(String? value, String label) =>
      value == null || value.trim().isEmpty ? '$label is required.' : null;

  String? _pinValidator(String? value) {
    if (value == null || !RegExp(r'^\d{4,12}$').hasMatch(value)) {
      return 'Enter a PIN with 4 to 12 digits.';
    }
    return null;
  }

  String? _staffPinValidator(String? value) {
    final pinError = _pinValidator(value);
    if (pinError != null) return pinError;
    if (value == _ownerPin.text) return 'Staff PIN must differ from Owner PIN.';
    return null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Welcome to KhataFlow',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Set up your shop profile and secure Owner and Staff PINs. '
                          'Your information is stored on this device.',
                        ),
                        const SizedBox(height: 24),
                        _field(_shopName, 'Shop Name',
                            validator: (v) => _required(v, 'Shop name')),
                        _field(_ownerNames, 'Owner Name(s)',
                            validator: (v) => _required(v, 'Owner name')),
                        _field(
                          _phone,
                          'Phone',
                          keyboardType: TextInputType.phone,
                          validator: (v) => _required(v, 'Phone'),
                        ),
                        _field(
                          _alternatePhone,
                          'Alt Phone (optional)',
                          keyboardType: TextInputType.phone,
                        ),
                        _field(
                          _gmail,
                          'Gmail',
                          keyboardType: TextInputType.emailAddress,
                          validator: (value) {
                            final required = _required(value, 'Gmail');
                            if (required != null) return required;
                            return value!.trim().contains('@')
                                ? null
                                : 'Enter a valid email address.';
                          },
                        ),
                        const Divider(height: 32),
                        _field(
                          _ownerPin,
                          'Owner PIN (4–12 digits)',
                          obscure: true,
                          keyboardType: TextInputType.number,
                          validator: _pinValidator,
                        ),
                        _field(
                          _staffPin,
                          'Staff PIN (4–12 digits)',
                          obscure: true,
                          keyboardType: TextInputType.number,
                          validator: _staffPinValidator,
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 8),
                          Text(_error!,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error)),
                        ],
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: _saving ? null : _save,
                          child:
                              Text(_saving ? 'Saving…' : 'Save and continue'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _field(
    TextEditingController controller,
    String label, {
    String? Function(String?)? validator,
    TextInputType? keyboardType,
    bool obscure = false,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: controller,
          decoration: InputDecoration(
              labelText: label, border: const OutlineInputBorder()),
          keyboardType: keyboardType,
          obscureText: obscure,
          validator: validator,
        ),
      );
}
