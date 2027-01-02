import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../service/images/masonry.dart';
import '../../service/photosets/converter.dart';
import '../../service/photosets/display_name.dart';
import '../../service/photosets/photoset_picker.dart';
import '../../service/photosets/photoset_scanner.dart';
import '../image_tile.dart';
import '../progress/progress_controller.dart';
import '../progress/run_kind.dart';
import '../progress/run_result.dart';
import '../release/release.dart';
import '../release/release_type.dart';
import '../screenshots/images.dart';
import '../section_title.dart';
import 'photosets_controller.dart';

/// The parts the photoset section and the drawing helpers share
///
/// (`ai/picking.md` §7): the state the run and the pictures read, the strings
///
/// resolved per type, one set as it is laid out, and the tile showing one photo
///
/// the rule picked. They are in this file rather than in the widget's, so the
///
/// layout and the strings can be tested on their own — the tests for the grid,
///
/// the strings and the tile read these names (`test/photosets_test.dart`).

// The name line under a tile, with the gap above it. The packing counts it,
//
// because a tile is the image and the name together, and it is a fixed height
//
// rather than a share of the column width.
const photosetLabelHeight = 20.0;

// The space between two tiles, which is the padding inside each one.
const photosetTileGap = 8.0;

// The line naming the set a tile's photo is from, with the gap above it, at the
//
// style the tile draws it in. It is drawn only when the grid shows photos from
//
// more than one set, because a tile is a small area and its label line is the
//
// only place that can say which of them it is from, and a tile with one label
//
// has room for the file name only when there is nothing to tell apart
//
// (`ai/picking.md` §7).
const photosetSetLineHeight = 24.0;

// The width a portrait photo's column is, and the width a landscape's is
//
// (`ai/picking.md` §7): as many columns of the portrait width as fit in the
//
// space are drawn, and the space they cannot use is shared out rather than left
//
// as a strip at the right. A landscape takes as many of those columns as make
//
// it the landscape width, so the two numbers have to stay a whole multiple
//
// apart. These are the numbers to change when the grid is being tried at a
//
// different density; the columns have no gap of their own, because a spanned
//
// column must be exactly as many of them as these two say — the space between
//
// two tiles is the padding inside them.
const photosetColumnWidth = 200.0;
const photosetLandscapeWidth = 400.0;

// The widest a column of this grid may be stretched to: twice the portrait
//
// width. A zone capped at the columns its photos need cannot always use the
//
// whole space, and past this the space is left at the right rather than a
//
// column being made wider (`ai/picking.md` §7). The share is bounded because
//
// the grid is split by kind, and both photoset types split it, so both are
//
// bounded the same way.
const photosetColumnMaxWidth = 2 * photosetColumnWidth;

/// The state the three places the feature draws read: the controller they all
/// use, the generation the pictures are keyed with, the records the run in
/// progress has written, and the scan a pick needs. It is not a widget's
/// counter, because the drawing that uses it is the helpers in this file, the
/// controller comes from the app's dependency injection, and the runs are shown
/// in more than one section: the button that starts a scan is the Source folder
/// section's, the pictures the pick wrote are the Screenshots section's, and a
/// list is a third (`AGENTS.md` §5, `ai/picking.md` §7). What a run has reached
/// is not part of it: that is the shared runs state's, which the rows and the
/// panel read (`ai/progress_runs.md`).
///
/// It is a `ChangeNotifier` for that same reason: the pictures a run writes are
/// shown by one widget while the run is asked for by another, so one widget's
/// state cannot serve both. What a run has reached is not part of it, so it is
/// not told for a report: the shared state notifies for that
/// (`ai/progress_runs.md` §2). Rule 3 is not broken by this — the controller
/// still owns no `Listenable` and still reports through a plain callback, and
/// this object does no work of its own: every run it holds is the controller's.
/// What a run could not read is not here either, because a state object cannot
/// name it: the widget that asked for the run maps the result to the words it
/// shows.
class PhotosetState extends ChangeNotifier {
  PhotosetState({
    required this.controller,
    required this.progress,
    required this.onApplyValues,
    required this.onImagesChanged,
  });

