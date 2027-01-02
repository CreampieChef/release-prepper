import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../service/photosets/converter.dart';
import '../../service/photosets/display_name.dart';
import '../progress/progress_controller.dart';
import '../progress/run_kind.dart';
import '../progress_row.dart';
import '../section_title.dart';
import 'photoset_group.dart';

/// The list of sets the scan read, as its own section (`ai/picking.md` §7,
///
/// `ai/photoset_pack.md` §4): the row naming the two columns its lines draw, as
///
/// the two tables name theirs, and the line naming each set the scan read,
/// tinted
///
/// as the two tables tint their rows (`ai/video_pack.md` §5). It is drawn only
///
/// for the type that has a list: a single photoset is one set, and the words a
///
/// list would need are null for it, so nothing is drawn for what its words are
/// null.
///
/// The page puts it between the Source folder section and the section showing
/// the
///
/// pictures, in the order the rail lists it, and it draws at the width the page
///
/// gives, as the section showing the pictures does; the sections that use the
///
/// shared cap are Upload and Torrent (`ai/picking.md` §7, `ai/doc.md` §2).
///
/// The scan is not asked for here: the run that fills the list is asked for
/// from
///
/// the Source folder section, where the values it counted are the rows, and the
///
/// state it reads is the one the whole feature shares. A line appears as the
/// scan
///
/// reads its set, through the report the controller makes
/// (`ai/photoset_pack.md`
///
/// §4), and the parity of a line is the position in the order the items are
/// stored rather than anything the drawing decides, so a re-scan of the same
/// folder does not change a line's colour.
///
/// The one control here is the Convert button, between the row naming the
/// columns
///
/// and the lines, because that is where a pack is read as a list of sets and
/// the
///
/// run is the work on the whole list (`ai/photoset_pack.md` §11). What a run
///
/// could not do is reported here, by the widget that asked for it, since a
/// state
///
/// object cannot name a message (rule 13).
class PhotosetListSection extends StatefulWidget {
  const PhotosetListSection({required this.state, super.key});

  /// The state the whole feature reads, and the controller the run goes
  ///
  /// through. Built by the editor, which places this widget (`AGENTS.md` §5).
  final PhotosetState state;

  @override
  State<PhotosetListSection> createState() => _PhotosetListSectionState();
}

class _PhotosetListSectionState extends State<PhotosetListSection> {
  // The gap a title row has before its content, the number the sections use. It
  //
  // is also the gap the row between the header and the lines has, because that
  //
  // row is content of the section and not a line of the list, and a line's own
  // inset is what separates it from what is above it.
  static const _titleGap = 12.0;

  // The horizontal inset inside a row of the list. It is what makes a tinted
  //
  /// line read as a band rather than as a line of text with a colour behind it,
  //
  /// and it is this list's own: the two tables have no horizontal padding. The
  //
  /// row naming the columns is drawn with the same inset, so its text sits
  /// above
  ///
  /// its column rather than to the left of it (`ai/picking.md` §7). The
  /// vertical
  //
  /// value is the one the two tables use.
  static const _listInset = 4.0;

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _convert(AppLocalizations l10n, PackKind direction) async {
    final result = await widget.state.convert(direction);

    if (!mounted) return;

    switch (result) {
      case ConversionSuccess success:
        // What the run could not do is reported, not guessed at: the sets it
        // could not write, and the photos inside a set it could not read or
        // write. Both are named here, and the reasons stay in the log, as the
        // scan's are (`ai/photoset_pack.md` §4).
        final notConverted = [
          for (final item in success.items)
            if (!item.converted) item.itemPath,
        ];

        if (notConverted.isNotEmpty) {
          _showMessage(l10n.convertNotConverted(notConverted.join(', ')));
        }

        final notWritten = [
          for (final item in success.items)
            for (final photo in item.notWritten)
              '${item.itemPath}/${photo.name}',
        ];

        if (notWritten.isNotEmpty) {
          _showMessage(l10n.convertNotWritten(notWritten.join(', ')));
        }
      case ConversionFailure failure:
        _showMessage(switch (failure.kind) {
          ConversionFailureKind.sourceNotFound => l10n.photosetSourceNotFound,
          ConversionFailureKind.backupExists => l10n.convertBackupExists,
          ConversionFailureKind.notCreated => l10n.convertNotCreated,
        });
    }
  }

  /// The row naming the two columns the lines of the list draw, as the two
  ///
  /// tables name theirs (`ai/picking.md` §7). It is drawn only when the list
  /// has lines, and the Convert row is what follows it: the line's own inset is
  /// the
  ///
  /// space between that row and the first line, as a table's header row is
  /// followed by its rows.
  Widget _listHeader(PhotosetStrings strings) {
    final heading = Theme.of(context).textTheme.labelMedium;

    return Padding(
      key: const ValueKey('photosetListHeader'),
      padding: const EdgeInsets.symmetric(horizontal: _listInset),
      child: Row(
        children: [
          Expanded(child: Text(strings.nameHeader!, style: heading)),
          Text(strings.countHeader!, style: heading),
        ],
      ),
    );
  }

