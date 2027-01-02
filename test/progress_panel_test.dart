import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:release_prepper/feature/progress/progress_controller.dart';
import 'package:release_prepper/feature/progress/progress_panel.dart';
import 'package:release_prepper/feature/progress/run_kind.dart';
import 'package:release_prepper/feature/progress/run_result.dart';
import 'package:release_prepper/feature/release/release.dart';
import 'package:release_prepper/feature/release/release_fields.dart';
import 'package:release_prepper/feature/release/release_type.dart';
import 'package:release_prepper/feature/release/tracker.dart';
import 'package:release_prepper/l10n/app_localizations.dart';

void main() {
  const path = '/tmp/release-one';
  const other = '/tmp/release-two';

  Release releaseOf(String releasePath, ReleaseType type) => Release(
    name: 'a release',
    directoryPath: releasePath,
    tracker: Tracker.pornolab,
    releaseType: type,
    source: releasePath,
    fields: FieldValues(),
    items: [],
  );

  // The panel is what the rail draws for the release the tab shows, so it reads
  // the state the runs report into — the same one the app provides
  // (`ai/progress_runs.md`).
  Future<void> openPanel(
    WidgetTester tester,
    Release release,
    ProgressController progress,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<ProgressController>.value(
        value: progress,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ProgressPanel(release: release)),
        ),
      ),
    );
  }

  Finder panel() => find.byKey(const ValueKey('progressPanel'));

  Finder block(String key) =>
      find.descendant(of: panel(), matching: find.byKey(ValueKey(key)));

  Text textIn(WidgetTester tester, String blockKey, String text) =>
      tester.widget<Text>(
        find.descendant(of: block(blockKey), matching: find.text(text)),
      );

  // The parts a block draws, in the order it draws them. The shape is what
  // these tests assert, so the parts are named here rather than looked for one
  // at a time: `name` is the name of the work, whether it is a row of its own
  // or the row it shares with the close button, `icon` is a row whose first
  // part is the icon naming the value, `counter` is the row with the numbers
  // and the percentage, `bar` is the bar, `completion` is the line saying how a
  // run ended, and a gap between two rows is `gap`. [name] is the words the
  // panel resolves for the run, so the test says the same words the block does.
  List<String> parts(WidgetTester tester, String blockKey, String name) =>
      tester
          .widget<Column>(
            find.descendant(of: block(blockKey), matching: find.byType(Column)),
          )
          .children
          .map((child) {
            if (child is Text) {
              return child.data == name ? 'name' : 'completion';
            }

            if (child is Row) {
              final first = child.children.first;

              if (first is Expanded) return 'name';
              if (first is Icon) return 'icon';

              return 'counter';
            }

            if (child is LinearProgressIndicator) return 'bar';

            return 'gap';
          })
          .toList();

  // The line at the left border of a block, which is the colour of the outcome.
  Color lineOf(WidgetTester tester, String blockKey) =>
      ((tester.widget<Container>(block(blockKey)).decoration as BoxDecoration)
                  .border
              as Border)
          .left
          .color;

  // The shape is the five rows a run is read by: the name of the work, the
  // rate, the time left, the numbers it has reached with the percentage at the
  // right, and the bar at the whole width of the block (`ai/progress_runs.md`
  // §3).
  testWidgets('a run is drawn as its five rows, with only the name centred', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final progress = ProgressController();
    addTearDown(progress.dispose);

    progress.report(
      path,
      RunKind.photosetPick,
      done: 12,
      total: 40,
      speed: '3.7 GiB/s',
      eta: '2m 3s',
    );

    await openPanel(
      tester,
      releaseOf(path, ReleaseType.photosetPack),
      progress,
    );

    const key = 'progress-panel-photosetPick';

    expect(block(key), findsOneWidget);

    expect(parts(tester, key, l10n.progressRunPhotosetPick), [
      'name',
      'gap',
      'icon',
      'gap',
      'icon',
      'gap',
      'counter',
      'gap',
      'bar',
    ]);

    // The name is the row that is centred, because a block is read as one thing
    // rather than as a row of a form. The rate comes before the time left, and
    // each is the row with the icon that names it.
    expect(
      textIn(tester, key, l10n.progressRunPhotosetPick).textAlign,
      TextAlign.center,
    );
    expect(
      find.descendant(of: block(key), matching: find.byIcon(Icons.speed)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: block(key), matching: find.byIcon(Icons.schedule)),
      findsOneWidget,
    );

    // The percentage is at the right edge of its own row, at a fixed width, so
    // a number changing does not move it away from that edge, and the bar is
    // the whole width of the block.
    expect(
      textIn(tester, key, l10n.progressPercent(30)).textAlign,
      TextAlign.right,
    );

    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.descendant(
              of: block(key),
              matching: find.byType(LinearProgressIndicator),
            ),
          )
          .value,
      0.3,
    );
  });

  // A row is drawn only for the parts that exist, as the section rows draw only
  // what a run reports: a run that reports a percentage rather than counting
  // items has no counter row with a count in it, and a run that has reported
  // nothing has no value rows at all — only the name and the empty bar, which
  // is what a run with nothing measured is.
  testWidgets('a row is drawn only for the parts a run has', (tester) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final progress = ProgressController();
    addTearDown(progress.dispose);

    progress.report(path, RunKind.torrent, percent: 78, speed: '1.2 MiB/s');

    await openPanel(tester, releaseOf(path, ReleaseType.singleVideo), progress);

    const key = 'progress-panel-torrent';

    expect(block(key), findsOneWidget);
    expect(textIn(tester, key, l10n.progressRunTorrent), isNotNull);

    // The counter row holds the percentage alone, because there is no count to
    // put at its left.
    expect(parts(tester, key, l10n.progressRunTorrent), [
      'name',
      'gap',
      'icon',
      'gap',
      'counter',
      'gap',
      'bar',
    ]);

    expect(
      find.descendant(of: block(key), matching: find.byIcon(Icons.speed)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: block(key), matching: find.byIcon(Icons.schedule)),
      findsNothing,
    );

    expect(
      textIn(tester, key, l10n.progressPercent(78)).textAlign,
      TextAlign.right,
    );

    // A run that has started and reported nothing has no row to draw but its
    // name, and the bar is empty.
    progress.report(path, RunKind.imageCopy);

    await tester.pump();

    const copy = 'progress-panel-imageCopy';

    expect(block(copy), findsOneWidget);
    expect(parts(tester, copy, l10n.progressRunImageCopy), [
      'name',
      'gap',
      'bar',
    ]);

    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.descendant(
              of: block(copy),
              matching: find.byType(LinearProgressIndicator),
            ),
          )
          .value,
      0.0,
    );
  });

  // A finished run is what the block says after it: the block stays, and its
  // rows are the name, the line saying how it ended, and the button that closes
  // it. The numbers it had reached are not drawn, because a run that is over is
  // read by its result rather than by a count that stopped moving
  // (`ai/progress_runs.md` §3).
  testWidgets(
    'a finished block is its name, its result, and the button that closes it',
    (tester) async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      final progress = ProgressController();
      addTearDown(progress.dispose);

      progress.report(path, RunKind.photosetPick, done: 12, total: 40);

      await openPanel(
        tester,
        releaseOf(path, ReleaseType.photosetPack),
        progress,
      );

      const key = 'progress-panel-photosetPick';

      progress.end(
        path,
        RunKind.photosetPick,
        result: RunResult.completed,
        duration: '3m 12s',
      );

      await tester.pump();

      expect(parts(tester, key, l10n.progressRunPhotosetPick), [
        'name',
        'gap',
        'completion',
      ]);

      expect(
        find.descendant(
          of: block(key),
          matching: find.text(
            l10n.progressRunCompletedIn(l10n.progressRunPhotosetPick, '3m 12s'),
          ),
        ),
        findsOneWidget,
      );

      // The words without a time are what a run the app cannot time is said
      // with, because a duration is a value the app has only when a run states
      // it. This is a second run, so its line is not the first run's time.
      progress.report(path, RunKind.torrent, percent: 60);
      progress.end(path, RunKind.torrent, result: RunResult.failed);

      await tester.pump();

      const failed = 'progress-panel-torrent';

      expect(
        find.descendant(
          of: block(failed),
          matching: find.text(l10n.progressRunFailed(l10n.progressRunTorrent)),
        ),
        findsOneWidget,
      );

      expect(
        find.descendant(
          of: block(key),
          matching: find.byType(LinearProgressIndicator),
        ),
        findsNothing,
      );

      // The button is at the top right of the block, with the words that name
      // what it closes, and it takes the block out. A finished block stays
      // until its button is used, so the panel is drawn while the release has
      // any and goes with the last one (`ai/progress_runs.md` §1).
      final button = tester.widget<IconButton>(
        find.descendant(of: block(key), matching: find.byType(IconButton)),
      );

      expect(button.tooltip, l10n.closeNotification);
      expect(
        find.descendant(of: block(key), matching: find.byIcon(Icons.close)),
        findsOneWidget,
      );

      button.onPressed!();

      await tester.pump();

      expect(block(key), findsNothing);
      expect(block(failed), findsOneWidget);

      tester
          .widget<IconButton>(
            find.descendant(
              of: block(failed),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed!();

      await tester.pump();

      expect(panel(), findsNothing);
    },
  );

  // The line at the left of a block is the theme's accent while its run goes
  // and the colour of its outcome afterwards (`ai/progress_runs.md` §3). There
  // is no success role in `ColorScheme`, so the green is the one the app
  // already uses for a result that worked.
  testWidgets('the line at the left of a block is the colour of the outcome', (
    tester,
  ) async {
    final progress = ProgressController();
    addTearDown(progress.dispose);

    progress.report(path, RunKind.torrent, percent: 20);

    await openPanel(tester, releaseOf(path, ReleaseType.singleVideo), progress);

    const torrent = 'progress-panel-torrent';
    final theme = Theme.of(tester.element(panel()));

    expect(lineOf(tester, torrent), theme.colorScheme.primary);

    progress.end(path, RunKind.torrent, result: RunResult.completed);

    await tester.pump();

    expect(lineOf(tester, torrent), Colors.green);

    progress.report(path, RunKind.imageCopy);
    progress.end(path, RunKind.imageCopy, result: RunResult.failed);

    await tester.pump();

    const copy = 'progress-panel-imageCopy';

    expect(lineOf(tester, copy), theme.colorScheme.error);

    // A report on a finished entry is the same run started again, so its line
    // is the accent again.
    progress.report(path, RunKind.imageCopy, percent: 40);

    await tester.pump();

    expect(lineOf(tester, copy), theme.colorScheme.primary);
  });

  // A run with no name draws no block, for the same reason the words for a scan
  // row counting items are null for the type whose item is one folder
  // (`ai/picking.md` §7), and the panel is not drawn at all when the release
  // has no runs (`AGENTS.md` rule 14).
  testWidgets(
    'nothing is drawn when nothing is running, and a run with no name draws no '
    'block',
    (tester) async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));

      final progress = ProgressController();
      addTearDown(progress.dispose);

      await openPanel(
        tester,
        releaseOf(path, ReleaseType.photosetPack),
        progress,
      );

      expect(panel(), findsNothing);

      progress.report(path, RunKind.photosetScan, done: 1, total: 4);

      await tester.pump();

      expect(panel(), findsOneWidget);

      // The single photoset's scan counts one item, so its block is not drawn.
      await openPanel(
        tester,
        releaseOf(path, ReleaseType.singlePhotoset),
        progress,
      );

      expect(
        find.descendant(
          of: panel(),
          matching: find.text(l10n.progressRunPhotosetScan),
        ),
        findsNothing,
      );
    },
  );

  // The panel shows the runs of the release the tab it belongs to, not the runs
  // of every release.
  testWidgets('only the runs of the release the panel is for are drawn', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final progress = ProgressController();
    addTearDown(progress.dispose);

    progress.report(other, RunKind.torrent, percent: 20);
    progress.report(path, RunKind.imageCopy, done: 2, total: 5);

    await openPanel(
      tester,
      releaseOf(path, ReleaseType.imageFolderUpload),
      progress,
    );

    expect(find.text(l10n.progressRunImageCopy), findsOneWidget);
    expect(find.text(l10n.progressRunTorrent), findsNothing);
  });

  // The display is not the widget that started the run: a tab's page is built
  // only while that tab is selected, so the numbers a run has reached have to
  // be the state's rather than the widget's, or a run is shown at a lower
  // number when the user comes back to the tab (`ai/progress_runs.md`). A run
  // that ended while the tab was closed is shown as the block saying how it
  // ended.
  testWidgets('the numbers are still there when the panel is built again', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final progress = ProgressController();
    addTearDown(progress.dispose);

    progress.report(path, RunKind.photosetPick, done: 3, total: 10);

    await openPanel(
      tester,
      releaseOf(path, ReleaseType.photosetPack),
      progress,
    );

    expect(
      find.descendant(
        of: panel(),
        matching: find.text(l10n.progressCounter(3, 10)),
      ),
      findsOneWidget,
    );

    // The tab is switched away and back: the widget is gone and built again,
    // and the run is still going.
    await tester.pumpWidget(const SizedBox());
    await openPanel(
      tester,
      releaseOf(path, ReleaseType.photosetPack),
      progress,
    );

    expect(
      find.descendant(
        of: panel(),
        matching: find.text(l10n.progressCounter(3, 10)),
      ),
      findsOneWidget,
    );

    // The run ends while the tab is away, and the block that says how it ended
    // is still there when the tab comes back.
    progress.end(path, RunKind.photosetPick, result: RunResult.completed);

    await tester.pumpWidget(const SizedBox());
    await openPanel(
      tester,
      releaseOf(path, ReleaseType.photosetPack),
      progress,
    );

    expect(
      find.descendant(
        of: panel(),
        matching: find.text(
          l10n.progressRunCompleted(l10n.progressRunPhotosetPick),
        ),
      ),
      findsOneWidget,
    );
  });

  // The name of a run that covers several parts names the part, because one
  // Upload run is several hosters at once and each has its own block. The
  // hoster is data, so it is not an l10n key of its own
  // (`ai/upload_images.md`).
  testWidgets('a run with parts names each part', (tester) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    final progress = ProgressController();
    addTearDown(progress.dispose);

    progress.report(path, RunKind.upload, hoster: 'fembot', done: 1, total: 4);
    progress.report(path, RunKind.upload, hoster: 'ncix', done: 2, total: 4);

    await openPanel(tester, releaseOf(path, ReleaseType.singleVideo), progress);

    expect(find.text(l10n.progressRunUploadTo('fembot')), findsOneWidget);
    expect(find.text(l10n.progressRunUploadTo('ncix')), findsOneWidget);

    expect(
      find.byKey(const ValueKey('progress-panel-upload-fembot')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('progress-panel-upload-ncix')),
      findsOneWidget,
    );
  });
}
