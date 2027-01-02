import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import 'package:release_prepper/feature/photosets/photosets_controller.dart';
import 'package:release_prepper/feature/photosets/photoset_group.dart';
import 'package:release_prepper/feature/photosets/photoset_list_section.dart';
import 'package:release_prepper/feature/photosets/photoset_scan_action.dart';
import 'package:release_prepper/feature/photosets/photoset_section.dart';
import 'package:release_prepper/feature/progress_row.dart';
import 'package:release_prepper/feature/progress/progress_controller.dart';
import 'package:release_prepper/feature/progress/run_kind.dart';
import 'package:release_prepper/feature/release/release.dart';
import 'package:release_prepper/feature/release/release_fields.dart';
import 'package:release_prepper/feature/release/release_store.dart';
import 'package:release_prepper/feature/release/release_type.dart';
import 'package:release_prepper/feature/release/tracker.dart';
import 'package:release_prepper/feature/section_title.dart';
import 'package:release_prepper/feature/tab/tab_manager.dart';
import 'package:release_prepper/l10n/app_localizations.dart';
import 'package:release_prepper/feature/screenshots/images.dart';
import 'package:release_prepper/feature/screenshots/images_store.dart';
import 'package:release_prepper/service/images/image_dimensions.dart';
import 'package:release_prepper/service/images/masonry.dart';
import 'package:release_prepper/service/logging/tool_log.dart';
import 'package:release_prepper/service/logging/tool_log_entry.dart';
import 'package:release_prepper/service/native_tools/ffmpeg.dart';
import 'package:release_prepper/service/native_tools/tool_runner.dart';
import 'package:release_prepper/service/photosets/converter.dart';
import 'package:release_prepper/service/photosets/directory_reader.dart';
import 'package:release_prepper/service/photosets/photoset_picker.dart';
import 'package:release_prepper/service/photosets/photoset_scanner.dart';

