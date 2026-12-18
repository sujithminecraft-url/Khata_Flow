import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/app_database.dart';

typedef SnapshotDirectoryProvider = Future<Directory> Function();

class DatabaseSnapshotException implements Exception {
  const DatabaseSnapshotException(this.message);

  final String message;

  @override
  String toString() => message;
}

class DatabaseRestoreResult {
  const DatabaseRestoreResult({
    required this.databaseFile,
    required this.rollbackDirectory,
  });

  final File databaseFile;
  final Directory? rollbackDirectory;
}

/// Operates on a database only while the application has no open DB handles.
class DatabaseSnapshotService {
  DatabaseSnapshotService({
    required this.databasePath,
    required this.databaseFactory,
    SnapshotDirectoryProvider? directoryProvider,
    int Function()? timestampProvider,
  })  : _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory,
        _timestampProvider = timestampProvider ??
            (() => DateTime.now().toUtc().microsecondsSinceEpoch);

  static const _sqliteHeader = <int>[
    83,
    81,
    76,
    105,
    116,
    101,
    32,
    102,
    111,
    114,
    109,
    97,
    116,
    32,
    51,
    0,
  ];
  static const _sidecarSuffixes = ['-wal', '-shm', '-journal'];

  final String databasePath;
  final DatabaseFactory databaseFactory;
  final SnapshotDirectoryProvider _directoryProvider;
  final int Function() _timestampProvider;

  Future<File> createSnapshot() async {
    final liveFile = File(databasePath);
    await _verifyHeader(liveFile, 'live database');
    final journalMode = await _prepareLiveDatabaseForSnapshot(liveFile);
    await _rejectPendingSidecars(liveFile, journalMode);

    final documentsDirectory = await _directoryProvider();
    final backupDirectory = Directory(
      path.join(documentsDirectory.path, 'KhataFlow', 'backups'),
    );
    await backupDirectory.create(recursive: true);

    final stamp = _timestampProvider();
    final snapshot = File(
      path.join(backupDirectory.path, 'khata_flow_$stamp.sqlite'),
    );
    final staged = File('${snapshot.path}.staging');
    if (await snapshot.exists() || await staged.exists()) {
      throw DatabaseSnapshotException(
        'A snapshot with timestamp $stamp already exists.',
      );
    }

    try {
      await liveFile.copy(staged.path);
      await _prepareSnapshotFile(staged);
      return await staged.rename(snapshot.path);
    } finally {
      await _deleteFileIfPresent(staged);
      await _deleteGeneratedSidecars(staged.path);
    }
  }

  Future<DatabaseRestoreResult> restoreSnapshot(File candidate) async {
    final normalizedDatabasePath = path.normalize(path.absolute(databasePath));
    final normalizedCandidatePath =
        path.normalize(path.absolute(candidate.path));
    if (normalizedDatabasePath == normalizedCandidatePath) {
      throw const DatabaseSnapshotException(
        'The live database cannot be used as its own restore snapshot.',
      );
    }

    await _verifyHeader(candidate, 'snapshot');
    await _rejectCandidateSidecars(candidate);

    final parentDirectory = Directory(path.dirname(databasePath));
    await parentDirectory.create(recursive: true);
    final token = _timestampProvider();
    final staged = File('$databasePath.restore-$token.staging');
    if (await staged.exists()) {
      throw DatabaseSnapshotException(
        'A restore staging file with timestamp $token already exists.',
      );
    }

    try {
      await candidate.copy(staged.path);
      await _prepareSnapshotFile(staged);

      await _checkpointLiveWalBeforeRestore();
      final rollback = await _moveLiveFilesToRollback(token);
      final movedFiles = rollback.$2;
      try {
        await staged.rename(databasePath);
      } catch (error) {
        if (!await staged.exists() && await File(databasePath).exists()) {
          await File(databasePath).rename(staged.path);
        }
        await _restoreMovedFiles(movedFiles);
        throw DatabaseSnapshotException(
          'Could not install the validated snapshot: $error',
        );
      }

      return DatabaseRestoreResult(
        databaseFile: File(databasePath),
        rollbackDirectory: rollback.$1,
      );
    } finally {
      await _deleteFileIfPresent(staged);
      await _deleteGeneratedSidecars(staged.path);
    }
  }

  Future<String> _prepareLiveDatabaseForSnapshot(File liveFile) async {
    final mode = await _withDatabase(liveFile.path, (database) async {
      final journalMode = await _journalMode(database);
      if (journalMode == 'wal') {
        await _checkpointWal(database);
      }
      await _verifyDatabaseVersionAndIntegrity(database);
      return journalMode;
    });
    return mode;
  }

