import 'package:flutter/foundation.dart';

import 'progress_entry.dart';
import 'run_kind.dart';
import 'run_result.dart';

/// The runs the app knows about, held for the whole app rather than for the
/// widget that asked for one.
///
/// It is the state holder for the runs because the display that shows them is
/// not the widget that starts them: a tab's page is built only while that tab
/// is the selected one, so a run that is still going has no widget left that
/// could keep its numbers (rule 9). The widget that asks for a run records its
/// start and its end, and every report the run makes is recorded as it arrives;
/// the end is recorded whatever the answer was, because the widget that showed
/// the row may be gone when the run finishes. The panel and the rows inside the
/// sections read this state, so a run is shown at the same numbers wherever it
/// is shown, and the same numbers are there when the user comes back to the
/// tab.
///
/// A run that has ended stays in the state, because how it ended is something
/// the panel shows: its block is the finished one until the user closes it. So
/// the state holds the runs that are going and the ones that ended, and "is
/// this run going" is answered by the outcome rather than by whether an entry
/// exists — a finished entry is not a run going, and a section's row is drawn
/// only for a run that is going, as it always was.
///
/// It is a `ChangeNotifier`, which is the fourth Listenable in the app after
/// `SettingsController`, `PhotosetState` and `RecentReleasesController`, for
/// the same kind of reason they are: the state is app-level and is shown in
/// more than one widget — the panel and the sections that draw a row for a run
/// — so one plain callback cannot serve both. It is recorded in `ai/doc.md` §4.
/// It owns nothing but the runs, builds no dependency (rule 4), and does no
/// work of its own: every entry is what a feature reported.
class ProgressController extends ChangeNotifier {
  /// The runs, keyed by the release and the run, plus the part when a run has
  /// several. Insertion order is what the panel draws, so a row does not move
  /// while a run goes.
  final Map<String, ProgressEntry> _entries = {};

  static String _key(String releasePath, RunKind kind, String? hoster) =>
      hoster == null
      ? '$releasePath/${kind.name}'
      : '$releasePath/${kind.name}/$hoster';

  /// The runs of one release, in the order they started. This is what the panel
  /// draws: the runs of the release the tab it belongs to shows, whether they
  /// are going or ended.
  List<ProgressEntry> entriesFor(String releasePath) => [
    for (final entry in _entries.values)
      if (entry.releasePath == releasePath) entry,
  ];

  /// One part of a run — the entry for one hoster of an Upload run, or the run
  /// itself when it has no parts. Only a run that is going answers this: the
  /// rows inside the sections read it, and a row is drawn only while its run
  /// goes, so a finished run is not what a section reads — it goes back to what
  /// it read before the run (`ai/progress_runs.md` §4). The finished run is
  /// still what the panel draws, through `entriesFor`.
  ProgressEntry? entryFor(String releasePath, RunKind kind, {String? hoster}) {
    final entry = _entries[_key(releasePath, kind, hoster)];

    return entry != null && entry.result == RunResult.running ? entry : null;
  }

  /// Whether a run is going, or any part of it. This is what a button that asks
  /// for a run shows a spinner for, and what says that a run cannot start while
  /// another is going, for the same reason the rows read this state: the answer
  /// has to belong to the run, not to a widget that may be gone. A run that
  /// ended is not one that is going, so its entry does not answer this.
  bool isRunning(String releasePath, RunKind kind) => entriesFor(releasePath)
      .any((entry) => entry.kind == kind && entry.result == RunResult.running);

  /// Whether any run is going on the release, which is what a feature that runs
  /// one at a time asks before it starts another.
  bool anyRunning(String releasePath) => _entries.values.any(
    (entry) =>
        entry.releasePath == releasePath && entry.result == RunResult.running,
  );

  /// Records what one report says, adding the run when this is its first
  /// report. A report keeps what an earlier one had: a tool's segment does not
  /// always carry all of its fields (`ai/torrents.md`), so a row that lost a
  /// rate it was shown would be saying less than the run has reported.
  ///
  /// A report for an entry that has already finished is the start of the same
  /// run again, so the outcome of the run that ended does not carry over: the
  /// numbers a report keeps are fields a segment may not carry, while how a run
  /// ended is a fact about a run that is over, and a run that began again has
  /// no answer yet.
  ProgressEntry report(
    String releasePath,
    RunKind kind, {
    String? hoster,
    int? done,
    int? total,
    int? percent,
    String? speed,
    String? eta,
  }) {
    final key = _key(releasePath, kind, hoster);
    final previous = _entries[key];
    final startedAgain =
        previous != null && previous.result != RunResult.running;

    final entry = ProgressEntry(
      releasePath: releasePath,
      kind: kind,
      hoster: hoster,
      done: done ?? previous?.done,
      total: total ?? previous?.total,
      percent: percent ?? previous?.percent,
      speed: speed ?? previous?.speed,
      eta: eta ?? previous?.eta,
      result: startedAgain
          ? RunResult.running
          : previous?.result ?? RunResult.running,
      duration: startedAgain ? null : previous?.duration,
    );

    if (previous == null || previous != entry) {
      _entries[key] = entry;
      notifyListeners();
    }

    return entry;
  }

  /// Records how a run ended, which is what its block shows until the user
  /// closes it. The entry is not taken out here, because a finished run is
  /// state the panel draws: the end is recorded whatever the answer was, so the
  /// answer is what the entry holds. A run that never reported anything has no
  /// entry, so an end for it records nothing — nothing is shown for a run that
  /// never began (rule 14).
  void end(
    String releasePath,
    RunKind kind, {
    String? hoster,
    required RunResult result,
    String? duration,
  }) {
    final key = _key(releasePath, kind, hoster);
    final previous = _entries[key];

    if (previous == null) {
      return;
    }

    final entry = ProgressEntry(
      releasePath: previous.releasePath,
      kind: previous.kind,
      hoster: previous.hoster,
      done: previous.done,
      total: previous.total,
      percent: previous.percent,
      speed: previous.speed,
      eta: previous.eta,
      result: result,
      duration: duration ?? previous.duration,
    );

    if (previous != entry) {
      _entries[key] = entry;
      notifyListeners();
    }
  }

  /// Takes one entry out of the state, which is what the block's close button
  /// does: a finished run is shown until the user says it is not.
  void remove(String releasePath, RunKind kind, {String? hoster}) {
    final key = _key(releasePath, kind, hoster);

    if (!_entries.containsKey(key)) {
      return;
    }

    _entries.remove(key);
    notifyListeners();
  }
}
