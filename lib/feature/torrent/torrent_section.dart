import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../service/launcher/path_opener.dart';
import '../../service/native_tools/mkbrr.dart';
import '../../service/torrent/piece_length.dart';
import '../../service/torrent/torrent_file.dart';
import '../../service/tracker/tracker_config.dart';
import '../../service/tracker/tracker_config_store.dart';
import '../progress/progress_controller.dart';
import '../progress/progress_entry.dart';
import '../progress/run_kind.dart';
import '../progress/run_result.dart';
import '../release/file_size.dart';
import '../release/release.dart';
import '../release/release_fields.dart';
import '../section_layout.dart';
import '../section_title.dart';
import 'torrent_controller.dart';

/// The Torrent section (`ai/torrents.md`): its title, the Private flag
/// checkbox, the progress bar with what the tool reports while it works, what
/// the run ended with, and the Create button at the bottom of the section,
/// below the lines the section draws.
///
/// With no source picked there is nothing to hash, so the title row has no
/// action and the section says what has to happen first instead, like the
/// Screenshots section does when it has no item. Which of the two wordings is
/// right is the release type's rule (`release_fields.dart`), not a string this
/// section can know on its own. What a file that is already there says is still
/// shown, because picking a source would not change it.
///
/// The flag row is the first thing under the title, because the flag is what
/// the section's run is asked for, and it is drawn only when there is
/// something it applies to (rule 14): a source a run would hash, or a file
/// whose flag it is. With neither the value belongs to no run and no file, so
/// the row is not drawn rather than shown inactive — the section says what has
/// to happen first instead. What it shows is the file when there is one,
/// because the file is the thing the flag describes; the value in
/// `release.json` is only what a row shows when there is no file, since that
/// is what a run would write. Reading the flag is not a change, so opening a
/// release writes nothing. A file that is already there is something the flag
/// describes on its own, so the row is drawn for it even when no source has
/// been picked, and hiding the row does not change what is stored: the row
/// shows the same value again when it is drawn.
///
/// Changing it while a file is there is a run, not a value, so the section asks
/// first: the row shows what the user picked while the popup is open, and goes
/// back to what the file states when the change is not made. A dismissed popup
/// is not an agreement, the same rule as the close popup. The row is inactive
/// while a run is going, and when the file cannot be read, because a row cannot
/// show a flag it has not read.
///
/// The flag is part of `release.json`, so the write is the editor's: this
/// section builds the row and reports the change to it, as the Message section
/// does with the two flags it owns. The flag is not something a render reads,
/// so nothing is noticed back.
///
/// Which of the editor's two write paths is the right one is which case the
/// section is in. With no file the value is only what a run would be asked for,
/// so it is a change and the tab becomes dirty. With a file the run has already
/// changed the thing the flag describes, so the record has to agree with it at
/// once: the value is written there and then, and the tab does not become
/// dirty, because there is nothing left to save.
///
/// The source is the model, not state this section holds, and typing in the
/// source row does not rebuild the editor, so this section registers its
/// rebuild with the editor — the widget that owns that row — and the editor
/// calls it when the row is written to. A plain callback, not a listener (rule
/// 3).
///
/// The size check is asked for at the two points a source is chosen: when the
/// section opens with a source already recorded, and when the user picks one.
/// Typing in the row does not call the tool, because a path typed one keystroke
/// at a time is not something to walk once per character, so the pick reaches
/// this section as the editor's own notice for it. The answer is widget state,
/// keyed by the path it was computed for: an answer is the answer for the files
/// the tool walked, so it is not shown for a different source until the tool
/// has walked that one. What it says is the line above the Create button — the
/// estimate when the file the source would make fits under the tracker's rules,
/// and the reason Create is disabled when no piece length can make one that
/// fits (`ai/torrents.md` §The size check). A plan reports no progress, so a
/// check has no bar: the line is the whole answer. Whether a check runs at all
/// is the release type's rule (`release_fields.dart`): the image folder is the
/// type it does not run for, so nothing about size is said for it and its run
/// is built from the tracker's maximum alone, as it was before the check
/// existed.
///
/// The run is built from the check's answer for this source. A path typed into
/// the row has no answer, so the check is asked for it before the run, and an
/// answer that is not an accepted plan is not a run: the app does not guess a
/// piece length it cannot know, and the line is what says so. A config problem
/// at either point is the same popup as for a run, because a rejected config is
/// not something a line can say. The tool cannot be used twice at the same
/// time, so the rows are inactive while a check is going, as they are while a
/// run is.
///
/// The run is one job, so there is one bar rather than a row per thing, and the
/// bar is drawn only once a run has started: before a run there is nothing to
/// show. The percentage, the rate and the remaining time are what the tool
/// reports as it works, so they change during the run; a run that finishes at
/// once reports only the final 100, and the bar shows that. The tool does not
/// say which file it is on, so there is no file to show.
///
/// A release opened again can already have the file. The app records nothing
/// for it, so the section asks the controller whether it is on disk and says
/// what it finds before any run.
///
/// The outcome is said here rather than in a snackbar, because this section is
/// already the thing that shows the run, and a message that disappears is worse
/// than one that stays next to the bar it belongs to. A config problem is the
/// exception, because there is no bar it belongs to: no run happened, and what
/// is wrong is a change the user has to make to a file, which is what a popup
/// is for. It is the same popup shape the Open Release flow uses, and the
/// section keeps nothing after it is closed, because the popup is the answer.
///
/// The widget owns the progress, the outcomes and the flag being asked about as
/// widget state; the controller owns the side effects. It resolves its
/// dependencies from the provider scope and builds its own per-widget
/// controller, as the other sections do.
class TorrentSection extends StatefulWidget {
  const TorrentSection({
    required this.release,
    required this.subscribeSourceChanged,
    required this.subscribeSourcePick,
    required this.onPrivateChanged,
    required this.onPrivateSaved,
    required this.onFileWritten,
    super.key,
  });