  final PhotosetController controller;

  /// The state the runs are recorded on, which is what the panel draws. This
  /// state keeps only what the drawing needs: the generation the pictures are
  /// keyed with, the records a run has written, the scan a pick needs, and the
  /// direction a conversion was asked for. What a run has reached is not here,
  /// because that is the shared state's (`ai/progress_runs.md`), and the rows
  /// read it from there.
  final ProgressController progress;

  /// What the shared state keys this feature's runs by: the release the state's
  /// controller works on, which is the release the tab that shows this feature
  /// is for (`ai/recent_releases.md` §6).
  String get releasePath => controller.release.directoryPath;

  /// The editor's single write path, for the values the runs counted, and the
  /// notice that a run wrote images. The editor gives both when it builds this
  /// state, because the runs are no longer inside the widget that shows them.
  final void Function(Map<String, String> values) onApplyValues;
  final void Function() onImagesChanged;

  /// Changes on each run that wrote files, so a photo written under the same
  ///
  /// name is re-resolved against the emptied cache — `AGENTS.md` §5. Re-picking
  ///
  /// writes the same names, which is the case the poster does not have.
  int generation = 0;

  /// What the run in progress has written. A photo is shown as it is written,
  ///
  /// so the cache entry for its path is dropped and the generation moves at
  ///
  /// that moment rather than at the end of the run — the same rule the
  ///
  /// Screenshots section follows. It is cleared when the run ends, because from
  ///
  /// then on the manifest is what the two widgets read.
  final List<ImageRecord> running = [];

  /// The direction the conversion was asked for, kept while that run is going.
  /// It is not read from the disk while its own run runs, because the run
  /// renames the folder the direction is read from and leaves the new one empty
  /// until it has written, so the row that started the run would lose the
  /// control it drew. Nothing is kept after the run: the direction is read
  /// again then (`ai/photoset_pack.md` §11).
  PackKind? convertDirection;

  /// The last scan the feature was given. The pick needs the photo names, and
  ///
  /// those are what the scan read, so a feature that has not scanned cannot
  ///
  /// pick, and Pick is disabled until the scan has been.
  ScanSuccess? lastScan;

  /// Runs a scan and records what it reports on the shared state, so the list
  ///
  /// draws the sets as the scan reads them. The values the run counted go
  /// through the write path at the
  ///
  /// end of the run, because they are what the whole run did, and the result is
  ///
  /// handed back to the widget that asked for the run: that widget is the one
  ///
  /// that shows what the run could not read.
  Future<PhotosetResult> scan() async {
    progress.report(releasePath, RunKind.photosetScan);

    // Recorded on the shared state rather than kept here: the panel and the
    // list read the same numbers, and a run that outlives the widget that asked
    // for it is still shown when the tab comes back (`ai/progress_runs.md`).
    final result = await controller.scan(
      onProgress: (report) => progress.report(
        releasePath,
        RunKind.photosetScan,
        done: report.scanned,
        total: report.total,
      ),
    );

    // Recorded whatever the answer was, and before the `mounted` checks, as the
    // end always is. How a run ended is what its block shows after it, so it is
    // recorded from the answer here: a scan that could not read a photo is a
    // failed one, while the entries it excluded because they are not photosets
    // are not items it failed, because they were never part of the run
    // (`ai/photoset_pack.md` §4).
    progress.end(
      releasePath,
      RunKind.photosetScan,
      result: result is PhotosetFailure || result.unreadPhotos.isNotEmpty
          ? RunResult.failed
          : RunResult.completed,
    );

    onApplyValues(result.values);

    if (result is PhotosetSuccess) {
      lastScan = result.scan;
    }

    return result;
  }