import 'fake_tool_log.dart';
import 'test_photo.dart';
import 'test_runner.dart';
import 'test_waits.dart';

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('release_prepper_test');
  });

  tearDown(() {
    directory.deleteSync(recursive: true);
  });

  // The service the feature is given by the app's providers. A test that
  // asserts where a run put a file uses its rule for the backup path, so the
  // test and the run cannot disagree about the name.
  const converter = PhotosetConverter();

  // A photo fixture: the shared header, written as a file inside a set folder.
  void writePhoto(String setName, String name, int width, int height) {
    File(p.join(directory.path, setName, name))
        .writeAsBytesSync(pngPhoto(width, height));
  }

  // A photo under a folder, so the source and the release directory are not the
  //
  // same place.
  void writePhotoAt(
    String folder,
    String name, [
    int width = 100,
    int height = 100,
  ]) {
    final set = Directory(p.join(directory.path, folder));
    set.createSync(recursive: true);
    File(p.join(set.path, name)).writeAsBytesSync(pngPhoto(width, height));
  }

  // A file with a photo extension and a header the reader does not understand:
  //
  // it is counted as a photo and reported, and the grid lays its tile out as a
  //
  // square.
  void writeRawAt(String folder, String name, List<int> bytes) {
    final set = Directory(p.join(directory.path, folder));
    set.createSync(recursive: true);
    File(p.join(set.path, name)).writeAsBytesSync(bytes);
  }

  // The size a photo has is the bytes the fixture wrote, so the total a test
  //
  // expects is the sum of the fixtures it wrote rather than a number written
  //
  // out.
  String totalOf(List<List<int>> fixtures) =>
      '${fixtures.fold(0, (total, bytes) => total + bytes.length)}';

  Release testRelease(
    String source, {
    ReleaseType releaseType = ReleaseType.photosetPack,
  }) => Release(
    name: 'x',
    directoryPath: directory.path,
    tracker: Tracker.pornolab,
    releaseType: releaseType,
    source: source,
    fields: FieldValues(),
    items: [],
  );

  PhotosetController testController(
    Release release,
    ImagesStore store,
    TabManager tabManager,
    String tabId, {
    List<PhotosetReader>? readers,
    _FakeFfmpeg? ffmpeg,
    ToolLog? log,
    PhotosetConverter? convertService,
  }) => PhotosetController(
    release: release,
    scanner: PhotosetScanner(
      readers: readers ?? [const DirectoryPhotosetReader()],
    ),
    converter: convertService ?? converter,
    ffmpeg: ffmpeg ?? _FakeFfmpeg(),
    store: store,
    releaseStore: ReleaseStore(),
    tabManager: tabManager,
    tabId: tabId,
    log: log ?? FakeToolLog(),
  );

  // The options a test that is not about the popup passes to the rule: the
  //
  // count the curve gives for the total, the division per set, and the extremes
  //
  // not asked for — the answer `confirmPick` gives the popup, so a controller
  //
  // test and a widget test that compare the same fixture get the same picks.
  PickOptions defaultOptions(int total) => PickOptions(
    count: PhotosetPicker.initialCount(total),
    strategy: PickStrategy.perSet,
    includeExtremes: false,
  );

  // The state the three places the feature draws read is built by the editor,
  // so
  //
  // a test builds it the way the editor does. The write path and the notice are
  //
  // given here rather than to a widget, because the runs are in the state now.
  PhotosetState testState(
    Release release, {
    List<PhotosetReader>? readers,
    _FakeFfmpeg? ffmpeg,
    PhotosetConverter? converter,
    void Function(Map<String, String> values) onApplyValues = discardValues,
    void Function() onImagesChanged = discardNotice,
  }) {
    final tabManager = TabManager();
    final tabId = tabManager.addReleaseEditor(release);

    final progress = ProgressController();

    final state = PhotosetState(
      controller: testController(
        release,
        ImagesStore(),
        tabManager,
        tabId,
        readers: readers,
        ffmpeg: ffmpeg,
        convertService: converter,
      ),
      progress: progress,
      onApplyValues: onApplyValues,
      onImagesChanged: onImagesChanged,
    );

    addTearDown(state.dispose);
    addTearDown(progress.dispose);

    return state;
  }

  // A test that shows a photoset builds the three widgets the editor places,
  // with
  //
  // the state they read: the scan action at the end of the Source folder
  // section,
  //
  // the list for the type that has one, and the section showing the pictures. A
  //
  // test that changes the state itself rather than running the feature calls
  // this
  //
  // again to make the drawing read the state it changed.
  Future<void> openPhotosets(WidgetTester tester, PhotosetState state) async {
    final type = state.controller.release.releaseType;

    // The widgets read the runs state for the rows they draw, so it is in the
    // scope, as it is in the app. It is given as a value: the state owns it, so
    // the provider must not dispose it.
    await tester.pumpWidget(
      ChangeNotifierProvider<ProgressController>.value(
        value: state.progress,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PhotosetScanAction(state: state),
                  if (type == ReleaseType.photosetPack) ...[
                    PhotosetListSection(state: state),
                  ],
                  PhotosetSection(state: state),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // The scan and the pick are async, and the widget does not hand out their
  // future, so a test that clicks one has to wait for it. Waiting for a fixed
  // time is what made these tests fail when the whole suite ran at once: under
  // load the run did not finish in time. So the wait is on what the run shows,
  // with a bound, and a run that does not finish within it fails rather than
  // passing by luck. The waits are the shared ones in `test/test_waits.dart`.
  //
  // A test that looks at what a run shows while it is going — a row that is
  // only drawn while the run is running — waits on what the run reports, so it
  // uses the finder wait on its own. Such a test still has to wait for the end
  // before it returns, because the fixture is removed at teardown and a run
  // still reading it throws afterwards. A test that needs the run to be over
  // cannot wait for the first thing the run draws, because a run draws those
  // before it ends: it waits for the end, which is what `scanAndWait`,
  // `confirmPick` and `waitUntilRunEnd` do. All of these only work inside
  // `runAsync`, because the scan reads on another isolate and the event loop is
  // only real there.
  Future<void> clickAndWait(
    WidgetTester tester,
    Finder trigger,
    Finder until,
  ) async {
    await tester.runAsync(() async {
      await tapInView(tester, trigger);

      await waitUntilFound(tester, until);
    });
  }

  // The end of a run is the point Pick gains its action, because Pick is
  //
  // disabled until a scan has run, and it is the point the row for a run stops
  //
  // being drawn and the values the run counted are handed to the write path. So
  //
  // waiting for that action is waiting for the whole run: a test that waits for
  //
  // the first thing a run draws would still have the run going when it asserts
  //
  // the rest of it, and a run that is still reading the fixture throws after
  //
  // the test has completed, because the fixture is removed at teardown.
  Future<void> waitUntilRunEnd(WidgetTester tester) async {
    await waitUntil(
      tester,
      () =>
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey('photosetPickButton')),
              )
              .onPressed !=
          null,
      'the end of the scan, which is Pick gaining its action',
    );
  }

  // A test that needs a run to be over — because what it asserts next is what
  //
  // the run does at its end, or because it clicks a button that only works
  //
  // after the run — waits for the end itself, not for the first thing the run
  //
  // shows. Both this and the finder wait only work inside `runAsync`, because
  // the
  //
  // scan reads on another isolate and the event loop is only real there.
  Future<void> scanAndWait(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.tap(find.text('Scan'));

      await waitUntilRunEnd(tester);
    });
  }

  // Pick now asks the popup first, so a test that wants the run to happen has
  //
  // to answer it. These tests are not about the popup, so the helper answers
  //
  // with what the popup opened with — the count and the strategy — and with the
  //
  // extremes off, because a test that is not about the extremes builds a
  //
  // fixture with no dimensions, and the extremes are the only part of the rule
  //
  // that reads them. Answering with them on would pick photos the fixture
  //
  // cannot describe, so the answer the helper gives is the one `defaultOptions`
  //
  // describes, and the numbers a widget test compares are the run's own.
  //
  // `confirmPick` answers for the run and then waits for its end rather than
  // for anything the run shows while it goes, because a test that is not about
  // the list has nothing to look at while a run works: the end of the run is
  // the point the values the run wrote are handed to the write path — which is
  // what the tests that compare a run's numbers read.
  Future<void> confirmPick(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('pickExtremesCheckbox')));
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('pickConfirmButton')));

      await waitUntilRunEnd(tester);
    });
  }

  // A line of the list of sets: found by the item's path, not by the name the
  // line is drawn with, because two items whose display names collide are still
  // two sets (`ai/photoset_pack.md` §4), and the count its right column says.
  Finder lineFor(String set, int picked, int total) => find.descendant(
    of: find.byKey(ValueKey(('setLine', set))),
    matching: find.text('$picked / $total'),
  );

  // The picked folder. A conversion writes the new containers at this same
  // path, so the path the release records does not change and the test that
  // asserts where the run put things uses the same name the release holds
  // (`ai/photoset_pack.md` §11).
  String sourcePath() => p.join(directory.path, 'source');

  // Where the run puts the originals, by the service's own rule rather than a
  //
  // name the test writes out.
  String backupPath() => converter.backupPath(sourcePath());

  // An item the app holds without a scan producing it, because the state can
  // hold an item from a scan whose folder was removed afterwards — that is a
  // state the app can be in, and a run is what reports it
  // (`ai/photoset_pack.md` §4).
  ReleaseItem testItem(String path) =>
      ReleaseItem(path: path, type: 'photoset', fields: FieldValues());

  // The end of a conversion run. A scan's end is Pick gaining its action and a
  // pick's is the values reaching the write path, but a conversion has nothing
  // that appears only at its end: its row is drawn while it goes, and a message
  // is shown only when the run could not do something. So the end is the runs
  // state having no entry for it, which is what the row and the button are
  // drawn from. The run writes on another isolate and the fixture is removed at
  // teardown, so a test that asserts what a run leaves behind has to reach the
  // end first, and all of this only works inside `runAsync`.
  Future<void> waitUntilConvertEnd(
    WidgetTester tester,
    PhotosetState state,
  ) async {
    await waitUntil(
      tester,
      () =>
          state.progress.entryFor(state.releasePath, RunKind.photosetConvert) ==
          null,
      'the end of the conversion',
    );
  }

  // A test that wants a conversion to happen, rather than to look at one while
  // it goes, taps the button and waits for its end. The run is what changes the
  // pack, so a test that asserts what a run leaves behind waits for the end and
  // then draws the frame that shows it.
  Future<void> convertAndWait(WidgetTester tester, PhotosetState state) async {
    await tester.runAsync(() async {
      await tapInView(
        tester,
        find.byKey(const ValueKey('photosetConvertButton')),
      );

      await waitUntilConvertEnd(tester, state);
    });

    await tester.pump();
  }

  // The controller records the items, because an item is what the scan
  //
  // produces, and returns the values for the editor's single write path.
  test(
    'the scan records the items and returns the values for the editor',
    () async {
      Directory(p.join(directory.path, 'set01')).createSync();
      writePhoto('set01', 'a.png', 100, 100);
      writePhoto('set01', 'b.png', 400, 150);

      final tabManager = TabManager();
      final release = testRelease(directory.path);
      final tabId = tabManager.addReleaseEditor(release);

      final controller = testController(
        release,
        ImagesStore(),
        tabManager,
        tabId,
      );

      final result = await controller.scan(
        onProgress: discardScanProgress,
      ) as PhotosetSuccess;

      expect(release.items.single.path, 'set01');
      expect(release.items.single.type, 'photoset');
      expect(release.items.single.fields.value('photoCount'), '2');

      expect(result.values, {
        'photosetCount': '1',
        'totalPhotoCount': '2',
        'totalSize': totalOf([pngPhoto(100, 100), pngPhoto(400, 150)]),
        'minResolution': '100x100',
        'maxResolution': '400x150',
      });

      expect(tabManager.tabs.single.hasUnsavedChanges, isTrue);
    },
  );

  // A single photoset is the source itself, so the scan records one item named
  //
  // by the source, and the values it returns are the names this type has: the
  //
  // formats, and no count of sets because there is only one
  //
  // (`ai/single_photoset.md` §3, §5).
  test('a single photoset is the source itself, and its values are the names it has', () async {
    writePhotoAt('set01', 'a.jpg', 100, 100);
    writePhotoAt('set01', 'b.png', 400, 150);

    final tabManager = TabManager();
    final release = testRelease(
      p.join(directory.path, 'set01'),
      releaseType: ReleaseType.singlePhotoset,
    );
    final tabId = tabManager.addReleaseEditor(release);

    final controller = testController(
      release,
      ImagesStore(),
      tabManager,
      tabId,
    );

    final result = await controller.scan(
      onProgress: discardScanProgress,
    ) as PhotosetSuccess;

    expect(release.items.single.path, 'set01');
    expect(release.items.single.fields.value('photoCount'), '2');

    expect(result.values, {
      'totalPhotoCount': '2',
      'totalSize': totalOf([pngPhoto(100, 100), pngPhoto(400, 150)]),
      'minResolution': '100x100',
      'maxResolution': '400x150',
      'imageFormats': 'jpg, png',
    });
  });

  // The scan counts the formats for every photoset type, but a value for a name
  //
  // the type does not have is stored and never shown, so it is not written
  //
  // (`ai/single_photoset.md` §3).
  test('a value for a name the type does not have is not written', () async {
    writePhotoAt('set01', 'a.jpg', 100, 100);

    final tabManager = TabManager();
    final release = testRelease(directory.path);
    final tabId = tabManager.addReleaseEditor(release);

    final controller = testController(
      release,
      ImagesStore(),
      tabManager,
      tabId,
    );

    final result = await controller.scan(
      onProgress: discardScanProgress,
    ) as PhotosetSuccess;

    expect(result.values.keys, [
      'photosetCount',
      'totalPhotoCount',
      'totalSize',
      'minResolution',
      'maxResolution',
    ]);
  });

  // A re-scan replaces the items, because the scan is what says what the source
  //
  // contains.
  test('a re-scan replaces the items', () async {
    Directory(p.join(directory.path, 'set01')).createSync();
    writePhoto('set01', 'a.png', 100, 100);

    final tabManager = TabManager();
    final release = testRelease(directory.path);
    final tabId = tabManager.addReleaseEditor(release);

    final controller = testController(
      release,
      ImagesStore(),
      tabManager,
      tabId,
    );

    await controller.scan(onProgress: discardScanProgress);

    // The source changed on disk: one set is gone and a loose file appeared.
    //
    // The re-scan is what notices, and it replaces what it recorded before.
    Directory(p.join(directory.path, 'set01')).deleteSync(recursive: true);
    Directory(p.join(directory.path, 'set02')).createSync();
    writePhoto('set02', 'a.png', 100, 100);
    File(p.join(directory.path, 'cover.png'))
        .writeAsBytesSync([0x89, 0x50, 0x4E, 0x47]);

    final result = await controller.scan(
      onProgress: discardScanProgress,
    ) as PhotosetSuccess;

    expect(release.items.map((item) => item.path), ['set02']);
    expect(result.skipped, ['cover.png']);
  });

  // What a run reports while it works is what the widgets show while it works,
  //
  // so the reports and the state they change are checked together here
  //
  // (`ai/photoset_pack.md` §4). The scan gives the total before it reads
  //
  // anything, because it decides what the entries are first, and the controller
  //
  // records an item at the report that names it.
  test('an item is recorded at the report that names it', () async {
    writePhotoAt('source/set01', 'a.png', 100, 100);
    writePhotoAt('source/set02', 'b.png', 100, 100);

    final tabManager = TabManager();
    final release = testRelease(p.join(directory.path, 'source'));
    final tabId = tabManager.addReleaseEditor(release);

    final controller = testController(
      release,
      ImagesStore(),
      tabManager,
      tabId,
    );

    // What the items are at each report: nothing at the report that only gives
    //
    // the total, then one set, then two.
    final seen = <List<String>>[];

    final reports = <List<int>>[];

    final result = await controller.scan(
      onProgress: (progress) {
        reports.add([progress.scanned, progress.total]);
        seen.add([for (final item in release.items) item.path]);
      },
    ) as PhotosetSuccess;

    expect(result.scan.sets.map((set) => set.path), ['set01', 'set02']);

    expect(reports, [
      [0, 2],
      [1, 2],
      [2, 2],
    ]);

    expect(seen, [
      [],
      ['set01'],
      ['set01', 'set02'],
    ]);
  });

  // The items are replaced at the report that only gives the total, so a scan
  //
  // that never gets there replaces nothing: a source that cannot be read is not
  //
  // evidence that it is empty.
  test('a scan that does not reach the reading replaces nothing', () async {
    writePhotoAt('source/set01', 'a.png', 100, 100);

    final tabManager = TabManager();
    final release = testRelease(p.join(directory.path, 'source'));
    final tabId = tabManager.addReleaseEditor(release);

    final controller = testController(
      release,
      ImagesStore(),
      tabManager,
      tabId,
    );

    await controller.scan(onProgress: discardScanProgress);

    expect(release.items.map((item) => item.path), ['set01']);

    // The source is gone, so the scan fails before it can name an item, and no
    //
    // report is made.
    Directory(p.join(directory.path, 'source')).deleteSync(recursive: true);

    final failed = await controller.scan(
      onProgress: discardScanProgress,
    ) as PhotosetFailure;

    expect(failed.kind, PhotosetFailureKind.sourceNotFound);
    expect(release.items.map((item) => item.path), ['set01']);
  });

  // What the scan could not read is recorded in the log with the reason. The
  // page names the photo, and a name is not a reason: a page shows the state
  // for a moment, and the log is where a run is read back from. Nothing is
  // written for what was read, because a real pack is tens of thousands of
  // photos.
  test('what the scan could not read is logged with the reason', () async {
    final log = FakeToolLog();

    Directory(p.join(directory.path, 'set01')).createSync();

    writePhoto('set01', 'read.png', 100, 100);

    // A header whose format is known but whose fields are not all there.
    File(p.join(directory.path, 'set01', 'unread.png'))
        .writeAsBytesSync([0x89, 0x50, 0x4E, 0x47]);

    final tabManager = TabManager();
    final release = testRelease(directory.path);
    final tabId = tabManager.addReleaseEditor(release);

    final controller = testController(
      release,
      ImagesStore(),
      tabManager,
      tabId,
      log: log,
    );

    await controller.scan(onProgress: discardScanProgress);

    // One entry: the photo that could not be read, and not the one that was.
    expect(log.entries, hasLength(1));

    final entry = log.entries.single.toJson();

    expect(entry['tool'], PhotosetController.scanLogName);
    expect(entry['stream'], ToolLogRead.readStream);
    expect(entry['input'], [directory.path, 'set01/unread.png']);
    expect(entry['error'], headerIsIncomplete);
  });

  // A container the reader cannot read at all is an item with a reason, not an
  // empty item with nothing said about it, and the names the page shows for a
  // moment are not what a run is read back from.
  test(
    'a container that could not be read is logged with what it failed with',
    () async {
      final log = FakeToolLog();

      File(p.join(directory.path, 'set01.zip')).writeAsStringSync('unreadable');

      final tabManager = TabManager();
      final release = testRelease(directory.path);
      final tabId = tabManager.addReleaseEditor(release);

      final controller = testController(
        release,
        ImagesStore(),
        tabManager,
        tabId,
        readers: [_UnreadableReader()],
        log: log,
      );

      await controller.scan(onProgress: discardScanProgress);

      expect(log.entries, hasLength(1));

      final entry = log.entries.single.toJson();

      expect(entry['input'], [directory.path, 'set01.zip']);
      expect(entry['error'], contains('cannot read this archive'));
    },
  );

  // The name a line draws is the display rule's, not the stored path, and the
  // part after a dot is an extension only when it is a format the app reads
  // (`ai/photoset_pack.md` §2), so a set named with a date is drawn with its
  // whole name.
  testWidgets('a line names a set named with a date in full', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    const name = '[oopsfamily.com] - 2023.11.10 - Chloe Rose (x160)';

    Directory(p.join(directory.path, name)).createSync();
    writePhoto(name, 'a.png', 100, 100);

    final state = testState(testRelease(directory.path));

    await openPhotosets(tester, state);
    await scanAndWait(tester);

    // The key is the item path, and the text is the name the rule gives it,
    // which for a folder is the name itself.
    expect(lineFor(name, 0, 1), findsOneWidget);
    expect(find.text(name), findsOneWidget);
  });

  // The section is its heading with its buttons and the rows the editor gives
  // it, and for the pack the header naming the list of sets, the row naming
  // each set the scan read (`ai/picking.md` §7). The line says the name the
  // display rule gives the item and the photos the run picked for it against
  // the count the scan took for it. What the run counted is a field value, so
  // it goes through the editor's write path rather than being written here, and
  // what the run could not take is reported rather than guessed at
  // (`ai/picking.md` §2).
  testWidgets('the section lists the sets the scan read', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    Directory(p.join(directory.path, 'set01')).createSync();
    writePhoto('set01', 'a.png', 100, 100);
    File(p.join(directory.path, 'cover.png'))
        .writeAsBytesSync([0x89, 0x50, 0x4E, 0x47]);

    final release = testRelease(directory.path);
    final applied = <Map<String, String>>[];
    final state = testState(
      release,
      onApplyValues: (values) => applied.add(values),
    );

    await openPhotosets(tester, state);

    // Nothing is shown before a scan: opening a release is a read and changes
    // nothing. A header naming a list is not drawn above an empty one, so what
    // the section says when it has read nothing takes the header's place
    // (`ai/picking.md` §7).
    expect(
      find.text('There are no photosets. Pick the folder and scan it.'),
      findsOneWidget,
    );
    expect(find.text('Photoset List'), findsNothing);

    // The wait is for the end of the run: the values and the report are what
    // the run does at its end, not what it draws while it reads the folder.
    await scanAndWait(tester);

    expect(find.text('Photoset List'), findsOneWidget);
    expect(lineFor('set01', 0, 1), findsOneWidget);

    // The values go through the editor's write path, not the section's.
    expect(applied.single['photosetCount'], '1');
    expect(applied.single['totalPhotoCount'], '1');

    // What the scan could not take is reported rather than guessed at.
    expect(find.text('Not photosets: cover.png'), findsOneWidget);
  });

  // A line appears while the scan is still reading the next set, so a root
  // with many sets shows what it has read rather than nothing until the run
  // ends (`ai/photoset_pack.md` §4). The reader here reads one set and then
  // waits, so the window between the two reports is the reader's own hold
  // rather than a guess at how long a run takes.
  testWidgets('a line appears while the scan is reading the next set', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    for (final set in ['set01', 'set02']) {
      writePhotoAt('source/$set', 'a.png', 100, 100);
    }

    final release = testRelease(p.join(directory.path, 'source'));
    final state = testState(release, readers: [_SlowReader(slow: 'set02')]);

    await openPhotosets(tester, state);

    await tester.runAsync(() async {
      await tester.tap(find.text('Scan'));

      // The count the row reports is what the scan can know before it reads
      // anything, so reaching it means the first set has been read and the
      // second is being held.
      await waitUntilFound(tester, find.text('Photosets scanned: 1 / 2'));

      expect(lineFor('set01', 0, 1), findsOneWidget);
      expect(find.byKey(ValueKey(('setLine', 'set02'))), findsNothing);

      await waitUntilFound(tester, lineFor('set02', 0, 1));
    });

    // The run is over, so the row for it is not drawn, and both lines are
    // there.
    await tester.pump();

    expect(find.byType(ProgressRow), findsNothing);
    expect(lineFor('set01', 0, 1), findsOneWidget);
    expect(lineFor('set02', 0, 1), findsOneWidget);
  });

  // The list is its own section for the pack, so its title is the row a section
  //
  // titles itself with, and the row naming its columns is below it. Only the
  // type
  //
  // with a list has it, and before a scan there is nothing to name, so neither
  // is
  //
  // drawn: the placeholder says what has to happen first instead
  //
  // (`ai/picking.md` §7).
  testWidgets('the list section titles itself above the lines it draws', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    writePhotoAt('source/set01', 'a.png', 100, 100);

    final release = testRelease(p.join(directory.path, 'source'));
    final state = testState(release);

    await openPhotosets(tester, state);

    expect(find.text('Photoset List'), findsNothing);

    await scanAndWait(tester);

    expect(find.text('Photoset List'), findsOneWidget);

    // The title names the section; the header names the lines, so it is drawn
    //
    // below the title and above the first line.
    final title = tester.getRect(find.text('Photoset List'));
    final header = tester.getRect(
      find.byKey(const ValueKey('photosetListHeader')),
    );
    final line = tester.getRect(find.byKey(ValueKey(('setLine', 'set01'))));

    expect(header.top, greaterThan(title.bottom));
    expect(line.top, greaterThan(header.bottom));
  });

  // The list names the two columns its lines draw, as the two tables name
  // theirs (`ai/picking.md` §7): the name, and the pair of numbers. The row
  // is drawn for the type that has a list, and each header sits where its
  // column's values sit.
  testWidgets('the row naming the columns is drawn above the lines', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    writePhotoAt('source/set01', 'a.png', 100, 100);

    final release = testRelease(p.join(directory.path, 'source'));
    const headerKey = ValueKey('photosetListHeader');
    final state = testState(release);

    await openPhotosets(tester, state);

    // Before a scan there is no list, so no row names its columns.
    expect(find.text('Set name'), findsNothing);
    expect(find.text('Photos (picked / total)'), findsNothing);

    await scanAndWait(tester);

    expect(find.text('Set name'), findsOneWidget);
    expect(find.text('Photos (picked / total)'), findsOneWidget);

    // Below the header naming the list and above the lines. What sits between
    // the row naming the columns and the first line is the Convert row, and the
    // test about that button is where its position is asserted; here the
    // fixture is a pack of folders, so the row is drawn, and the lines are
    // still below the row that names their columns.
    final listHeader = tester.getRect(find.text('Photoset List'));
    final columnHeader = tester.getRect(find.byKey(headerKey));
    final line = tester.getRect(find.byKey(ValueKey(('setLine', 'set01'))));

    expect(columnHeader.top, greaterThan(listHeader.bottom));
    expect(line.top, greaterThan(columnHeader.bottom));

    // Each header follows its column: the name is at the left edge where the
    // names are, the count at the right edge where the numbers are. The row has
    // the lines' inset, so both edges are the same as the line's.
    expect(
      tester.getRect(find.text('Set name')).left,
      equals(tester.getRect(find.text('set01')).left),
    );
    expect(
      tester.getRect(find.text('Photos (picked / total)')).right,
      equals(tester.getRect(lineFor('set01', 0, 1)).right),
    );

    // The row is not a line, so it has no band of its own: the nearest
    // `Material` above it is the page's, not a tinted one.
    final theme = Theme.of(tester.element(find.byType(PhotosetListSection)));

    expect(
      tester
          .widget<Material>(
            find
                .ancestor(
                  of: find.byKey(headerKey),
                  matching: find.byType(Material),
                )
                .first,
          )
          .color,
      isNot(theme.colorScheme.surfaceContainerHigh),
    );
  });

  // The Convert row is the list's one control, and it is drawn between the row
  // naming the columns and the lines, because that is where a pack is read as a
  // list of sets and the run is the work on the whole list
  // (`ai/photoset_pack.md` §11). The button is the shape the feature's other
  // two run buttons have: the shared action width, at the left of the row
  // (`ai/doc.md` §2).
  testWidgets(
    'the convert row is drawn between the row naming the columns and the lines',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      writePhotoAt('source/set01', 'a.png', 100, 100);

      final release = testRelease(sourcePath());
      final state = testState(release);

      await openPhotosets(tester, state);

      await scanAndWait(tester);

      final listHeader = tester.getRect(find.text('Photoset List'));
      final section = tester.getRect(
        find.byKey(const ValueKey('photosetListSection')),
      );
      final columnHeader = tester.getRect(
        find.byKey(const ValueKey('photosetListHeader')),
      );
      final convertRow = tester.getRect(
        find.byKey(const ValueKey('photosetConvertRow')),
      );
      final button = tester.getRect(
        find.byKey(const ValueKey('photosetConvertButton')),
      );
      final line = tester.getRect(find.byKey(ValueKey(('setLine', 'set01'))));

      expect(columnHeader.top, greaterThan(listHeader.bottom));
      expect(convertRow.top, greaterThan(columnHeader.bottom));
      expect(line.top, greaterThan(convertRow.bottom));

      // The row is not a line, so it has no band of its own, and the button is
      //
      // at the left edge of the section rather than inside a line's inset, at
      // the width the feature's other two run buttons are drawn at. The label
      // is longer than the Pick label, so the minimum is not what decides this
      // button's width — the assertion is that it is at least that wide, as the
      // test for the shared action rule reads it (`ai/doc.md` §2).
      expect(button.left, closeTo(section.left, 0.5));
      expect(button.width, greaterThanOrEqualTo(SectionTitle.actionMinWidth));
    },
  );

  // The label is the words for the direction, and the direction is what the
  // pack is on disk. A run changes what the pack is, so the same row asks for
  // the other direction afterwards: the direction is read again, not
  // remembered. The line names the item by the path the run wrote, because that
  // is the name the form it became says it has (`ai/photoset_pack.md` §2, §11).
  testWidgets('the label is the direction, and a run changes it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    writePhotoAt('source/set01', 'a.png', 100, 100);

    final release = testRelease(sourcePath());
    final state = testState(release);

    await openPhotosets(tester, state);

    await scanAndWait(tester);

    expect(find.text('Convert folders to archives'), findsOneWidget);

    await convertAndWait(tester, state);

    expect(find.text('Convert archives to folders'), findsOneWidget);

    expect(find.byKey(ValueKey(('setLine', 'set01.zip'))), findsOneWidget);
    expect(find.byKey(ValueKey(('setLine', 'set01'))), findsNothing);

    // The archive is at the path the app records the source as, and the
    // original folder is where the run put it.
    expect(File(p.join(sourcePath(), 'set01.zip')).existsSync(), isTrue);
    expect(Directory(p.join(backupPath(), 'set01')).existsSync(), isTrue);

    // A run that converted everything has nothing to report.
    expect(find.byType(SnackBar), findsNothing);
  });

  // A pack of archives is asked for in the other direction, and a pack with
  //
  // nothing on disk has no direction, so nothing is drawn for it (rule 14): the
  //
  // lines are still there, because the app holds the items it read.
  testWidgets('the label follows the pack as the disk answers for it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    // An archive the scan can record without a real ZIP, as the tests that are
    //
    // about the reader use. The kind is what the entry is, so a file with the
    //
    // extension is an archive here.
    writeRawAt('source', 'set01.zip', [1, 2, 3]);

    final release = testRelease(sourcePath());
    final state = testState(release, readers: [_FakeArchiveReader()]);

    await openPhotosets(tester, state);

    await scanAndWait(tester);

    expect(find.text('Convert archives to folders'), findsOneWidget);

    // The entry the app holds an item for is not on disk, so the direction
    // cannot be read and there is nothing to draw. The run is the place that
    // says what the folder contains, so this is reported by the run rather than
    // decided here. The drawing reads the state again, so the widgets are
    // opened again after the fixture changes.
    File(p.join(sourcePath(), 'set01.zip')).deleteSync();

    await openPhotosets(tester, state);

    expect(find.text('Convert archives to folders'), findsNothing);
    expect(find.byKey(const ValueKey('photosetConvertRow')), findsNothing);
    expect(lineFor('set01.zip', 0, 1), findsOneWidget);
  });

  // A pack whose items are not all one kind has no single direction, so there
  // is no run to ask for. The absence of a button would be nothing the page
  // says, so the section states it (rule 14, `ai/doc.md` §2). Converting such a
  // pack one item at a time is in `lib/TODO.MD`.
  testWidgets('a pack that is not one kind says there is no direction', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    writePhotoAt('source/set01', 'a.png', 100, 100);
    writeRawAt('source', 'set02.zip', [1, 2, 3]);

    final release = testRelease(sourcePath());
    final state = testState(
      release,
      readers: [const DirectoryPhotosetReader(), _FakeArchiveReader()],
    );

    await openPhotosets(tester, state);

    await scanAndWait(tester);

    expect(find.text('Convert archives to folders'), findsNothing);
    expect(find.text('Convert folders to archives'), findsNothing);
    expect(
      find.text(
        'The pack has both archives and folders, so there is no one direction '
        'to convert it in.',
      ),
      findsOneWidget,
    );

    expect(lineFor('set01', 0, 1), findsOneWidget);
    expect(lineFor('set02.zip', 0, 1), findsOneWidget);
  });

  // The row a conversion reports on is drawn while its run is going and not
  // before or after it, as the other sections draw theirs (`ai/picking.md` §7),
  // and it is drawn for the run it started even though the direction is read
  // from the disk: the run renames the folder that answer comes from and leaves
  // the new one empty until it writes, so this is what the app does when the
  // button is clicked (`ai/photoset_pack.md` §11).
  //
  // A conversion has no reader to slow, so the converter this test is given is
  // one that holds on the item it is asked for, which is what makes the state
  // between two reports something the test sees rather than something it races
  // (`ai/doc.md` §9).
  testWidgets('the row is drawn for the run it started, while that run goes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    for (final set in ['set01', 'set02']) {
      writePhotoAt('source/$set', 'a.png', 100, 100);
    }

    final release = testRelease(sourcePath());
    final state = testState(release, converter: _SlowConverter());

    await openPhotosets(tester, state);

    await scanAndWait(tester);

    // Before a run there is nothing to show: the row is the button and the row
    // below it, and no run has started.
    expect(find.byKey(const ValueKey('photosetConvertButton')), findsOneWidget);
    expect(find.byType(ProgressRow), findsNothing);

    await tester.runAsync(() async {
      await tapInView(
        tester,
        find.byKey(const ValueKey('photosetConvertButton')),
      );

      await waitUntilFound(
        tester,
        find.byKey(const ValueKey('photosetConvertProgress')),
      );

      final row = tester.widget<ProgressRow>(
        find.byKey(const ValueKey('photosetConvertProgress')),
      );
      final l10n = AppLocalizations.of(
        tester.element(find.byKey(const ValueKey('photosetConvertProgress'))),
      )!;

      // The count is below the total, so this is the run in flight rather than
      // its end, and the numbers are the report the run made rather than a
      // count the widget worked out.
      expect(row.total, 2);
      expect(row.done, lessThan(row.total));
      expect(
        find.text(l10n.convertProgress(row.done, row.total)),
        findsOneWidget,
      );

      // The button is still drawn, and with its spinner, as the feature's other
      // two are, because this is the row that asked for the run.
      expect(
        find.byKey(const ValueKey('photosetConvertButton')),
        findsOneWidget,
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await waitUntilConvertEnd(tester, state);
    });

    await tester.pump();

    // Only while the run is going: at its end the row is not drawn, and the
    // direction is read from the disk again.
    expect(find.byType(ProgressRow), findsNothing);
  });

  // What a run could not do is reported by the widget that asked for it, since
  // a state object cannot name a message (rule 13). An item with no entry in
  // the folder is the case the run cannot answer for itself, so it is reported
  // as the run found it; the reasons stay in the log, as the scan's do
  // (`ai/photoset_pack.md` §4).
  testWidgets('the run reports the sets it could not convert', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    writePhotoAt('source/set01', 'a.png', 100, 100);

    final release = testRelease(sourcePath());

    // The state can hold an item from a scan whose folder was removed
    // afterwards, so an item with no entry on disk is a state the app can be
    // in, and a run is what reports it. The one that is on disk decides the
    // direction.
    release.items.addAll([testItem('set01'), testItem('set02')]);

    final state = testState(release);

    await openPhotosets(tester, state);

    // The direction is read from what is on disk, so the one item that is there
    //
    // decides it, and the item that is not is left for the run to report.
    await tester.runAsync(() async {
      await tapInView(
        tester,
        find.byKey(const ValueKey('photosetConvertButton')),
      );

      await waitUntilConvertEnd(tester, state);

      await waitUntilFound(tester, find.text('Could not convert: set02'));
    });

    // The set the run could write is the archive it wrote, and the item the run
    //
    // could not is recorded as the app held it.
    expect(File(p.join(sourcePath(), 'set01.zip')).existsSync(), isTrue);
    expect(release.items.last.path, 'set02');
  });

  // The name the originals are renamed to is not overwritten, so a second run
  // in the same folder is refused and reported, and nothing is written: the
  // pack stays as the first run left it (`ai/photoset_pack.md` §11).
  testWidgets('a second run is refused because the name is taken', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    writePhotoAt('source/set01', 'a.png', 100, 100);

    final release = testRelease(sourcePath());
    final state = testState(release);

    await openPhotosets(tester, state);

    await scanAndWait(tester);

    await convertAndWait(tester, state);

    expect(find.byType(SnackBar), findsNothing);

    await convertAndWait(tester, state);

    await tester.runAsync(() async {
      await waitUntilFound(
        tester,
        find.text(
          'The folder with the originals is already there, so nothing was '
          'written.',
        ),
      );
    });

    // Nothing was written for a name that is taken, so the pack and the item
    // are as the first run left them: the first backup is still there, and a
    // second one was not made.
    expect(File(p.join(sourcePath(), 'set01.zip')).existsSync(), isTrue);
    expect(Directory(p.join(backupPath(), 'set01')).existsSync(), isTrue);
    expect(
      Directory(
        p.join(
          directory.path,
          'source${PhotosetConverter.backupSuffix}'
          '${PhotosetConverter.backupSuffix}',
        ),
      ).existsSync(),
      isFalse,
    );
    expect(release.items.single.path, 'set01.zip');
  });

  // Every other line of the list is tinted, so it reads as bands of text,
  // as the two tables the app has do (`ai/video_pack.md` §5). The parity is
  // the position in the order the items are stored — the order the scan
  // wrote them here — rather than anything the drawing decides.
  testWidgets('the lines of the list alternate', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    for (final set in ['set01', 'set02', 'set03']) {
      writePhotoAt('source/$set', 'a.png', 100, 100);
    }

    final release = testRelease(p.join(directory.path, 'source'));
    final state = testState(release);

    await openPhotosets(tester, state);

    // The wait is for the end of the run, so all three lines are there before
    // they are read: the lines appear one by one as the scan reads them.
    await scanAndWait(tester);

    final theme = Theme.of(tester.element(find.byType(PhotosetListSection)));

    // The line's own `Material` is the nearest one above it, which is the shape
    // the two tables use.
    Material lineMaterial(String path) => tester.widget<Material>(
      find
          .ancestor(
            of: find.byKey(ValueKey(('setLine', path))),
            matching: find.byType(Material),
          )
          .first,
    );

    expect(lineMaterial('set01').color, Colors.transparent);
    expect(lineMaterial('set02').color, theme.colorScheme.surfaceContainerHigh);
    expect(lineMaterial('set03').color, Colors.transparent);

    // The header naming the list is not a line, so it has no band of its own.
    expect(
      find.ancestor(
        of: find.text('Photoset List'),
        matching: find.byType(SectionTitle),
      ),
      findsOneWidget,
    );
  });

  // The count the pick wrote is a field value, so the section hands it to the
  //
  // editor's write path instead of writing it, and hands it at the end of the
  //
  // run: the count is what the whole run copied, not what it has copied so far
  //
  // (`ai/picking.md` §7).
  testWidgets(
    'the pick hands its count to the write path at the end of the run',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      for (var index = 0; index < 10; index++) {
        writePhotoAt('source/set01', '${index.toString().padLeft(3, '0')}.png');
      }

      final release = testRelease(p.join(directory.path, 'source'));
      final applied = <Map<String, String>>[];
      final state = testState(
        release,
        onApplyValues: (values) => applied.add(values),
      );

      await openPhotosets(tester, state);

      await scanAndWait(tester);

      // The scan is the only call so far, and it is the one this test is not
      //
      // about.
      expect(applied.length, 1);

      await clickAndWait(
        tester,
        find.text('Pick'),
        find.byKey(const ValueKey('pickOptionsDialog')),
      );

      // What the rule gives for this fixture, asked rather than assumed, so the
      //
      // number the test compares is the run's own.
      final result = PhotosetPicker.pick([
        ScannedSet(
          entry: SourceEntry(
            name: 'set01',
            isDirectory: true,
            readPath: 'set01',
          ),
          photos: [
            // The rule reads counts, not sizes, so the fixture gives none.
            for (var index = 0; index < 10; index++)
              ScannedPhoto(
                name: '${index.toString().padLeft(3, '0')}.png',
                size: 0,
              ),
          ],
        ),
      ], defaultOptions(10));

      await confirmPick(tester);

      // The helper waits for the end of the run, so the write path has one call
      //
      // for the scan and one for the pick, and the pick's is the count the run
      //
      // copied.
      expect(applied.length, 2);
      expect(
        applied.last['pickedPhotoCount'],
        '${result.picks.single.photos.length}',
      );
    },
  );

  // Pick is the first row below the section's title, at the width a section
  // action is drawn at and at the left of the row, rather than the title row's
  // action or the width the section gives it (`ai/picking.md` §7, `ai/doc.md`
  // §2). Scan is not here: it is the row at the end of the Source folder
  // section, and `test/release_editor_test.dart` is where that placement and
  // the same width are checked.
  testWidgets('the Pick button is the row below the section title', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final release = testRelease('');
    final state = testState(release);

    await openPhotosets(tester, state);

    final section = tester.getRect(
      find.byKey(const ValueKey('photosetSection')),
    );
    final title = tester.getRect(find.text('Screenshots'));
    final button = tester.getRect(
      find.byKey(const ValueKey('photosetPickButton')),
    );

    expect(button.top, greaterThan(title.bottom));
    expect(button.left, closeTo(section.left, 0.5));
    expect(button.width, equals(SectionTitle.actionMinWidth));
  });

  // The same section for a single set: the strings that read wrong for one set
  //
  // are resolved per type, and the area it shows its pictures in is the same
  //
  // area a pack has, so it says the same word (`ai/single_photoset.md` §4,
  // `ai/picking.md` §7). What a list of sets would need is not resolved for
  // this type: one set is nothing to list, so the section draws nothing below
  // its rows.
  testWidgets('the section shows the strings of the type it is showing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    writePhotoAt('set01', 'a.png', 100, 100);

    // The source is empty at first, so the section says which folder it needs.
    final release = testRelease('', releaseType: ReleaseType.singlePhotoset);
    final applied = <Map<String, String>>[];
    final state = testState(
      release,
      onApplyValues: (values) => applied.add(values),
    );

    await openPhotosets(tester, state);

    // One title, and it is the word the app uses for the section that shows a
    //
    // release's pictures — the same for both types. Nothing is drawn below the
    //
    // rows, because this type has no list (`ai/picking.md` §7).
    expect(find.text('Screenshots'), findsOneWidget);
    expect(find.byType(Positioned), findsNothing);

    await clickAndWait(
      tester,
      find.text('Scan'),
      find.text('Pick the folder with the photos first.'),
    );

    expect(find.text('Pick the folder with the photos first.'), findsOneWidget);

    // The scan itself is the same for both types; only the words differ.
    release.source = p.join(directory.path, 'set01');

    // For this type the section draws no scan row at all — a row counting items
    // says nothing when the item is the folder (`ai/picking.md` §7) — and no
    // line for what it read, because it has no list to draw, so the page shows
    // nothing for the scan.
    await scanAndWait(tester);

    expect(find.text('set01'), findsNothing);

    expect(applied.last['imageFormats'], 'png');
    expect(applied.last.containsKey('photosetCount'), isFalse);
  });

  // The scan row is drawn only for the words the type has: for the type whose
  //
  // item is the folder the user picked, a row counting items says nothing and
  //
  // its words are null, so nothing is drawn (`ai/picking.md` §7). A row built
  //
  // from a null value is a widget that throws, and a test that let the run
  //
  // finish before the first build would never reach it — so the run here is
  //
  // genuinely going, held by the reader's own delay, and the section is read
  //
  // while it is mid-run.
  testWidgets('the scan row is drawn only for the words the type has', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    writePhotoAt('source', 'a.png', 100, 100);

    final release = testRelease(
      p.join(directory.path, 'source'),
      releaseType: ReleaseType.singlePhotoset,
    );
    final reader = _SlowReader(slow: 'source');
    final state = testState(release, readers: [reader]);

    await openPhotosets(tester, state);

    await tester.runAsync(() async {
      await tapInView(tester, find.text('Scan'));

      // The first report is the one that only gives the total, and it comes
      // before any reading, so the section is built with a run going. This is a
      // fixed period, not a wait, because there is no state to wait for: for
      // this type no row is drawn, so what the test asserts is an absence, and
      // the run being going is what the reader's own hold guarantees — the
      // reader is called on another isolate, so the test cannot see which set
      // the run is on.
      await Future.delayed(const Duration(milliseconds: 200));

      await tester.pump();

      // The section itself, not an error widget in its place: a build that
      // threw
      //
      // is the failure this test is about, and it would show here as well as in
      //
      // the row's absence.
      expect(find.byKey(const ValueKey('photosetSection')), findsOneWidget);
      expect(find.byType(ProgressRow), findsNothing);

      // The test cannot return with the run still going: the fixture is removed
      //
      // at teardown, and the listing throws after the test has completed.
      await waitUntilRunEnd(tester);
    });
  });

  testWidgets('a source that is not there is shown as a message', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final release = testRelease(p.join(directory.path, 'missing'));
    final state = testState(release);

    await openPhotosets(tester, state);

    await clickAndWait(
      tester,
      find.text('Scan'),
      find.text('The picked folder was not found.'),
    );

    expect(find.text('The picked folder was not found.'), findsOneWidget);
  });

  testWidgets('a display name two items would share is shown as a message', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    Directory(p.join(directory.path, 'set01')).createSync();
    writePhoto('set01', 'a.png', 100, 100);

    // The archive is not a real one: the point here is the report, not the
    //
    // reader.
    File(p.join(directory.path, 'set01.zip'))
        .writeAsStringSync('not a real archive');

    final release = testRelease(directory.path);
    final state = testState(
      release,
      readers: [const DirectoryPhotosetReader(), _FakeArchiveReader()],
    );

    await openPhotosets(tester, state);

    await clickAndWait(
      tester,
      find.text('Scan'),
      find.text('Names that collide: set01 (set01, set01.zip)'),
    );

    // The two items keep their own paths, which are their IDs; only the names
    //
    // shown for them collide, and the scan reports that rather than renaming
    //
    // anything.
    expect(
      find.text('Names that collide: set01 (set01, set01.zip)'),
      findsOneWidget,
    );
  });

  // The rule itself is tested in `photoset_pick_test.dart`. These are the parts
  //
  // that write.
  test('the pick copies the photos the rule picked and records them', () async {
    // 20 photos in two sets: the rule picks 5, three from the first and two
    //
    // from the second.
    for (var index = 0; index < 10; index++) {
      writePhotoAt('source/set01', '${index.toString().padLeft(3, '0')}.png');
    }

    for (var index = 0; index < 10; index++) {
      writePhotoAt('source/set02', '${index.toString().padLeft(3, '0')}.png');
    }

    final tabManager = TabManager();
    final store = ImagesStore();
    final release = testRelease(p.join(directory.path, 'source'));
    final tabId = tabManager.addReleaseEditor(release);

    final controller = testController(release, store, tabManager, tabId);

    final scan = await controller.scan(
      onProgress: discardScanProgress,
    ) as PhotosetSuccess;
    final result = await controller.pick(
      scan.scan,
      defaultOptions(20),
      onProgress: discardCopyProgress,
    );

    // The release folder mirrors the structure the user picked, so the folder
    //
    // carries the display name, and the record path is relative to the release
    //
    // directory.
    expect(result.written.map((record) => record.file), [
      'set01/001.png',
      'set01/005.png',
      'set01/008.png',
      'set02/002.png',
      'set02/007.png',
    ]);

    for (final record in result.written) {
      expect(File(controller.absolutePath(record)).existsSync(), isTrue);
    }

    // The record links to the item by its path, which is the ID.
    expect(result.written.first.item, 'set01');
    expect(result.written.first.kind, ImageKind.photo);

    expect(store.loadSync(directory.path).of(ImageKind.photo), hasLength(5));
  });

  // With no override the rule is deterministic, so a second run writes the same
  //
  // photos and the manifest holds them once.
  test('a re-pick replaces the photo records it writes', () async {
    for (var index = 0; index < 10; index++) {
      writePhotoAt('source/set01', '${index.toString().padLeft(3, '0')}.png');
    }

    final tabManager = TabManager();
    final store = ImagesStore();
    final release = testRelease(p.join(directory.path, 'source'));
    final tabId = tabManager.addReleaseEditor(release);

    final controller = testController(release, store, tabManager, tabId);

    final scan = await controller.scan(
      onProgress: discardScanProgress,
    ) as PhotosetSuccess;

    await controller.pick(
      scan.scan,
      defaultOptions(10),
      onProgress: discardCopyProgress,
    );
    final second = await controller.pick(
      scan.scan,
      defaultOptions(10),
      onProgress: discardCopyProgress,
    );

    expect(
      store.loadSync(directory.path).of(ImageKind.photo),
      hasLength(second.written.length),
    );
  });

  // A poster belongs to the release rather than to an item, and a pick is not
  //
  // what writes it.
  test('a pick keeps the records of other kinds', () async {
    for (var index = 0; index < 10; index++) {
      writePhotoAt('source/set01', '${index.toString().padLeft(3, '0')}.png');
    }

    final tabManager = TabManager();
    final store = ImagesStore();
    final release = testRelease(p.join(directory.path, 'source'));
    final tabId = tabManager.addReleaseEditor(release);

    final controller = testController(release, store, tabManager, tabId);

    await store.save(
      directory.path,
      ImagesManifest(
        images: [
          const ImageRecord(
            item: null,
            kind: ImageKind.poster,
            file: 'poster.png',
            urls: {},
          ),
        ],
      ),
    );

    final scan = await controller.scan(
      onProgress: discardScanProgress,
    ) as PhotosetSuccess;
    final result = await controller.pick(
      scan.scan,
      defaultOptions(10),
      onProgress: discardCopyProgress,
    );

    final manifest = store.loadSync(directory.path);

    expect(manifest.of(ImageKind.poster), hasLength(1));
    expect(manifest.of(ImageKind.photo), hasLength(result.written.length));
  });

  test('a photo that cannot be copied is reported, not guessed at', () async {
    for (var index = 0; index < 10; index++) {
      writePhotoAt('source/set01', '${index.toString().padLeft(3, '0')}.png');
    }

    final tabManager = TabManager();
    final store = ImagesStore();
    final release = testRelease(p.join(directory.path, 'source'));
    final tabId = tabManager.addReleaseEditor(release);

    final controller = testController(release, store, tabManager, tabId);

    final scan = await controller.scan(
      onProgress: discardScanProgress,
    ) as PhotosetSuccess;

    // The file the rule picked is gone by the time the pick runs.
    File(p.join(directory.path, 'source/set01/001.png')).deleteSync();

    final result = await controller.pick(
      scan.scan,
      defaultOptions(10),
      onProgress: discardCopyProgress,
    );

    expect(result.notCopied, ['set01/001.png']);
    expect(result.written.map((record) => record.file), [
      'set01/003.png',
      'set01/005.png',
      'set01/007.png',
      'set01/009.png',
    ]);
  });

  // The name a thumbnail is written under. The photo's own name is kept as it
  //
  // is, and the extension the tool writes is not added to a name that is
  //
  // already a JPEG, so nothing doubles (`ai/picking.md` §8). Keeping the whole
  //
  // name is what makes two photos in one set reach two different files.
  test("the thumbnail name keeps the photo's name as it is", () {
    expect(
      PhotosetController.thumbnailFileName('001.jpg'),
      '_rp_thumb_001.jpg',
    );
    expect(
      PhotosetController.thumbnailFileName('001.jpeg'),
      '_rp_thumb_001.jpeg',
    );
    expect(
      PhotosetController.thumbnailFileName('001.png'),
      '_rp_thumb_001.png.jpg',
    );
    expect(
      PhotosetController.thumbnailFileName('001.webp'),
      '_rp_thumb_001.webp.jpg',
    );

    expect(
      PhotosetController.thumbnailFileName('a.jpg'),
      isNot(PhotosetController.thumbnailFileName('a.png')),
    );
  });

  // Only a photo larger than the cap is written: for one already within it the
  //
  // tool would produce the same picture again, so the only thing gained is a
  //
  // process (`ai/picking.md` §8).
  test('the run writes a thumbnail only for a photo above the cap', () async {
    writePhotoAt('source/set01', '001.png', 1200, 900);
    writePhotoAt('source/set01', '002.png', 800, 400);

    final tabManager = TabManager();
    final store = ImagesStore();
    final release = testRelease(p.join(directory.path, 'source'));
    final tabId = tabManager.addReleaseEditor(release);

    final ffmpeg = _FakeFfmpeg();
    final controller = testController(
      release,
      store,
      tabManager,
      tabId,
      ffmpeg: ffmpeg,
    );

    final scan = await controller.scan(
      onProgress: discardScanProgress,
    ) as PhotosetSuccess;
    final result = await controller.pick(
      scan.scan,
      defaultOptions(2),
      onProgress: discardCopyProgress,
    );

    expect(ffmpeg.calls.map((call) => p.basename(call.inputPath)), ['001.png']);

    // The tool is asked for the file the run copied into the release, not for
    //
    // the source: the source may be gone later, and the release folder is what
    //
    // the tile reads.
    expect(ffmpeg.calls.map((call) => call.inputPath), [
      controller.absolutePath(result.written.first),
    ]);
    expect(ffmpeg.calls.first.maxSize, 800);

    expect(
      File(
        p.join(
          directory.path,
          'set01',
          PhotosetController.thumbnailFileName('001.png'),
        ),
      ).existsSync(),
      isTrue,
    );

    // Nothing is recorded for a thumbnail, so the manifest holds the photos as
    //
    // it did before this feature: the tile's path comes from the record, not
    //
    // from a record of its own.
    expect(
      store.loadSync(directory.path).images.map((record) => record.file),
      result.written.map((record) => record.file),
    );
  });

  // A photo whose header cannot be read has no dimensions, so the rule cannot
  //
  // know whether it is within the cap. It writes one for it: the rule skips
  //
  // what it can know, never what it guesses (`ai/picking.md` §8).
  test(
    'a photo whose dimensions are not known is not skipped by the cap',
    () async {
      writePhotoAt('source/set01', 'small.png', 100, 100);
      writeRawAt('source/set01', 'unknown.png', [0x47, 0x49, 0x46, 0x38, 0x39]);

      final tabManager = TabManager();
      final store = ImagesStore();
      final release = testRelease(p.join(directory.path, 'source'));
      final tabId = tabManager.addReleaseEditor(release);

      final ffmpeg = _FakeFfmpeg();
      final controller = testController(
        release,
        store,
        tabManager,
        tabId,
        ffmpeg: ffmpeg,
      );

      final scan = await controller.scan(
        onProgress: discardScanProgress,
      ) as PhotosetSuccess;

      await controller.pick(
        scan.scan,
        defaultOptions(2),
        onProgress: discardCopyProgress,
      );

      expect(ffmpeg.calls.map((call) => p.basename(call.inputPath)), [
        'unknown.png',
      ]);
    },
  );

  // A tool that is not installed does not stop the run, and a call that fails
  //
  // does not stop the next photo: what a tile shows is the photo, so a
  //
  // thumbnail the run could not write is not something the user is told about
  //
  // (`ai/picking.md` §8).
  test(
    'the photos a run could not give a thumbnail are still copied and reported',
    () async {
      writePhotoAt('source/set01', '001.png', 1200, 900);
      writePhotoAt('source/set01', '002.png', 1200, 900);

      final tabManager = TabManager();
      final store = ImagesStore();
      final release = testRelease(p.join(directory.path, 'source'));
      final tabId = tabManager.addReleaseEditor(release);

      final ffmpeg = _FakeFfmpeg(failsFor: {'001.png'});
      final controller = testController(
        release,
        store,
        tabManager,
        tabId,
        ffmpeg: ffmpeg,
      );

      final scan = await controller.scan(
        onProgress: discardScanProgress,
      ) as PhotosetSuccess;
      final result = await controller.pick(
        scan.scan,
        defaultOptions(2),
        onProgress: discardCopyProgress,
      );

      expect(result.notCopied, isEmpty);
      expect(result.written, hasLength(2));

      // The photo whose call failed has no thumbnail on disk, so its tile takes
      //
      // the fallback path; the other has one.
      expect(
        controller.thumbnailOnDisk(
          controller.absolutePath(result.written.first),
        ),
        isNull,
      );
      expect(
        controller.thumbnailOnDisk(
          controller.absolutePath(result.written.last),
        ),
        isNotNull,
      );
    },
  );

  test('a run with the tool not installed writes no thumbnails', () async {
    writePhotoAt('source/set01', '001.png', 1200, 900);

    final tabManager = TabManager();
    final store = ImagesStore();
    final release = testRelease(p.join(directory.path, 'source'));
    final tabId = tabManager.addReleaseEditor(release);

    final ffmpeg = _FakeFfmpeg(notAvailable: true);
    final controller = testController(
      release,
      store,
      tabManager,
      tabId,
      ffmpeg: ffmpeg,
    );

    final scan = await controller.scan(
      onProgress: discardScanProgress,
    ) as PhotosetSuccess;
    final result = await controller.pick(
      scan.scan,
      defaultOptions(1),
      onProgress: discardCopyProgress,
    );

    expect(result.written, hasLength(1));
    expect(ffmpeg.calls, hasLength(1));
    expect(
      File(controller.absolutePath(result.written.first)).existsSync(),
      isTrue,
    );
    expect(
      controller.thumbnailOnDisk(controller.absolutePath(result.written.first)),
      isNull,
    );
  });

  // The rule does not branch on the type, so a single photoset's run writes
  //
  // them too, with the same names and the same cap as the pack's
  //
  // (`ai/picking.md` §8).
  test('the run writes preview thumbnails for a single photoset too', () async {
    writePhotoAt('source', '001.png', 1200, 900);

    final tabManager = TabManager();
    final store = ImagesStore();
    final release = testRelease(
      p.join(directory.path, 'source'),
      releaseType: ReleaseType.singlePhotoset,
    );
    final tabId = tabManager.addReleaseEditor(release);

    final ffmpeg = _FakeFfmpeg();
    final controller = testController(
      release,
      store,
      tabManager,
      tabId,
      ffmpeg: ffmpeg,
    );

    final scan = await controller.scan(
      onProgress: discardScanProgress,
    ) as PhotosetSuccess;

    await controller.pick(
      scan.scan,
      defaultOptions(1),
      onProgress: discardCopyProgress,
    );

    // The call is the one the pack's run makes for the same photo, so nothing
    //
    // in it knows about the type.
    expect(ffmpeg.calls, [
      (
        inputPath: p.join(directory.path, 'source', '001.png'),
        outputPath: p.join(
          directory.path,
          'source',
          PhotosetController.thumbnailFileName('001.png'),
        ),
        maxSize: PhotosetController.thumbnailMaxSize,
      ),
    ]);
  });

  // The number a pick reports against is what the rule chose, so it is known
  //
  // before anything is copied, and each photo is reported as it is written
  //
  // (`ai/picking.md` §7).
  test('a pick reports each photo against the total the rule chose', () async {
    for (var index = 0; index < 10; index++) {
      writePhotoAt('source/set01', '${index.toString().padLeft(3, '0')}.png');
    }

    final tabManager = TabManager();
    final store = ImagesStore();
    final release = testRelease(p.join(directory.path, 'source'));
    final tabId = tabManager.addReleaseEditor(release);

    final controller = testController(release, store, tabManager, tabId);

    final scan = await controller.scan(
      onProgress: discardScanProgress,
    ) as PhotosetSuccess;

    final reports = <List<int>>[];
    final files = <String>[];

    final result = await controller.pick(
      scan.scan,
      defaultOptions(10),
      onProgress: (progress) {
        reports.add([progress.done, progress.total]);

        if (progress.record != null) {
          files.add(progress.record!.file);
        }
      },
    );

    // The first report gives the total with nothing written, so the bar has a
    //
    // measure before the first file exists.
    expect(reports.first, [0, 5]);

    // Then one report per photo, in the order the run wrote them, each naming
    //
    // the record it wrote so the caller can show it.
    expect(reports, [
      [0, 5],
      [1, 5],
      [2, 5],
      [3, 5],
      [4, 5],
      [5, 5],
    ]);

    expect(files, result.written.map((record) => record.file));
  });

  // A photo the run could not write does not move the count: the number is what
  //
  // the run wrote, not what it tried, which is the rule the Upload section's
  //
  // bar follows (`ai/upload_images.md`).
  test('a photo that could not be written does not move the count', () async {
    for (var index = 0; index < 10; index++) {
      writePhotoAt('source/set01', '${index.toString().padLeft(3, '0')}.png');
    }

    final tabManager = TabManager();
    final store = ImagesStore();
    final release = testRelease(p.join(directory.path, 'source'));
    final tabId = tabManager.addReleaseEditor(release);

    final controller = testController(release, store, tabManager, tabId);

    final scan = await controller.scan(
      onProgress: discardScanProgress,
    ) as PhotosetSuccess;

    File(p.join(directory.path, 'source/set01/001.png')).deleteSync();

    final reports = <List<int>>[];

    await controller.pick(
      scan.scan,
      defaultOptions(10),
      onProgress: (progress) {
        reports.add([progress.done, progress.total]);
      },
    );

    // Four of the five the rule chose were written, so the count reaches four
    //
    // against five.
    expect(reports, [
      [0, 5],
      [1, 5],
      [2, 5],
      [3, 5],
      [4, 5],
    ]);
  });

  test('a set with no photos contributes nothing and is reported', () async {
    Directory(p.join(directory.path, 'source/set01'))
        .createSync(recursive: true);
    writePhotoAt('source/set02', 'a.png');

    final tabManager = TabManager();
    final store = ImagesStore();
    final release = testRelease(p.join(directory.path, 'source'));
    final tabId = tabManager.addReleaseEditor(release);

    final controller = testController(release, store, tabManager, tabId);

    final scan = await controller.scan(
      onProgress: discardScanProgress,
    ) as PhotosetSuccess;
    final result = await controller.pick(
      scan.scan,
      defaultOptions(1),
      onProgress: discardCopyProgress,
    );

    expect(result.emptySets, ['set01']);
    expect(result.written.map((record) => record.file), ['set02/a.png']);

    // The count the run wrote is the count of what it copied, kept to the name
    //
    // this type has (`ai/picking.md` §7).
    expect(result.values, {'pickedPhotoCount': '1'});
  });

  // A run that copied nothing answers 0, because the count is what the run
  //
  // wrote: a run replaces the photo records it wrote, so the count after it is
  //
  // the count this run wrote, whatever was on disk before it (`ai/picking.md`
  //
  // §7).
  test('a run that copied nothing answers 0', () async {
    Directory(p.join(directory.path, 'source/set01'))
        .createSync(recursive: true);

    final tabManager = TabManager();
    final store = ImagesStore();
    final release = testRelease(p.join(directory.path, 'source'));
    final tabId = tabManager.addReleaseEditor(release);

    final controller = testController(release, store, tabManager, tabId);

    final scan = await controller.scan(
      onProgress: discardScanProgress,
    ) as PhotosetSuccess;
    final result = await controller.pick(
      scan.scan,
      defaultOptions(1),
      onProgress: discardCopyProgress,
    );

    expect(result.written, isEmpty);
    expect(result.values, {'pickedPhotoCount': '0'});
  });

  // The grid shows the photos the rule picked — every set's photos together,
  //
  // not one column per set — so each tile says which set its photo is from as
  //
  // well as its file name, because the section draws nothing that names a set
  //
  // (`ai/picking.md` §7).
  testWidgets('the picked photos are one grid labelled with their set', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    for (var index = 0; index < 10; index++) {
      writePhotoAt('source/set01', '${index.toString().padLeft(3, '0')}.png');
    }

    for (var index = 0; index < 10; index++) {
      writePhotoAt('source/set02', '${index.toString().padLeft(3, '0')}.png');
    }

    final release = testRelease(p.join(directory.path, 'source'));
    final state = testState(release);

    await openPhotosets(tester, state);

    // The rule reads the counts, so it cannot run before the scan has.
    final pickButton = tester.widget<FilledButton>(
      find.byKey(const ValueKey('photosetPickButton')),
    );
    expect(pickButton.onPressed, isNull);

    // Pick is the next step, so the run has to be over before it is clicked,
    //
    // and the section draws nothing while a scan reads, so the wait is for the
    //
    // end of the run.
    await scanAndWait(tester);

    // What the rule gives for this fixture, asked rather than assumed, so the
    //
    // names and the numbers the test compares are the rule's own.
    final result = PhotosetPicker.pick([
      for (final set in ['set01', 'set02'])
        ScannedSet(
          entry: SourceEntry(name: set, isDirectory: true, readPath: set),
          photos: [
            // The rule reads counts, not sizes, so the fixture gives none.
            for (var index = 0; index < 10; index++)
              ScannedPhoto(
                name: '${index.toString().padLeft(3, '0')}.png',
                size: 0,
              ),
          ],
        ),
    ], defaultOptions(20));

    // Before a run nothing is drawn for a set: the section names no list, so
    // the
    //
    // only thing the page shows is the photos a run has written, and there are
    //
    // none yet (`ai/picking.md` §7).
    expect(find.byType(Positioned), findsNothing);

    await clickAndWait(
      tester,
      find.text('Pick'),
      find.byKey(const ValueKey('pickOptionsDialog')),
    );

    // The popup confirms at the values it opened at, and the helper waits for
    //
    // the end of the run rather than for the first photo it copies.
    await confirmPick(tester);

    // A run rebuilds the section as it copies, because the same widget draws
    // the
    //
    // list and the grid, so the tiles it wrote are there without the test
    //
    // building anything again.

    // The picks, in the order the source gives the sets and, within a set, the
    //
    // order it gives the photos.
    final picked = [
      for (final pick in result.picks)
        for (final photo in pick.photos) (pick.set.path, photo.name),
    ];

    for (final photo in picked) {
      final path = p.join(directory.path, photo.$1, photo.$2);
      final tile = find.byKey(ValueKey(('photoTile', path)));

      expect(tile, findsOneWidget);

      // The two lines a grid that mixes sets draws: the set it is from, and the
      //
      // file.
      expect(
        find.descendant(of: tile, matching: find.text(photo.$1)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tile, matching: find.text(photo.$2)),
        findsOneWidget,
      );
    }
  });

  // Pick answers through the popup, so a test that is about the popup itself
  //
  // reads what the popup opened with from the widgets rather than assuming it,
  //
  // and a Cancel is not an agreement: it closes the popup and runs nothing, the
  //
  // same rule as the close popup (`ai/picking.md` §7).
  testWidgets("the popup opens at the rule's values and a Cancel runs nothing", (
    tester,
  ) async {
    for (var set = 0; set < 2; set++) {
      for (var index = 0; index < 10; index++) {
        writePhotoAt(
          'source/set0${set + 1}',
          '${index.toString().padLeft(3, '0')}.png',
        );
      }
    }

    final release = testRelease(p.join(directory.path, 'source'));
    final applied = <Map<String, String>>[];
    final state = testState(
      release,
      onApplyValues: (values) => applied.add(values),
    );

    await openPhotosets(tester, state);

    // Pick cannot run before the scan has, so the wait is for the end of the
    //
    // run.
    await scanAndWait(tester);

    await tester.tap(find.byKey(const ValueKey('photosetPickButton')));
    await tester.pumpAndSettle();

    // The values it opens at are the rule's: the count the curve gives for the
    //
    // scanned total, the division per set, the extremes kept. The count row is
    //
    // the same shape the Screenshots section has, so the test reads the row
    //
    // from the same widgets.
    final checkbox = tester.widget<Checkbox>(
      find.byKey(const ValueKey('pickExtremesCheckbox')),
    );
    expect(checkbox.value, isTrue);

    final group = tester.widget<RadioGroup<PickStrategy>>(
      find.byKey(const ValueKey('pickStrategy')),
    );
    expect(group.groupValue, PickStrategy.perSet);

    final slider = tester.widget<Slider>(
      find.byKey(const ValueKey('pickCountSlider')),
    );
    expect(slider.value, 5.0);

    // The initial value is the row's minimum, so the user can only raise it,
    //
    // and only as far as this fixture has: the maximum is the cap taken as far
    //
    // as the pack (`ai/picking.md` §1).
    expect(slider.min, 5.0);
    expect(slider.max, PhotosetPicker.maximumCountFor(20));

    await tester.tap(find.byKey(const ValueKey('pickCancel')));
    await tester.pumpAndSettle();

    // A dismissed popup is not an agreement, so nothing ran: the write path was
    //
    // called once, for the scan, and not again for a pick that did not happen,
    //
    // and nothing was copied for the grid to place.
    expect(find.byKey(const ValueKey('pickOptionsDialog')), findsNothing);
    expect(applied.length, 1);
    expect(find.byType(Positioned), findsNothing);
  });

  // A pack at or below the rule's minimum: the number the count row would open
  //
  // at is the whole of what the pack has, so there is no range to move it in
  //
  // and the row is not drawn (`ai/picking.md` §1). The run takes what exists,
  //
  // which is the clamping the rule already does, so the test compares against
  //
  // the rule rather than against a number written in it — the run's answer is
  //
  // read from what it hands to the editor's write path, since the section draws
  //
  // nothing for it. The part of the popup this fixture does have is drawn: a
  //
  // pack has a choice of strategy, and the row for it is there.
  testWidgets("a pack at or below the rule's minimum shows no count row", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    for (var index = 0; index < 4; index++) {
      writePhotoAt('source/set01', '${index.toString().padLeft(3, '0')}.png');
    }

    final release = testRelease(p.join(directory.path, 'source'));
    final applied = <Map<String, String>>[];
    final state = testState(
      release,
      onApplyValues: (values) => applied.add(values),
    );

    await openPhotosets(tester, state);

    await scanAndWait(tester);

    await tester.tap(find.byKey(const ValueKey('photosetPickButton')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('pickStrategy')), findsOneWidget);
    expect(find.byKey(const ValueKey('pickCountRow')), findsNothing);
    expect(find.byKey(const ValueKey('pickCountSlider')), findsNothing);

    // What the rule gives for this fixture: the count the row would have opened
    //
    // at, taken as far as the four photos that exist.
    final result = PhotosetPicker.pick([
      ScannedSet(
        entry: SourceEntry(name: 'set01', isDirectory: true, readPath: 'set01'),
        photos: [
          // The rule reads counts, not sizes, so the fixture gives none.
          for (var index = 0; index < 4; index++)
            ScannedPhoto(
              name: '${index.toString().padLeft(3, '0')}.png',
              size: 0,
            ),
        ],
      ),
    ], defaultOptions(4));

    await confirmPick(tester);

    // The run's count is the rule's, through the editor's write path: the count
    //
    // the row would have opened at is the whole of what the pack has.
    expect(
      applied.last['pickedPhotoCount'],
      '${result.picks.single.photos.length}',
    );
  });

  // The same for the type whose item is the folder it picked: the count row is
  //
  // not drawn either, because there is no range for it (`ai/picking.md` §1).
  //
  // Its strategy row is absent for a different reason, which the test below
  //
  // this one covers; here the fixture is one set, and its total is the set's
  //
  // own size.
  testWidgets(
    "a single photoset at or below the rule's minimum shows no count row",
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      for (var index = 0; index < 5; index++) {
        writePhotoAt('source', '${index.toString().padLeft(3, '0')}.png');
      }

      final release = testRelease(
        p.join(directory.path, 'source'),
        releaseType: ReleaseType.singlePhotoset,
      );
      final applied = <Map<String, String>>[];
      final state = testState(
        release,
        onApplyValues: (values) => applied.add(values),
      );

      await openPhotosets(tester, state);

      await scanAndWait(tester);

      await tester.tap(find.byKey(const ValueKey('photosetPickButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('pickCountRow')), findsNothing);
      expect(find.byKey(const ValueKey('pickCountSlider')), findsNothing);

      // What the rule gives for this fixture: the count the row would have
      //
      // opened at, taken as far as the five photos that exist. The row is
      //
      // absent because the two bounds are equal there, not because the fixture
      //
      // is a particular size, so the number the test compares is the rule's,
      //
      // read from what the run hands to the editor's write path.
      final result = PhotosetPicker.pick([
        ScannedSet(
          entry: SourceEntry(
            name: 'source',
            isDirectory: true,
            readPath: 'source',
          ),
          photos: [
            // The rule reads counts, not sizes, so the fixture gives none.
            for (var index = 0; index < 5; index++)
              ScannedPhoto(
                name: '${index.toString().padLeft(3, '0')}.png',
                size: 0,
              ),
          ],
        ),
      ], defaultOptions(5));

      await confirmPick(tester);

      expect(
        applied.last['pickedPhotoCount'],
        '${result.picks.single.photos.length}',
      );
    },
  );

  // The popup is one implementation for both photoset types, so the rows it has
  //
  // are drawn for both; the choice of strategy is not one for the type with a
  //
  // single set, because the whole pack is that set and both answers give the
  //
  // same picks, so its row is not drawn (`ai/picking.md` §7,
  //
  // `ai/single_photoset.md` §6). What the popup answers with there is the
  //
  // strategy it opens with, which is the only answer there is, so the run
  //
  // copies what the rule gives for the fixture — the same as the tests that ask
  //
  // the rule rather than assume.
  testWidgets('the popup draws the choice only for the type that has one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    for (var index = 0; index < 10; index++) {
      writePhotoAt('source', '${index.toString().padLeft(3, '0')}.png');
    }

    final release = testRelease(
      p.join(directory.path, 'source'),
      releaseType: ReleaseType.singlePhotoset,
    );
    final applied = <Map<String, String>>[];
    final state = testState(
      release,
      onApplyValues: (values) => applied.add(values),
    );

    await openPhotosets(tester, state);

    await scanAndWait(tester);

    await tester.tap(find.byKey(const ValueKey('photosetPickButton')));
    await tester.pumpAndSettle();

    // The rows this type has are drawn: the checkbox and the slider, at the
    //
    // same values the pack's popup opens at for the same number of photos.
    final checkbox = tester.widget<Checkbox>(
      find.byKey(const ValueKey('pickExtremesCheckbox')),
    );
    expect(checkbox.value, isTrue);

    final slider = tester.widget<Slider>(
      find.byKey(const ValueKey('pickCountSlider')),
    );
    expect(slider.value, 5.0);

    // The group is not there at all, so a test that read its value would read
    //
    // nothing; the labels for the choices are not drawn either.
    expect(find.byKey(const ValueKey('pickStrategy')), findsNothing);
    expect(find.byType(RadioGroup<PickStrategy>), findsNothing);

    // What the rule gives for this fixture. The strategy is not observable
    //
    // here, because both answers are the same for one set, so what the test can
    //
    // observe is that the run ran with the values the popup opened at — the
    //
    // count it hands to the editor's write path at the end of the run.
    final result = PhotosetPicker.pick([
      ScannedSet(
        entry: SourceEntry(
          name: 'source',
          isDirectory: true,
          readPath: 'source',
        ),
        photos: [
          // The rule reads counts, not sizes, so the fixture gives none.
          for (var index = 0; index < 10; index++)
            ScannedPhoto(
              name: '${index.toString().padLeft(3, '0')}.png',
              size: 0,
            ),
        ],
      ),
    ], defaultOptions(10));

    await confirmPick(tester);

    expect(
      applied.last['pickedPhotoCount'],
      '${result.picks.single.photos.length}',
    );
  });

  // The strategy the popup answers with is what the rule runs with, so the
  //
  // whole-pack choice reaches the files: the test asks the rule for the picks
  //
  // its own fixture would give under that strategy, as the tests do, and
  //
  // compares the names the run wrote against them.
  testWidgets('the strategy the popup answers with is what the run copies', (
    tester,
  ) async {
    for (var set = 0; set < 2; set++) {
      for (var index = 0; index < 10; index++) {
        writePhotoAt(
          'source/set0${set + 1}',
          '${index.toString().padLeft(3, '0')}.png',
        );
      }
    }

    final release = testRelease(p.join(directory.path, 'source'));
    final state = testState(release);

    await openPhotosets(tester, state);

    // The rule is asked after the run, and Pick cannot run before the scan has,
    //
    // so the wait is for the end of the run.
    await scanAndWait(tester);

    await clickAndWait(
      tester,
      find.byKey(const ValueKey('photosetPickButton')),
      find.byKey(const ValueKey('pickOptionsDialog')),
    );

    await tester.tap(find.byKey(const ValueKey('pickStrategy-wholePack')));
    await tester.pumpAndSettle();

    // What the rule gives for this fixture under the strategy the popup was
    //
    // answered with: the interval centres of the whole 20, read back per set.
    //
    // The test asks the rule rather than assuming, so the names it compares are
    //
    // the ones the run wrote.
    final result = PhotosetPicker.pick(
      [
        for (final set in ['set01', 'set02'])
          ScannedSet(
            entry: SourceEntry(name: set, isDirectory: true, readPath: set),
            photos: [
              // The rule reads counts, not sizes, so the fixture gives none.
              for (var index = 0; index < 10; index++)
                ScannedPhoto(
                  name: '${index.toString().padLeft(3, '0')}.png',
                  size: 0,
                ),
            ],
          ),
      ],
      PickOptions(
        count: PhotosetPicker.initialCount(20),
        strategy: PickStrategy.wholePack,
        includeExtremes: false,
      ),
    );

    final picked = [
      for (final pick in result.picks)
        for (final photo in pick.photos) (pick.set.path, photo.name),
    ];

    await confirmPick(tester);

    // The same widget draws the list and the grid, so a run rebuilds both as it
    //
    // copies, and the test reads what it wrote without building again.

    for (final photo in picked) {
      expect(
        find.byKey(
          ValueKey(('photoTile', p.join(directory.path, photo.$1, photo.$2))),
        ),
        findsOneWidget,
      );
    }
  });

  // A single photoset draws its photos in the same grid as the pack, because
  //
  // the drawing is one implementation for both types: the same two widths, the
  //
  // split by kind, and the cap on the share (`ai/picking.md` §7). What differs
  //
  // is only what a tile says: a grid with one set has nothing to tell apart, so
  //
  // a tile there keeps one label line (`ai/single_photoset.md` §7). The test
  //
  // works the placement out with the rule, as the pack's test does.
  testWidgets('a single photoset draws the photos in the same columns as the pack', (
    tester,
  ) async {
    // A space that can hold a column of both kinds, which is the least the two
    //
    // zones can be given, and wide enough that the share of it is more than the
    //
    // cap, so the cap is what the drawing is measured with (`ai/picking.md`
    //
    // §7).
    tester.view.physicalSize = const Size(2000, 4000);
    tester.view.devicePixelRatio = 1.0;

    // The source is the set, so the photos are at its top level: a portrait, a
    //
    // landscape, and one whose header is not one the reader understands, which
    //
    // is the null the drawing lays out as a square — and a square is not a
    //
    // landscape, so it is drawn in the portrait zone. A set this small is
    //
    // picked in full (`ai/picking.md` §1), so all three are drawn.
    writePhotoAt('source', 'a.png', 100, 300);
    writePhotoAt('source', 'b.png', 300, 100);
    writeRawAt('source', 'c.png', [0x47, 0x49, 0x46, 0x38, 0x39]);

    final release = testRelease(
      p.join(directory.path, 'source'),
      releaseType: ReleaseType.singlePhotoset,
    );
    final state = testState(release);

    await openPhotosets(tester, state);

    // Pick cannot run before the scan has, so the wait is for the end of the
    //
    // run.
    await scanAndWait(tester);

    // A set this small is picked in full: the count the popup opened at is the
    //
    // whole of what it has, so there is no range to move (`ai/picking.md` §1).
    await clickAndWait(
      tester,
      find.text('Pick'),
      find.byKey(const ValueKey('pickOptionsDialog')),
    );

    // The grid is what the run writes, so the helper answers for the run and
    //
    // waits for its end.
    await confirmPick(tester);

    // The test is not the editor, so the pictures are built again the way the
    //
    // editor builds them after a run.
    await openPhotosets(tester, state);

    final grid = tester.getRect(find.byKey(const ValueKey('photosetGrid')));

    final span = photoSpanCount(
      portraitWidth: photosetColumnWidth,
      landscapeWidth: photosetLandscapeWidth,
    );
    final fit = photoColumnCount(width: grid.width, min: photosetColumnWidth);

    // The two zones, in the order the drawing places them: portraits first,
    //
    // then landscapes. Within a zone the order is the order the source gives,
    //
    // which is the order the run wrote the records in.
    const names = ['a.png', 'b.png', 'c.png'];
    const ratios = {'a.png': 100 / 300, 'b.png': 300 / 100, 'c.png': null};

    final portraits = [
      for (final name in names)
        if (!isLandscape(ratios[name])) name,
    ];
    final landscapes = [
      for (final name in names)
        if (isLandscape(ratios[name])) name,
    ];

    final zones = photoZoneColumnCounts(
      portraitPhotos: portraits.length,
      landscapePhotos: landscapes.length,
      columnCount: fit,
      landscapeSpan: span,
    );

    // What makes this fixture worth drawing as two zones: both kinds have a
    //
    // photo, and the space can hold a column of each, which is what a single
    //
    // photoset is drawn as now, because nothing in the grid branches on the
    //
    // type.
    expect(fit, greaterThanOrEqualTo(1 + span));
    expect(zones, isNotNull);
    expect(portraits.length, greaterThan(1));
    expect(landscapes.length, greaterThan(0));

    final columnWidth = photoColumnWidth(
      width: grid.width,
      columnCount: zones!.portraitColumns + zones.landscapeColumns,
      maxWidth: photosetColumnMaxWidth,
    );

    // The share is wider than the cap here, so the columns are drawn at the cap
    //
    // and what they cannot use is left at the right: the same bound the pack's
    //
    // grid has (`ai/picking.md` §7).
    expect(columnWidth, photosetColumnMaxWidth);

    // A tile here has one label line, because the grid shows one set and there
    //
    // is nothing to tell apart; the second line is reserved only by a grid that
    //
    // mixes sets. So the boxes can only match the packing measured with one
    //
    // line (`ai/picking.md` §7, `ai/single_photoset.md` §7).
    final labelHeight = photosetLabelHeight;

    // The origin is read from the drawing, because the test cannot know what a
    //
    // widget is given by its parent: the first photo of the first zone is
    //
    // placed at the top of its first column, so its box is where the grid
    //
    // starts.
    final origin = tester.getRect(
      find.byKey(
        ValueKey((
          'photoTile',
          p.join(directory.path, 'source', portraits.first),
        )),
      ),
    );

    var start = 0;

    for (final zone in [
      (photos: portraits, columns: zones.portraitColumns),
      (photos: landscapes, columns: zones.landscapeColumns),
    ]) {
      final tiles = masonryPositions(
        ratios: [for (final name in zone.photos) ratios[name]],
        columnCount: zone.columns,
        columnWidth: columnWidth,
        labelHeight: labelHeight,
        gap: photosetTileGap,
        maxSpan: span,
      );

      // A photo is placed in the columns of its own kind, so a tile is never
      //
      // drawn in the other zone, and the second zone starts at the column the
      //
      // first ends at and at the same top.
      for (final tile in tiles) {
        final name = zone.photos[tile.index];
        final finder = find.byKey(
          ValueKey(('photoTile', p.join(directory.path, 'source', name))),
        );
        final rect = tester.getRect(finder);

        expect(
          rect.left,
          closeTo(origin.left + (start + tile.column) * columnWidth, 0.5),
        );
        expect(rect.top, closeTo(origin.top + tile.top, 0.5));
        expect(rect.width, closeTo(tile.span * columnWidth, 0.5));
        expect(
          rect.height,
          closeTo(tile.height + labelHeight + photosetTileGap, 0.5),
        );

        // The tile says its file name and nothing else.
        expect(
          find.descendant(of: finder, matching: find.text(name)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: finder, matching: find.text('source')),
          findsNothing,
        );
      }

      start += zone.columns;
    }
  });

  // The pack's grid is the same drawing at the same two widths, and a tile
  //
  // there does name its set, because the grid mixes sets. The drawing uses the
  //
  // same heights the assignment works with, so the test works the placement out
  //
  // with the rule, including the split by kind, and compares the boxes against
  //
  // it (`ai/picking.md` §7).
  testWidgets('the pack draws the photos in the columns the assignment gives', (
    tester,
  ) async {
    // A space that can hold a column of both kinds: one for a portrait and one
    //
    // for a landscape is the least the two zones can be given, and below that
    //
    // the grid is not split at all (`ai/picking.md` §7).
    tester.view.physicalSize = const Size(1400, 4000);
    tester.view.devicePixelRatio = 1.0;

    // Three sets of two, one landscape, one portrait, one read as a square, so
    //
    // both kinds are present and the placement is not the same for every tile.
    //
    // The dimensions are the ratios themselves, so the test compares with the
    //
    // same numbers the reader reads from the fixtures.
    const sets = ['set01', 'set02', 'set03'];
    const sizes = [
      [300, 100],
      [100, 300],
      [100, 100],
    ];

    for (var set = 0; set < sets.length; set++) {
      for (var index = 0; index < 2; index++) {
        writePhotoAt(
          'source/${sets[set]}',
          'p$index.png',
          sizes[set][0],
          sizes[set][1],
        );
      }
    }

    final release = testRelease(p.join(directory.path, 'source'));
    final state = testState(release);

    // What the rule picks for this fixture, in the order the source gives the
    //
    // sets and, within a set, the order it gives the photos: the test asks the
    //
    // rule rather than assuming, so the names it compares are the ones the pick
    //
    // writes, and the order the assignment works with is the order the drawing
    //
    // uses.
    final scanned = [
      for (final set in sets)
        ScannedSet(
          entry: SourceEntry(name: set, isDirectory: true, readPath: set),
          photos: [
            // The rule reads counts, not sizes, so the fixture gives none.
            for (var index = 0; index < 2; index++)
              ScannedPhoto(name: 'p$index.png', size: 0),
          ],
        ),
    ];
    final result = PhotosetPicker.pick(scanned, defaultOptions(6));

    final picked = [
      for (final pick in result.picks)
        for (final photo in pick.photos) (pick.set.path, photo.name),
    ];

    await openPhotosets(tester, state);

    // Pick cannot run before the scan has, so the wait is for the end of the
    //
    // run.
    await scanAndWait(tester);

    // The pick runs in the section, and the same widget draws the grid, so the
    //
    // run rebuilds the pictures as it copies them. The helper waits for the end
    //
    // of the run, which is the point the run has copied every photo it picked.
    await clickAndWait(
      tester,
      find.text('Pick'),
      find.byKey(const ValueKey('pickOptionsDialog')),
    );

    await confirmPick(tester);

    // More than one photo and more than one set, which is what the drawing
    //
    // needs: a grid that mixes sets names the set on each tile.
    expect(picked.length, greaterThan(1));
    expect(picked.map((photo) => photo.$1).toSet().length, greaterThan(1));

    final grid = tester.getRect(find.byKey(const ValueKey('photosetGrid')));

    // The test cannot know what a widget is given by its parent, so it reads
    //
    // the drawing for the space, and from that the rule gives the columns and
    //
    // the width each is drawn at. The drawing is then compared against both, so
    //
    // the test follows whatever the two constants are changed to.
    final span = photoSpanCount(
      portraitWidth: photosetColumnWidth,
      landscapeWidth: photosetLandscapeWidth,
    );
    final fit = photoColumnCount(width: grid.width, min: photosetColumnWidth);

    final ratiosBySet = {
      for (var set = 0; set < sets.length; set++)
        sets[set]: sizes[set][0] / sizes[set][1],
    };

    // The two zones, in the order the drawing places them: portraits first,
    //
    // then landscapes. Within a zone the order is the order the source gives,
    //
    // which is the order the picked list is in, so the test keeps it as it is.
    final portraits = [
      for (final photo in picked)
        if (!isLandscape(ratiosBySet[photo.$1])) photo,
    ];
    final landscapes = [
      for (final photo in picked)
        if (isLandscape(ratiosBySet[photo.$1])) photo,
    ];
    final zones = photoZoneColumnCounts(
      portraitPhotos: portraits.length,
      landscapePhotos: landscapes.length,
      columnCount: fit,
      landscapeSpan: span,
    );

    // What makes this fixture worth drawing as two zones: both kinds have
    //
    // photos, the space can hold a column of each, and neither zone is the
    //
    // single column a kind is given when it has nothing else to fill it with.
    expect(fit, greaterThanOrEqualTo(1 + span));
    expect(zones, isNotNull);
    expect(portraits.length, greaterThan(1));
    expect(landscapes.length, greaterThan(1));
    expect(zones!.portraitColumns, greaterThan(1));
    expect(zones.landscapeColumns, greaterThan(span));

    final columnWidth = photoColumnWidth(
      width: grid.width,
      columnCount: zones.portraitColumns + zones.landscapeColumns,
      maxWidth: photosetColumnMaxWidth,
    );

    final labelHeight = photosetLabelHeight + photosetSetLineHeight;

    // The grid's title row is above the grid, and its height comes from
    //
    // measuring text, which the test cannot compute from the constants. So the
    //
    // origin is read from the drawing: the first photo of the first zone is
    //
    // placed at the top of its first column, so its box is where the grid
    //
    // starts.
    final origin = tester.getRect(
      find.byKey(
        ValueKey((
          'photoTile',
          p.join(directory.path, portraits.first.$1, portraits.first.$2),
        )),
      ),
    );

    var start = 0;

    for (final zone in [
      (photos: portraits, columns: zones.portraitColumns),
      (photos: landscapes, columns: zones.landscapeColumns),
    ]) {
      final tiles = masonryPositions(
        ratios: [for (final photo in zone.photos) ratiosBySet[photo.$1]!],
        columnCount: zone.columns,
        columnWidth: columnWidth,
        labelHeight: labelHeight,
        gap: photosetTileGap,
        maxSpan: span,
      );

      // A photo is placed in the columns of its own kind, so a tile is never
      //
      // drawn in the other zone, and the second zone starts at the column the
      //
      // first ends at and at the same top, which is what the expectation is.
      for (final tile in tiles) {
        final photo = zone.photos[tile.index];
        final finder = find.byKey(
          ValueKey(('photoTile', p.join(directory.path, photo.$1, photo.$2))),
        );
        final rect = tester.getRect(finder);

        expect(
          rect.left,
          closeTo(origin.left + (start + tile.column) * columnWidth, 0.5),
        );
        expect(rect.top, closeTo(origin.top + tile.top, 0.5));
        expect(rect.width, closeTo(tile.span * columnWidth, 0.5));
        expect(
          rect.height,
          closeTo(tile.height + labelHeight + photosetTileGap, 0.5),
        );

        // A tile in a grid that mixes sets names the set its photo is from,
        //
        // because there is no group to say it, and its file name under that.
        expect(
          find.descendant(of: finder, matching: find.text(photo.$1)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: finder, matching: find.text(photo.$2)),
          findsOneWidget,
        );
      }

      start += zone.columns;
    }
  });

  // A set with no photos is drawn nowhere: the section names no list, and the
  //
  // grid has no column for a set with no photos in it, so the only thing the
  //
  // page shows for a set is the photos a run wrote (`ai/photoset_pack.md` §6,
  //
  // `ai/picking.md` §7).
  testWidgets('a set with no photos shows nothing in the grid', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    for (var index = 0; index < 3; index++) {
      writePhotoAt('source/set01', 'p$index.png', 100, 100);
    }

    // A set the scan finds but cannot read.
    Directory(p.join(directory.path, 'source/set02'))
        .createSync(recursive: true);

    final release = testRelease(p.join(directory.path, 'source'));
    final state = testState(release);

    await openPhotosets(tester, state);

    // Pick cannot run before the scan has, so the wait is for the end of the
    //
    // run.
    await scanAndWait(tester);

    // A scan is a read, so it shows nothing: there is no list to name the sets,
    //
    // and no photo for the grid to place.
    expect(find.byType(Positioned), findsNothing);

    await clickAndWait(
      tester,
      find.text('Pick'),
      find.byKey(const ValueKey('pickOptionsDialog')),
    );

    // A set this small is picked in full; the set with no photos is picked as
    //
    // nothing.
    // The same widget draws the list and the grid, so the run has already
    //
    // built the tiles it wrote by the time it answers.
    await confirmPick(tester);

    for (var index = 0; index < 3; index++) {
      expect(
        find.byKey(
          ValueKey((
            'photoTile',
            p.join(directory.path, 'set01', 'p$index.png'),
          )),
        ),
        findsOneWidget,
      );
    }

    // Three tiles and nothing else: the set with no photos has no tile, and
    //
    // nothing else is drawn for it.
    expect(find.byType(Positioned), findsNWidgets(3));
  });

  // A tile's picture is the thumbnail the run wrote for its photo when that
  //
  // file is on disk, and the photo when it is not (`ai/picking.md` §8). The
  //
  // tile is still the photo's: the grid positions it by the photo and the line
  //
  // under it names the photo, so only the picture inside it is the thumbnail.
  testWidgets(
    'a tile shows the thumbnail when it is on disk and the photo when not',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      // One photo above the cap, so the fake tool writes a thumbnail for it,
      //
      // and one already within it, so nothing is written and that tile takes
      //
      // the fallback path.
      writePhotoAt('source/set01', 'big.png', 1200, 900);
      writePhotoAt('source/set01', 'small.png', 100, 100);

      final ffmpeg = _FakeFfmpeg();
      final release = testRelease(p.join(directory.path, 'source'));
      final state = testState(release, ffmpeg: ffmpeg);

      await openPhotosets(tester, state);

      await scanAndWait(tester);

      await clickAndWait(
        tester,
        find.byKey(const ValueKey('photosetPickButton')),
        find.byKey(const ValueKey('pickOptionsDialog')),
      );

      // A pack this small is picked in full, so both tiles are drawn.
      await confirmPick(tester);

      // The same widget draws the list and the grid, so a run rebuilds both as
      //
      // it copies, and the test reads what it wrote without building again.

      expect(
        find.byKey(
          ValueKey(('photoTile', p.join(directory.path, 'set01', 'big.png'))),
        ),
        findsOneWidget,
      );

      final paths = tester
          .widgetList<Image>(find.byType(Image))
          .map((image) => (image.image as FileImage).file.path);

      expect(
        paths,
        containsAll([
          p.join(directory.path, 'set01', '_rp_thumb_big.png.jpg'),
          p.join(directory.path, 'set01', 'small.png'),
        ]),
      );
    },
  );

  // A run rewrites a thumbnail under the same name, so the tile that shows it
  //
  // has to re-resolve it, which is what `AGENTS.md` §5 requires: the cache
  //
  // entry for the path it wrote is emptied, and the key changes with the
  //
  // generation. A second run cannot be waited for, because its count is already
  //
  // what the first one reached, so the test reports the record through the
  //
  // callback the section uses.
  testWidgets('a tile re-resolves a thumbnail written under the same name', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    writePhotoAt('source/set01', 'big.png', 1200, 900);

    final ffmpeg = _FakeFfmpeg();
    final release = testRelease(p.join(directory.path, 'source'));
    final state = testState(release, ffmpeg: ffmpeg);

    await openPhotosets(tester, state);

    await scanAndWait(tester);

    await clickAndWait(
      tester,
      find.byKey(const ValueKey('photosetPickButton')),
      find.byKey(const ValueKey('pickOptionsDialog')),
    );

    // A set this small is picked in full.
    await confirmPick(tester);

    await openPhotosets(tester, state);

    final record = ImageRecord(
      item: 'set01',
      kind: ImageKind.photo,
      file: 'set01/big.png',
      urls: const {},
    );

    final key = tester.widget<Image>(find.byType(Image).first).key;

    // The picture is the thumbnail, so the key names that path.
    expect((key as ValueKey<String>).value, contains('_rp_thumb_'));

    state.recordCopy(record);

    await openPhotosets(tester, state);

    expect(
      tester.widget<Image>(find.byType(Image).first).key,
      isNot(key),
      reason: 'the tile must re-resolve the rewritten thumbnail',
    );
  });
}