  /// The Convert button, and the row its run reports on while it is going,
  /// between the row naming the columns and the lines. The button is the shape
  /// the two other run buttons of this feature have — the shared action width,
  /// at the left of the row — because a row stretches a control it does not
  /// fill (`ai/doc.md` §2), so the three buttons of the feature match each
  /// other. The label is the words for the direction, which is what the pack is
  /// on disk rather than a rule of the release type, so it is not one of the
  /// strings resolved per type. A pack that has no direction — no set with an
  /// entry on disk, so nothing can be converted — draws no row at all, as rule
  /// 14 gives, and a pack that mixes the two says that there is nothing to
  /// choose, because the absence of a button would otherwise be nothing the
  /// page says. The row is kept while the run it started is going, because the
  /// run has emptied the folder the direction is read from, so while it works
  /// the row draws from what that run was asked for (`ai/photoset_pack.md`
  /// §11).
  Widget _convertRow(
    AppLocalizations l10n,
    PhotosetState state,
    PackKind kind,
    ProgressController progress,
  ) {
    final entry = progress.entryFor(state.releasePath, RunKind.photosetConvert);

    if (kind == PackKind.mixed) {
      return Text(
        l10n.convertMixedPack,
        style: Theme.of(context).textTheme.bodyMedium,
      );
    }

    final label = kind == PackKind.archives
        ? l10n.convertArchivesToFolders
        : l10n.convertFoldersToArchives;

    return Column(
      key: const ValueKey('photosetConvertRow'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        photosetRunButton(
          context,
          state,
          progress,
          'photosetConvertButton',
          label,
          true,
          RunKind.photosetConvert,
          () => _convert(l10n, kind),
        ),
        // The row for the run going now, below the button that started it, as
        // the scan action and the two other sections draw theirs
        // (`ai/picking.md` §7, `ai/torrents.md`). The numbers are the shared
        // state's, the same as the panel's block for this run
        // (`ai/progress_runs.md`).
        if (entry != null && entry.done != null && entry.total != null) ...[
          const SizedBox(height: _titleGap),
          ProgressRow(
            key: const ValueKey('photosetConvertProgress'),
            done: entry.done!,
            total: entry.total!,
            count: l10n.convertProgress(entry.done!, entry.total!),
          ),
        ],
      ],
    );
  }

  /// The line naming one set the scan read: the name it is shown under, and the
  ///
  /// photos the rule picked for it against the count the scan took for it. The
  /// key
  ///
  /// is the item's path rather than the name it is shown under, because two
  /// items
  ///
  /// whose display names collide are still two sets (`ai/photoset_pack.md` §4).
  Widget _line(
    AppLocalizations l10n,
    PhotosetState state,
    PhotosetGroup group,
    int index,
  ) {
    final theme = Theme.of(context);

    return Material(
      color: index.isOdd
          ? theme.colorScheme.surfaceContainerHigh
          : Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: _listInset,
          vertical: _listInset,
        ),
        child: Row(
          key: ValueKey(('setLine', group.item.path)),
          children: [
            Expanded(
              child: Text(
                photosetDisplayName(group.item.path),
                style: theme.textTheme.bodyMedium,
              ),
            ),
            Text(
              l10n.photosetPickedOfTotal(
                group.paths.length,
                group.item.fields.value('photoCount'),
              ),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final state = widget.state;
    final progress = context.watch<ProgressController>();
    final strings = photosetStrings(state.controller.release.releaseType, l10n);

    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        // The sets the lines name, in the order the scan wrote them, read again
        /// for each report the run makes, which is what a line appears as its
        /// set is read. A header is not drawn above an empty list, so what the
        /// section says when it has read nothing takes the header's place, and
        /// the title row is not drawn either: there is nothing to name
        /// (`ai/picking.md` §7).
        final groups = photosetGroups(state, state.controller.photosets());

        // The direction is what the entries are on disk, except for the run
        // this row started: while that run goes the folder the direction is
        // read from is the empty one the run made, so the row keeps what the
        // run was asked for. Nothing is read from the state after a run
        // (`ai/photoset_pack.md` §11).
        final kind = state.convertDirection ?? state.controller.convertKind();

        return Column(
          key: const ValueKey('photosetListSection'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (groups.isEmpty)
              Text(strings.emptyText!, style: theme.textTheme.bodyMedium)
            else ...[
              SectionTitle(title: strings.listTitle!),
              const SizedBox(height: _titleGap),
              _listHeader(strings),
              // Between the header and the list, and only for the direction the
              // pack has (`ai/photoset_pack.md` §11).
              if (kind != null) ...[
                const SizedBox(height: _titleGap),
                _convertRow(l10n, state, kind, progress),
              ],
              for (final (index, group) in groups.indexed)
                _line(l10n, state, group, index),
            ],
          ],
        );
      },
    );
  }
}