  Future<void> _prepareSnapshotFile(File file) async {
    await _verifyHeader(file, 'staged snapshot');
    try {
      await _withDatabase(file.path, (database) async {
        await _verifyDatabaseVersionAndIntegrity(database);
        final journalMode = await _journalMode(database);
        if (journalMode == 'wal') {
          await _checkpointWal(database);
        }

        final normalizedMode = await database.rawQuery(
          'PRAGMA journal_mode = DELETE',
        );
        if (_singleValue(normalizedMode, 'journal_mode').toString().toLowerCase() !=
            'delete') {
          throw const DatabaseSnapshotException(
            'Could not make the staged snapshot self-contained.',
          );
        }
        await _verifyDatabaseVersionAndIntegrity(database);
      });
    } on DatabaseSnapshotException {
      rethrow;
    } catch (error) {
      throw DatabaseSnapshotException(
        'The snapshot is unreadable or corrupt: $error',
      );
    }

    await _deleteGeneratedSidecars(file.path);
    await _validateReadOnly(file);
  }

  Future<void> _validateReadOnly(File file) async {
    await _verifyHeader(file, 'snapshot');
    await _rejectCandidateSidecars(file);
    try {
      await _withDatabase(
        file.path,
        _verifyDatabaseVersionAndIntegrity,
        readOnly: true,
      );
    } on DatabaseSnapshotException {
      rethrow;
    } catch (error) {
      throw DatabaseSnapshotException(
        'The snapshot failed read-only validation: $error',
      );
    }
  }

  Future<void> _verifyDatabaseVersionAndIntegrity(Database database) async {
    final versionRows = await database.rawQuery('PRAGMA user_version');
    final versionValue = _singleValue(versionRows, 'user_version');
    final version = (versionValue as num).toInt();
    if (version != AppDatabase.schemaVersion) {
      throw DatabaseSnapshotException(
        'Expected database schema ${AppDatabase.schemaVersion}, found $version.',
      );
    }

    final integrityRows = await database.rawQuery('PRAGMA integrity_check');
    final integrity = integrityRows
        .map((row) => row.values.single.toString().toLowerCase())
        .toList();
    if (integrity.length != 1 || integrity.single != 'ok') {
      throw DatabaseSnapshotException(
        'SQLite integrity_check failed: ${integrity.join('; ')}',
      );
    }
  }

  Future<void> _checkpointLiveWalBeforeRestore() async {
    final liveFile = File(databasePath);
    final walFile = File('$databasePath-wal');
    if (!await walFile.exists()) return;
    if (!await liveFile.exists()) {
      if (await walFile.length() > 0) {
        throw const DatabaseSnapshotException(
          'A WAL sidecar exists without its database; restore was stopped.',
        );
      }
      return;
    }

    final mode = await _journalModeFromHeader(liveFile);
    if (mode != 'wal') return;

    var checkpointedWal = false;
    try {
      await _withDatabase(liveFile.path, (database) async {
        final openedMode = await _journalMode(database);
        if (openedMode != 'wal') {
          throw const DatabaseSnapshotException(
            'The live database journal mode changed before checkpoint.',
          );
        }
        await _checkpointWal(database);
        checkpointedWal = true;
      });
    } on DatabaseSnapshotException {
      rethrow;
    } catch (error) {
      throw DatabaseSnapshotException(
        'Could not recover/checkpoint the live WAL before restore: $error',
      );
    }

    if (checkpointedWal &&
        await walFile.exists() &&
        await walFile.length() > 0) {
      throw const DatabaseSnapshotException(
        'The live WAL still contains data after checkpoint; restore was stopped.',
      );
    }
  }

  Future<void> _checkpointWal(Database database) async {
    final rows = await database.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    if (rows.length != 1) {
      throw const DatabaseSnapshotException(
        'SQLite did not return a WAL checkpoint result.',
      );
    }
    final row = {
      for (final entry in rows.single.entries)
        entry.key.toLowerCase(): entry.value,
    };
    final busy = _checkpointValue(row, 'busy');
    final logFrames = _checkpointValue(row, 'log');
    final checkpointedFrames = _checkpointValue(row, 'checkpointed');
    if (busy != 0 ||
        (logFrames >= 0 && checkpointedFrames < logFrames)) {
      throw DatabaseSnapshotException(
        'WAL checkpoint was incomplete (busy=$busy, '
        'log=$logFrames, checkpointed=$checkpointedFrames).',
      );
    }
  }

  Future<String> _journalMode(Database database) async {
    final rows = await database.rawQuery('PRAGMA journal_mode');
    return _singleValue(rows, 'journal_mode').toString().toLowerCase();
  }

  Future<String> _journalModeFromHeader(File file) async {
    final handle = await file.open(mode: FileMode.read);
    try {
      await handle.setPosition(18);
      final versions = await handle.read(2);
      if (versions.length != 2) {
        throw const DatabaseSnapshotException(
          'The database header is truncated before its journal mode.',
        );
      }
      if (versions[0] == 1 && versions[1] == 1) return 'delete';
      if (versions[0] == 2 && versions[1] == 2) return 'wal';
      throw DatabaseSnapshotException(
        'The database has unsupported SQLite journal markers '
        '${versions[0]}/${versions[1]}.',
      );
    } finally {
      await handle.close();
    }
  }