// What the feature hands to the editor's write path is the values the scan
///
/// counted. A test that does not check them takes a function that takes
///
/// nothing, because the helper's default has to be one value rather than a
///
/// function written at each call.
void discardValues(Map<String, String> values) {}

/// The same for the notice a run sends when it wrote images, for the same
/// reason.
void discardNotice() {}

/// The same for the two progress callbacks: a test that is not about what a run
///
/// reports while it works takes a function that does nothing with the report,
///
/// so the tests that are about it are the ones that read it.
void discardScanProgress(ScanProgress progress) {}

void discardCopyProgress(CopyProgress progress) {}

/// A reader that reads one set and then waits, so a test can look at what a
///
/// widget shows between two reports (`ai/photoset_pack.md` §4). A reader is
///
/// called on another isolate, so it holds nothing an isolate cannot take: the
///
/// name it was given and the files it lists.
class _SlowReader implements PhotosetReader {
  _SlowReader({required this.slow});

  /// How long this reader waits on the name it is given. The window between two
  ///
  /// reports has to be wide enough that the test sees the state between them
  ///
  /// rather than racing it, and it stays inside the bound the test's wait uses.
  static const delay = Duration(seconds: 5);

  /// The set this reader waits on, named as the scan names an entry. The scan
  ///
  /// reads the items in order, so the sets before it are read first and
  ///
  /// reported first.
  final String slow;

