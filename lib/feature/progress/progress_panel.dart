import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../release/release.dart';
import '../release/release_type.dart';
import 'progress_controller.dart';
import 'progress_entry.dart';
import 'run_kind.dart';
import 'run_result.dart';

/// The block the editor's navigation rail draws at its bottom: one block per
/// run the release the tab shows has (`ai/progress_runs.md` §3, `ai/doc.md`
/// §2). Only the active tab's runs are shown, for the same reason the rows
/// inside the sections are drawn only for their own runs: before a run there is
/// nothing to show. A run that is going is drawn as its rows; a run that ended
/// keeps its block, because how it ended is what the user is shown, and the
/// block goes when its close button is pressed.
///
/// A block is drawn with the accent line at its left border, which is the
/// theme's accent while its run is going and the colour of its outcome
/// afterwards.
///
/// While a run goes the block is the five rows a run is read by: the name of
/// the work, the rate, the time left, the numbers it has reached with the
/// percentage at the right, and the bar at the whole width of the block. The
/// name is the row that is centred, because a block is read as one thing rather
/// than as a row of a form. The other rows are drawn only when they have a part
/// to draw, and the percentage keeps its fixed width so a number changing does
/// not move it.
///
/// A finished block is the name with the button that closes it at the top
/// right, then the line saying how the run ended. The name is centred in the
/// space its row has, which is all a title with a close button beside it can
/// be. What the run had reached is not read after it, because the results it
/// produced are what the page shows.
///
/// It holds no state of its own: it reads the state the runs report into, and
/// resolves the words for what it draws, as every widget does (rule 13). The
/// close button is the one thing it asks of that state, and it asks it as the
/// state's own rule, not as a value it keeps.
class ProgressPanel extends StatelessWidget {
  const ProgressPanel({required this.release, super.key});

  final Release release;

  /// The gap between two blocks, the number a section uses between its rows.
  static const _blockGap = 12.0;

  /// The width the percentage is drawn at, so a number changing does not
  /// move it away from the right edge of its row.
  static const _percentWidth = 36.0;

  /// The size an icon is drawn at, and the gap it keeps from the value it
  /// names: the numbers `StatusMark` uses for a mark and the text beside it.
  static const _iconSize = 16.0;
  static const _iconGap = 6.0;

  /// The accent line, and the gap it keeps from the block's text so it reads as
  /// a border rather than as the start of the text.
  static const _accentWidth = 3.0;
  static const _accentGap = 8.0;

  /// The colour the line is drawn in: the theme's accent while the run goes,
  /// the colour of its outcome afterwards. There is no success role in
  /// `ColorScheme`, so the green is the one the app already uses for a result
  /// that worked — `Colors.green`, the Settings page's for a login that came
  /// back.
  Color _accentColour(ProgressEntry entry, ThemeData theme) =>
      switch (entry.result) {
        RunResult.completed => Colors.green,
        RunResult.failed => theme.colorScheme.error,
        RunResult.running => theme.colorScheme.primary,
      };

  /// What a run is named with. Null for a run the app has no words for, which
  /// is the rule `photosetStrings` already states for the type whose item is
  /// one folder: it has one item, so a row counting items says nothing there
  /// (`ai/picking.md` §7). A run with no name draws no block, for the same
  /// reason.
  String? _runName(AppLocalizations l10n, ProgressEntry entry) =>
      switch (entry.kind) {
        RunKind.photosetScan =>
          release.releaseType == ReleaseType.singlePhotoset
              ? null
              : l10n.progressRunPhotosetScan,
        RunKind.photosetPick => l10n.progressRunPhotosetPick,
        RunKind.photosetConvert => l10n.progressRunPhotosetConvert,
        RunKind.imageCopy => l10n.progressRunImageCopy,
        RunKind.videoScan => l10n.progressRunVideoScan,
        // The name names the part of the work, because one Upload run is
        // several hosters at once and each has its own block. The hoster is
        // data, like a tool name, so it is not a key.
        RunKind.upload => l10n.progressRunUploadTo(entry.hoster!),
        RunKind.torrent => l10n.progressRunTorrent,
      };

  /// The line a finished run is said with: the name of the work and how it
  /// ended, with the time it took when there is one — the time is a value the
  /// app has only for a run that states it, so the two wordings without it are
  /// what a run the app cannot time is said with. Null for a run that has not
  /// ended.
  String? _completionLine(AppLocalizations l10n, ProgressEntry entry) {
    final name = _runName(l10n, entry)!;

    return switch (entry.result) {
      RunResult.running => null,
      RunResult.completed =>
        entry.duration == null
            ? l10n.progressRunCompleted(name)
            : l10n.progressRunCompletedIn(name, entry.duration!),
      RunResult.failed =>
        entry.duration == null
            ? l10n.progressRunFailed(name)
            : l10n.progressRunFailedIn(name, entry.duration!),
    };
  }

