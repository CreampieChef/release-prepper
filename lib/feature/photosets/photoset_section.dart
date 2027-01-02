import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../progress/progress_controller.dart';
import '../progress/run_kind.dart';
import '../progress_row.dart';
import '../section_title.dart';
import '../../service/photosets/photoset_picker.dart';
import 'photoset_group.dart';

/// The section that shows the picked photos (`ai/picking.md` §7,
/// `ai/photoset_pack.md` §4, §6, `ai/single_photoset.md` §7): its title row,
/// the Pick button as the first row below it, the row a pick reports on while
/// it is going, and the pictures as one grid. Both photoset types name it with
/// the word the app uses for the section that shows a release's pictures, so
/// the title is the shared string and not a per-type one, and the rail row for
/// the section reads the same word (`ai/doc.md` §2).
///
/// The values the runs counted are not rows here: they are the Source folder
/// section's, where every other type has them, and the list of sets the scan
/// read is its own section for the pack. So this widget draws the pictures, the
/// button that asks the rule for them, and the row its own run reports on, and
/// it reads the state the whole feature shares — the generation the pictures
/// are keyed with, the records the run in progress has written, and what the
/// runs report (`AGENTS.md` §5). The grid is drawn at the width the section is
/// given, as the grid the feature fits from the two widths it gives, and a
/// photo appears as the run copies it.
///
/// Pick is disabled until a scan has run, because what the popup opens with is
/// what the scan read: the slider's value is the number the rule's curve gives
/// for the total, and a feature that has not scanned has no total. Pick opens
/// the popup, the popup's values are its own widget state, opened at the rule's
/// values on every open rather than remembered from the last one, and the run
/// happens on the popup's answer — a dismissed popup is not an agreement, the
/// same rule as the close popup, so Cancel and any other dismissal runs nothing
/// (`ai/picking.md` §7).
///
/// What a run could not do is reported here, by the widget that asked for the
/// run, because a state object cannot name a message (`AGENTS.md` rule 13).
class PhotosetSection extends StatefulWidget {
  const PhotosetSection({required this.state, super.key});

  /// The state the whole feature reads: the controller the runs use, the
  ///
  /// generation the pictures are keyed with, and what the runs report.
  ///
  /// Built by the editor, which places the section (`AGENTS.md` §5).
  final PhotosetState state;

  @override
  State<PhotosetSection> createState() => _PhotosetSectionState();
}