  @override
  bool canRead(SourceEntry entry) => entry.isDirectory;

  @override
  Future<List<ScannedPhoto>> read(String path) async {
    if (p.basename(path) == slow) {
      await Future.delayed(delay);
    }

    final entries = await Directory(path).list().toList();

    final names = [for (final entry in entries) p.basename(entry.path)];

    return [
      for (final name in names)
        ScannedPhoto(name: name, size: await File(p.join(path, name)).length()),
    ];
  }

  @override
  Future<List<int>> photoBytes(String path, String name) async {
    try {
      return await File(p.join(path, name)).readAsBytes();
    } catch (_) {
      return const [];
    }
  }
}

/// A reader for an archive, so two items can share a display name without
///
/// writing a real ZIP.
class _FakeArchiveReader implements PhotosetReader {
  @override
  bool canRead(SourceEntry entry) => entry.name.endsWith('.zip');

  @override
  Future<List<ScannedPhoto>> read(String path) async => [
    const ScannedPhoto(name: 'a.png', size: 0),
  ];

  @override
  Future<List<int>> photoBytes(String path, String name) async {
    try {
      return await File(p.join(path, name)).readAsBytes();
    } catch (_) {
      return const [];
    }
  }
}

/// A reader for a container it cannot read at all, so a test can show what the
/// scan and the log do with the one case a reader cannot answer for itself
/// (`ai/photoset_pack.md` §4).
class _UnreadableReader implements PhotosetReader {
  @override
  bool canRead(SourceEntry entry) => entry.name.endsWith('.zip');