  /// One row of a running block: the icon that names what the value is, and the
  /// value. The value is drawn in an `Expanded`, so a long tool string wraps
  /// inside the block instead of overflowing it, since a block is the rail's
  /// width. Only a part that exists is drawn, as the row has always drawn them,
  /// and no separator is needed when each part has its own row with its own
  /// icon.
  Widget _valueRow(IconData icon, String value, ThemeData theme) => Row(
    children: [
      Icon(icon, size: _iconSize),
      SizedBox(width: _iconGap),
      Expanded(child: Text(value, style: theme.textTheme.bodySmall)),
    ],
  );

  /// The row a running block's numbers are read from: what the run has reached
  /// at the left, and the percentage at the right edge, at a fixed width so a
  /// number changing does not move it. The row is drawn only when there is a
  /// part to draw: a run that counts nothing has no counter, and a run that has
  /// not reported yet has neither, so it has no percentage either.
  Widget _counterRow(
    ProgressEntry entry,
    AppLocalizations l10n,
    ThemeData theme,
  ) {
    final percent = entry.percentage;

    return Row(
      children: [
        if (entry.done != null && entry.total != null)
          Text(
            l10n.progressCounter(entry.done!, entry.total!),
            style: theme.textTheme.bodySmall,
          ),
        const Spacer(),
        SizedBox(
          width: _percentWidth,
          child: Text(
            percent == null ? '' : l10n.progressPercent(percent),
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.right,
          ),
        ),
      ],
    );
  }

  /// The button a finished block closes with, drawn at its top right, at the
  /// size the app draws an icon button at, with the words naming what it closes
  /// (rule 11).
  Widget _closeButton(
    ProgressEntry entry,
    AppLocalizations l10n,
    ProgressController progress,
  ) {
    return IconButton(
      tooltip: l10n.closeNotification,
      visualDensity: VisualDensity.compact,
      iconSize: _iconSize,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      padding: EdgeInsets.zero,
      icon: const Icon(Icons.close),
      onPressed: () =>
          progress.remove(entry.releasePath, entry.kind, hoster: entry.hoster),
    );
  }

  /// The rows a run that is going is read by, in the order the block reads
  /// them.
  Widget _runningBlock(
    ProgressEntry entry,
    AppLocalizations l10n,
    ThemeData theme,
  ) {
    final percent = entry.percentage;
    final hasCounter = entry.done != null && entry.total != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _nameText(entry, l10n, theme),
        if (entry.speed != null) ...[
          const SizedBox(height: 4),
          _valueRow(Icons.speed, entry.speed!, theme),
        ],
        if (entry.eta != null) ...[
          const SizedBox(height: 4),
          _valueRow(Icons.schedule, entry.eta!, theme),
        ],
        if (hasCounter || percent != null) ...[
          const SizedBox(height: 4),
          _counterRow(entry, l10n, theme),
        ],
        const SizedBox(height: 4),
        LinearProgressIndicator(value: entry.value),
      ],
    );
  }

  /// The rows a finished run is read by: the name of the work with the button
  /// that closes the block at its top right, then the line saying how it ended.
  /// What the run had reached is not drawn, because a run that is over is read
  /// by its result rather than by a count that stopped moving.
  Widget _finishedBlock(
    ProgressEntry entry,
    AppLocalizations l10n,
    ThemeData theme,
    ProgressController progress,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _nameText(entry, l10n, theme)),
            _closeButton(entry, l10n, progress),
          ],
        ),
        const SizedBox(height: 4),
        Text(_completionLine(l10n, entry)!, style: theme.textTheme.bodySmall),
      ],
    );
  }

  Widget _nameText(
    ProgressEntry entry,
    AppLocalizations l10n,
    ThemeData theme,
  ) => Text(
    _runName(l10n, entry)!,
    style: theme.textTheme.bodyMedium,
    textAlign: TextAlign.center,
  );

  /// The key a block is drawn with, so a test can name the block for one run.
  String _blockKey(ProgressEntry entry) => [
    'progress-panel',
    entry.kind.name,
    if (entry.hoster != null) entry.hoster!,
  ].join('-');

  Widget _block(
    ProgressEntry entry,
    AppLocalizations l10n,
    ThemeData theme,
    ProgressController progress,
  ) {
    return Container(
      key: ValueKey(_blockKey(entry)),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: _accentColour(entry, theme),
            width: _accentWidth,
          ),
        ),
      ),
      padding: const EdgeInsets.only(left: _accentGap),
      child: entry.result == RunResult.running
          ? _runningBlock(entry, l10n, theme)
          : _finishedBlock(entry, l10n, theme, progress),
    );
  }

  @override
  Widget build(BuildContext context) {
    final progress = context.watch<ProgressController>();
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    final entries = [
      for (final entry in progress.entriesFor(release.directoryPath))
        if (_runName(l10n, entry) != null) entry,
    ];

    // Nothing is drawn when the release has no runs (rule 14).
    if (entries.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      key: const ValueKey('progressPanel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in entries) ...[
          _block(entry, l10n, theme, progress),
          if (entry != entries.last) SizedBox(height: _blockGap),
        ],
      ],
    );
  }
}
