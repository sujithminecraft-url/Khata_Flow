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
  late final _ownerNames =
      TextEditingController(text: widget.profile.ownerNames);
  late final _phone = TextEditingController(text: widget.profile.phonePrimary);
  late final _alternatePhone =
      TextEditingController(text: widget.profile.phoneAlternate ?? '');
  late final _gmail = TextEditingController(text: widget.profile.gmail);
  late String _theme = widget.profile.themeMode;
  bool _saving = false;
  String? _message;
  bool _saveFailed = false;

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
      if (mounted) {
        setState(() {
          _message = 'Shop profile saved.';
          _saveFailed = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = 'Could not save settings: $error';
          _saveFailed = true;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF141D19) : const Color(0xFFEEF3F0),
      appBar: AppBar(
        backgroundColor:
            isDark ? const Color(0xFF18231E) : const Color(0xFFF5F8F6),
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Settings',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
              children: [
                _ClayPanel(
                  child: Row(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Icon(
                          Icons.tune_rounded,
                          color: theme.colorScheme.primary,
                          size: 27,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'SHOP SETTINGS',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.1,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Your shop, your preferences',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Manage your profile and how KhataFlow looks.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                _SectionHeading(
                  title: 'Shop profile',
                  subtitle: 'These details appear on your local shop profile.',
                ),
                const SizedBox(height: 10),
                Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ClayPanel(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          children: [
                            _field(
                              _shopName,
                              'Shop Name',
                              icon: Icons.storefront_outlined,
                            ),
                            _field(
                              _ownerNames,
                              'Owner Name(s)',
                              icon: Icons.person_outline,
                            ),
                            _field(
                              _phone,
                              'Phone',
                              keyboardType: TextInputType.phone,
                              icon: Icons.phone_outlined,
                            ),
                            _field(
                              _alternatePhone,
                              'Alt Phone (optional)',
                              keyboardType: TextInputType.phone,
                              icon: Icons.phone_android_outlined,
                            ),
                            _field(
                              _gmail,
                              'Gmail',
                              keyboardType: TextInputType.emailAddress,
                              icon: Icons.mail_outline,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      _SectionHeading(
                        title: 'Appearance',
                        subtitle:
                            'Choose the theme that feels right at your counter.',
                      ),
                      const SizedBox(height: 10),
                      _ClayPanel(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'App theme',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: SegmentedButton<String>(
                                segments: const [
                                  ButtonSegment(
                                    value: 'LIGHT',
                                    label: Text('Light'),
                                    icon: Icon(Icons.light_mode_outlined),
                                  ),
                                  ButtonSegment(
                                    value: 'DARK',
                                    label: Text('Dark'),
                                    icon: Icon(Icons.dark_mode_outlined),
                                  ),
                                  ButtonSegment(
                                    value: 'SYSTEM',
                                    label: Text('System'),
                                    icon: Icon(
                                      Icons.settings_brightness_outlined,
                                    ),
                                  ),
                                ],
                                selected: {_theme},
                                onSelectionChanged: (value) =>
                                    setState(() => _theme = value.first),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Your selection is applied when you save settings.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(
                          onPressed: _saving ? null : _save,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(28),
                            ),
                          ),
                          icon: Icon(
                            _saving ? Icons.hourglass_top : Icons.save_outlined,
                          ),
                          label: Text(
                            _saving ? 'Saving…' : 'Save settings',
                          ),
                        ),
                      ),
                      if (_message != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                _saveFailed
                                    ? Icons.error_outline
                                    : Icons.check_circle_outline,
                                size: 19,
                                color: _saveFailed
                                    ? theme.colorScheme.error
                                    : theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: SelectableText(
                                  _message!,
                                  style: TextStyle(
                                    color: _saveFailed
                                        ? theme.colorScheme.error
                                        : theme.colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                _SectionHeading(
                  title: 'Help & support',
                  subtitle: 'Quick guidance and ways to get help.',
                ),
                const SizedBox(height: 10),
                _ClayPanel(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      _HelpAction(
                        icon: Icons.play_circle_outline,
                        title: 'Quick-Start Guide',
                        onTap: widget.onQuickStart,
                      ),
                      _HelpAction(
                        icon: Icons.help_outline,
                        title: 'Help & Troubleshooting',
                        onTap: widget.onHelp,
                      ),
                      _HelpAction(
                        icon: Icons.support_agent_outlined,
                        title: 'Customer Care',
                        onTap: widget.onCustomerCare,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    TextInputType? keyboardType,
    required IconData icon,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          decoration: _fieldDecoration(context, label, icon),
          validator: label.endsWith('(optional)')
              ? null
              : (value) => value == null || value.trim().isEmpty
                  ? '$label is required.'
                  : null,
        ),
      );

  InputDecoration _fieldDecoration(
    BuildContext context,
    String label,
    IconData icon,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: theme.colorScheme.outlineVariant),
    );
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      filled: true,
      fillColor: isDark ? const Color(0xFF1B2822) : const Color(0xFFF8FBF9),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: theme.colorScheme.primary, width: 1.8),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Text(subtitle, style: theme.textTheme.bodyMedium),
      ],
    );
  }
}

class _HelpAction extends StatelessWidget {
  const _HelpAction({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
      );
}

class _ClayPanel extends StatelessWidget {
  const _ClayPanel({
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF202C27) : const Color(0xFFF7FAF8),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDark ? Colors.white.withOpacity(0.07) : Colors.white,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.22 : 0.08),
            blurRadius: 18,
            offset: const Offset(7, 8),
          ),
          BoxShadow(
            color: Colors.white.withOpacity(isDark ? 0.035 : 0.8),
            blurRadius: 12,
            offset: const Offset(-4, -4),
          ),
        ],
      ),
      child: child,
    );
  }
}
