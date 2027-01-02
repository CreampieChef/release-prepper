import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import 'package:release_prepper/feature/progress/progress_controller.dart';
import 'package:release_prepper/feature/release/file_size.dart';
import 'package:release_prepper/feature/release/release.dart';
import 'package:release_prepper/feature/release/release_fields.dart';
import 'package:release_prepper/feature/release/release_type.dart';
import 'package:release_prepper/feature/release/tracker.dart';
import 'package:release_prepper/feature/section_title.dart';
import 'package:release_prepper/feature/torrent/torrent_section.dart';
import 'package:release_prepper/l10n/app_localizations.dart';
import 'package:release_prepper/service/launcher/path_opener.dart';
import 'package:release_prepper/service/native_tools/mkbrr.dart';
import 'package:release_prepper/service/tracker/tracker_config.dart';
import 'package:release_prepper/service/tracker/tracker_config_store.dart';

import 'test_bencode.dart';
import 'test_runner.dart';

// The wrapper answers with the result the test gives instead of running the
// tool. Only `create()`, `plan()` and `modify()` are overridden, so the
// arguments stay the ones the app builds.
class _FakeMkbrr extends Mkbrr {
  _FakeMkbrr(
    this.result, {
    this.progress = const [],
    this.writeFile = false,
    // What each plan answers with, in the order the calls are made. The default
    // is an answer the rules accept, so a test that does not look at the size
    // check sees the section as one that has an answer for its source, and
    // Create is not gated by a refusal the test did not ask for.
    this.plans = const [
      MkbrrPlanned(pieceLengthExponent: 18, predictedSize: 8192),
    ],
  }) : super(runner: testRunner());

  final MkbrrResult result;

  /// What the run reports while it works.
  final List<MkbrrProgress> progress;

  /// Whether the fake writes the file a flag change would write. A test that
  /// looks at what the row shows after the change needs the file to hold the
  /// new flag, and the fake does not run the tool.
  final bool writeFile;

  /// What each plan answers with, in the order the calls are made.
  final List<MkbrrResult> plans;

  /// Set when a test wants to look at the section while the run is going.
  Completer<void>? gate;

  /// What each call was given, as the source and the output path.
  final calls = <List<String>>[];

  /// What each flag change was given, as the file, the name, and the flag.
  final modifyCalls = <List<String>>[];

  /// What each run was given as the maximum, which is the byte count the rules
  /// answer with: the conversion to 2^n is the wrapper's, and this fake does
  /// not run the tool, so the value it records is what the controller passed.
  final maxes = <int?>[];

  /// What each run was given as the piece length the check found, which is the
  /// exponent itself, asked for as a value rather than as a maximum.
  final pieces = <int?>[];

  /// What each plan was given, as the exponent it was asked for, or nothing
  /// when the tool was left to choose.
  final asked = <int?>[];

  @override
  Future<MkbrrResult> create({
    required String releaseDirectory,
    required String sourcePath,
    required String outputPath,
    required bool private,
    required void Function(MkbrrProgress progress) onProgress,
    int? maxPieceLength,
    int? pieceLengthExponent,
  }) async {
    calls.add([sourcePath, outputPath]);
    maxes.add(maxPieceLength);
    pieces.add(pieceLengthExponent);

    for (final segment in progress) {
      onProgress(segment);
    }

    if (gate != null) await gate!.future;

    return result;
  }

  @override
  Future<MkbrrResult> plan({
    required String releaseDirectory,
    required String sourcePath,
    required bool private,
    int? maxPieceLength,
    int? pieceLengthExponent,
  }) async {
    asked.add(pieceLengthExponent);

    if (gate != null) await gate!.future;

    return plans[asked.length - 1];
  }

  @override
  Future<MkbrrResult> modify({
    required String releaseDirectory,
    required String torrentPath,
    required String outputName,
    required bool private,
  }) async {
    modifyCalls.add([torrentPath, outputName, private.toString()]);

    if (writeFile) {
      File(torrentPath).writeAsBytesSync(torrentBytes(private));
    }

    if (gate != null) await gate!.future;

    return result;
  }
}

// The bytes a real torrent file is, with the flag the test asks for, built from
// the parts in `test_bencode.dart`.
List<int> torrentBytes(bool private) => utf8.encode(
  bencodeDict(
    bencodeEntry(
      'info',
      bencodeDict(bencodeEntry('private', bencodeInteger(private ? 1 : 0))),
    ),
  ),
);

// The opener answers with the result the test gives instead of asking the OS.
class _FakePathOpener extends PathOpener {
  _FakePathOpener(this.result);

  final OpenPathResult result;

  /// The paths each call asked for.
  final calls = <String>[];

  @override
  Future<OpenPathResult> open(String path) async {
    calls.add(path);

    return result;
  }
}

// The store answers with what the test gives instead of reading a file, so no
// test reaches the app data directory. The rules the run is given are what this
// answers with, as the reader states them.
class _FakeStore extends TrackerConfigStore {
  _FakeStore(this.result)
    : super(appDirectory: () async => Directory.systemTemp);

  final TrackerConfigResult result;

  @override
  Future<TrackerConfigResult> load() async => result;
}

// The editor registers this section's rebuild. A test that does not look at
// what the source row says does not need it, so it ignores it. A default
// parameter must be a constant, so this is a named function rather than a
// lambda.
void ignoreSourceChanged(void Function() rebuild) {}

// The same for the notice the pick is, which is the point the size check is
// asked for.
void ignoreSourcePick(void Function() onPicked) {}

// The same for the write path the editor owns for what `release.json` stores.
void ignorePrivateChanged(bool private) {}

// The same for the save path, the one for the case where a run changed the file
// the flag describes.
Future<void> ignorePrivateSaved(bool private) async {}

// The same for the notice a run ends with: a test that does not look at what
// the editor is told does not need it.
void ignoreFileWritten() {}