  /// Runs a pick for the options the popup answered with, on the scan this
  /// state
  ///
  /// holds. A photo is shown as it is written, so the records the drawing reads
  ///
  /// are the manifest's plus the ones the run has written. The count the run
  /// wrote
  ///
  /// goes through the write path at the end of the run for the same reason the
  ///
  /// scan's counts do, and the notice that images changed is for the sections
  /// that
  ///
  /// read `images.json` (`ai/upload_images.md`, `ai/picking.md` §7).
  Future<PhotosetPickResult> pick(PickOptions options) async {
    progress.report(releasePath, RunKind.photosetPick);

    final result = await controller.pick(
      lastScan!,
      options,
      onProgress: (report) {
        progress.report(
          releasePath,
          RunKind.photosetPick,
          done: report.done,
          total: report.total,
        );

        if (report.record != null) {
          recordCopy(report.record!);
        }

        // The records and the generation are this state's, so the widgets that
        // draw them are told here; the numbers the row shows are the store's
        // and the store tells its own listeners.
        notifyListeners();
      },
    );

    // The run is over, so what the drawing reads is the manifest again.
    endRun();

    // A pick that could not read or write a photo is a failed one; the sets
    // with no photos contributed nothing to the run, so they are not items it
    // failed (`ai/picking.md` §2).
    progress.end(
      releasePath,
      RunKind.photosetPick,
      result: result.notCopied.isEmpty ? RunResult.completed : RunResult.failed,
    );
    notifyListeners();

    onApplyValues(result.values);

    if (result.written.isNotEmpty) {
      onImagesChanged();
    }

    return result;
  }

  /// Runs the conversion for the pack, on the items the controller holds, and
  /// records what it reports on the shared state so the row under the button
  /// and the panel show the count as the run goes (`ai/picking.md` §7,
  /// `ai/progress_runs.md` §4). The direction the run was asked for is kept for
  /// the length of the run, because the row cannot read it from the disk while
  /// the run is emptying the folder it reads (`ai/photoset_pack.md` §11). The
  /// result is handed back to the widget that asked for the run, because that
  /// widget is the one that shows what the run could not do (rule 13). The item
  /// paths and the records that point at them are the controller's writes, not
  /// this state's, and nothing goes through the write path: a run counts the
  /// same photos, so there are no values to hand over (`ai/photoset_pack.md`
  /// §11). The notice that images changed is not called either, because this
  /// run writes nothing the Upload section counts — the records it rewrites are
  /// the link from a shown photo to its item, and the photo and its count are
  /// the same afterwards. What the list draws is read again at the end of the
  /// run, through this notification.
  Future<ConversionResult> convert(PackKind direction) async {
    progress.report(releasePath, RunKind.photosetConvert);

    convertDirection = direction;

    final result = await controller.convert(
      onProgress: (report) {
        progress.report(
          releasePath,
          RunKind.photosetConvert,
          done: report.done,
          total: report.total,
        );

        notifyListeners();
      },
    );

    // A run that could not be done as a whole is a failed one, and so is one
    // that could not convert an item or write the records it reported for it.
    // The items it did are not failures (`ai/picking.md` §7).
    final runFailed = switch (result) {
      ConversionFailure() => true,
      ConversionSuccess success => success.items.any(
        (item) => item.error != null || item.notWritten.isNotEmpty,
      ),
    };

    progress.end(
      releasePath,
      RunKind.photosetConvert,
      result: runFailed ? RunResult.failed : RunResult.completed,
    );
    convertDirection = null;
    notifyListeners();

    return result;
  }

  void recordCopy(ImageRecord record) {
    // The thumbnail is rewritten under the same name too, so the rule covers it
    //
    // as well: both paths are emptied, and the picture is keyed with this
    //
    // generation so it resolves against the empty cache (`AGENTS.md` §5).
    final photo = controller.absolutePath(record);

    evictCachedImages([photo, controller.thumbnailPath(photo)]);

    running.add(record);
    generation += 1;
  }

  /// The run is over: what it wrote is in `images.json`, so the records the two
  ///
  /// widgets read are the manifest's again.
  void endRun() {
    running.clear();
  }
}