class _PhotosetSectionState extends State<PhotosetSection> {
  /// The gap a title row has before its content, and the gap between two rows
  /// of
  ///
  /// a form: the same numbers the sections and the editor's columns use.
  static const _titleGap = 12.0;
  static const _rowGap = 16.0;

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Pick asks the popup first (`ai/picking.md` §7), and the run happens on the
  ///
  /// popup's answer. A popup dismissed without an answer — Cancel, or any other
  ///
  /// dismissal, which `showDialog` reports as null — runs nothing, as the close
  ///
  /// popup is not an agreement either.
  Future<void> _pick(AppLocalizations l10n) async {
    final scan = widget.state.lastScan;

    if (scan == null) {
      return;
    }

    // The values the popup opens at are the rule's, for the total the scan
    // read.
    //
    // The widget keeps no values of its own: it asks the rule what the popup
    //
    // should open with, the way the feature asks the rule for the rest —
    //
    // including the top of the range the number can be moved in. The strings
    // are
    //
    // resolved for the type here, because the popup draws a row only for the
    // part
    //
    // of itself a type has (`ai/picking.md` §7).
    final total = scan.totalPhotoCount;

    final strings = photosetStrings(
      widget.state.controller.release.releaseType,
      l10n,
    );

    final options = await showDialog<PickOptions>(
      context: context,
      builder: (_) => _PickOptionsDialog(
        strings: strings,
        initialCount: PhotosetPicker.initialCount(total),
        maximumCount: PhotosetPicker.maximumCountFor(total),
      ),
    );

    if (options == null) {
      return;
    }

    final result = await widget.state.pick(options);

    if (!mounted) return;

    if (result.notCopied.isNotEmpty) {
      _showMessage(l10n.photosetNotCopied(result.notCopied.join(', ')));
    }

    // A set with no photos contributes nothing to the pick, so it is reported
    //
    // rather than left out.
    if (result.emptySets.isNotEmpty) {
      _showMessage(l10n.photosetEmptySets(result.emptySets.join(', ')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = widget.state;
    final progress = context.watch<ProgressController>();
    final strings = photosetStrings(state.controller.release.releaseType, l10n);

    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final entry = progress.entryFor(
          state.releasePath,
          RunKind.photosetPick,
        );

        // The sets the pictures are drawn from, in the order the scan wrote
        // them,
        //
        // read again for each report the run makes. The lines naming them are
        //
        // another widget's, so this reads the same groups only for the grid
        //
        // (`ai/picking.md` §7).
        final groups = photosetGroups(state, state.controller.photosets());

        return Column(
          key: const ValueKey('photosetSection'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Pick is the first row of the section's content, below the title,
            // at the width an action is drawn at and at the left of the row,
            // the same shape as the row the scan is asked from in the Source
            // folder section (`ai/picking.md` §7, `ai/doc.md` §2). It is not in
            // the title row, which is where a section's action is otherwise
            // drawn: the layout puts this button under the section's label, so
            // the title row is the title alone. The folder the pick copies
            // from is the scan's, and that run is asked for from the Source
            // folder section, so this row cannot run anything until a scan has
            // been: the rule reads the counts, and the photo names are what the
            // scan read.
            SectionTitle(title: l10n.screenshotsSectionTitle),
            const SizedBox(height: _titleGap),
            photosetRunButton(
              context,
              state,
              progress,
              'photosetPickButton',
              l10n.pickPhotosets,
              state.lastScan != null,
              RunKind.photosetPick,
              () => _pick(l10n),
            ),
            // The row for the run going now. A row built with a null value is a
            // widget that throws, so this is drawn only for the words the type
            // has (`ai/picking.md` §7). The two numbers are the shared state's,
            // so this row and the panel's block for the same run say the same
            // thing, and are still there when the tab is switched away
            // (`ai/progress_runs.md`).
            if (entry != null && entry.done != null && entry.total != null) ...[
              const SizedBox(height: _rowGap),
              ProgressRow(
                key: const ValueKey('photosetPickProgress'),
                done: entry.done!,
                total: entry.total!,
                count: strings.pickProgress(entry.done!, entry.total!),
              ),
            ],
            const SizedBox(height: _rowGap),
            // Nothing is shown before a run, because opening a release is a
            // read and changes nothing (`ai/release_structure.md` §4).
            photosetPhotoGrid(state, groups),
          ],
        );
      },
    );
  }
}

/// The popup Pick opens (`ai/picking.md` §7): the extremes checkbox, the choice
///
/// of strategy, and the slider for the count. The choice is drawn only for the
///
/// type that has one, which is the pack: for one set the whole pack is that
/// set,
///
/// so the two answers are the same and there is nothing to choose
///
/// (`ai/single_photoset.md` §6). The values are the popup's own widget state,
/// as
///
/// the sections hold their slider values, and they open at the rule's values on
///
/// every open — the count the curve gives, the division per set, the extremes
///
/// kept — rather than remembering the last popup. The slider can only be
/// raised,
///
/// because its minimum is the value it opens at, and only as far as the rule's
/// top
///
/// allows for the pack — the smaller of the cap and what the pack has. For a
/// pack
///
/// at or below the rule's minimum the two are the same number, so there is
/// nothing
///
/// to choose and the row is not drawn (`ai/picking.md` §1). The popup answers
/// with
///
/// what it decided, and the run happens only on that answer; Cancel pops with
///
/// nothing, which is read as no agreement.
class _PickOptionsDialog extends StatefulWidget {
  const _PickOptionsDialog({
    required this.strings,
    required this.initialCount,
    required this.maximumCount,
  });

  /// The strings resolved for the type the popup is asking for. The popup is
  /// one
  ///
  /// implementation for both photoset types, and what a type does not have is
  ///
  /// null here, so the row for it is not drawn (`ai/picking.md` §7).
  final PhotosetStrings strings;

  /// The value the slider opens at, which is its minimum: what the rule's curve
  ///
  /// gives for the total the scan read.
  final int initialCount;

  /// The top of the range the slider can be moved in: the cap, taken as far as
  ///
  /// what the pack has (`ai/picking.md` §1). When this is the same as the value
  ///
  /// the row opens at, there is nothing to move and the row is not drawn.
  final int maximumCount;