void main() {
  final release = Release(
    name: 'my release',
    directoryPath: '/tmp/release_prepper_test',
    tracker: Tracker.pornolab,
    releaseType: ReleaseType.singleVideo,
    source: '/home/user/videos/movie.mp4',
    fields: FieldValues(),
    items: [
      ReleaseItem(
        path: 'movie.mp4',
        type: itemTypeVideo,
        fields: FieldValues(),
      ),
    ],
  );

  Widget app({
    required _FakeMkbrr mkbrr,
    required _FakePathOpener opener,
    required Release release,
    // The editor registers this section's rebuild; a test that does not look at
    // what the source row says does not need it, so the default is the no-op
    // above.
    void Function(void Function()) subscribeSourceChanged = ignoreSourceChanged,
    // The same for the pick notice, the one the size check is asked for.
    void Function(void Function()) subscribeSourcePick = ignoreSourcePick,
    // The same for the write paths: a test that does not look at what they
    // record does not need them.
    void Function(bool) onPrivateChanged = ignorePrivateChanged,
    Future<void> Function(bool) onPrivateSaved = ignorePrivateSaved,
    // The same for the notice a run ends with: a test that does not look at
    // what the editor is told does not need it.
    void Function() onFileWritten = ignoreFileWritten,
    // What the run is given: the empty answer is the app's own rules, which is
    // what a test that does not look at what the run receives does not need.
    TrackerConfigResult rules = const TrackerConfigRead(configs: {}),
  }) => MultiProvider(
    providers: [
      Provider<Mkbrr>(create: (_) => mkbrr),
      Provider<PathOpener>(create: (_) => opener),
      Provider<TrackerConfigStore>(create: (_) => _FakeStore(rules)),
      ChangeNotifierProvider<ProgressController>(
        create: (_) => ProgressController(),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(
          child: TorrentSection(
            release: release,
            subscribeSourceChanged: subscribeSourceChanged,
            subscribeSourcePick: subscribeSourcePick,
            onPrivateChanged: onPrivateChanged,
            onPrivateSaved: onPrivateSaved,
            onFileWritten: onFileWritten,
          ),
        ),
      ),
    ),
  );

  // A release with the flag the test asks for. The tests share one release
  // object, and a write path that would carry the change into the next test, so
  // a test that looks at the flag builds its own. The type is the single video
  // one unless a test needs another, because which rules apply is the type's.
  Release releaseWith({
    required bool torrentPrivate,
    String directoryPath = '/tmp/release_prepper_test',
    String source = '/home/user/videos/movie.mp4',
    ReleaseType releaseType = ReleaseType.singleVideo,
  }) => Release(
    name: 'my release',
    directoryPath: directoryPath,
    tracker: Tracker.pornolab,
    releaseType: releaseType,
    source: source,
    fields: FieldValues(),
    items: [],
    torrentPrivate: torrentPrivate,
  );

  Finder flagCheckbox() => find.descendant(
    of: find.byKey(const ValueKey('torrentPrivate')),
    matching: find.byType(Checkbox),
  );

  // One run per test: the section keeps the outcome as its own state, so a test
  // that ran once and then pumped the same widget again would still show the
  // first run's outcome.
  Future<void> run(
    WidgetTester tester,
    AppLocalizations l10n,
    MkbrrResult result, {
    _FakePathOpener? opener,
  }) async {
    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(result),
        opener: opener ?? _FakePathOpener(const PathOpened()),
        release: release,
      ),
    );

    await tester.tap(find.text(l10n.torrentButton));
    await tester.pumpAndSettle();
  }

  // The controller asks the store at the point of the run, and the run is
  // given the value the rules answer with for the release's tracker. What the
  // fake records is the byte count, because the conversion to 2^n is the
  // wrapper's and the fake does not run the tool.
  testWidgets(
    'the run is given the maximum as the store answers with it, not as the '
    'app knows it',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;

      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      final mkbrr = _FakeMkbrr(const MkbrrCreated(path: 'out.torrent'));

      await tester.pumpWidget(
        app(
          mkbrr: mkbrr,
          opener: _FakePathOpener(const PathOpened()),
          release: release,
          rules: const TrackerConfigRead(
            configs: {
              Tracker.pornolab: TrackerConfig({maxPieceLengthKey: 262144}),
            },
          ),
        ),
      );

      await tester.tap(find.text(l10n.torrentButton));
      await tester.pumpAndSettle();

      expect(mkbrr.maxes, [262144]);
    },
  );

  // A file the reader rejects gates the call, so nothing is asked for and the
  // popup says what the configuration is. Each case has its own words, which is
  // what the mapping is for, so each is shown here. The section keeps a call's
  // answer as its own state, so each case needs its own widget: the same tree
  // pumped again would still show the first answer. The words are the popup's,
  // so once it is closed nothing is left in the section — the popup is the
  // answer, and a line under it would be the same thing said twice.
  //
  // For a type the check runs for, the popup is what the check shows, because
  // the check is asked for when the section opens with a source recorded, and
  // the run that needs the same rules is refused with it: nothing can be built
  // from rules that cannot be read, so there is no press left to make.
  testWidgets(
    'a rejected configuration is not run, and each case has its own words in the popup',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;

      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      const key = 'trackers.pornolab.maxPieceLength';

      // The values the rule allows, shown as the byte count and the same size
      // in the human form, which is what the case that names them lists.
      final values = expressiblePieceLengths()
          .map((bytes) => '$bytes (${humanFileSize(bytes.toString())})')
          .join(', ');

      final cases = [
        (TrackerConfigProblem.notReadable, '', l10n.configNotReadable),
        (TrackerConfigProblem.notJson, '', l10n.configNotJson),
        (TrackerConfigProblem.missingKey, key, l10n.configMissingKey(key)),
        (TrackerConfigProblem.wrongShape, key, l10n.configWrongShape(key)),
        (
          TrackerConfigProblem.notExpressible,
          key,
          l10n.configNotExpressible(key, values),
        ),
        (
          TrackerConfigProblem.unknownTracker,
          'trackers.shelfservice',
          l10n.configUnknownTracker('trackers.shelfservice'),
        ),
        (TrackerConfigProblem.writeFailed, '', l10n.configWriteFailed),
      ];

      for (final (problem, detail, words) in cases) {
        await tester.pumpWidget(const SizedBox());

        final mkbrr = _FakeMkbrr(const MkbrrCreated(path: 'out.torrent'));

        await tester.pumpWidget(
          app(
            mkbrr: mkbrr,
            opener: _FakePathOpener(const PathOpened()),
            release: release,
            rules: TrackerConfigRejected(problem: problem, detail: detail),
          ),
        );

        await tester.pumpAndSettle();

        // The check was refused, and the run that needed the same rules with
        // it, so nothing was walked and nothing was run.
        expect(mkbrr.asked, isEmpty, reason: 'the case is $problem');
        expect(mkbrr.calls, isEmpty, reason: 'the case is $problem');
        expect(
          find.byType(AlertDialog),
          findsOneWidget,
          reason: 'the case is $problem',
        );
        expect(
          find.text(l10n.configErrorTitle),
          findsOneWidget,
          reason: 'the case is $problem',
        );
        expect(
          find.text(words),
          findsOneWidget,
          reason: 'the case is $problem',
        );

        await tester.tap(find.text(l10n.close));
        await tester.pumpAndSettle();

        expect(
          find.text(words),
          findsNothing,
          reason: 'the case is $problem, and the popup is what said it',
        );
      }
    },
  );

  // The words for the case that lists values show them as the byte count with
  // the same size in the human form, so one of them can be written into the
  // file as it is read. The text the test expects is built from the exponent
  // range itself, so it is not the same expression the section uses, and every
  // value the popup shows is checked against the rule the reader applies: the
  // words and the rule cannot disagree about what is allowed.
  testWidgets(
    'the case that lists values shows each as the byte count and the human size',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;

      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      const key = 'trackers.pornolab.maxPieceLength';

      final shown = [
        for (
          var exponent = firstPieceLengthExponent;
          exponent <= lastPieceLengthExponent;
          exponent++
        )
          '${1 << exponent} (${humanFileSize((1 << exponent).toString())})',
      ];

      expect(
        shown.first,
        '65536 (64.0 KiB)',
        reason: 'the first value the rule allows',
      );
      expect(
        shown.last,
        '134217728 (128.0 MiB)',
        reason: 'the last value the rule allows',
      );

      final values = shown.join(', ');

      final mkbrr = _FakeMkbrr(const MkbrrCreated(path: 'out.torrent'));

      await tester.pumpWidget(
        app(
          mkbrr: mkbrr,
          opener: _FakePathOpener(const PathOpened()),
          release: release,
          rules: TrackerConfigRejected(
            problem: TrackerConfigProblem.notExpressible,
            detail: key,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text(l10n.configNotExpressible(key, values)), findsOneWidget);

      // What the popup lists is what the rule accepts, so a value shown as
      // allowed is a value the reader would take.
      for (final value in values.split(', ')) {
        expect(
          isExpressiblePieceLength(int.parse(value.split(' ').first)),
          isTrue,
          reason: 'the popup shows $value as allowed',
        );
      }
    },
  );

  // The popup is capped at 1000 px like the other popups, so the list of values
  // it names is lines rather than a popup as wide as the window.
  testWidgets('the popup is capped at 1000 px wide', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    const key = 'trackers.pornolab.maxPieceLength';

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrCreated(path: 'out.torrent')),
        opener: _FakePathOpener(const PathOpened()),
        release: release,
        rules: TrackerConfigRejected(
          problem: TrackerConfigProblem.notExpressible,
          detail: key,
        ),
      ),
    );

    await tester.pumpAndSettle();

    // The box the dialog builds from the constraints it is given, which is the
    // one inside the popup: the other ConstrainedBox with this width is the
    // section cap the widget is built inside.
    expect(
      tester
          .getSize(
            find.descendant(
              of: find.byType(AlertDialog),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is ConstrainedBox &&
                    widget.constraints.maxWidth == 1000,
              ),
            ),
          )
          .width,
      1000,
    );
  });

  // The file the section is about is the one a run would write, and a run the
  // configuration refused wrote nothing, so the notice the editor is not told
  // for it. The run is asked for here through the type the size check does not
  // run for, because for a checked type the gate refused the check at open and
  // there is no press left to make.
  testWidgets(
    'a run the configuration refused does not make the notice a run makes',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;

      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      var notices = 0;

      await tester.pumpWidget(
        app(
          mkbrr: _FakeMkbrr(const MkbrrCreated(path: 'out.torrent')),
          opener: _FakePathOpener(const PathOpened()),
          release: releaseWith(
            torrentPrivate: true,
            source: '/home/user/images',
            releaseType: ReleaseType.imageFolderUpload,
          ),
          onFileWritten: () => notices++,
          rules: const TrackerConfigRejected(
            problem: TrackerConfigProblem.notJson,
            detail: '',
          ),
        ),
      );

      await tester.tap(find.text(l10n.torrentButton));
      await tester.pumpAndSettle();

      expect(notices, 0);
    },
  );

  // With no source picked there is nothing to hash, so the title row has no
  // action, the section says what has to happen first instead, and the flag row
  // is not drawn: with neither a source nor a file there is no run the flag
  // could be asked for and no file it describes (rule 14). Which of the two
  // wordings it says is the release type's rule (`release_fields.dart`): the
  // single video type picks a file, a pack picks a folder.
  testWidgets('with no source and no file the section says what to pick first and draws no '
      'flag row', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrNotPresent()),
        opener: _FakePathOpener(const PathOpened()),
        release: Release(
          name: 'my release',
          directoryPath: '/tmp/release_prepper_test',
          tracker: Tracker.pornolab,
          releaseType: ReleaseType.singleVideo,
          source: '',
          fields: FieldValues(),
          items: [],
        ),
      ),
    );

    expect(find.text(l10n.torrentButton), findsNothing);
    expect(find.text(l10n.torrentPickFileFirst), findsOneWidget);
    expect(find.byKey(const ValueKey('torrentPrivate')), findsNothing);
  });

  testWidgets('a type that picks a folder says so', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrNotPresent()),
        opener: _FakePathOpener(const PathOpened()),
        release: Release(
          name: 'my release',
          directoryPath: '/tmp/release_prepper_test',
          tracker: Tracker.pornolab,
          releaseType: ReleaseType.videoPack,
          source: '',
          fields: FieldValues(),
          items: [],
        ),
      ),
    );

    expect(find.text(l10n.torrentPickFolderFirst), findsOneWidget);
  });

  // The source row is not part of this section, and typing in it does not
  // rebuild the editor, so the section is only updated through the rebuild it
  // registered (`ai/torrents.md`).
  testWidgets('the button appears when the editor says a source was picked', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    void Function()? rebuild;

    final picked = Release(
      name: 'my release',
      directoryPath: '/tmp/release_prepper_test',
      tracker: Tracker.pornolab,
      releaseType: ReleaseType.singleVideo,
      source: '',
      fields: FieldValues(),
      items: [],
    );

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrNotPresent()),
        opener: _FakePathOpener(const PathOpened()),
        release: picked,
        subscribeSourceChanged: (callback) => rebuild = callback,
      ),
    );

    expect(find.text(l10n.torrentButton), findsNothing);

    // The path is written to the model, and the editor tells this section.
    picked.source = '/home/user/videos/movie.mp4';

    rebuild!();
    await tester.pump();

    expect(find.text(l10n.torrentButton), findsOneWidget);
    expect(find.text(l10n.torrentPickFileFirst), findsNothing);
  });

  // The lines are what the answer is, so the text the test expects is built
  // from the same helpers the section uses: the human form of a byte count, and
  // 2^n for an exponent. They are not copies of the section's expressions, so
  // the test checks what the section says rather than how it says it.
  String estimate(AppLocalizations l10n, int size, int exponent) =>
      l10n.torrentSizeEstimate(
        humanFileSize(size.toString()),
        humanFileSize((1 << exponent).toString()),
      );

  String refused(AppLocalizations l10n, int size, int exponent, int limit) =>
      l10n.torrentSizeError(
        humanFileSize(size.toString()),
        humanFileSize((1 << exponent).toString()),
        humanFileSize(limit.toString()),
      );

  // The button is the last thing in the section, so the answer about the size
  // is what the user reads before the action that is gated on it. The test
  // keeps what it checked before: the section cap, the button not being in the
  // title row, and no bar before a run.
  testWidgets('the Create button is the last thing the section draws', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrCreated(path: 'out.torrent')),
        opener: _FakePathOpener(const PathOpened()),
        release: release,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SectionTitle), findsOneWidget);
    expect(find.text(l10n.torrentSectionTitle), findsOneWidget);
    expect(find.text(l10n.torrentButton), findsOneWidget);

    final sectionRect = tester.getRect(
      find.byKey(const ValueKey('torrentSection')),
    );
    expect(sectionRect.width, closeTo(1000, 0.5));
    expect(
      find.ancestor(
        of: find.widgetWithText(FilledButton, l10n.torrentButton),
        matching: find.byType(SectionTitle),
      ),
      findsNothing,
    );

    final lineRect = tester.getRect(find.text(estimate(l10n, 8192, 18)));
    final flagRect = tester.getRect(
      find.byKey(const ValueKey('torrentPrivate')),
    );
    final createRect = tester.getRect(
      find.widgetWithText(FilledButton, l10n.torrentButton),
    );
    expect(createRect.top, greaterThan(flagRect.bottom));
    expect(createRect.top, greaterThan(lineRect.bottom));

    // Nothing has run, so there is nothing to show.
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  // The size check is asked for at the points a source is chosen: the section
  // opening with one already recorded, and the pick. The row being typed into
  // is not one of them, because a path typed one keystroke at a time is not
  // something to walk once per character (`ai/torrents.md` §The size check).
  testWidgets(
    'the check is asked for when a source is picked, and not when the '
    'row is typed into',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;

      final mkbrr = _FakeMkbrr(const MkbrrNotPresent());

      void Function()? picked;
      void Function()? rebuild;

      final chosen = releaseWith(torrentPrivate: true, source: '');

      await tester.pumpWidget(
        app(
          mkbrr: mkbrr,
          opener: _FakePathOpener(const PathOpened()),
          release: chosen,
          subscribeSourceChanged: (callback) => rebuild = callback,
          subscribeSourcePick: (callback) => picked = callback,
        ),
      );

      await tester.pumpAndSettle();

      // Nothing is asked for a source that is not there.
      expect(mkbrr.asked, isEmpty);

      // The pick is the point the check is asked for.
      chosen.source = '/home/user/videos/movie.mp4';

      picked!();
      await tester.pumpAndSettle();

      expect(mkbrr.asked, [null]);

      // The row is written to again, which is not a pick: the tool is not asked
      // to walk a path typed one character at a time.
      chosen.source = '/home/user/videos/other.mp4';

      rebuild!();
      await tester.pumpAndSettle();

      expect(mkbrr.asked, [null]);
    },
  );

  // A release can be opened with a source already recorded, so the check is
  // asked for when the section opens. The first call is the one a run would be
  // built from: the tool's own choice, capped at the tracker's maximum.
  testWidgets('the check is asked for when the section opens with a source '
      'already recorded', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final mkbrr = _FakeMkbrr(const MkbrrNotPresent());

    await tester.pumpWidget(
      app(
        mkbrr: mkbrr,
        opener: _FakePathOpener(const PathOpened()),
        release: release,
      ),
    );

    await tester.pumpAndSettle();

    expect(mkbrr.asked, [null]);

    // The answer is the estimate, because the file it predicts is under the
    // maximum the app knows for this tracker.
    expect(find.text(estimate(l10n, 8192, 18)), findsOneWidget);
  });

  // An answer is the answer for the files the tool walked, so it is not shown
  // for a different source until the tool has walked that one.
  testWidgets('an answer is not shown for a source it was not computed for', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final mkbrr = _FakeMkbrr(const MkbrrNotPresent());

    void Function()? rebuild;

    final typed = releaseWith(
      torrentPrivate: true,
      source: '/home/user/videos/movie.mp4',
    );

    await tester.pumpWidget(
      app(
        mkbrr: mkbrr,
        opener: _FakePathOpener(const PathOpened()),
        release: typed,
        subscribeSourceChanged: (callback) => rebuild = callback,
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text(estimate(l10n, 8192, 18)), findsOneWidget);

    // The row is written to, which is not a pick, so nothing is walked for the
    // new path and the first answer is not the answer for it.
    typed.source = '/home/user/videos/other.mp4';

    rebuild!();
    await tester.pumpAndSettle();

    expect(find.text(estimate(l10n, 8192, 18)), findsNothing);
    expect(mkbrr.asked, [null]);
  });

  // The search goes upward through the exponents it can ask for and stops at
  // the first answer the rules accept, which is the smallest the app can be
  // asked for. The run is built from that answer, stated as a value because it
  // is the app's choice rather than the tool's.
  testWidgets('the search stops at the first answer the rules accept, and the run '
      'is built from it', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final mkbrr = _FakeMkbrr(
      const MkbrrCreated(path: 'out.torrent'),
      plans: [
        const MkbrrPlanned(pieceLengthExponent: 16, predictedSize: 2097152),
        const MkbrrPlanned(pieceLengthExponent: 17, predictedSize: 921600),
      ],
    );

    await tester.pumpWidget(
      app(
        mkbrr: mkbrr,
        opener: _FakePathOpener(const PathOpened()),
        release: release,
        rules: const TrackerConfigRead(
          configs: {
            Tracker.pornolab: TrackerConfig({
              maxPieceLengthKey: 16 * 1024 * 1024,
              maxFileSizeKey: 1024 * 1024,
            }),
          },
        ),
      ),
    );

    await tester.pumpAndSettle();

    // The first answer is over the maximum, so the search asks for the exponent
    // above it and stops at the answer it accepts.
    expect(mkbrr.asked, [null, 17]);
    expect(find.text(estimate(l10n, 921600, 17)), findsOneWidget);

    await tester.tap(find.text(l10n.torrentButton));
    await tester.pumpAndSettle();

    expect(mkbrr.pieces, [17]);
  });

  // Nothing fits when the largest piece the rules allow still gives a file over
  // the maximum: that is said as the reason, and Create is disabled because no
  // run can make a file the tracker would accept.
  testWidgets('the line names the reason Create is disabled when nothing fits', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final mkbrr = _FakeMkbrr(const MkbrrNotPresent());

    await tester.pumpWidget(
      app(
        mkbrr: mkbrr,
        opener: _FakePathOpener(const PathOpened()),
        release: release,
        rules: const TrackerConfigRead(
          configs: {
            Tracker.pornolab: TrackerConfig({
              maxPieceLengthKey: 1 << 18,
              maxFileSizeKey: 1024,
            }),
          },
        ),
      ),
    );

    await tester.pumpAndSettle();

    // The tool's own choice is already the maximum the rules allow, so there is
    // nothing to search and the answer is the one the search could not improve.
    expect(mkbrr.asked, [null]);

    final words = refused(l10n, 8192, 18, 1024);

    expect(find.text(words), findsOneWidget);
    expect(
      Theme.of(tester.element(find.text(words))).colorScheme.error,
      tester.widget<Text>(find.text(words)).style?.color,
    );

    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, l10n.torrentButton),
    );
    expect(button.onPressed, null);
  });

  // A path typed into the row has no answer, because the check is asked for at
  // a pick and not at every keystroke, so Create asks for it first. A search
  // that refuses is not a run: the app does not guess a piece length it cannot
  // know.
  testWidgets(
    'Create asks for the check for a typed path, and a refused search '
    'is not a run',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;

      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      final mkbrr = _FakeMkbrr(const MkbrrCreated(path: 'out.torrent'));

      void Function()? rebuild;

      final typed = releaseWith(torrentPrivate: true, source: '');

      await tester.pumpWidget(
        app(
          mkbrr: mkbrr,
          opener: _FakePathOpener(const PathOpened()),
          release: typed,
          subscribeSourceChanged: (callback) => rebuild = callback,
          rules: const TrackerConfigRead(
            configs: {
              Tracker.pornolab: TrackerConfig({
                maxPieceLengthKey: 1 << 18,
                maxFileSizeKey: 1024,
              }),
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(mkbrr.asked, isEmpty);

      // The path is written through the row, which is not a pick, so nothing is
      // walked and Create is the point the check is asked for.
      typed.source = '/home/user/videos/movie.mp4';

      rebuild!();
      await tester.pumpAndSettle();

      expect(mkbrr.asked, isEmpty);

      await tester.tap(find.text(l10n.torrentButton));
      await tester.pumpAndSettle();

      expect(mkbrr.asked, [null]);
      expect(find.text(refused(l10n, 8192, 18, 1024)), findsOneWidget);

      // Nothing was run, so the notice a run makes is not made and the message
      // a run writes is not shown.
      expect(mkbrr.calls, isEmpty);
      expect(find.textContaining('Created'), findsNothing);
    },
  );

  // The image folder is the type the check does not run for, so nothing about
  // size is asked for or said for it, and its run is built from the tracker's
  // maximum alone, as it was before the check existed.
  testWidgets('the type the check does not run for says nothing about size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final mkbrr = _FakeMkbrr(const MkbrrCreated(path: 'out.torrent'));

    await tester.pumpWidget(
      app(
        mkbrr: mkbrr,
        opener: _FakePathOpener(const PathOpened()),
        release: Release(
          name: 'my release',
          directoryPath: '/tmp/release_prepper_test',
          tracker: Tracker.pornolab,
          releaseType: ReleaseType.imageFolderUpload,
          source: '/home/user/images',
          fields: FieldValues(),
          items: [],
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(mkbrr.asked, isEmpty);
    expect(find.textContaining('Estimated torrent file'), findsNothing);

    await tester.tap(find.text(l10n.torrentButton));
    await tester.pumpAndSettle();

    // The run is still built from the maximum, with no piece length stated,
    // because there is no answer to build it from.
    expect(mkbrr.pieces, [null]);
    expect(mkbrr.maxes, [16 * 1024 * 1024]);
  });

  // A plan that cannot answer is said as the reason it cannot, with the same
  // words that tool's answer has anywhere else (rule 13). It is not the error
  // colour, because it is not a rule the app applied: it is a size the app does
  // not know. It is still an answer a run cannot be built from, so the button
  // is disabled for it too.
  testWidgets('a plan the tool could not answer says what it said', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final mkbrr = _FakeMkbrr(
      const MkbrrNotPresent(),
      plans: const [MkbrrPlanUnreadable()],
    );

    await tester.pumpWidget(
      app(
        mkbrr: mkbrr,
        opener: _FakePathOpener(const PathOpened()),
        release: release,
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text(l10n.mkbrrPlanUnreadable), findsOneWidget);

    // The refusal is the line drawn in the error colour, because it is the
    // reason Create is disabled. This one is not: it is not a rule the app
    // applied, it is a size the app does not know, so it is the plain line a
    // run's failure is.
    final style = tester
        .widget<Text>(find.text(l10n.mkbrrPlanUnreadable))
        .style;

    expect(
      style?.color,
      isNot(
        Theme.of(tester.element(find.text(l10n.mkbrrPlanUnreadable)))
            .colorScheme
            .error,
      ),
    );

    // But a run cannot be built from an answer that gives no piece length, so
    // the button is disabled all the same.
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, l10n.torrentButton),
    );
    expect(button.onPressed, null);
  });

  // A plan reports no progress, so a check has no bar: the line is the whole
  // answer, and the rows are inactive while the tool is being used for it.
  testWidgets(
    'a check has no bar, and the rows are inactive while it is going',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;

      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      final mkbrr = _FakeMkbrr(const MkbrrNotPresent());
      mkbrr.gate = Completer<void>();

      await tester.pumpWidget(
        app(
          mkbrr: mkbrr,
          opener: _FakePathOpener(const PathOpened()),
          release: release,
        ),
      );

      await tester.pump();

      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(tester.widget<Checkbox>(flagCheckbox()).onChanged, isNull);

      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, l10n.torrentButton),
      );
      expect(button.onPressed, null);

      mkbrr.gate!.complete();
      await tester.pumpAndSettle();

      expect(tester.widget<Checkbox>(flagCheckbox()).onChanged, isNotNull);
    },
  );

  // The bar shows the percentage as the tool reports it, and the button is
  // disabled while the run is going.
  testWidgets(
    'the bar shows the percentage as the tool reports it, and the button is '
    'disabled while the run is going',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;

      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      final mkbrr = _FakeMkbrr(
        const MkbrrCreated(path: 'out.torrent'),
        progress: [const MkbrrProgress(percent: 78)],
      );

      // The check answers first, so the run is held on its own and the section
      // can be looked at while it works.
      final gate = Completer<void>();

      await tester.pumpWidget(
        app(
          mkbrr: mkbrr,
          opener: _FakePathOpener(const PathOpened()),
          release: release,
        ),
      );

      await tester.pumpAndSettle();

      mkbrr.gate = gate;

      await tester.tap(find.text(l10n.torrentButton));

      // One frame, not a settled one: the run has not ended.
      await tester.pump();

      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        0.78,
      );
      expect(find.text(l10n.progressPercent(78)), findsOneWidget);

      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, l10n.torrentButton),
      );
      expect(button.onPressed, null);

      gate.complete();
      await tester.pumpAndSettle();

      // The run ended, so the outcome is shown with the bar.
      expect(find.text(l10n.torrentCreated('out.torrent')), findsOneWidget);
    },
  );

  // The rate and the remaining time are shown as the tool gives them, each on
  // its own line, and only when the segment had it.
  testWidgets('what the tool reports while it works is shown with the bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final mkbrr = _FakeMkbrr(
      const MkbrrCreated(path: 'out.torrent'),
      progress: [
        const MkbrrProgress(percent: 78, speed: '3.7 GiB/s', eta: '2m 3s'),
      ],
    );

    final gate = Completer<void>();

    await tester.pumpWidget(
      app(
        mkbrr: mkbrr,
        opener: _FakePathOpener(const PathOpened()),
        release: release,
      ),
    );

    // The check answers first, so the run is held on its own.
    await tester.pumpAndSettle();

    mkbrr.gate = gate;

    await tester.tap(find.text(l10n.torrentButton));
    await tester.pump();

    expect(find.text(l10n.progressPercent(78)), findsOneWidget);
    expect(find.text(l10n.torrentSpeed('3.7 GiB/s')), findsOneWidget);
    expect(find.text(l10n.torrentEta('2m 3s')), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a segment that reports no rate shows no line for it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final mkbrr = _FakeMkbrr(
      const MkbrrCreated(path: 'out.torrent'),
      progress: [const MkbrrProgress(percent: 40)],
    );

    final gate = Completer<void>();

    await tester.pumpWidget(
      app(
        mkbrr: mkbrr,
        opener: _FakePathOpener(const PathOpened()),
        release: release,
      ),
    );

    // The check answers first, so the run is held on its own.
    await tester.pumpAndSettle();

    mkbrr.gate = gate;

    await tester.tap(find.text(l10n.torrentButton));
    await tester.pump();

    expect(find.text(l10n.progressPercent(40)), findsOneWidget);

    // The lines are built only from a value the segment had, so the English
    // strings the loaded delegate gives appear nowhere.
    expect(find.textContaining('Speed:'), findsNothing);
    expect(find.textContaining('ETA:'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('the output is the release name in the release directory', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final mkbrr = _FakeMkbrr(const MkbrrCreated(path: 'out.torrent'));

    await tester.pumpWidget(
      app(
        mkbrr: mkbrr,
        opener: _FakePathOpener(const PathOpened()),
        release: release,
      ),
    );

    await tester.tap(find.text(l10n.torrentButton));
    await tester.pumpAndSettle();

    expect(mkbrr.calls.first, [
      '/home/user/videos/movie.mp4',
      p.join('/tmp/release_prepper_test', 'my release.torrent'),
    ]);
  });

  testWidgets('a run that wrote the file says where', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    await run(tester, l10n, const MkbrrCreated(path: 'out.torrent'));

    expect(find.text(l10n.torrentCreated('out.torrent')), findsOneWidget);
  });

  // The file is what the Upload draft section gates its publish action on, and
  // a file that appears is not something that section can see without building
  // again, so a run that wrote one tells the editor (`ai/pornolab_upload.md`
  // §7).
  testWidgets(
    'a run that wrote the file tells the editor, which is what builds the '
    'section that reads the file',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;

      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      final written = <String>[];

      await tester.pumpWidget(
        app(
          mkbrr: _FakeMkbrr(const MkbrrCreated(path: 'out.torrent')),
          opener: _FakePathOpener(const PathOpened()),
          release: release,
          onFileWritten: () => written.add('written'),
        ),
      );

      await tester.tap(find.text(l10n.torrentButton));
      await tester.pumpAndSettle();

      expect(written, ['written']);
    },
  );

  // The notice says what a run wrote, so a run that wrote nothing says nothing:
  // a failed run leaves no file, and the section that reads the file would show
  // the same thing if it were built again.
  testWidgets('a run that wrote no file tells the editor nothing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final written = <String>[];

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrRunFailed(exitCode: 1)),
        opener: _FakePathOpener(const PathOpened()),
        release: release,
        onFileWritten: () => written.add('written'),
      ),
    );

    await tester.tap(find.text(l10n.torrentButton));
    await tester.pumpAndSettle();

    expect(written, isEmpty);
  });

  // A flag change rewrites a file that is already there, so the run is the same
  // one that can make a file and it ends with the same notice.
  testWidgets('a flag change that rewrote the file tells the editor too', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    File(p.join(directory.path, 'my release.torrent'))
        .writeAsBytesSync(torrentBytes(true));

    final written = <String>[];

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(
          MkbrrModified(path: p.join(directory.path, 'my release.torrent')),
          writeFile: true,
        ),
        opener: _FakePathOpener(const PathOpened()),
        release: releaseWith(
          torrentPrivate: true,
          directoryPath: directory.path,
        ),
        onFileWritten: () => written.add('written'),
      ),
    );

    await tester.tap(flagCheckbox());
    await tester.pumpAndSettle();

    await tester.tap(find.text(l10n.torrentPrivateConfirm));
    await tester.pumpAndSettle();

    expect(written, ['written']);

    directory.deleteSync(recursive: true);
  });

  // A release opened again can already have the file, and the app records
  // nothing for it, so the section says what it finds on disk before any run.
  testWidgets('a release whose file is already on disk says so', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    File(p.join(directory.path, 'my release.torrent')).writeAsBytesSync([1]);

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrNotPresent()),
        opener: _FakePathOpener(const PathOpened()),
        release: Release(
          name: 'my release',
          directoryPath: directory.path,
          tracker: Tracker.pornolab,
          releaseType: ReleaseType.singleVideo,
          source: '/home/user/videos/movie.mp4',
          fields: FieldValues(),
          items: [],
        ),
      ),
    );

    expect(
      find.text(
        l10n.torrentAlreadyCreated(
          p.join(directory.path, 'my release.torrent'),
        ),
      ),
      findsOneWidget,
    );

    directory.deleteSync(recursive: true);
  });

  // A file under another name is not the one this release would write, so it is
  // not what the section reports.
  testWidgets('a file named after an older release name is not reported', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    File(p.join(directory.path, 'older name.torrent')).writeAsBytesSync([1]);

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrNotPresent()),
        opener: _FakePathOpener(const PathOpened()),
        release: Release(
          name: 'my release',
          directoryPath: directory.path,
          tracker: Tracker.pornolab,
          releaseType: ReleaseType.singleVideo,
          source: '/home/user/videos/movie.mp4',
          fields: FieldValues(),
          items: [],
        ),
      ),
    );

    expect(
      find.text(
        l10n.torrentAlreadyCreated(
          p.join(directory.path, 'older name.torrent'),
        ),
      ),
      findsNothing,
    );

    directory.deleteSync(recursive: true);
  });

  // The path the section shows is text that opens the folder it is in.
  testWidgets('the path is a link that opens the release directory', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final opener = _FakePathOpener(const PathOpened());

    await run(
      tester,
      l10n,
      const MkbrrCreated(path: 'out.torrent'),
      opener: opener,
    );

    expect(
      find.widgetWithText(TextButton, '/tmp/release_prepper_test'),
      findsOneWidget,
    );

    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();

    expect(opener.calls, ['/tmp/release_prepper_test']);
    expect(find.text(l10n.folderOpenFailed), findsNothing);
  });

  testWidgets('a folder that could not be opened says so', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final opener = _FakePathOpener(const PathOpenFailed());

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrCreated(path: 'out.torrent')),
        opener: opener,
        release: release,
      ),
    );

    await tester.tap(find.text(l10n.torrentButton));
    await tester.pumpAndSettle();

    await tester.tap(
      find.widgetWithText(TextButton, '/tmp/release_prepper_test'),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.folderOpenFailed), findsOneWidget);
  });

  // There is no path before anything has run or been found, so there is no
  // link.
  testWidgets('there is no link while nothing has run and no file is found', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrNotPresent()),
        opener: _FakePathOpener(const PathOpened()),
        release: release,
      ),
    );

    expect(find.byType(TextButton), findsNothing);
  });

  testWidgets('a tool that is not in the bundle is shown as such', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    await run(tester, l10n, const MkbrrNotPresent());

    expect(find.text(l10n.mkbrrNotAvailable), findsOneWidget);
  });

  testWidgets('a run that exited with a non-zero code says the code', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    await run(tester, l10n, const MkbrrRunFailed(exitCode: 1));

    expect(find.text(l10n.mkbrrRunFailed(1)), findsOneWidget);
  });

  testWidgets('a run stopped by the timeout is shown as such', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    await run(tester, l10n, const MkbrrRunTimeout());

    expect(find.text(l10n.mkbrrRunTimeout), findsOneWidget);
  });

  // The row is the first thing under the title, because the flag is what the
  // section's run is asked for.
  testWidgets('the flag row is the first thing under the section title', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrNotPresent()),
        opener: _FakePathOpener(const PathOpened()),
        release: release,
      ),
    );

    final row = find.byKey(const ValueKey('torrentPrivate'));

    expect(row, findsOneWidget);
    expect(
      tester.getRect(row).top,
      greaterThan(tester.getRect(find.text(l10n.torrentSectionTitle)).bottom),
    );
  });

  // The flag is part of `release.json`, so the row shows what the record holds,
  // and the state a new release is created with is the checked one.
  testWidgets('the row shows the flag the release has', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrNotPresent()),
        opener: _FakePathOpener(const PathOpened()),
        release: releaseWith(torrentPrivate: false),
      ),
    );

    expect(tester.widget<Checkbox>(flagCheckbox()).value, isFalse);
  });

  testWidgets('a release whose record does not say is shown as private', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrNotPresent()),
        opener: _FakePathOpener(const PathOpened()),
        release: release,
      ),
    );

    expect(tester.widget<Checkbox>(flagCheckbox()).value, isTrue);
  });

  // The file is the thing the flag describes, so when there is one the row
  // shows what it states rather than what the record says.
  testWidgets('a file on disk is what the row shows, not the record', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    File(p.join(directory.path, 'my release.torrent'))
        .writeAsBytesSync(torrentBytes(false));

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrNotPresent()),
        opener: _FakePathOpener(const PathOpened()),
        release: releaseWith(
          torrentPrivate: true,
          directoryPath: directory.path,
        ),
      ),
    );

    expect(tester.widget<Checkbox>(flagCheckbox()).value, isFalse);

    directory.deleteSync(recursive: true);
  });

  // A file that is already there is something the flag describes on its own, so
  // the row is drawn for it even when no source has been picked (rule 14): the
  // row is what the file states, and a change to it is a run on that file, so
  // it is active and the placeholder saying what to pick first is not shown,
  // because the section has something else to say.
  testWidgets(
    'a file on disk is drawn the row even when no source has been picked',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;

      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      final directory = Directory.systemTemp.createTempSync(
        'release_prepper_test',
      );

      File(p.join(directory.path, 'my release.torrent'))
          .writeAsBytesSync(torrentBytes(false));

      await tester.pumpWidget(
        app(
          mkbrr: _FakeMkbrr(const MkbrrNotPresent()),
          opener: _FakePathOpener(const PathOpened()),
          release: releaseWith(
            torrentPrivate: true,
            directoryPath: directory.path,
            source: '',
          ),
        ),
      );

      expect(find.byKey(const ValueKey('torrentPrivate')), findsOneWidget);
      expect(tester.widget<Checkbox>(flagCheckbox()).value, isFalse);
      expect(tester.widget<Checkbox>(flagCheckbox()).onChanged, isNotNull);
      expect(find.text(l10n.torrentPickFileFirst), findsNothing);

      directory.deleteSync(recursive: true);
    },
  );

  // A file the app cannot read is reported rather than guessed at, and the row
  // cannot show a flag it has not read, so it is inactive.
  testWidgets('a file that is not a readable torrent says so and the row is '
      'inactive', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    File(p.join(directory.path, 'my release.torrent')).writeAsBytesSync([1]);

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrNotPresent()),
        opener: _FakePathOpener(const PathOpened()),
        release: releaseWith(
          torrentPrivate: true,
          directoryPath: directory.path,
        ),
      ),
    );

    expect(find.text(l10n.torrentPrivateNotReadable), findsOneWidget);
    expect(tester.widget<Checkbox>(flagCheckbox()).onChanged, isNull);

    directory.deleteSync(recursive: true);
  });

  // With no file there is nothing to change, so the value is only what the next
  // run would be asked for and the write is the editor's: no popup, and the
  // change path rather than the save path, because there is no file for the
  // record to agree with.
  testWidgets('changing the flag with no file writes through the write path '
      'without asking', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final chosen = <bool>[];
    final saved = <bool>[];
    final release = releaseWith(torrentPrivate: true);

    await tester.pumpWidget(
      app(
        mkbrr: _FakeMkbrr(const MkbrrNotPresent()),
        opener: _FakePathOpener(const PathOpened()),
        release: release,
        onPrivateChanged: (value) {
          chosen.add(value);
          release.torrentPrivate = value;
        },
        onPrivateSaved: (value) async => saved.add(value),
      ),
    );

    await tester.tap(flagCheckbox());
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(chosen, [false]);
    expect(saved, isEmpty);
    expect(tester.widget<Checkbox>(flagCheckbox()).value, isFalse);
  });

  // With a file the change is a run, so the section asks first. The row shows
  // what the user picked while the popup is open, and a decline writes nothing
  // and goes back to what the file states.
  testWidgets('changing the flag while a file is on disk asks first, and a '
      'decline writes nothing', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    File(p.join(directory.path, 'my release.torrent'))
        .writeAsBytesSync(torrentBytes(true));

    final chosen = <bool>[];
    final mkbrr = _FakeMkbrr(const MkbrrNotPresent());

    await tester.pumpWidget(
      app(
        mkbrr: mkbrr,
        opener: _FakePathOpener(const PathOpened()),
        release: releaseWith(
          torrentPrivate: false,
          directoryPath: directory.path,
        ),
        onPrivateChanged: chosen.add,
      ),
    );

    await tester.tap(flagCheckbox());
    await tester.pumpAndSettle();

    expect(find.text(l10n.torrentPrivateTitle), findsOneWidget);
    expect(
      find.text(l10n.torrentPrivateMessage(l10n.torrentPrivateValueNotPrivate)),
      findsOneWidget,
    );

    // The row shows what was picked while the answer is being given.
    expect(tester.widget<Checkbox>(flagCheckbox()).value, isFalse);

    await tester.tap(find.text(l10n.cancel));
    await tester.pumpAndSettle();

    expect(chosen, isEmpty);
    expect(mkbrr.modifyCalls, isEmpty);
    expect(tester.widget<Checkbox>(flagCheckbox()).value, isTrue);

    directory.deleteSync(recursive: true);
  });

  testWidgets(
    'agreeing runs the tool, writes the flag through the save path, and the '
    'row shows it',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;

      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      final directory = Directory.systemTemp.createTempSync(
        'release_prepper_test',
      );

      File(p.join(directory.path, 'my release.torrent'))
          .writeAsBytesSync(torrentBytes(true));

      final chosen = <bool>[];
      final saved = <bool>[];
      final mkbrr = _FakeMkbrr(
        MkbrrModified(path: p.join(directory.path, 'my release.torrent')),
        writeFile: true,
      );

      await tester.pumpWidget(
        app(
          mkbrr: mkbrr,
          opener: _FakePathOpener(const PathOpened()),
          release: releaseWith(
            torrentPrivate: true,
            directoryPath: directory.path,
          ),
          onPrivateChanged: chosen.add,
          onPrivateSaved: (value) async => saved.add(value),
        ),
      );

      await tester.tap(flagCheckbox());
      await tester.pumpAndSettle();

      await tester.tap(find.text(l10n.torrentPrivateConfirm));
      await tester.pumpAndSettle();

      expect(mkbrr.modifyCalls, [
        [p.join(directory.path, 'my release.torrent'), 'my release', 'false'],
      ]);

      // The file is already changed, so the record has to agree with it at
      // once: the value goes through the save path, not the change path,
      // because there is nothing left to save and nothing should mark the tab
      // dirty.
      expect(saved, [false]);
      expect(chosen, isEmpty);
      expect(tester.widget<Checkbox>(flagCheckbox()).value, isFalse);

      directory.deleteSync(recursive: true);
    },
  );

  // A change the tool could not make is said, and the row goes back to what the
  // file states, because nothing was written.
  testWidgets('a change the tool could not make says what it said and the row '
      'goes back', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    File(p.join(directory.path, 'my release.torrent'))
        .writeAsBytesSync(torrentBytes(true));

    final chosen = <bool>[];
    final mkbrr = _FakeMkbrr(
      const MkbrrModifyFailed(reason: 'could not load torrent'),
    );

    await tester.pumpWidget(
      app(
        mkbrr: mkbrr,
        opener: _FakePathOpener(const PathOpened()),
        release: releaseWith(
          torrentPrivate: true,
          directoryPath: directory.path,
        ),
        onPrivateChanged: chosen.add,
      ),
    );

    await tester.tap(flagCheckbox());
    await tester.pumpAndSettle();

    await tester.tap(find.text(l10n.torrentPrivateConfirm));
    await tester.pumpAndSettle();

    expect(
      find.text(l10n.mkbrrModifyFailed('could not load torrent')),
      findsOneWidget,
    );
    expect(chosen, isEmpty);
    expect(tester.widget<Checkbox>(flagCheckbox()).value, isTrue);

    directory.deleteSync(recursive: true);
  });

  // The tool cannot be run twice on the same file at once, so the row is
  // inactive while a run is going.
  testWidgets('the row is inactive while a run is going', (tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1.0;

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final mkbrr = _FakeMkbrr(const MkbrrCreated(path: 'out.torrent'));

    await tester.pumpWidget(
      app(
        mkbrr: mkbrr,
        opener: _FakePathOpener(const PathOpened()),
        release: release,
      ),
    );

    // The check answers first, so what is being held here is the run.
    await tester.pumpAndSettle();

    mkbrr.gate = Completer<void>();

    await tester.tap(find.text(l10n.torrentButton));
    await tester.pump();

    expect(tester.widget<Checkbox>(flagCheckbox()).onChanged, isNull);

    mkbrr.gate!.complete();
    await tester.pumpAndSettle();

    expect(tester.widget<Checkbox>(flagCheckbox()).onChanged, isNotNull);
  });
}