/// The button a run's widget draws. The two runs are in two different widgets
/// now — the scan's is the Source folder section's last row, the pick's is the
/// row below the title of the section showing the pictures — so the shape is
/// here rather than in one widget's own state. Both show a spinner for the run
/// that is going, and both are disabled while another run is going; Pick is
/// also disabled until a scan has been, because the rule needs the photo names
/// the scan read. Which run is going is the shared state's answer, so a section
/// drawn again while a run it had started is still going shows the same thing,
/// which is what the panel shows beside it (`ai/progress_runs.md`).
///
/// The button is the width a section action is drawn at
/// (`SectionTitle.actionMinWidth`, `ai/doc.md` §2), and it is drawn at the left
/// of its row rather than stretched to the width the section gives it, which is
/// what a row of a section does with a control it does not fill (`ai/doc.md`
/// §2). The width is the shared one, so a short label is the same shape as a
/// long one and the two buttons of this feature match each other.
Widget photosetRunButton(
  BuildContext context,
  PhotosetState state,
  ProgressController progress,
  String keyName,
  String label,
  bool enabled,
  RunKind kind,
  void Function() onPressed,
) {
  final theme = Theme.of(context);
  final releasePath = state.releasePath;

  return Align(
    alignment: Alignment.centerLeft,
    child: ConstrainedBox(
      constraints: BoxConstraints(minWidth: SectionTitle.actionMinWidth),
      child: FilledButton(
        key: ValueKey(keyName),
        onPressed: enabled && !progress.anyRunning(releasePath)
            ? onPressed
            : null,
        child: progress.isRunning(releasePath, kind)
            ? SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: theme.colorScheme.onPrimary,
                ),
              )
            : Text(label),
      ),
    ),
  );
}

/// The strings this feature shows for the release type it is showing
///
/// (`ai/single_photoset.md` §4). They assume several sets, so they read wrong
///
/// for one, and they are resolved per type as `fieldLabel` is. The words naming
///
/// the list of sets are here and null for the type with no list: a single
///
/// photoset is one set, so it has no list to name and the section draws nothing
///
/// for it (`ai/picking.md` §7). The title of the section showing the pictures
/// is
///
/// not resolved here: it is the shared word the app uses for that section, the
///
/// same for both types, and the widget and the rail row read it from
///
/// `screenshotsSectionTitle` directly. The Scan and Pick buttons, the count
/// line
///
/// and the report lines are not here either: they say the same thing for one
/// set
///
/// as for many.
class PhotosetStrings {
  const PhotosetStrings({
    required this.pickHint,
    required this.pickProgress,
    this.listTitle,
    this.nameHeader,
    this.countHeader,
    this.emptyText,
    this.scanProgress,
    this.strategyChoices,
  });

  /// The title the list of sets gives itself, the two words naming the columns
  ///
  /// its lines draw, and what it says when it has read nothing. All four are
  /// null
  ///
  /// for the type with no list, so nothing is drawn for it; the header naming
  /// the
  ///
  /// list is not drawn above an empty one, so the empty text takes its place
  ///
  /// rather than sitting under it (`ai/picking.md` §7).
  final String? listTitle;
  final String? nameHeader;
  final String? countHeader;
  final String? emptyText;

  /// What the section says when the user asks it to pick before the source has
  ///
  /// been picked.
  final String pickHint;

  /// The words for a run's progress, with the two numbers it reports. The pick
  ///
  /// counts photos, which is the same measure for one set as for many, so it is
  ///
  /// one set of words. The scan counts the sets the scan found, and that is
  ///
  /// only a count for the type that has a list: for the type whose item is one
  ///
  /// folder the scan has one item, so a row counting it says nothing and is
  ///
  /// null there, and the section draws nothing (`ai/picking.md` §7).
  final String Function(int done, int total) pickProgress;
  final String Function(int done, int total)? scanProgress;

  /// The choices the strategy row offers, each with the label it has, in the
  ///
  /// order the row lists them. Only a pack has a choice: the two strategies
  ///
  /// differ in what the count is divided across, and for the type with one set
  ///
  /// the whole pack is that set, so the two answers are the same and there is
  ///
  /// nothing to choose. It is null for that type and the popup draws nothing
  ///
  /// (`ai/picking.md` §7, `ai/single_photoset.md` §6); the answer then carries
  ///
  /// the strategy the popup opens with, which is what both answers give for one
  ///
  /// set.
  final Map<PickStrategy, String>? strategyChoices;
}

