import 'package:flutter_test/flutter_test.dart';

import 'package:release_prepper/feature/progress/progress_controller.dart';
import 'package:release_prepper/feature/progress/run_kind.dart';
import 'package:release_prepper/feature/progress/run_result.dart';

void main() {
  const release = '/tmp/release-one';
  const other = '/tmp/release-two';

  ProgressController store() {
    final progress = ProgressController();

    addTearDown(progress.dispose);

    return progress;
  }

  // The state is keyed by the release, because one release is one editor tab
  // (`ai/recent_releases.md` §6), so the panel shows a release's runs to the
  // tab that shows that release and to no other.
  test('the runs of one release are not the runs of another', () {
    final progress = store();

    progress.report(release, RunKind.torrent, percent: 10);

    expect(progress.entriesFor(release).length, 1);
    expect(progress.entriesFor(other), isEmpty);
    expect(progress.isRunning(release, RunKind.torrent), isTrue);
    expect(progress.isRunning(other, RunKind.torrent), isFalse);
  });

  // A run with parts is one entry per part, because each part has its own bar
  // (`ai/upload_images.md`).
  test('the parts of a run are held apart', () {
    final progress = store();

    progress.report(
      release,
      RunKind.upload,
      hoster: 'fembot',
      done: 1,
      total: 4,
    );
    progress.report(release, RunKind.upload, hoster: 'ncix', done: 2, total: 4);

    expect(progress.entriesFor(release).length, 2);
    expect(
      progress.entryFor(release, RunKind.upload, hoster: 'fembot')!.done,
      1,
    );
    expect(progress.entryFor(release, RunKind.upload, hoster: 'ncix')!.done, 2);

    // One part ending does not end the run for the other: the entry of the part
    // that ended stays as its result, which is what its block shows, and the
    // run is still going for the part that did not.
    progress.end(
      release,
      RunKind.upload,
      hoster: 'fembot',
      result: RunResult.failed,
    );

    expect(progress.entriesFor(release).length, 2);

    expect(
      progress
          .entriesFor(release)
          .firstWhere((entry) => entry.hoster == 'fembot')
          .result,
      RunResult.failed,
    );

    expect(progress.isRunning(release, RunKind.upload), isTrue);
    expect(
      progress.entryFor(release, RunKind.upload, hoster: 'fembot'),
      isNull,
    );
  });

  // A tool's segment does not always carry all of its fields — mkbrr's rate
  // only appears once it has a measurement (`ai/torrents.md`) — so a report
  // that says nothing about a field keeps what an earlier report said.
  test('a report keeps what an earlier report had', () {
    final progress = store();

    progress.report(release, RunKind.torrent, percent: 20, speed: '1.2 MiB/s');
    progress.report(release, RunKind.torrent, percent: 40);

    final entry = progress.entryFor(release, RunKind.torrent)!;

    expect(entry.percent, 40);
    expect(entry.speed, '1.2 MiB/s');
  });

  // A run is shown from its start, and how it ended is what it is shown as
  // afterwards: the end records the outcome rather than taking the entry out,
  // and the entry goes when the block that says the outcome is closed
  // (`ai/progress_runs.md` §1).
  test('a finished run is its result until its block is closed', () {
    final progress = store();

    progress.report(release, RunKind.photosetScan);

    expect(progress.isRunning(release, RunKind.photosetScan), isTrue);
    expect(progress.anyRunning(release), isTrue);

    progress.report(release, RunKind.photosetScan, done: 3, total: 10);

    expect(progress.entriesFor(release).length, 1);

    progress.end(
      release,
      RunKind.photosetScan,
      result: RunResult.completed,
      duration: '2m 4s',
    );

    final finished = progress.entriesFor(release).first;

    expect(finished.result, RunResult.completed);
    expect(finished.duration, '2m 4s');
    expect(finished.done, 3);

    // A finished entry is not a run going, so the busy flags say the run is not
    // going while the panel still has the run to draw.
    expect(progress.isRunning(release, RunKind.photosetScan), isFalse);
    expect(progress.anyRunning(release), isFalse);

    // What a section reads is a run that is going, so a finished run is not
    // what its row reads and the row goes back to what it read before the run.
    expect(progress.entryFor(release, RunKind.photosetScan), isNull);

    progress.remove(release, RunKind.photosetScan);

    expect(progress.entriesFor(release), isEmpty);
  });

  // A report on an entry that has already finished is the same run started
  // again, so the outcome of the run that ended does not carry over: the
  // numbers a report keeps are fields a segment may not carry, while how a run
  // ended is a fact about a run that is over (`ai/progress_runs.md` §2).
  test('a report on a finished entry starts the run again', () {
    final progress = store();

    progress.report(release, RunKind.torrent, percent: 20);
    progress.end(release, RunKind.torrent, result: RunResult.failed);

    expect(progress.isRunning(release, RunKind.torrent), isFalse);

    progress.report(release, RunKind.torrent, percent: 5);

    final entry = progress.entriesFor(release).first;

    expect(entry.result, RunResult.running);
    expect(entry.percent, 5);

    // The rate an earlier report gave is still kept, because a report keeps
    // what a report had.
    progress.report(release, RunKind.torrent, speed: '1.2 MiB/s');

    expect(progress.entriesFor(release).first.speed, '1.2 MiB/s');
  });

  // A run that never reported anything has no entry, so an end for it records
  // nothing: nothing is shown for a run that never began (rule 14).
  test('an end for a run that never began records nothing', () {
    final progress = store();

    progress.end(release, RunKind.torrent, result: RunResult.failed);

    expect(progress.entriesFor(release), isEmpty);
  });

  // A report that changes nothing does not notify, so a redraw is not caused by
  // a number that did not move.
  test('a report that says the same thing does not notify', () {
    final progress = store();
    final notices = <int>[];

    progress.addListener(() => notices.add(1));

    progress.report(release, RunKind.torrent, percent: 5);
    expect(notices.length, 1);

    progress.report(release, RunKind.torrent, percent: 5);
    expect(notices.length, 1);

    progress.report(release, RunKind.torrent, percent: 6);
    expect(notices.length, 2);
  });

  // The bar and the percentage are the same measure from either kind of number:
  // what a run counts, or the percentage a tool reports (`ai/torrents.md`).
  test('the numbers give the bar and the percentage', () {
    final progress = store();

    final counted = progress.report(
      release,
      RunKind.photosetPick,
      done: 3,
      total: 10,
    );

    expect(counted.value, 0.3);
    expect(counted.percentage, 30);

    final reported = progress.report(release, RunKind.torrent, percent: 78);

    expect(reported.value, 0.78);
    expect(reported.percentage, 78);

    // Nothing to count, and nothing reported, is an empty bar with no
    // percentage to draw.
    final started = progress.report(release, RunKind.imageCopy);

    expect(started.value, 0.0);
    expect(started.percentage, null);
  });
}
