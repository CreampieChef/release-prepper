import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:release_prepper/feature/photosets/photosets_controller.dart';
import 'package:release_prepper/feature/release/release.dart';
import 'package:release_prepper/feature/release/release_fields.dart';
import 'package:release_prepper/feature/release/release_store.dart';
import 'package:release_prepper/feature/release/release_type.dart';
import 'package:release_prepper/feature/release/tracker.dart';
import 'package:release_prepper/feature/screenshots/images.dart';
import 'package:release_prepper/feature/screenshots/images_store.dart';
import 'package:release_prepper/feature/tab/tab_manager.dart';
import 'package:release_prepper/service/native_tools/ffmpeg.dart';
import 'package:release_prepper/service/photosets/converter.dart';
import 'package:release_prepper/service/photosets/directory_reader.dart';
import 'package:release_prepper/service/photosets/display_name.dart';
import 'package:release_prepper/service/photosets/photoset_scanner.dart';

import 'fake_tool_log.dart';
import 'test_photo.dart';
import 'test_runner.dart';

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('release_prepper_test');
  });

  tearDown(() {
    directory.deleteSync(recursive: true);
  });

  const converter = PhotosetConverter();

  String sourcePath() => p.join(directory.path, 'source');
  String backupPath() => converter.backupPath(sourcePath());

  // A set as a folder, which is one of the two forms a pack can be in. The set
  // folder is made first, because the fixture is the source, not the release.
  void writePhoto(String setName, String name, int width, int height) {
    final set = p.join(sourcePath(), setName);
    Directory(set).createSync(recursive: true);
    File(p.join(set, name)).writeAsBytesSync(pngPhoto(width, height));
  }

  // A set as an archive, and the bytes the fixture wrote so the test can say
  // the file the run left in the backup is still those bytes. The fixture is
  // written with the package because the point of it is that a source archive
  // may have compression, which is the case the run decodes
  // (`ai/photoset_pack.md` §11); the assertions are about what the run writes,
  // not about what the package read.
  List<int> writeArchive(
    String setName,
    Map<String, List<int>> photos, {
    bool deflated = false,
  }) {
    Directory(sourcePath()).createSync(recursive: true);

    final archive = Archive();

    for (final photo in photos.entries) {
      final entry = ArchiveFile.bytes(photo.key, photo.value);

      if (!deflated) {
        entry.compression = CompressionType.none;
      }

      archive.add(entry);
    }

    final bytes = ZipEncoder().encode(archive);
    File(p.join(sourcePath(), setName)).writeAsBytesSync(bytes);

    return bytes;
  }

  // The items, as the feature gives them to the run: the path the app records
  // each one by, and the name the display rule gives it (`ai/photoset_pack.md`
  // §2), in the order the app holds the items in.
  List<ConversionItem> items(List<String> paths) => [
    for (final path in paths)
      ConversionItem(itemPath: path, displayName: photosetDisplayName(path)),
  ];

  Future<ConversionResult> run(
    List<String> paths, {
    List<ConversionProgress>? reports,
  }) => converter.convert(
    sourcePath(),
    items(paths),
    onProgress: reports == null ? (_) {} : reports.add,
  );

  // The entries of an archive the run wrote, read back through the package the
  // scan uses, so the test says what the file is rather than what the run
  // meant.
  List<ArchiveFile> entriesOf(String name) {
    final stream = InputFileStream(p.join(sourcePath(), name));

    try {
      return ZipDecoder().decodeStream(stream).files;
    } finally {
      stream.closeSync();
    }
  }

  PhotosetController testController(
    Release release,
    ImagesStore store,
    TabManager tabManager,
    String tabId,
  ) => PhotosetController(
    release: release,
    scanner: PhotosetScanner(readers: [const DirectoryPhotosetReader()]),
    converter: converter,
    // The conversion writes no image, so the tool is never called here; it is
    // given because the controller takes its dependencies rather than building
    // them (rule 4).
    ffmpeg: Ffmpeg(runner: testRunner()),
    store: store,
    releaseStore: ReleaseStore(),
    tabManager: tabManager,
    tabId: tabId,
    log: FakeToolLog(),
  );

  Release testRelease(String source) => Release(
    name: 'x',
    directoryPath: directory.path,
    tracker: Tracker.pornolab,
    releaseType: ReleaseType.photosetPack,
    source: source,
    fields: FieldValues(),
    items: [],
  );

  // The kind rule, because the run converts a pack as the filesystem says it
  // is, not as a name says it is (`ai/photoset_pack.md` §11).
  test('the kind is what the entry is, not what its name says', () {
    Directory(sourcePath()).createSync(recursive: true);
    Directory(p.join(sourcePath(), 'set01.zip')).createSync();
    File(p.join(sourcePath(), 'set02.zip')).writeAsBytesSync([1, 2, 3]);
    File(p.join(sourcePath(), 'notes.txt')).writeAsBytesSync([1, 2, 3]);

    expect(
      converter.kindOf(p.join(sourcePath(), 'set01.zip')),
      ContainerKind.folder,
    );
    expect(
      converter.kindOf(p.join(sourcePath(), 'set02.zip')),
      ContainerKind.archive,
    );
    expect(converter.kindOf(p.join(sourcePath(), 'notes.txt')), null);
  });

  test('the direction is what all the items are', () {
    Directory(sourcePath()).createSync(recursive: true);
    Directory(p.join(sourcePath(), 'set01')).createSync();
    File(p.join(sourcePath(), 'set02.zip')).writeAsBytesSync([1, 2, 3]);

    expect(converter.packKind(sourcePath(), ['set01']), PackKind.folders);
    expect(converter.packKind(sourcePath(), ['set02.zip']), PackKind.archives);
    expect(
      converter.packKind(sourcePath(), ['set01', 'set02.zip']),
      PackKind.mixed,
    );

    // Nothing has a kind, so there is nothing to decide and nothing to draw.
    expect(converter.packKind(sourcePath(), ['set03']), null);
  });

  // A pack of folders is written as archives, and every entry is stored: the
  // photos are already compressed, so a stored archive is the same bytes with
  // nothing done to them (`ai/photoset_pack.md` §11).
  test('a pack of folders is written as stored archives', () async {
    writePhoto('set01', 'b.png', 100, 100);
    writePhoto('set01', 'a.png', 400, 150);

    final result = await run(['set01']) as ConversionSuccess;

    // The path the user picked is the folder the run writes, and the originals
    // are where the run put them (`ai/photoset_pack.md` §11).
    expect(Directory(sourcePath()).existsSync(), isTrue);
    expect(Directory(backupPath()).existsSync(), isTrue);
    expect(result.backupPath, backupPath());

    final entries = entriesOf('set01.zip');

    // The order is the order a file manager shows a folder by, which is by name
    // (`ai/photoset_pack.md` §4).
    expect(entries.map((entry) => entry.name), ['a.png', 'b.png']);
    expect(
      entries.every((entry) => entry.compression == CompressionType.none),
      isTrue,
    );
    expect(entries.first.size, pngPhoto(400, 150).length);

    // The original files are not modified: what the backup holds is still what
    // was written there.
    expect(
      File(p.join(backupPath(), 'set01', 'a.png')).readAsBytesSync(),
      pngPhoto(400, 150),
    );
  });

  // The name the run writes is the display rule's name with the extension of
  // the form it became, and the part after the dot in a date is not an
  // extension, so the whole name is what is on disk (`ai/photoset_pack.md` §2).
  test('a set named with a date is packed under its whole name', () async {
    const name = '[oopsfamily.com] - 2023.11.10 - Chloe Rose (x160)';

    writePhoto(name, 'a.png', 100, 100);

    final result = await run([name]) as ConversionSuccess;

    expect(result.items.single.convertedPath, '$name.zip');
    expect(entriesOf('$name.zip').map((entry) => entry.name), ['a.png']);
  });

  // A pack of archives is written as folders, and an entry with compression is
  // decoded rather than copied as it was (`ai/photoset_pack.md` §11).
  test(
    'a pack of archives is unpacked, and a deflated entry is decoded',
    () async {
      final fixture = writeArchive('set01.zip', {
        'a.png': pngPhoto(100, 100),
      }, deflated: true);

      final result = await run(['set01.zip']) as ConversionSuccess;

      // The folder is named by the display rule, and that name is the item path
      // after the run (`ai/photoset_pack.md` §2, §11).
      expect(result.items.single.convertedPath, 'set01');
      expect(
        File(p.join(sourcePath(), 'set01', 'a.png')).readAsBytesSync(),
        pngPhoto(100, 100),
      );
      expect(
        File(p.join(backupPath(), 'set01.zip')).readAsBytesSync(),
        fixture,
      );
    },
  );

  // Only what the scan counts as a photo is written, so a file outside the
  // extension list and an entry in a folder inside an archive are not part of
  // the item (`ai/photoset_pack.md` §4, §9).
  test('what the run does not count as a photo is not written', () async {
    writePhoto('set01', 'a.png', 100, 100);
    File(p.join(sourcePath(), 'set01', 'notes.txt'))
        .writeAsBytesSync([1, 2, 3]);

    await run(['set01']);

    expect(entriesOf('set01.zip').map((entry) => entry.name), ['a.png']);
    expect(
      File(p.join(sourcePath(), 'set01', 'notes.txt')).existsSync(),
      isFalse,
    );
  });

  // An entry that has no content is reported for that entry, and the set itself
  // is still the folder it is: a run does not fail an item for one file
  // (`ai/photoset_pack.md` §4).
  test('an entry with no content is reported for that entry', () async {
    writeArchive('set01.zip', {'a.png': const []});

    final result = await run(['set01.zip']) as ConversionSuccess;

    expect(result.items.single.converted, isTrue);
    expect(Directory(p.join(sourcePath(), 'set01')).existsSync(), isTrue);
    expect(result.items.single.notWritten.single.name, 'a.png');
    expect(result.items.single.notWritten.single.error, isNotNull);
  });

  test('a second run is refused because the name is taken', () async {
    writePhoto('set01', 'a.png', 100, 100);

    await run(['set01']);

    final second = await run(['set01']) as ConversionFailure;

    // Nothing is written for a name that is taken, so the pack is as the first
    // run left it and there is no second backup (`ai/photoset_pack.md` §11).
    expect(second.kind, ConversionFailureKind.backupExists);
    expect(File(p.join(sourcePath(), 'set01.zip')).existsSync(), isTrue);
    expect(Directory(p.join(backupPath(), 'set01')).existsSync(), isTrue);
    expect(
      File(p.join(directory.path, 'source${PhotosetConverter.backupSuffix}'))
          .existsSync(),
      isFalse,
    );
    expect(
      Directory(
        p.join(
          directory.path,
          'source${PhotosetConverter.backupSuffix}${PhotosetConverter.backupSuffix}',
        ),
      ).existsSync(),
      isFalse,
    );
  });

  // The count the run reports is what it wrote, so an item it could not convert
  // does not move it (`ai/picking.md` §7, `ai/upload_images.md`).
  test('the run reports what it wrote, not what it looked at', () async {
    writePhoto('set01', 'a.png', 100, 100);

    final reports = <ConversionProgress>[];
    final result =
        await run(['set01', 'set02'], reports: reports) as ConversionSuccess;

    expect(reports.first.done, 0);
    expect(reports.first.total, 2);
    expect(reports.first.item, isNull);

    expect(reports[1].done, 1);
    expect(reports[1].item!.converted, isTrue);

    // The item that is not in the folder is reported, because the run cannot
    // answer for itself what a name that is not there is.
    expect(reports[2].done, 1);
    expect(reports[2].item!.error, isNotNull);
    expect(result.items.last.converted, isFalse);
  });

  // The controller's half: the item path is the ID the records link to, so the
  // run moves it and the records that point at it move with it
  // (`ai/release_structure.md` §4).
  test('the run moves the item and the records that point at it', () async {
    writePhoto('set01', 'a.png', 100, 100);

    final store = ImagesStore();
    final tabManager = TabManager();
    final release = testRelease(sourcePath());
    release.items.add(
      ReleaseItem(path: 'set01', type: 'photoset', fields: FieldValues()),
    );

    final tabId = tabManager.addReleaseEditor(release);

    await store.save(
      directory.path,
      ImagesManifest(
        images: [
          ImageRecord(
            item: 'set01',
            kind: ImageKind.photo,
            file: 'set01/a.png',
            urls: const {},
          ),
        ],
      ),
    );

    final controller = testController(release, store, tabManager, tabId);

    await controller.convert(onProgress: (_) {});

    expect(release.items.single.path, 'set01.zip');

    final manifest = await store.load(directory.path);
    expect(manifest.images.single.item, 'set01.zip');
    expect(manifest.images.single.file, 'set01/a.png');

    expect(tabManager.tabs.single.hasUnsavedChanges, isTrue);
  });

  // A run that converted nothing changed nothing, so nothing is written and the
  // tab is not marked.
  test('a run that wrote nothing marks nothing', () async {
    Directory(sourcePath()).createSync();

    final store = ImagesStore();
    final tabManager = TabManager();
    final release = testRelease(sourcePath());
    release.items.add(
      ReleaseItem(path: 'set01', type: 'photoset', fields: FieldValues()),
    );

    final tabId = tabManager.addReleaseEditor(release);

    final controller = testController(release, store, tabManager, tabId);

    final result =
        await controller.convert(onProgress: (_) {}) as ConversionSuccess;

    expect(result.items.single.converted, isFalse);
    expect(release.items.single.path, 'set01');
    expect(File(store.filePath(directory.path)).existsSync(), isFalse);
    expect(tabManager.tabs.single.hasUnsavedChanges, isFalse);
  });
}