  @override
  Future<List<ScannedPhoto>> read(String path) async =>
      throw Exception('cannot read this archive');

  @override
  Future<List<int>> photoBytes(String path, String name) async => const [];
}

/// The tool a pick run writes a preview thumbnail with (`ai/picking.md` §8). It
///
/// records the calls it was asked for and writes a stub file for the one it
///
/// accepts, so a test can tell what the run wrote apart from what it decided to
///
/// write. `failsFor` is the set of inputs it refuses, and `notAvailable` is the
///
/// tool not being installed: neither writes a file, which is the case the tile
///
/// falls back for.
class _FakeFfmpeg implements Ffmpeg {
  _FakeFfmpeg({this.failsFor = const {}, this.notAvailable = false});

  final Set<String> failsFor;
  final bool notAvailable;

  final calls = <({String inputPath, String outputPath, int maxSize})>[];

  @override
  ToolRunner get runner => testRunner();

  @override
  Future<ToolRunResult> version({required String releaseDirectory}) async =>
      const ToolRunSuccess(stdout: '', stderr: '');

  @override
  Future<ToolRunResult> resizeImage({
    required String releaseDirectory,
    required String inputPath,
    required String outputPath,
    required int maxSize,
  }) async {
    calls.add((inputPath: inputPath, outputPath: outputPath, maxSize: maxSize));

    if (notAvailable) {
      return const ToolRunNotAvailable();
    }

    if (failsFor.contains(p.basename(inputPath))) {
      return const ToolRunFailure(exitCode: 1, stdout: '', stderr: '');
    }

    // A file the widget test can find; its contents are not a real image.
    File(outputPath).writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);

