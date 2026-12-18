import 'dart:async';

import 'package:flutter/material.dart';

import '../services/ota_update_service.dart';

class UpdateBannerOrDialog extends StatefulWidget {
  const UpdateBannerOrDialog({
    super.key,
    required this.release,
    required this.updateService,
  });

  final ReleaseManifest release;
  final OtaUpdateService updateService;

  @override
  State<UpdateBannerOrDialog> createState() => _UpdateBannerOrDialogState();
}

class _UpdateBannerOrDialogState extends State<UpdateBannerOrDialog> {
  StreamSubscription<OtaUpdateProgress>? _subscription;
  OtaUpdateProgress? _progress;
  String? _errorMessage;
  bool _busy = false;
  bool _installerOpened = false;

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _installUpdate() async {
    if (_busy || _installerOpened) return;
    setState(() {
      _busy = true;
      _errorMessage = null;
      _progress = const OtaUpdateProgress(
        stage: OtaUpdateStage.downloading,
        message: 'Preparing update download…',
      );
    });

    try {
      _subscription =
          widget.updateService.downloadAndInstall(widget.release).listen(
        (progress) {
          if (!mounted) return;
          setState(() {
            _progress = progress;
            if (progress.stage == OtaUpdateStage.installing) {
              _installerOpened = true;
            } else if (progress.stage == OtaUpdateStage.failed) {
              _errorMessage = progress.message;
              _busy = false;
            }
          });
        },
        onError: (Object error, StackTrace _) {
          if (!mounted) return;
          setState(() {
            _errorMessage = 'Could not start the update: $error';
            _busy = false;
          });
        },
        onDone: () {
          if (!mounted) return;
          setState(() => _busy = false);
        },
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not start the update: $error';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    final isDownloading = progress?.stage == OtaUpdateStage.downloading;
    final percent = progress?.percent;
    return AlertDialog(
      title: const Text('KhataFlow update available'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Version ${widget.release.versionName} '
                '(build ${widget.release.versionCode})',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (widget.release.notes.trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                SelectableText(widget.release.notes),
              ],
              if (progress != null) ...[
                const SizedBox(height: 18),
                if (isDownloading)
                  LinearProgressIndicator(
                    value: percent == null ? null : percent / 100,
                  ),
                const SizedBox(height: 8),
                Text(progress.message),
                if (percent != null && isDownloading) Text('$percent%'),
              ],
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Later'),
        ),
        FilledButton.icon(
          onPressed: _busy || _installerOpened ? null : _installUpdate,
          icon: Icon(_busy ? Icons.downloading : Icons.system_update_alt),
          label: Text(
            _installerOpened
                ? 'Installer opened'
                : _busy
                    ? 'Downloading…'
                    : 'Install Update',
          ),
        ),
      ],
    );
  }
}
