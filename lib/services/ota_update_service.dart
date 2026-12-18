import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';

class ReleaseManifest {
  const ReleaseManifest({
    required this.versionCode,
    required this.versionName,
    required this.apkUrl,
    required this.sha256,
    required this.notes,
  });

  factory ReleaseManifest.fromJson(Map<String, dynamic> json) {
    final versionCode = json['versionCode'];
    final versionName = json['versionName'];
    final apkUrl = json['apkUrl'];
    final sha256 = json['sha256'];
    final notes = json['notes'];
    if (versionCode is! int || versionCode < 1) {
      throw const FormatException(
          'Release versionCode must be a positive integer.');
    }
    if (versionName is! String || versionName.trim().isEmpty) {
      throw const FormatException('Release versionName is missing.');
    }
    if (apkUrl is! String) {
      throw const FormatException('Release apkUrl is missing.');
    }
    if (sha256 is! String || !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(sha256)) {
      throw const FormatException(
          'Release sha256 must be a 64-character hexadecimal digest.');
    }
    if (notes is! String) {
      throw const FormatException('Release notes must be a string.');
    }

    return ReleaseManifest(
      versionCode: versionCode,
      versionName: versionName.trim(),
      apkUrl: _requireHttpsUrl(apkUrl, 'apkUrl').toString(),
      sha256: sha256.toLowerCase(),
      notes: notes,
    );
  }

  final int versionCode;
  final String versionName;
  final String apkUrl;
  final String sha256;
  final String notes;

  static Uri _requireHttpsUrl(String value, String field) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw FormatException(
          '$field must be an HTTPS URL without embedded credentials.');
    }
    return uri;
  }
}

enum OtaUpdateStage { downloading, installing, failed }

class OtaUpdateProgress {
  const OtaUpdateProgress({
    required this.stage,
    required this.message,
    this.percent,
  });

  final OtaUpdateStage stage;
  final String message;
  final int? percent;
}

class OtaUpdateService {
  OtaUpdateService({
    required String feedUrl,
    Duration timeout = const Duration(seconds: 15),
  })  : _feedUrl = feedUrl.trim(),
        _timeout = timeout;

  final String _feedUrl;
  final Duration _timeout;

  bool get isSupported => Platform.isAndroid;
  bool get hasReleaseFeed => _feedUrl.isNotEmpty;

  Future<ReleaseManifest?> checkForUpdate() async {
    if (!isSupported) return null;
    if (!hasReleaseFeed) {
      throw StateError(
        'The release feed is not configured. Set '
        'KHATAFLOW_RELEASE_FEED_URL at build time.',
      );
    }

    final feedUri = ReleaseManifest._requireHttpsUrl(_feedUrl, 'Release feed');
    final manifest = await _fetchManifest(feedUri);
    final packageInfo = await PackageInfo.fromPlatform();
    final currentBuild = int.tryParse(packageInfo.buildNumber);
    if (currentBuild == null) {
      throw FormatException(
        'The installed app build number is invalid: ${packageInfo.buildNumber}',
      );
    }
    return manifest.versionCode > currentBuild ? manifest : null;
  }

  Future<ReleaseManifest> _fetchManifest(Uri uri) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final request = await client.getUrl(uri).timeout(_timeout);
      request.followRedirects = false;
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Release feed returned HTTP ${response.statusCode}.',
          uri: uri,
        );
      }

      final body =
          await response.transform(utf8.decoder).join().timeout(_timeout);
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Release feed must contain a JSON object.');
      }
      return ReleaseManifest.fromJson(decoded);
    } finally {
      client.close(force: true);
    }
  }

  Stream<OtaUpdateProgress> downloadAndInstall(ReleaseManifest release) {
    if (!isSupported) {
      return Stream<OtaUpdateProgress>.error(
        UnsupportedError('APK updates are available only on Android.'),
      );
    }
    return OtaUpdate()
        .execute(
          release.apkUrl,
          sha256checksum: release.sha256,
          destinationFilename: 'kathabook_update.apk',
        )
        .map(_mapEvent);
  }

  OtaUpdateProgress _mapEvent(OtaEvent event) {
    final value = int.tryParse(event.value?.toString() ?? '');
    switch (event.status) {
      case OtaStatus.DOWNLOADING:
        return OtaUpdateProgress(
          stage: OtaUpdateStage.downloading,
          message: 'Downloading update…',
          percent: value?.clamp(0, 100).toInt(),
        );
      case OtaStatus.INSTALLING:
        return const OtaUpdateProgress(
          stage: OtaUpdateStage.installing,
          message: 'Opening the Android installer…',
        );
      case OtaStatus.ALREADY_RUNNING_ERROR:
        return const OtaUpdateProgress(
          stage: OtaUpdateStage.failed,
          message: 'An update download is already running.',
        );
      case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
        return const OtaUpdateProgress(
          stage: OtaUpdateStage.failed,
          message:
              'Allow KhataFlow to install unknown apps in Android settings, then try again.',
        );
      case OtaStatus.CHECKSUM_ERROR:
        return const OtaUpdateProgress(
          stage: OtaUpdateStage.failed,
          message: 'The downloaded APK failed its SHA-256 verification.',
        );
      case OtaStatus.DOWNLOAD_ERROR:
        return const OtaUpdateProgress(
          stage: OtaUpdateStage.failed,
          message:
              'The APK download failed. Check your connection and try again.',
        );
      case OtaStatus.CANCELED:
        return const OtaUpdateProgress(
          stage: OtaUpdateStage.failed,
          message: 'The update was canceled.',
        );
      case OtaStatus.INTERNAL_ERROR:
        return OtaUpdateProgress(
          stage: OtaUpdateStage.failed,
          message:
              event.value?.toString() ?? 'The update could not be started.',
        );
    }
  }
}
