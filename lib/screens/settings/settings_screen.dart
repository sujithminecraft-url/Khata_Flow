import 'package:flutter/material.dart';

import '../../data/shop_profile_repository.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.profile,
    required this.onProfileChanged,
    required this.onQuickStart,
    required this.onHelp,
    required this.onCustomerCare,
  });

  final ShopProfile profile;
  final Future<void> Function(ShopProfile) onProfileChanged;
  final VoidCallback onQuickStart;
  final VoidCallback onHelp;
  final VoidCallback onCustomerCare;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _shopName = TextEditingController(text: widget.profile.shopName);
  late final _ownerNames = TextEditingController(text: widget.profile.ownerNames);
  late final _phone = TextEditingController(text: widget.profile.phonePrimary);
  late final _alternatePhone = TextEditingController(text: widget.profile.phoneAlternate ?? '');
  late final _gmail = TextEditingController(text: widget.profile.gmail);
  late String _theme = widget.profile.themeMode;
  bool _saving = false;
  String? _message;

  @override
  void dispose() {
    _shopName.dispose();
    _ownerNames.dispose();
    _phone.dispose();
    _alternatePhone.dispose();
    _gmail.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    final updated = ShopProfile(
      shopName: _shopName.text.trim(),
      ownerNames: _ownerNames.text.trim(),
      phonePrimary: _phone.text.trim(),
      phoneAlternate: _alternatePhone.text.trim(),
      gmail: _gmail.text.trim(),
      address: widget.profile.address,
      gstin: widget.profile.gstin,
      themeMode: _theme,
      ownerPinHash: widget.profile.ownerPinHash,
      staffPinHash: widget.profile.staffPinHash,
      defaultCreditLimit: widget.profile.defaultCreditLimit,
    );
    try {
      await widget.onProfileChanged(updated);
      if (mounted) setState(() => _message = 'Shop profile saved.');
    } catch (error) {
      if (mounted) setState(() => _message = 'Could not save settings: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Shop Profile', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Form(
              key: _formKey,
              child: Column(
                children: [
                  _field(_shopName, 'Shop Name'),
                  _field(_ownerNames, 'Owner Name(s)'),
                  _field(_phone, 'Phone', keyboardType: TextInputType.phone),
                  _field(_alternatePhone, 'Alt Phone (optional)', keyboardType: TextInputType.phone),
                  _field(_gmail, 'Gmail', keyboardType: TextInputType.emailAddress),
                  const SizedBox(height: 20),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Appearance', style: Theme.of(context).textTheme.titleLarge),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'LIGHT', label: Text('Light'), icon: Icon(Icons.light_mode_outlined)),
                      ButtonSegment(value: 'DARK', label: Text('Dark'), icon: Icon(Icons.dark_mode_outlined)),
                      ButtonSegment(value: 'SYSTEM', label: Text('System'), icon: Icon(Icons.settings_brightness_outlined)),
                    ],
                    selected: {_theme},
                    onSelectionChanged: (value) => setState(() => _theme = value.first),
                  ),
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? 'Saving…' : 'Save settings'),
                    ),
                  ),
                  if (_message != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Align(alignment: Alignment.centerLeft, child: Text(_message!)),
                    ),
                ],
              ),
            ),
            const Divider(height: 36),
            Text('Help', style: Theme.of(context).textTheme.titleLarge),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.play_circle_outline),
              title: const Text('Quick-Start Guide'),
              onTap: widget.onQuickStart,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.help_outline),
              title: const Text('Help & Troubleshooting'),
              onTap: widget.onHelp,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.support_agent_outlined),
              title: const Text('Customer Care'),
              onTap: widget.onCustomerCare,
            ),
          ],
        ),
      );

  Widget _field(
    TextEditingController controller,
    String label, {
    TextInputType? keyboardType,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
          validator: label.endsWith('(optional)')
              ? null
              : (value) => value == null || value.trim().isEmpty ? '$label is required.' : null,
        ),
      );
}
