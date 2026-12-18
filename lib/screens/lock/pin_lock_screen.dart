import 'package:flutter/material.dart';

import '../../data/shop_profile_repository.dart';
import '../../state/session_controller.dart';

class PinLockScreen extends StatefulWidget {
  const PinLockScreen({
    super.key,
    required this.profile,
    required this.session,
    required this.onAuthenticated,
  });

  final ShopProfile profile;
  final SessionController session;
  final VoidCallback onAuthenticated;

  @override
  State<PinLockScreen> createState() => _PinLockScreenState();
}

class _PinLockScreenState extends State<PinLockScreen> {
  final _pin = TextEditingController();
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final accepted =
          await widget.session.authenticate(_pin.text, widget.profile);
      if (!mounted) return;
      if (accepted) {
        widget.onAuthenticated();
      } else {
        setState(() {
          _error = 'That PIN was not recognized.';
          _pin.clear();
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not verify PIN: $error');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Card(
              margin: const EdgeInsets.all(24),
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(Icons.lock_outline,
                        size: 44, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: 12),
                    Text('KhataFlow is locked',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall),
                    Text(widget.profile.shopName, textAlign: TextAlign.center),
                    const SizedBox(height: 24),
                    TextField(
                      controller: _pin,
                      autofocus: true,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      maxLength: 12,
                      decoration: const InputDecoration(
                        labelText: 'Enter Owner or Staff PIN',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                      onSubmitted: (_) => _unlock(),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(_error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                    ],
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _checking ? null : _unlock,
                      child: Text(_checking ? 'Checking…' : 'Unlock'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
