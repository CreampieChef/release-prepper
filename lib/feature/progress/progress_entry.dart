import 'run_kind.dart';
import 'run_result.dart';

/// One run as the shared state holds it: what the run is doing, on which
/// release, and what it has reported so far. Only what a run can report is
/// here, so a field is null when the run has nothing for it and the row draws
/// what exists.
///
/// [result] is not something a report carries: a report says what a run is
/// doing, and its end records how it finished, so an entry holds the outcome
/// from the moment it is recorded. A finished run stays in the state — the
/// block that says how it ended is what a finished run is shown as — and the
/// entry goes only when the user closes that block. [duration] is the time the
/// run took, kept as the string that states it, like the rate and the time left
/// are, and it is null for a run the app has no time for; a block shows the
/// completion without a time in that case.
///
/// The two numbers are what a run counts. The percentage is what a tool reports
/// when it reports one rather than counting items — mkbrr is the only run like
/// that, and it never names a current file, so there is no name to show and no
/// pair of numbers to show. The rate and the time left are the tool's own
/// strings, kept as the tool wrote them, like a tool name is.
///
/// [releasePath] is what the state is keyed by, because a run is a run on a
/// release, and one release is one editor tab (`ai/recent_releases.md` §6), so
/// the runs of a release are the runs of the tab that shows it. [hoster] is
/// what a run that covers several parts is keyed by on top of that, because one
/// Upload run is several hosters running at the same time and each has its own
/// bar (`ai/upload_images.md`). A run with parts is one entry per part, not one
/// entry for the run.
class ProgressEntry {
  const ProgressEntry({
    required this.releasePath,
    required this.kind,
    this.hoster,
    this.done,
    this.total,
    this.percent,
    this.speed,
    this.eta,
    this.result = RunResult.running,
    this.duration,
  });

  final String releasePath;
  final RunKind kind;
  final String? hoster;
  final int? done;
  final int? total;
  final int? percent;
  final String? speed;
  final String? eta;
  final RunResult result;
  final String? duration;

  /// The share the bar shows: the percentage the run reported when it reports
  /// one, otherwise the share of the numbers it counts. A run with nothing to
  /// do is an empty bar, the same measure the Upload section's rows use
  /// (`ai/upload_images.md`).
  double get value {
    if (percent != null) return percent! / 100;
    if (total == null || total == 0) return 0;
    return done! / total!;
  }

  /// The percentage the row draws at the right of the bar: the reported one, or
  /// the one the two numbers give. Null when neither can give it — a run that
  /// has started but reported nothing yet, or one with nothing to count.
  int? get percentage {
    if (percent != null) return percent;
    if (done == null || total == null || total == 0) return null;
    return (done! * 100 / total!).floor();
  }

  // The state compares an entry with what the same run reported before, so a
  // report that says the same numbers is not a change and does not redraw the
  // rows (`ai/progress_runs.md`).
  @override
  bool operator ==(Object other) =>
      other is ProgressEntry &&
      other.releasePath == releasePath &&
      other.kind == kind &&
      other.hoster == hoster &&
      other.done == done &&
      other.total == total &&
      other.percent == percent &&
      other.speed == speed &&
      other.eta == eta &&
      other.result == result &&
      other.duration == duration;

  @override
  int get hashCode => Object.hash(
    releasePath,
    kind,
    hoster,
    done,
    total,
    percent,
    speed,
    eta,
    result,
    duration,
  );
}
