import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../service/images/masonry.dart';
import '../../service/photosets/photoset_scanner.dart';
import '../image_tile.dart';
import '../progress/progress_controller.dart';
import '../progress/run_kind.dart';
import '../progress/run_result.dart';
import '../progress_row.dart';
import '../release/release.dart';
import '../release/release_store.dart';
import '../screenshots/images.dart';
import '../screenshots/images_store.dart';
import '../section_title.dart';
import '../tab/tab_manager.dart';
import 'image_folder_controller.dart';

/// The Image folder section, in place of the Screenshots and Photosets sections
/// for this type (`ai/image_folder_upload.md`): its title row with the Scan
/// button at the right, the images it found shown as a masonry, and what the
/// run could not take reported as a message. The images shown are the ones the
/// run has copied so far, so a tile appears when its file is written rather
/// than when the run ends, and while a run is going its title row is followed
/// by the progress row the Upload section uses for each hoster.
///
/// There is no Pick button, because for this type the scan and the copy are the
/// same action: what the rule copies is every image in the folder, so there is
/// nothing to choose after the scan, and no popup to choose it in: the picking
/// rule the Photoset section applies is not applied to this type, so there is
/// no count to ask for (`ai/picking.md` §1).
///
/// The widget owns the layout and the widget state — the records the run has
/// written and the generation counter; the controller owns the side effects and
/// reports what it copies through the callback this widget passes. Whether a
/// run is going and what it has reached are not the widget's state: they are
/// read from the state every run reports into, because this widget is the part
/// that is thrown away when another tab is selected, and a run that is still
/// going then has no widget that could hold its numbers
/// (`ai/progress_runs.md` §1, §4). It
/// resolves its dependencies from the provider scope and builds its own
/// per-widget controller, as the other sections do.
///
/// The section does not write fields itself: the values the scan counts are
/// handed to the editor's single write path through `onApplyValues`, so the tab
/// becomes dirty and Ctrl+S saves them.
class ImageFolderSection extends StatefulWidget {
  const ImageFolderSection({
    required this.release,
    required this.tabId,
    required this.onApplyValues,
    super.key,
  });

  final Release release;
  final String tabId;

  /// Writes the values the scan counted through the editor's single write path.
  final void Function(Map<String, String> values) onApplyValues;

  @override
  State<ImageFolderSection> createState() => _ImageFolderSectionState();
}

class _ImageFolderSectionState extends State<ImageFolderSection> {
  late final ImageFolderController _controller;

  /// What the run going now has written, as the controller reports it. Widget
  /// state: the row for a run is drawn from the shared state, but the files a
  /// run has copied are shown as they are written, so the records and the
  /// generation counter stay here. They are cleared when the run ends, because
  /// from then on the manifest is what the section reads, and the run's records
  /// are in it.
  final List<ImageRecord> _running = [];

  /// Changes on each run, so an image written under the same name is
  /// re-resolved against the emptied cache — see the note on the generation
  /// counter in `AGENTS.md` §5. Re-scanning writes the same names, which is the
  /// case the poster does not have.
  ///
  /// It changes on each file the run copies rather than once per run, because a
  /// file is shown as it is copied and the tile for it must re-resolve at that
  /// moment, not at the end of the run.
  int _generation = 0;

  // The narrowest a column may be: the grid takes as many columns of this width
  // as the space allows. Each tile is as wide as its column, or two columns
  // when the image is clearly landscape, and keeps the image's own ratio, so
  // nothing is cropped (`ai/picking.md` §7).
  static const _tileWidth = 160.0;

  // The name line under a tile, with the gap above it. The packing counts it
  // because a tile is the image and the name together, and it is a fixed height
  // rather than a share of the column width.
  static const _labelHeight = 20.0;

  // The space between two tiles, which is the padding inside each one.
  static const _gap = 8.0;