PhotosetStrings photosetStrings(
  ReleaseType releaseType,
  AppLocalizations l10n,
) => switch (releaseType) {
  ReleaseType.photosetPack => PhotosetStrings(
    pickHint: l10n.photosetPackSourceEmpty,
    pickProgress: l10n.photosetPickProgress,
    // Several sets, so there is a list to name: the title the list gives
    // itself,
    //
    // the two columns its lines draw, and what it says when it has read nothing
    //
    // yet.
    listTitle: l10n.photosetListSectionTitle,
    nameHeader: l10n.photosetListNameHeader,
    countHeader: l10n.photosetListCountHeader,
    emptyText: l10n.photosetPackNoPhotosets,
    scanProgress: l10n.photosetScanProgress,
    // Several sets, so the choice is a real one: the count can be divided
    //
    // across them or over the whole pack as one set, and the two give different
    //
    // picks. The order here is the order the row lists them.
    strategyChoices: {
      PickStrategy.perSet: l10n.pickStrategyPerSet,
      PickStrategy.wholePack: l10n.pickStrategyWholePack,
    },
  ),
  ReleaseType.singlePhotoset => PhotosetStrings(
    pickHint: l10n.singlePhotosetSourceEmpty,
    pickProgress: l10n.photosetPickProgress,
    // One set, so there is no list to name and the list section is not placed
    //
    // for this type: the words a list would need are null here, and nothing is
    //
    // drawn for them (`ai/picking.md` §7).
    listTitle: null,
    nameHeader: null,
    countHeader: null,
    emptyText: null,
    // One item, so a row counting the items says nothing and the strings that
    //
    // assume several sets are not used here (`ai/picking.md` §7).
    scanProgress: null,
    // One set, so the whole pack is that set and the two strategies give the
    //
    // same picks: there is nothing to choose, so nothing is drawn
    //
    // (`ai/picking.md` §7, `ai/single_photoset.md` §6). The answer carries the
    //
    // strategy the popup opens with, which is what both answers give for one
    //
    // set.
    strategyChoices: null,
  ),
  // Only here because a switch over the release types has to be exhaustive:
  //
  // these have the Screenshots section, the Video pack section and the Image
  //
  // folder section, so they never reach it.
  ReleaseType.singleVideo ||
  ReleaseType.videoPack ||
  ReleaseType.imageFolderUpload => PhotosetStrings(
    pickHint: l10n.photosetPackSourceEmpty,
    pickProgress: l10n.photosetPickProgress,
    listTitle: null,
    nameHeader: null,
    countHeader: null,
    emptyText: null,
    scanProgress: null,
    strategyChoices: null,
  ),
};

/// One photoset as the feature lays it out: the item, the photos the rule
///
/// picked for it in the order the source gives them, and the ratio each of
///
/// those has.
class PhotosetGroup {
  const PhotosetGroup({
    required this.item,
    required this.paths,
    required this.ratios,
  });

  final ReleaseItem item;
  final List<String> paths;
  final List<double?> ratios;
}

/// Reads the sets as the feature lays them out, in the order the scan wrote
///
/// them. The manifest is read once for the whole list rather than once per set,
///
/// because a run rebuilds the list for every set it has already read.
List<PhotosetGroup> photosetGroups(
  PhotosetState state,
  List<ReleaseItem> items,
) {
  final manifest = state.controller.store.loadSync(
    state.controller.release.directoryPath,
  );

  return [for (final item in items) photosetGroup(state, item, manifest)];
}