  final Release release;

  /// Registers this section's rebuild with the editor, which calls it when the
  /// source row is written to. The source is not state this section holds, so a
  /// change to it is only seen by building again.
  final void Function(void Function() rebuild) subscribeSourceChanged;

  /// Registers this section's notice for the source being chosen, which is the
  /// point the size check is asked for. It is the pick rather than the row's
  /// rebuild, because a path typed one keystroke at a time is not something the
  /// tool should be asked to walk once per character (rule 3).
  final void Function(void Function() onPicked) subscribeSourcePick;

  /// Reports the chosen flag to the editor, which is the widget with the write
  /// path for what `release.json` stores. A plain callback, not a listener
  /// (rule 3), the same shape as the one above.
  ///
  /// This is the path for the case where there is no file: the value is only
  /// what the next run would be asked for, so the write is a change and the tab
  /// becomes dirty.
  final void Function(bool private) onPrivateChanged;

  /// The same flag for the case where a run changed the file it describes: the
  /// record has to agree with the file at once, so the write is a save rather
  /// than a change and the tab does not become dirty. The section is the one
  /// that knows which of the two cases it is in, so the two write paths are two
  /// callbacks.
  final Future<void> Function(bool private) onPrivateSaved;

  /// Tells the editor that a run wrote the file, as an upload run ends by
  /// telling it what it wrote. Both of this section's runs write it: a create
  /// makes the file, a flag change rewrites one that is already there. The
  /// Upload draft section gates its publish action on the file being there
  /// (`ai/pornolab_upload.md` §7), and a file that appears is not something
  /// that section can see without building again, so the editor is where the
  /// two meet (rule 3). A run that did not write a file reports nothing, as the
  /// notice says what a run wrote.
  final void Function() onFileWritten;

  @override
  State<TorrentSection> createState() => _TorrentSectionState();
}

class _TorrentSectionState extends State<TorrentSection> {
  late final TorrentController _controller;

  /// What the last run answered with — a create, or a flag change. Widget
  /// state, for the bar and the message: the app records nothing for the
  /// torrent file, so the section is the only place a run's outcome exists, and
  /// it is not read back from the release. A create the configuration refused
  /// is recorded too, because the gate and the notice read what was answered;
  /// the words for it are the popup's, so nothing about it is shown after the
  /// popup is closed. What the last report of a run said, for the row after the
  /// run: the app records nothing for a run's progress, so the row is drawn
  /// from what it reported. While the run is going the row reads the shared
  /// runs state instead, so the numbers are the panel's and are still there
  /// when the tab is switched away and comes back (`ai/progress_runs.md`,
  /// `ai/torrents.md`).
  ProgressEntry? _lastReport;