  @override
  void initState() {
    super.initState();

    _controller = ImageFolderController(
      release: widget.release,
      scanner: context.read<PhotosetScanner>(),
      store: context.read<ImagesStore>(),
      releaseStore: context.read<ReleaseStore>(),
      tabManager: context.read<TabManager>(),
      tabId: widget.release.directoryPath,
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _scan(AppLocalizations l10n) async {
    // The run is recorded in the state every run reports into, at the points
    // this widget asks for one and at its end, and the end is recorded whatever
    // the answer was: the widget that showed the row may be gone by then, so
    // the state is what says whether a run is going (`ai/progress_runs.md` §2).
    final progress = context.read<ProgressController>();
    progress.report(widget.release.directoryPath, RunKind.imageCopy);

    setState(() => _running.clear());

    final result = await _controller.scan(
      onProgress: (report) {
        progress.report(
          widget.release.directoryPath,
          RunKind.imageCopy,
          done: report.done,
          total: report.total,
        );

        if (!mounted) return;

        // A file the run has just copied is shown as it is written, so its
        // cache entry is dropped and its key changes at that moment: an
        // already-mounted image keeps the stream it resolved the first time
        // (`AGENTS.md` §5).
        if (report.record != null) {
          evictCachedImages([_controller.absolutePath(report.record!)]);

          setState(() {
            _running.add(report.record!);
            _generation += 1;
          });
        }
      },
    );

    // Recorded whatever the answer was, as the end always is. A run that could
    // not be done as a whole is a failed one, and so is one that could not read
    // an image or copy it. The files in the folder that are not images are not
    // items the run failed, because they were never part of it
    // (`ai/image_folder_upload.md` §5).
    final runFailed = switch (result) {
      ImageFolderFailure() => true,
      ImageFolderSuccess success =>
        success.unreadImages.isNotEmpty || success.notCopied.isNotEmpty,
    };

    progress.end(
      widget.release.directoryPath,
      RunKind.imageCopy,
      result: runFailed ? RunResult.failed : RunResult.completed,
    );

    if (!mounted) return;

    if (result is ImageFolderSuccess) {
      widget.onApplyValues(result.values);

      // What the run could not take is reported rather than guessed at: the
      // files in the folder that are not images, the images whose header could
      // not be read, and the images that could not be copied. The strings for
      // the last two are the ones the Photoset section already has, because
      // they say the same thing (`ai/image_folder_upload.md` §5).
      if (result.notImages.isNotEmpty) {
        _showMessage(l10n.imageFolderNotImages(result.notImages.join(', ')));
      }

      if (result.unreadImages.isNotEmpty) {
        _showMessage(l10n.photosetUnreadPhotos(result.unreadImages.join(', ')));
      }

      if (result.notCopied.isNotEmpty) {
        _showMessage(l10n.photosetNotCopied(result.notCopied.join(', ')));
      }
    } else if (result case ImageFolderFailure failure) {
      _showMessage(switch (failure.kind) {
        ImageFolderFailureKind.sourceEmpty => l10n.imageFolderSourceEmpty,
        ImageFolderFailureKind.sourceNotFound => l10n.photosetSourceNotFound,
        ImageFolderFailureKind.sourceNotReadable =>
          l10n.photosetSourceNotReadable,
      });
    }

    if (!mounted) return;

    // The run is over, so the section reads the images the way it always does —
    // the manifest — and the row for a run that is not going is not drawn.
    // Whatever the run copied is still shown, because a run that copied most of
    // the folder is not an error.
    setState(() => _running.clear());
  }

  /// What the section shows for an item: the records it has that are on disk,
  /// plus the records the run going now has copied. A run replaces the item's
  /// records, so the two are the same set at the end of it; while it runs the
  /// files already on disk stay shown and each new one is added as it is
  /// copied, so a re-scan does not blank the section while it works.
  List<ImageRecord> _imagesFor(ReleaseItem item) {
    if (_running.isEmpty) {
      return _controller.imagesFor(item);
    }

    final shown = {
      for (final record in _controller.imagesFor(item)) record.file: record,
      for (final record in _running) record.file: record,
    };

    return [for (final record in shown.values) record];
  }

  Widget _tile(String path, double imageHeight) => Padding(
    padding: const EdgeInsets.all(4),
    child: ImageTile(
      path: path,
      // The box is the size the packing worked out for this image, which is its
      // own ratio, so nothing is cropped.
      height: imageHeight,
      picture: imageFromFile(path, _generation, fit: BoxFit.cover),
    ),
  );

  /// The images of the folder as a masonry: columns of equal width, each image
  /// placed where its column is free, and an image clearly wider than it is
  /// tall spanning two columns (`ai/picking.md` §7). An image whose header
  /// could not be read takes a square tile.
  ///
  /// A tile that spans two columns cannot be a child of one column, so the grid
  /// is placed by position rather than by nesting, and the positions come from
  /// the pure function.
  Widget _grid(List<String> paths) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : _tileWidth * 3;

        // At least one column. Each column is at least the tile width, so the
        // number of columns is bounded by the space there is, and no cap is
        // needed. With one column nothing can span.
        final columnCount = width >= _tileWidth ? width ~/ _tileWidth : 1;
        final columnWidth = width / columnCount;

        final ratios = [
          for (final path in paths) _controller.aspectRatio(path),
        ];

        final tiles = masonryPositions(
          ratios: ratios,
          columnCount: columnCount,
          columnWidth: columnWidth,
          labelHeight: _labelHeight,
          gap: _gap,
        );

        var gridHeight = 0.0;

        for (final tile in tiles) {
          final bottom = tile.top + tile.height + _labelHeight + _gap;

          if (bottom > gridHeight) {
            gridHeight = bottom;
          }
        }

        return SizedBox(
          height: gridHeight,
          child: Stack(
            children: [
              for (final tile in tiles)
                Positioned(
                  left: tile.column * columnWidth,
                  top: tile.top,
                  width: tile.span * columnWidth,
                  height: tile.height + _labelHeight + _gap,
                  child: _tile(paths[tile.index], tile.height),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _button(String label, void Function() onPressed, bool running) {
    final theme = Theme.of(context);

    return FilledButton(
      key: const ValueKey('imageFolderScanButton'),
      onPressed: running ? null : onPressed,
      child: running
          ? SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: theme.colorScheme.onPrimary,
              ),
            )
          : Text(label),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final items = _controller.imageFolder();

    // The run is read from the state the controller reports into rather than
    // from this widget's own, so a run that is going while this tab is not the
    // selected one is still shown when the user comes back
    // (`ai/progress_runs.md` §1, §4).
    final progress = context.watch<ProgressController>();
    final report = progress.entryFor(
      widget.release.directoryPath,
      RunKind.imageCopy,
    );

    return Column(
      key: const ValueKey('imageFolderSection'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The button is in the title row because it is the action of the whole
        // section, not of a row inside it. The folder it reads is the source
        // row above the form; the section does not repeat it.
        SectionTitle(
          title: l10n.imageFolderSectionTitle,
          action: _button(
            l10n.scanPhotosets,
            () => _scan(l10n),
            progress.isRunning(widget.release.directoryPath, RunKind.imageCopy),
          ),
        ),
        const SizedBox(height: 12),
        // Only the copy row, because for this type the item is the folder the
        // user picked: a row counting items would always say 1 / 1
        // (`ai/picking.md` §7). The row is drawn only while the run is going.
        if (report != null && report.done != null && report.total != null)
          ProgressRow(
            key: const ValueKey('imageFolderCopyProgress'),
            done: report.done!,
            total: report.total!,
            count: l10n.imageFolderCopyProgress(report.done!, report.total!),
          ),
        if (items.isEmpty)
          Text(l10n.imageFolderNoImages, style: theme.textTheme.bodyMedium)
        else
          for (final item in items) _itemRow(l10n, item),
      ],
    );
  }

  Widget _itemRow(AppLocalizations l10n, ReleaseItem item) {
    final theme = Theme.of(context);
    final images = _imagesFor(item);

    return Column(
      key: ValueKey('image-folder-row-${item.path}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(item.path, style: theme.textTheme.bodyMedium),
              ),
              // The number is the count of what is shown, so it grows as the
              // run copies: the section shows what is on disk, not what the
              // folder held before the run.
              Text(
                l10n.imageFolderCount(images.length),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        _grid([for (final record in images) _controller.absolutePath(record)]),
      ],
    );
  }
}
