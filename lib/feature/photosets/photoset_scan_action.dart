import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../progress/progress_controller.dart';
import '../progress/run_kind.dart';
import '../progress_row.dart';
import 'photoset_group.dart';
import 'photosets_controller.dart';

/// The Scan action the editor puts at the end of the Source folder section for
///
/// the two photoset types (`ai/picking.md` §7, `ai/doc.md` §2): the button, and
///
/// the row a scan reports on while it is going. It is not a section of its own,
///
/// because the values a scan writes are that section's rows already, so the run
///
/// that counted them belongs with them, and the folder it reads is the path row
///
/// the form has for every type (`ai/doc.md` §2).
///
/// What the run read is drawn in other widgets — the list of sets and the
///
/// pictures — because the state a run reports into is the one the whole feature
///
/// shares, and the row is drawn only while the run is going, since before a run
///
/// there is nothing to show and after it the lines and the pictures are what
/// the
///
/// feature shows (`ai/torrents.md`, `ai/picking.md` §7). The row is drawn only
///
/// for the words the type has: the type whose item is one folder has one item,
/// so
///
/// a row counting items says nothing there and its words are null. The two
/// numbers are the shared runs state's, so this row and the panel's block for
/// the same run say the same thing (`ai/progress_runs.md`).
///
/// What a run could not read is reported here, by the widget that asked for the
///
/// run: a state object cannot name a message, so the words are mapped from the
///
/// result here rather than in the state (`AGENTS.md` rule 13).
class PhotosetScanAction extends StatefulWidget {
  const PhotosetScanAction({required this.state, super.key});

  /// The state the whole feature reads, and the controller the run goes
  /// through.
  ///
  /// Built by the editor, which places this widget (`AGENTS.md` §5).
  final PhotosetState state;

  @override
  State<PhotosetScanAction> createState() => _PhotosetScanActionState();
}

class _PhotosetScanActionState extends State<PhotosetScanAction> {
  /// The gap between two rows of a form, the number the editor's columns use.
  static const _rowGap = 16.0;

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _scan(AppLocalizations l10n) async {
    final result = await widget.state.scan();

    if (!mounted) return;

    // What the scan could not take is reported rather than guessed at: entries
    //
    // at the top level that are not photosets, photos whose header could not be
    //
    // read, and display names two items would share.
    if (result.skipped.isNotEmpty) {
      _showMessage(l10n.photosetSkippedEntries(result.skipped.join(', ')));
    }

    if (result.unreadPhotos.isNotEmpty) {
      _showMessage(l10n.photosetUnreadPhotos(result.unreadPhotos.join(', ')));
    }

    // A display name is derived from the path, so `set01.zip` and `set01` both
    //
    // show as `set01`. The two items keep their own paths, which are their IDs.
    if (result.nameCollisions.isNotEmpty) {
      _showMessage(
        l10n.photosetNameCollisions(
          [
            for (final collision in result.nameCollisions.entries)
              '${collision.key} (${collision.value.join(', ')})',
          ].join(', '),
        ),
      );
    }

    if (result case PhotosetFailure failure) {
      _showMessage(switch (failure.kind) {
        PhotosetFailureKind.sourceEmpty => photosetStrings(
          widget.state.controller.release.releaseType,
          l10n,
        ).pickHint,
        PhotosetFailureKind.sourceNotFound => l10n.photosetSourceNotFound,
        PhotosetFailureKind.sourceNotReadable => l10n.photosetSourceNotReadable,
      });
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
          RunKind.photosetScan,
        );

        return Column(
          key: const ValueKey('photosetScanAction'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            photosetRunButton(
              context,
              state,
              progress,
              'photosetScanButton',
              l10n.scanPhotosets,
              true,
              RunKind.photosetScan,
              () => _scan(l10n),
            ),
            // The row for the run going now, below the button that started it,
            //
            // and only for the words the type has: a row built with a null
            // value
            //
            // is a widget that throws (`ai/picking.md` §7).
            if (strings.scanProgress != null &&
                entry != null &&
                entry.done != null &&
                entry.total != null) ...[
              const SizedBox(height: _rowGap),
              ProgressRow(
                key: const ValueKey('photosetScanProgress'),
                done: entry.done!,
                total: entry.total!,
                count: strings.scanProgress!(entry.done!, entry.total!),
              ),
            ],
          ],
        );
      },
    );
  }
}