    return const ToolRunSuccess(stdout: '', stderr: '');
  }

  // Not a call this feature makes; the fake is the tool, and the tool has the
  //
  // calls the app can ask it for.
  @override
  Future<ToolRunResult> screenshot({
    required String releaseDirectory,
    required String inputPath,
    required String outputPath,
    required double seekSeconds,
  }) async => const ToolRunSuccess(stdout: '', stderr: '');
}

/// A converter that holds on the item it is asked for, so a test can look at
/// what the widget shows between two reports (`ai/doc.md` §9), the way
/// `_SlowReader` does for the scan.
///
/// It answers the direction as a real run does while it is going: a real run
/// renames the folder the direction is read from and leaves the new one empty
/// until it writes, so nothing there answers while it works, and only the row
/// that started the run still knows which way the pack was being converted.
class _SlowConverter extends PhotosetConverter {
  _SlowConverter() : super();

  /// How long this converter holds on an item. The window between two reports
  /// has to be wide enough that the test sees the state between them, and it
  /// stays inside the bound the test's wait uses.
  static const delay = Duration(seconds: 2);

  bool running = false;

  @override
  PackKind? packKind(String sourcePath, List<String> itemPaths) =>
      running ? null : super.packKind(sourcePath, itemPaths);

  @override
  Future<ConversionResult> convert(
    String sourcePath,
    List<ConversionItem> items, {
    required void Function(ConversionProgress progress) onProgress,
  }) async {
    running = true;

    onProgress(ConversionProgress(done: 0, total: items.length));

    final converted = <ConvertedItem>[];

    for (final item in items) {
      await Future.delayed(delay);

      converted.add(
        ConvertedItem(itemPath: item.itemPath, convertedPath: item.displayName),
      );

      onProgress(
        ConversionProgress(
          done: converted.length,
          total: items.length,
          item: converted.last,
        ),
      );
    }

    return ConversionSuccess(
      backupPath: backupPath(sourcePath),
      items: converted,
    );
  }
}