/// Reads one set as the feature lays it out: the photos the rule picked for it
///
/// in the order the source gives them, and the ratio each of those has. A photo
///
/// whose header cannot be read is the null that lays out as a square
///
/// (`ai/picking.md` §7). The records are the manifest's plus the ones the run
///
/// in progress has written. A run replaces the records it writes, so the two
///
/// are the same set at the end of it; while it runs what is already on disk
///
/// stays shown and each new photo is added as it is written, so a re-pick does
///
/// not blank the list while it works. They are keyed by the record path,
///
/// because that is the record ID and the same photo cannot be counted twice.
PhotosetGroup photosetGroup(
  PhotosetState state,
  ReleaseItem item,
  ImagesManifest manifest,
) {
  final paths = <String>{};

  for (final path in state.controller.pickedPhotos(manifest, item.path)) {
    paths.add(path);
  }

  for (final record in state.running) {
    if (record.item == item.path) {
      paths.add(state.controller.absolutePath(record));
    }
  }

  final ordered = [for (final path in paths) path];

  return PhotosetGroup(
    item: item,
    paths: ordered,
    ratios: [for (final path in ordered) state.controller.aspectRatio(path)],
  );
}

/// One picked photo as the app shows it, in the box the packing worked out for
///
/// it, which is its own ratio, so nothing is cropped. `setName` is the line
///
/// naming the set the photo is from, which only a grid mixing sets draws
///
/// (`ai/picking.md` §7). The picture is the run's thumbnail when that file is
///
/// on disk, and the photo itself when it is not (`ai/picking.md` §8). The tile
///
/// is still the photo's: its key and the name under it are the photo's, not the
///
/// thumbnail's, because the tile is the record and the thumbnail is only how
///
/// the record is drawn. A tile that takes the fallback path is a photo the run
///
/// skipped or could not write, and the same rule as the image boxes applies:
///
/// only a file that is there is shown.
Widget photosetTile(
  PhotosetState state,
  String path,
  double pictureHeight, {
  String? setName,
}) {
  final picture = state.controller.thumbnailOnDisk(path) ?? path;

  return Padding(
    padding: EdgeInsets.all(photosetTileGap / 2),
    child: ImageTile(
      path: path,
      height: pictureHeight,
      groupLabel: setName,
      picture: imageFromFile(picture, state.generation, fit: BoxFit.cover),
    ),
  );
}

/// One photo in the grid: the set it is from and which of that set's photos it
///
/// is. The grid is the photos of every set together, in the order the source
///
/// gives the sets and, within a set, the order it gives the photos, so a tile
///
/// is not part of one set's stack (`ai/picking.md` §7).
class _GridPhoto {
  const _GridPhoto({required this.group, required this.index});

  final PhotosetGroup group;
  final int index;

  String get path => group.paths[index];
}

/// One zone of the grid: the photos of one kind and the columns that zone has,
///
/// counted from the column the zone starts at, so the drawing places the zones
///
/// side by side (`ai/picking.md` §7).
class _PhotoZone {
  const _PhotoZone({
    required this.photos,
    required this.columns,
    required this.start,
  });

  /// The photos of this kind, in the order the source gives them.
  final List<_GridPhoto> photos;

  /// The columns this zone has, which its own photos are packed into.
  final int columns;

  /// The column the zone starts at, in the grid's base columns.
  final int start;
}

