// ABOUTME: Widget tests for exporting and importing a JSON backup from SettingsScreen.
// ABOUTME: Replaces the share sheet and file picker at their platform interfaces with hand-written fakes.

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermit_prov_app/core/di/app_services.dart';
import 'package:hermit_prov_app/features/settings/settings_screen.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';

class _FakeShare extends SharePlatform {
  ShareParams? shared;

  @override
  Future<ShareResult> share(ShareParams params) async {
    shared = params;
    return const ShareResult('ok', ShareResultStatus.success);
  }
}

// A file with no local path, like the content URIs Android can return.
final class _PickedFile extends PlatformFile {
  _PickedFile(this.bytes);

  final Uint8List bytes;

  @override
  String get name => 'backup.json';

  @override
  Uri get uri => Uri.parse('content://backups/backup.json');

  @override
  XFile get xFile => XFile.fromData(bytes);

  @override
  int? lengthSync() => bytes.length;

  @override
  Future<int?> length() async => bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => bytes;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}

class _FakePicker extends FilePickerPlatform {
  PlatformFile? file;
  PlatformException? error;
  FileType? requestedType;
  List<String>? requestedExtensions;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    dynamic Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    requestedType = type;
    requestedExtensions = allowedExtensions;
    if (error != null) throw error!;
    return file;
  }
}

Uint8List _backup() => utf8.encode(
      jsonEncode({
        'schemaVersion': 1,
        'exportedAt': '2026-01-02T03:04:05.000Z',
        'customPrompts': <Object>[],
        'journalEntries': [
          {
            'id': 'entry-1',
            'body': 'Café “notes” 🦀',
            'createdAt': '2026-01-02T03:04:05.000Z',
            'updatedAt': '2026-01-02T03:04:05.000Z',
            'drillId': null,
          },
        ],
        'drillSettings': <String, Object>{},
        'preferences': <String, Object>{},
      }),
    );

void main() {
  // SharePlus.instance keeps the first platform it sees, so one fake serves every test.
  final share = _FakeShare();
  SharePlatform.instance = share;

  late _FakePicker picker;

  setUp(() {
    share.shared = null;
    picker = _FakePicker();
    FilePickerPlatform.instance = picker;
  });

  Future<AppServices> tapTile(WidgetTester tester, String title) async {
    final services = AppServices.withInMemory(
      child: const MaterialApp(home: SettingsScreen()),
    );
    await tester.pumpWidget(services);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text(title), 200);
    await tester.ensureVisible(find.text(title));
    await tester.pumpAndSettle();
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    return services;
  }

  testWidgets('export shares one dated JSON backup', (tester) async {
    await tapTile(tester, 'Export Data');

    final params = share.shared!;
    expect(
      params.fileNameOverrides!.single,
      matches(r'^hermit_prov_backup_\d{4}-\d{2}-\d{2}\.json$'),
    );
    final file = params.files!.single;
    expect(file.mimeType, 'application/json');
    final json = jsonDecode(utf8.decode(await file.readAsBytes())) as Map<String, dynamic>;
    expect(json['schemaVersion'], 1);
    expect(find.text('Backup exported.'), findsOneWidget);
  });

  testWidgets('import asks for JSON and restores a file that has no local path', (tester) async {
    picker.file = _PickedFile(_backup());

    final services = await tapTile(tester, 'Import Data');

    expect(picker.requestedType, FileType.custom);
    expect(picker.requestedExtensions, ['json']);
    final entries = await services.journalRepository.getEntries();
    expect(entries.single.body, 'Café “notes” 🦀');
    expect(find.text('Restored: 1 journal entries.'), findsOneWidget);
  });

  testWidgets('cancelling import changes and reports nothing', (tester) async {
    final services = await tapTile(tester, 'Import Data');

    expect(picker.requestedType, FileType.custom);
    expect(await services.journalRepository.getEntries(), isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('import reports a file that is not a backup', (tester) async {
    picker.file = _PickedFile(utf8.encode('not json'));

    await tapTile(tester, 'Import Data');

    expect(find.text('Import failed: invalid backup file.'), findsOneWidget);
  });

  testWidgets('import reports a picker failure', (tester) async {
    picker.error = PlatformException(code: 'read_failed');

    await tapTile(tester, 'Import Data');

    expect(find.textContaining('Import failed: PlatformException'), findsOneWidget);
  });
}