  TorrentResult? _result;

  /// What the last size check answered with, and the source it was computed
  /// for. Widget state, because the app records nothing for a check either: the
  /// answer is about the files the tool walked, and the section is the only
  /// place it exists. It is keyed by the path so it is not shown for a
  /// different source — a change to the row is not an answer for the new path
  /// until the tool has walked it.
  TorrentResult? _answer;

  String? _answerSource;

  /// The flag the row shows while the popup is open. Widget state, because the
  /// change is not applied until the popup is answered: the row shows what the
  /// user picked, and goes back to what the file states when the change is not
  /// made.
  bool? _pending;

  /// Whether this widget has a call going — a size check or a flag change. A
  /// run is not part of it: that is the shared state's answer, so a run this
  /// section started is still known while the section is not on screen
  /// (`ai/progress_runs.md`). The tool cannot be used twice at the same time,
  /// so the rows are inactive while either is going.
  bool _busy = false;

  /// Whether the tool can be used: this widget's call, or a run on the release.
  bool _toolBusy(ProgressController progress) =>
      _busy ||
      progress.isRunning(widget.release.directoryPath, RunKind.torrent);

  /// Whether the last attempt to open the folder failed. Widget state, because
  /// nothing is recorded for it either.
  bool _openFailed = false;

  @override
  void initState() {
    super.initState();

    _controller = TorrentController(
      release: widget.release,
      mkbrr: context.read<Mkbrr>(),
      pathOpener: context.read<PathOpener>(),
      trackerConfigStore: context.read<TrackerConfigStore>(),
    );

    widget.subscribeSourceChanged(_rebuild);
    widget.subscribeSourcePick(_sourcePicked);

    // A release can be opened with a source already recorded, so the check is
    // asked for when the section opens. It runs after the first build, because
    // the words for a config problem need the locale, which `initState` does
    // not have.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_check());
    });
  }

  /// The source was chosen through the picker. Building again is what reads the
  /// row again, and the pick is the point the size check is asked for.
  void _sourcePicked() {
    _rebuild();

    unawaited(_check());
  }

  /// The section builds again, which is what reads the source row again. The
  /// editor calls this when that row is written to.
  void _rebuild() {
    if (!mounted) return;

    setState(() {});
  }

  /// Whether the size check runs for this release type (`release_fields.dart`).
  /// The image folder is the type it does not run for, so nothing about size is
  /// asked for or said for it, and its run is built from the tracker's maximum
  /// alone.
  bool _runsCheck() =>
      fieldListFor(widget.release.releaseType).checksTorrentSize;

  /// What a run can be asked for at all: there is nothing to hash until the
  /// user picks the source.
  bool _hasSource() => widget.release.source.trim().isNotEmpty;

  /// The answer for the source as it is now. An answer is the answer for the
  /// path it was computed for, so a different path has none until the tool has
  /// walked it.
  TorrentResult? _answerForSource() =>
      _answerSource == widget.release.source ? _answer : null;

  /// Ask the tool for the plan for the source as it is now, and record what it
  /// answers with. Nothing is asked for a type the check does not run for, for
  /// a source that is not there, or while another call is going. The key is the
  /// path as it is here, before the call, so an answer is recorded against the
  /// files that were walked rather than against whatever the row holds when the
  /// answer arrives.
  Future<void> _check() async {
    final progress = context.read<ProgressController>();

    if (!mounted || !_runsCheck() || !_hasSource() || _toolBusy(progress)) {
      return;
    }

    final l10n = AppLocalizations.of(context)!;
    final source = widget.release.source;

    setState(() => _busy = true);

    final result = await _controller.check();

    if (!mounted) return;

    setState(() {
      _busy = false;
      _answer = result;
      _answerSource = source;
    });

    // A config problem is the popup, as it is for a run: nothing is kept after
    // it is closed, because the popup is the answer.
    if (result case ConfigRejected rejected) {
      await _showConfigError(l10n, rejected);
    }
  }

  Future<void> _create(AppLocalizations l10n) async {
    // Read before anything is awaited, so the recording does not use `context`
    // across an async gap.
    final progress = context.read<ProgressController>();
    final releasePath = widget.release.directoryPath;

    // The run is built from the check's answer for this source. A path typed
    // into the row has no answer, because the check is asked for at a pick and
    // not at every keystroke, so it is asked for here first.
    var answer = _answerForSource();

    if (answer == null && _runsCheck()) {
      await _check();
      answer = _answerForSource();
    }

    // For a type the check runs for, an answer that is not an accepted plan is
    // not a run: no piece length the rules allows gives a file the tracker
    // would accept, or the tool could not answer, or the rules could not be
    // read. The app does not guess a piece length it cannot know, so the line —
    // or the popup, for the config — is the whole answer.
    if (_runsCheck() && answer is! CheckAccepted) {
      return;
    }

    // A piece length the search found is asked for as a value; the tool's own
    // choice is not, because the app states the maximum and lets the tool pick,
    // as its rule states it.
    int? exponent;

    if (answer is CheckAccepted && answer.explicit) {
      exponent = answer.plan.pieceLengthExponent;
    }

    // A run starts from nothing, so a second run does not show the numbers of
    // the previous one while it works.
    setState(() {
      _lastReport = null;
      _result = null;
      _openFailed = false;
    });

    progress.report(releasePath, RunKind.torrent);

    final result = await _controller.create(
      onProgress: (report) {
        final entry = progress.report(
          releasePath,
          RunKind.torrent,
          percent: report.percent,
          speed: report.speed,
          eta: report.eta,
        );

        if (!mounted) return;

        setState(() => _lastReport = entry);
      },
      pieceLengthExponent: exponent,
    );

    // Recorded whatever the answer was, before the `mounted` checks, because
    // the row may be gone when the run finishes. A run that wrote the file
    // completed, and one the tool could not is failed. An answer that is not a
    // tool run is the gate refusing the call before it began, so there is no
    // outcome for it to have and the entry from its start is what goes — a run
    // that never began is not shown (rule 14).
    if (result case ToolAnswer(result: MkbrrCreated() || MkbrrModified())) {
      progress.end(releasePath, RunKind.torrent, result: RunResult.completed);
    } else if (result case ToolAnswer()) {
      progress.end(releasePath, RunKind.torrent, result: RunResult.failed);
    } else {
      progress.remove(releasePath, RunKind.torrent);
    }

    if (!mounted) return;

    // Only a run that wrote the file is reported, because the notice says what
    // a run wrote rather than that one happened. A run the configuration
    // refused never started, so it wrote nothing.
    if (result case ToolAnswer(result: MkbrrCreated())) {
      widget.onFileWritten();
    }

    setState(() {
      _result = result;
    });

    // A config problem is shown as a popup, not as a line in the section,
    // because no run happened and there is no bar a line would belong to, and
    // because what is wrong is something the user has to change in a file. The
    // section keeps no label for it afterwards: the popup is the answer.
    if (result case ConfigRejected rejected) {
      await _showConfigError(l10n, rejected);
    }
  }

  /// Change the flag. With no file there is nothing to run, so the value is
  /// only what the next run would be asked for and the write is the editor's,
  /// the same rule as for a field. With a file the change is a run, so the
  /// section asks first and runs only on the answer.
  Future<void> _changePrivate(AppLocalizations l10n, bool value) async {
    final path = _controller.existingTorrent();

    if (path == null) {
      widget.onPrivateChanged(value);
      setState(() {});
      return;
    }

    setState(() => _pending = value);

    if (!await _ask(l10n, value)) {
      if (!mounted) return;

      setState(() => _pending = null);
      return;
    }

    // The change is a call, so it is the same single job as a run or a check:
    // nothing else can use the tool while it is going.
    setState(() => _busy = true);

    final outcome = await _controller.modify(torrentPath: path, private: value);

    if (!mounted) return;

    // A flag change is an answer the tool gave, so it is recorded the same way
    // as any other answer: the tool's answer inside the shared result type. The
    // config case cannot be it, because a flag change builds no run's arguments
    // from the rules.
    if (outcome case ToolAnswer(result: MkbrrModified())) {
      // The record has to agree with the file the run changed, so this is the
      // save path rather than the change path: the value is written there and
      // then, and the tab is not marked dirty, because the file is already
      // changed and there is nothing left to save.
      await widget.onPrivateSaved(value);

      if (!mounted) return;

      // The file was rewritten, so the same notice a create makes is made here.
      widget.onFileWritten();
    }

    setState(() {
      _busy = false;
      _pending = null;
      _result = outcome;
    });
  }

  Future<bool> _ask(AppLocalizations l10n, bool value) async {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.torrentPrivateTitle),
        content: Text(
          l10n.torrentPrivateMessage(
            value
                ? l10n.torrentPrivateValuePrivate
                : l10n.torrentPrivateValueNotPrivate,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.torrentPrivateConfirm),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
        ],
      ),
    );

    return agreed ?? false;
  }

  Future<void> _open() async {
    final result = await _controller.openDirectory();

    if (!mounted) return;

    setState(() => _openFailed = result is PathOpenFailed);
  }

  /// The popup a config problem shows. A config the user has to change is what
  /// a popup is for, not a line in the section, and this is the shape the house
  /// uses for a failure the user has to act on: `release_open_flow.dart`'s
  /// error popup with the reason and Close, capped at the shared popup width
  /// because the list of values one case names is longer than the cap. The
  /// content is the words for the case, which are in `_configProblemText`.
  Future<void> _showConfigError(
    AppLocalizations l10n,
    ConfigRejected rejected,
  ) async {
    await showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        // Capped at the shared popup width (`ai/doc.md` §2), because the values
        // this case lists are text longer than the cap.
        constraints: const BoxConstraints(maxWidth: popupMaxWidth),
        title: Text(l10n.configErrorTitle),
        content: Text(
          _configProblemText(l10n, rejected.problem, rejected.detail),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.close),
          ),
        ],
      ),
    );
  }

  /// The words for the case the reader states, which is what the reader states
  /// rather than a string this section can know on its own (rule 13). Each case
  /// has its own words, so this is the mapping, and the only place the words
  /// for a config problem are.
  ///
  /// The case that names the values the rule allows lists them as the file
  /// writes them — the byte count and the same size in the human form, so one
  /// of them can be written into the file as it is read. They are the ones
  /// [isExpressiblePieceLength] accepts, so the words cannot state a list the
  /// reader would refuse.
  String _configProblemText(
    AppLocalizations l10n,
    TrackerConfigProblem problem,
    String key,
  ) {
    return switch (problem) {
      TrackerConfigProblem.notReadable => l10n.configNotReadable,
      TrackerConfigProblem.notJson => l10n.configNotJson,
      TrackerConfigProblem.missingKey => l10n.configMissingKey(key),
      TrackerConfigProblem.wrongShape => l10n.configWrongShape(key),
      TrackerConfigProblem.notExpressible => l10n.configNotExpressible(
        key,
        expressiblePieceLengths()
            .map((bytes) => '$bytes (${humanFileSize(bytes.toString())})')
            .join(', '),
      ),
      TrackerConfigProblem.unknownTracker => l10n.configUnknownTracker(key),
      TrackerConfigProblem.writeFailed => l10n.configWriteFailed,
    };
  }

  /// The words for what the tool answered with. They are the same wherever the
  /// answer came from — from a run, or from a plan — because the same result
  /// has the same words (rule 13), and the tool name is in the strings, as the
  /// other tool messages are. The reason a flag change gives is what the tool
  /// printed, because a modify that cannot process the file still exits 0, and
  /// the reason a plan gives is that it printed nothing that can be read as a
  /// plan.
  ///
  /// A call that worked has nothing to say here: a create is answered by the
  /// line naming the file it wrote, a flag change by the row showing the new
  /// flag, and a plan by the estimate line, which is the size check's own
  /// words.
  String? _toolResultText(AppLocalizations l10n, MkbrrResult result) {
    return switch (result) {
      MkbrrCreated(path: final path) => l10n.torrentCreated(path),
      MkbrrModifyFailed(reason: final reason) => l10n.mkbrrModifyFailed(reason),
      MkbrrNotPresent() => l10n.mkbrrNotAvailable,
      MkbrrRunFailed(exitCode: final exitCode) => l10n.mkbrrRunFailed(exitCode),
      MkbrrRunTimeout() => l10n.mkbrrRunTimeout,
      MkbrrPlanUnreadable() => l10n.mkbrrPlanUnreadable,
      // A readable plan is never an answer here: the size check records it as
      // its own accepted or refused case, which has its own words. The case is
      // here because the switch has to name every result the tool can answer
      // with.
      MkbrrPlanned() => null,
      MkbrrModified() => null,
    };
  }

  /// What the section says about the file: what a run wrote, what a flag change
  /// answered with, or what was already there when the release was opened.
  ///
  /// A call the configuration refused has not run, so there is nothing here for
  /// it: the popup is what says what is wrong, and the section keeps no label
  /// for it after the popup is closed. A check's answer is not a line about a
  /// file, so nothing comes from it here; that line is `_checkLine`.
  ///
  /// A flag change that worked has nothing to say for itself: the row showing
  /// the new flag is the answer, and the line naming the file is the same as
  /// before it.
  String? _message(AppLocalizations l10n, String? path) {
    final outcome = switch (_result) {
      ConfigRejected() => null,
      ToolAnswer(result: final result) => _toolResultText(l10n, result),
      CheckAccepted() => null,
      CheckRefused() => null,
      null => null,
    };

    return outcome ?? (path == null ? null : l10n.torrentAlreadyCreated(path));
  }

  /// The line the size check's answer is, the line above the Create button, for
  /// the source it was computed for. The estimate when the file the source
  /// would make fits under the tracker's rules, and the reason Create is
  /// disabled when no piece length can make one that fits. The numbers are the
  /// human form, as a size is shown everywhere else (`file_size.dart`), and a
  /// piece length is 2^n, the form the tool takes it in, so the line names the
  /// size the run would write and the length it would be built at.
  ///
  /// A config problem is not a line here: it is the popup, and nothing is kept
  /// after it is closed. The refusal is the error colour, because it is the
  /// reason Create is disabled. A plan the tool could not answer is the plain
  /// line, as a run's failure is: it is not a rule the app applied, it is a
  /// size the app does not know — but it is still an answer a run cannot be
  /// built from, so the button is disabled for it too.
  String? _checkLine(AppLocalizations l10n, TorrentResult? answer) {
    return switch (answer) {
      CheckAccepted(plan: final plan) => l10n.torrentSizeEstimate(
        humanFileSize(plan.predictedSize.toString()),
        humanFileSize(pieceLengthBytes(plan.pieceLengthExponent).toString()),
      ),
      CheckRefused(plan: final plan, limit: final limit) =>
        l10n.torrentSizeError(
          humanFileSize(plan.predictedSize.toString()),
          humanFileSize(pieceLengthBytes(plan.pieceLengthExponent).toString()),
          humanFileSize(limit.toString()),
        ),
      ToolAnswer(result: final result) => _toolResultText(l10n, result),
      ConfigRejected() => null,
      null => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final progress = context.watch<ProgressController>();

    // What the bar shows: the shared state while the run is going, otherwise
    // what the last run reported (`ai/progress_runs.md`, `ai/torrents.md`).
    final entry =
        progress.entryFor(widget.release.directoryPath, RunKind.torrent) ??
        _lastReport;

    // The file the section is about: what a run wrote, what a flag change
    // answered with, or what was already there when the release was opened.
    // Nothing is recorded for it, so the section asks the controller while it
    // builds, the same way the poster box asks for its file. It is also what
    // the link points at, so the link is shown only when there is a path to be
    // next to.
    final path = switch (_result) {
      ToolAnswer(result: MkbrrCreated(path: final created)) => created,
      ToolAnswer(result: MkbrrModified(path: final modified)) => modified,
      null => _controller.existingTorrent(),
      _ => null,
    };

    // The flag the row shows. The file on disk is what the flag describes, so a
    // row shows what it states when there is one; the value in `release.json`
    // is what a run would write, so it is what the row shows when there is no
    // file.
    final diskPath = _controller.existingTorrent();
    final flag = diskPath == null ? null : _controller.privateFlag(diskPath);

    final shown =
        _pending ??
        (flag is TorrentFlagRead ? flag.value : widget.release.torrentPrivate);

    final message = _message(l10n, path);

    // Whether a run can start at all: there is nothing to hash until the user
    // picks the source. Which of the two wordings is right is the release
    // type's rule (`release_fields.dart`), not something this section can know
    // on its own.
    final hasSource = _hasSource();

    // The check's answer for the source as it is now, which is what the line
    // above the Create button says and what Create is built from. It is only
    // the answer for the path it was computed for, so a different source has
    // none.
    final answer = _answerForSource();

    // Create is disabled while a call is going, and for a type the check runs
    // for it is disabled when the check has answered with something it cannot
    // be built from: the refusal is the reason no run can make a file the
    // tracker would accept, and a plan that could not answer says nothing the
    // app can act on. A type the check does not run for is not gated by an
    // answer it cannot have.
    final canCreate =
        !_toolBusy(progress) &&
        (!_runsCheck() || answer == null || answer is CheckAccepted);

    final checkLine = _checkLine(l10n, answer);

    // The refusal is the error colour because it is the reason Create is
    // disabled; every other answer is the plain line, as a run's failure is.
    final checkStyle = answer is CheckRefused
        ? theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.error)
        : theme.textTheme.bodySmall;

    // The row is drawn only when there is something the flag applies to
    // (rule 14): a source a run would hash, or a file whose flag it is. With
    // neither there is no run the value could be asked for and no file it
    // describes, so the row would show a value nothing uses. A file that is
    // already there is such a thing on its own, so the row is drawn for it
    // whatever else the section can do.
    final applies = hasSource || diskPath != null;

    final placeholder =
        fieldListFor(widget.release.releaseType).sourceKind ==
            SourceKind.directory
        ? l10n.torrentPickFolderFirst
        : l10n.torrentPickFileFirst;

    return capSectionWidth(
      Column(
        key: const ValueKey('torrentSection'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(title: l10n.torrentSectionTitle),
          const SizedBox(height: 12),
          // The flag is what a run is asked for, so the row is the first
          // thing under the title, and only when there is something it applies
          // to. It is inactive while a call is going, and when the file cannot
          // be read, because a row cannot show a flag it has not read.
          if (applies) ...[
            Row(
              key: const ValueKey('torrentPrivate'),
              children: [
                Checkbox(
                  value: shown,
                  onChanged:
                      _toolBusy(progress) || flag is TorrentFlagUnreadable
                      ? null
                      : (value) => _changePrivate(l10n, value ?? shown),
                ),
                Expanded(child: Text(l10n.torrentPrivateLabel)),
              ],
            ),
            if (flag is TorrentFlagUnreadable) ...[
              const SizedBox(height: 4),
              Text(
                l10n.torrentPrivateNotReadable,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
          if (entry != null && entry.percent != null) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(value: entry.percent! / 100),
            const SizedBox(height: 4),
            Text(
              l10n.progressPercent(entry.percent!),
              style: theme.textTheme.bodySmall,
            ),
            if (entry.speed != null) ...[
              const SizedBox(height: 4),
              Text(
                l10n.torrentSpeed(entry.speed!),
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (entry.eta != null) ...[
              const SizedBox(height: 4),
              Text(
                l10n.torrentEta(entry.eta!),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
          // What has to happen first, shown only when there is nothing else to
          // say: a file that is already there is not something picking a source
          // would change, so the section still reports it.
          if (!hasSource && message == null) ...[
            const SizedBox(height: 8),
            Text(placeholder, style: theme.textTheme.bodySmall),
          ] else if (message != null) ...[
            const SizedBox(height: 8),
            Text(message, style: theme.textTheme.bodySmall),
          ],
          if (_openFailed) ...[
            const SizedBox(height: 4),
            Text(l10n.folderOpenFailed, style: theme.textTheme.bodySmall),
          ],
          if (path != null) ...[
            // The link is the directory the file is in, and its text is the
            // path itself: a path is data, not a string, so it needs no key of
            // its own.
            const SizedBox(height: 4),
            TextButton(
              onPressed: _open,
              child: Text(widget.release.directoryPath),
            ),
          ],
          // The size check's answer, the line above the button: the estimate
          // when the file the source would make fits, and the reason Create is
          // disabled when nothing does. It is the answer for the source it was
          // computed for, so it is not drawn for another one, and it is not
          // drawn for a type the check does not run for, which has no answer at
          // all.
          if (checkLine != null) ...[
            const SizedBox(height: 8),
            Text(checkLine, style: checkStyle),
          ],
          // The button is the last thing in the section, below the lines, so
          // the answer about the size is what the user reads before the action
          // that is gated on it. It is not drawn when there is nothing a run
          // could hash (rule 14), and it is disabled while a call is going and
          // for an answer a run cannot be built from.
          if (hasSource) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: canCreate ? () => _create(l10n) : null,
                child: Text(l10n.torrentButton),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