/// The picked photos as the grid draws them, at the two widths this file gives
/// (`ai/picking.md` §7): as many columns of `photosetColumnWidth` as fit in the
/// space, and the space the columns cannot use shared out rather than left as a
/// strip at the right. A photo clearly wider than it is tall takes the number
/// of columns that makes it `photosetLandscapeWidth` wide, which is what makes
/// a landscape read as a landscape; a photo whose header could not be read
/// takes a square tile.
///
/// The grid is split by kind (`ai/picking.md` §7): the counts decide the
/// columns each kind gets, a kind with no photos has none, and a zone is not
/// given more than its photos need. The zones are drawn side by side, portraits
/// first, each starting at the top of the area, and a kind is packed inside its
/// own zone, so a tile cannot cross into the other kind's columns. The grid is
/// the one zone that is the whole space when the space cannot hold a column of
/// both kinds, or when only one kind of photo is present.
///
/// The columns have no gap of their own, because a spanned column must be
/// exactly as many of them as the two widths say: the space between two tiles
/// is the padding inside them.
///
/// A tile that spans cannot be a child of one column, so the grid is placed by
/// position rather than by nesting, and the positions come from the pure
/// function. A tile labels itself with its file name, and with the set it is
/// from when the grid has more than one set, because with no grouping a tile
/// has to say which set its photo is from.
Widget photosetPhotoGrid(PhotosetState state, List<PhotosetGroup> groups) {
  return LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth.isFinite
          ? constraints.maxWidth
          : photosetColumnWidth;

      final span = photoSpanCount(
        portraitWidth: photosetColumnWidth,
        landscapeWidth: photosetLandscapeWidth,
      );

      final photos = [
        for (final group in groups)
          for (var index = 0; index < group.paths.length; index++)
            _GridPhoto(group: group, index: index),
      ];

      // The set line is only drawn where the grid mixes sets: a grid with one
      //
      // set has nothing to tell apart, so its tiles keep one label line.
      final showSet = groups.length > 1;
      final labelHeight =
          photosetLabelHeight + (showSet ? photosetSetLineHeight : 0);

      // The zones, in the order they are drawn: portraits first, then
      //
      // landscapes, which is what `ai/picking.md` §7 says. With one kind, or
      //
      // with a space that cannot hold a column of both, there is no split and
      //
      // the grid is the one zone that is the whole space.
      final zones = <_PhotoZone>[];
      final fit = photoColumnCount(width: width, min: photosetColumnWidth);

      final portrait = [
        for (final photo in photos)
          if (!isLandscape(photo.group.ratios[photo.index])) photo,
      ];
      final landscape = [
        for (final photo in photos)
          if (isLandscape(photo.group.ratios[photo.index])) photo,
      ];

      final split = photoZoneColumnCounts(
        portraitPhotos: portrait.length,
        landscapePhotos: landscape.length,
        columnCount: fit,
        landscapeSpan: span,
      );

      if (split != null) {
        zones.add(
          _PhotoZone(
            photos: portrait,
            columns: split.portraitColumns,
            start: 0,
          ),
        );
        zones.add(
          _PhotoZone(
            photos: landscape,
            columns: split.landscapeColumns,
            start: split.portraitColumns,
          ),
        );
      }

      if (zones.isEmpty) {
        zones.add(_PhotoZone(photos: photos, columns: fit, start: 0));
      }

      var used = 0;

      for (final zone in zones) {
        used += zone.columns;
      }

      final columnWidth = photoColumnWidth(
        width: width,
        columnCount: used,
        maxWidth: photosetColumnMaxWidth,
      );

      // Each kind is packed inside its own zone, so a tile is never placed in
      //
      // the other kind's columns, and the height the grid takes is the tallest
      //
      // of the zones, because they are drawn side by side.
      final grid = <Widget>[];
      var gridHeight = 0.0;

      for (final zone in zones) {
        final tiles = masonryPositions(
          ratios: [
            for (final photo in zone.photos) photo.group.ratios[photo.index],
          ],
          columnCount: zone.columns,
          columnWidth: columnWidth,
          labelHeight: labelHeight,
          gap: photosetTileGap,
          maxSpan: span,
        );

        for (final tile in tiles) {
          final photo = zone.photos[tile.index];
          final bottom = tile.top + tile.height + labelHeight + photosetTileGap;

          if (bottom > gridHeight) {
            gridHeight = bottom;
          }

          grid.add(
            Positioned(
              key: ValueKey(('photoTile', photo.path)),
              left: (zone.start + tile.column) * columnWidth,
              top: tile.top,
              width: tile.span * columnWidth,
              height: tile.height + labelHeight + photosetTileGap,
              child: photosetTile(
                state,
                photo.path,
                tile.height,
                setName: showSet
                    ? photosetDisplayName(photo.group.item.path)
                    : null,
              ),
            ),
          );
        }
      }

      return SizedBox(
        // Keyed so a test can read the box the grid reserves rather than the
        //
        // whole section, which is what the assignment is measured against.
        key: const ValueKey('photosetGrid'),
        height: gridHeight,
        child: Stack(children: grid),
      );
    },
  );
}