  Future<T> _withDatabase<T>(
    String filePath,
    Future<T> Function(Database database) action, {
    bool readOnly = false,
  }) async {
    Database? database;
    try {
      database = await databaseFactory.openDatabase(
        filePath,
        options: OpenDatabaseOptions(
          readOnly: readOnly,
          singleInstance: false,
        ),
      );
      return await action(database);
    } finally {
      if (database != null) await database.close();
    }
  }

  Future<void> _verifyHeader(File file, String description) async {
    if (!await file.exists()) {
      throw DatabaseSnapshotException('$description file does not exist.');
    }
    if (await file.length() < 100) {
      throw DatabaseSnapshotException(
        '$description is empty or truncated.',
      );
    }

    final handle = await file.open(mode: FileMode.read);
    try {
      final header = await handle.read(_sqliteHeader.length);
      if (!_bytesEqual(header, _sqliteHeader)) {
        throw DatabaseSnapshotException(
          '$description has an invalid SQLite header.',
        );
      }
    } finally {
      await handle.close();
    }
  }

  Future<void> _rejectPendingSidecars(
    File file,
    String journalMode,
  ) async {
    final wal = File('${file.path}-wal');
    if (await wal.exists() && await wal.length() > 0) {
      throw DatabaseSnapshotException(
        journalMode == 'wal'
            ? 'WAL data remains after checkpoint; no snapshot was created.'
            : 'A non-empty WAL sidecar exists; no snapshot was created.',
      );
    }
    final journal = File('${file.path}-journal');
    if (await journal.exists() && await journal.length() > 0) {
      throw const DatabaseSnapshotException(
        'A non-empty rollback journal remains; no snapshot was created.',
      );
    }
  }

  Future<void> _rejectCandidateSidecars(File candidate) async {
    for (final suffix in _sidecarSuffixes) {
      if (await File('${candidate.path}$suffix').exists()) {
        throw DatabaseSnapshotException(
          'Snapshot has a $suffix sidecar and is not self-contained.',
        );
      }
    }
  }

  Future<void> _deleteGeneratedSidecars(String filePath) async {
    for (final suffix in _sidecarSuffixes) {
      final sidecar = File('$filePath$suffix');
      if (await sidecar.exists()) {
        if (suffix == '-wal' || suffix == '-journal') {
          if (await sidecar.length() > 0) {
            throw DatabaseSnapshotException(
              'A non-empty staged $suffix sidecar remains.',
            );
          }
        }
        await sidecar.delete();
      }
    }
  }

  Future<(Directory?, List<_MovedFile>)> _moveLiveFilesToRollback(
    int token,
  ) async {
    final files = [
      File(databasePath),
      for (final suffix in _sidecarSuffixes) File('$databasePath$suffix'),
    ];
    final existing = <File>[];
    for (final file in files) {
      if (await file.exists()) existing.add(file);
    }
    if (existing.isEmpty) return (null, <_MovedFile>[]);

    final rollback = Directory(
      path.join(
        path.dirname(databasePath),
        'khata_flow_rollback_$token',
      ),
    );
    if (await rollback.exists()) {
      throw DatabaseSnapshotException(
        'Rollback directory already exists: ${rollback.path}',
      );
    }
    await rollback.create();
    final moved = <_MovedFile>[];
    try {
      for (final file in existing) {
        final destination = File(path.join(rollback.path, path.basename(file.path)));
        await file.rename(destination.path);
        moved.add(_MovedFile(file, destination));
      }
    } catch (error) {
      await _restoreMovedFiles(moved);
      if (await rollback.exists() &&
          (await rollback.list().toList()).isEmpty) {
        await rollback.delete();
      }
      throw DatabaseSnapshotException(
        'Could not preserve the current database for rollback: $error',
      );
    }
    return (rollback, moved);
  }

  Future<void> _restoreMovedFiles(List<_MovedFile> moved) async {
    for (final entry in moved.reversed) {
      if (await entry.rollback.exists()) {
        await entry.rollback.rename(entry.original.path);
      }
    }
  }

  Future<void> _deleteFileIfPresent(File file) async {
    if (await file.exists()) await file.delete();
  }

  int _checkpointValue(Map<String, Object?> row, String name) {
    final value = row[name];
    if (value is! num) {
      throw DatabaseSnapshotException(
        'SQLite checkpoint result did not contain "$name".',
      );
    }
    return value.toInt();
  }

  Object? _singleValue(List<Map<String, Object?>> rows, String name) {
    if (rows.length != 1 || rows.single.length != 1) {
      throw DatabaseSnapshotException(
        'SQLite did not return a single "$name" value.',
      );
    }
    return rows.single.values.single;
  }

  bool _bytesEqual(List<int> first, List<int> second) {
    if (first.length != second.length) return false;
    for (var index = 0; index < first.length; index++) {
      if (first[index] != second[index]) return false;
    }
    return true;
  }
}

class _MovedFile {
  const _MovedFile(this.original, this.rollback);

  final File original;
  final File rollback;
}
