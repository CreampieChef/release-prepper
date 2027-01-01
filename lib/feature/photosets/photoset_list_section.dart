import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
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
/// for
///
/// the type that has a list: a single photoset is one set, and the words a list
///
/// would need are null for it, so nothing is drawn for what its words are null.
///
/// The page puts it between the Source folder section and the section showing
/// the pictures, in the order the rail lists it, and it draws at the width the
/// page gives, as the section showing the pictures does; the sections that use
/// the shared cap are Upload and Torrent (`ai/picking.md` §7, `ai/doc.md` §2).
///
/// It draws no button: the run that fills it is started from the Source folder
///
/// section, where the values it counted are the rows, and the state it reads is
///
/// the one the whole feature shares. A line appears as the scan reads its set,
///
/// through the report the controller makes (`ai/photoset_pack.md` §4), and the
///
/// parity of a line is the position in the order the items are stored rather
/// than
///
/// anything the drawing decides, so a re-scan of the same folder does not
/// change
///
/// a line's colour.
class PhotosetListSection extends StatefulWidget {
  const PhotosetListSection({required this.state, super.key});

  /// The state the whole feature reads. Built by the editor, which places this
  ///
  /// widget (`AGENTS.md` §5).
  final PhotosetState state;

  @override
  State<PhotosetListSection> createState() => _PhotosetListSectionState();
}

class _PhotosetListSectionState extends State<PhotosetListSection> {
  // The gap a title row has before its content, the number the sections use.
  static const _titleGap = 12.0;

  // The horizontal inset inside a row of the list. It is what makes a tinted
  //
  // line read as a band rather than as a line of text with a colour behind it,
  //
  // and it is this list's own: the two tables have no horizontal padding. The
  //
  // row naming the columns is drawn with the same inset, so its text sits above
  //
  // its column rather than to the left of it (`ai/picking.md` §7). The vertical
  //
  // value is the one the two tables use.
  static const _listInset = 4.0;

  /// The row naming the two columns the lines of the list draw, as the two
  ///
  /// tables name theirs (`ai/picking.md` §7). It is drawn only when the list
  /// has
  ///
  /// lines, and nothing is put between it and the first one: the line's own
  /// inset
  ///
  /// is the space, as a table's header row is followed by its rows.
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
                state.controller.displayName(group.item.path),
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
    final strings = photosetStrings(state.controller.release.releaseType, l10n);

    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        // The sets the lines name, in the order the scan wrote them, read again
        //
        // for each report the run makes, which is what a line appears as its
        // set
        //
        // is read. A header is not drawn above an empty list, so what the
        // section
        //
        // says when it has read nothing takes the header's place, and the title
        //
        // row is not drawn either: there is nothing to name (`ai/picking.md`
        // §7).
        final groups = photosetGroups(state, state.controller.photosets());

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
              for (final (index, group) in groups.indexed)
                _line(l10n, state, group, index),
            ],
          ],
        );
      },
    );
  }
}