  @override
  State<_PickOptionsDialog> createState() => _PickOptionsDialogState();
}

class _PickOptionsDialogState extends State<_PickOptionsDialog> {
  bool _extremes = true;

  /// The answer for the type that has no choice is the one the popup opens
  /// with,
  ///
  /// because for one set the whole pack is that set and both strategies give
  /// the
  ///
  /// same picks (`ai/single_photoset.md` §6). The row is drawn only for the
  /// type
  ///
  /// that has a choice, so this is the value nothing can change there.
  PickStrategy _strategy = PickStrategy.perSet;

  /// The count the row opened at. When the row is not drawn there is no range
  /// to
  ///
  /// change it in, so the answer carries this value and the run takes what
  /// exists
  ///
  /// — the clamping the rule already does with a count above the pack
  ///
  /// (`ai/picking.md` §1).
  late int _count;

  @override
  void initState() {
    super.initState();

    _count = widget.initialCount;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final strings = widget.strings;

    return AlertDialog(
      key: const ValueKey('pickOptionsDialog'),
      title: Text(l10n.pickOptionsTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            key: const ValueKey('pickExtremesRow'),
            children: [
              Checkbox(
                key: const ValueKey('pickExtremesCheckbox'),
                value: _extremes,
                onChanged: (value) => setState(() => _extremes = value == true),
              ),
              Expanded(child: Text(l10n.pickExtremesLabel)),
            ],
          ),
          // Each row is drawn with the gap before it, so a row that is not
          // drawn
          //
          // does not leave a gap behind either.
          if (strings.strategyChoices != null) ...[
            const SizedBox(height: 8),
            // The choice of strategy, the same shape as the row of shapes in
            // the
            //
            // Message section: one group, one row per option. The row is drawn
            //
            // only for the type that has a choice, and the labels come from the
            //
            // strings resolved for it (`ai/picking.md` §7); for the type
            // without
            //
            // one there is nothing to draw, and the answer carries the strategy
            // the
            //
            // popup opened with.
            RadioGroup<PickStrategy>(
              key: const ValueKey('pickStrategy'),
              groupValue: _strategy,
              onChanged: (strategy) {
                if (strategy == null) {
                  return;
                }

                setState(() => _strategy = strategy);
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final entry in strings.strategyChoices!.entries)
                    Row(
                      children: [
                        Radio<PickStrategy>(
                          key: ValueKey('pickStrategy-${entry.key.name}'),
                          value: entry.key,
                        ),
                        Expanded(child: Text(entry.value)),
                      ],
                    ),
                ],
              ),
            ),
          ],
          if (widget.maximumCount > widget.initialCount) ...[
            const SizedBox(height: 8),
            // The count row, the same shape the Screenshots section has, with
            // the
            //
            // count at a fixed width so the number changing does not move the
            //
            // slider. The row is drawn only when the number can be moved: for a
            //
            // pack at or below the rule's minimum, the value this row opens at
            // is
            //
            // the whole of what the pack has, so there is no range and nothing
            // to
            //
            // draw (`ai/picking.md` §1). The answer then carries the value it
            //
            // opened at, and the run takes what exists, which is what the rule
            //
            // does with a count above the pack.
            Row(
              key: const ValueKey('pickCountRow'),
              children: [
                Text(l10n.pickCountLabel),
                Expanded(
                  child: Slider(
                    key: const ValueKey('pickCountSlider'),
                    value: _count.toDouble(),
                    min: widget.initialCount.toDouble(),
                    max: widget.maximumCount.toDouble(),
                    divisions: widget.maximumCount - widget.initialCount,
                    label: '$_count',
                    onChanged: (value) =>
                        setState(() => _count = value.round()),
                  ),
                ),
                SizedBox(
                  width: 28,
                  child: Text('$_count', textAlign: TextAlign.center),
                ),
              ],
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('pickCancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('pickConfirmButton'),
          onPressed: () => Navigator.of(context).pop(
            PickOptions(
              count: _count,
              strategy: _strategy,
              includeExtremes: _extremes,
            ),
          ),
          child: Text(l10n.pickPhotosets),
        ),
      ],
    );
  }
}
