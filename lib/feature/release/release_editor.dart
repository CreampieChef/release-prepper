import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../service/images/masonry.dart';
import '../../service/launcher/path_opener.dart';
import '../../service/launcher/url_opener.dart';
import '../../service/logging/tool_log.dart';
import '../../service/native_tools/ffmpeg.dart';
import '../../service/native_tools/ffprobe.dart';
import '../../service/native_tools/media_info.dart';
import '../../service/network/image_downloader.dart';
import '../../service/photosets/converter.dart';
import '../../service/photosets/photoset_scanner.dart';
import '../draft/draft_section.dart';
import '../image_folder/image_folder_section.dart';
import '../message/message_section.dart';
import '../message/screenshot_layout.dart';
import '../photosets/photoset_group.dart';
import '../photosets/photoset_list_section.dart';
import '../photosets/photoset_scan_action.dart';
import '../photosets/photoset_section.dart';
import '../photosets/photosets_controller.dart';
import '../progress/progress_panel.dart';
import '../progress/progress_controller.dart';
import '../screenshots/images_store.dart';
import '../screenshots/screenshots_section.dart';
import '../section_layout.dart';
import '../section_title.dart';
import '../stashdb/stash_section.dart';
import '../tab/tab_manager.dart';
import '../text_width.dart';
import '../torrent/torrent_section.dart';
import '../tracker_icon.dart';
import '../upload/upload_section.dart';
import '../video_pack/video_pack_section.dart';
import 'field_validation.dart';
import 'file_size.dart';
import 'release.dart';
import 'release_editor_controller.dart';
import 'release_fields.dart';
import 'release_store.dart';
import 'release_type.dart';
import 'tag_sort.dart';
import 'tracker.dart';

/// The key of the row that shows the path the user picked. It is not a field,
/// so it has no field name to key itself by.
const sourceRowKey = ValueKey('source');

class ReleaseEditor extends StatefulWidget {
  const ReleaseEditor({required this.release, required this.tabId, super.key});

  final Release release;

  /// The tab this editor belongs to; the dirty flag is reported to it.
  final String tabId;

  @override
  State<ReleaseEditor> createState() => _ReleaseEditorState();
}

class _ReleaseEditorState extends State<ReleaseEditor> {
  late final ReleaseEditorController _controller;

  /// The rail has its own controller so it does not inherit the content area's
  /// page controller. The targets are keyed here so a click can find the
  /// section it names without adding a controller to any of the sections.
  final ScrollController _navigationController = ScrollController();
  final Map<String, GlobalKey> _navigationTargets = {
    'releaseInfo': GlobalKey(debugLabel: 'releaseInfo'),
    'sourceFolder': GlobalKey(debugLabel: 'sourceFolder'),
    'video': GlobalKey(debugLabel: 'video'),
    'images': GlobalKey(debugLabel: 'images'),
    'screenshots': GlobalKey(debugLabel: 'screenshots'),
    'photosets': GlobalKey(debugLabel: 'photosets'),
    'photosetList': GlobalKey(debugLabel: 'photosetList'),
    'upload': GlobalKey(debugLabel: 'upload'),
    'message': GlobalKey(debugLabel: 'message'),
    'torrent': GlobalKey(debugLabel: 'torrent'),
    'draft': GlobalKey(debugLabel: 'draft'),
  };

  static const _navigationWidth = 200.0;

  /// The state the three places the photoset feature draws read: the section
  ///
  /// showing the pictures, the list of sets, and the scan action at the end of
  /// the
  ///
  /// Source folder section. Only the two photoset types have it: the other
  /// types
  ///
  /// have no photosets, so there is no controller for them to read. It is built
  ///
  /// here rather than inside one of them because its controller is what the
  /// app's
  ///
  /// dependency injection hands out, and the same state is what the tile
  /// drawing
  ///
  /// reads and what more than one widget shows, so it is not a widget's own
  ///
  /// counter (`AGENTS.md` §5, `ai/picking.md` §7).
  PhotosetState? _photosets;

  /// The field list of the type this release is. It is what says which names
  /// exist; the values are the same `FieldValues` model for every type. Every
  /// type the app can open has one, so there is no type to be without a field
  /// list for.
  late final FieldList _fieldList = fieldListFor(widget.release.releaseType);

  /// One text controller per field the form shows, seeded from the field model.
  /// Keyed by the field name, because a field list is data and has no type to
  /// key by.
  final Map<String, TextEditingController> _textControllers = {};

  /// The text controller for the source row. It is not a field: the path the
  /// user picked is part of the release record, not one of its fields
  /// (`ai/release_structure.md` §2).
  late final TextEditingController _sourceController;

  /// The movie file is being read. Widget state: it only decides what the row
  /// shows while the probe is in flight.
  bool _probing = false;

  /// The poster is being written. Widget state, for the same reason.
  bool _posterBusy = false;

  /// Increments on every poster write. It is part of the key of the poster
  /// box's image, so a poster written over one already shown is re-resolved.
  /// The poster file keeps the same name (`_rp_poster.jpg`), so evicting the
  /// cache entry is not enough on its own — see the note on the image cache in
  /// `ai/doc.md`.
  int _posterGeneration = 0;

  /// Whether the placeholder-only second poster slot is shown for single video.
  /// Real second-poster records and backup behavior are tracked in
  /// `lib/TODO.MD`.
  bool _secondPosterSlot = false;

  /// Additional placeholder slots for a video pack. Each entry is a slot ID, so
  /// removing one placeholder does not renumber or remove the others. These are
  /// placeholders only; real additional poster records remain future work.
  final List<int> _videoPackPosterPlaceholders = [];
  int _nextVideoPackPosterSlot = 1;

  /// The fields the last generation refused, as the rule sees them
  /// (`ai/description_template.md` §Validation). The Message section reports
  /// them: it is the widget that runs the check, and the rows are this
  /// widget's, so the problems reach it through a plain callback (rule 3).
  ///
  /// After a generation is refused the form shows the rule as it stands, so
  /// an error goes away when the field is filled; a change to a field is
  /// read through the same rule rather than remembered as what was reported
  /// once.
  ///
  /// Only a row the user can type into shows it: a row the app fills is not
  /// something the user can fix here, so it is said in the message the section
  /// shows instead.
  Map<String, FieldProblem> _refusedFields = {};

  /// The rule, read as the values are now. It is the same function the
  /// controller calls, so the row and the message cannot disagree.
  Map<String, FieldProblem> _fieldProblems() => {
    for (final problem in validateFields(_fieldList, _controller.fields))
      problem.field: problem,
  };

  void _fieldsRefused(List<FieldProblem> problems) {
    _refusedFields = {for (final problem in problems) problem.field: problem};

    setState(() {});
  }

  /// What the sections rebuild with, registered by them when they open. A
  /// change in one is something another one shows: an upload run changes the
  /// counts the Upload section shows and whether the Message section can
  /// generate, the source row changes what the Torrent section can run on, a
  /// field written through the write path is a value the Message section's
  /// message was built from, the two files the Message section writes are what
  /// the Upload draft section sends, and the file a Torrent run writes is what
  /// its publish action needs. The sections cannot see each other, so the
  /// editor — the widget that places them all — is where they meet. A plain
  /// callback, not a listener (rule 3).
  final List<void Function()> _imageRebuilds = [];
  final List<void Function()> _sourceRebuilds = [];
  final List<void Function()> _fieldRebuilds = [];
  final List<void Function()> _messageRebuilds = [];
  final List<void Function()> _fileRebuilds = [];

  /// The pick is its own notice, not part of the source row's rebuild: the size
  /// check is asked for when a source is chosen, and a path typed one keystroke
  /// at a time is not something to walk once per character, so the row's write
  /// path keeps the rebuild it already had (`ai/torrents.md` §The size check).
  final List<void Function()> _sourcePicks = [];

  void _registerImageRebuild(void Function() rebuild) =>
      _imageRebuilds.add(rebuild);

  void _registerSourceRebuild(void Function() rebuild) =>
      _sourceRebuilds.add(rebuild);

  void _registerSourcePick(void Function() onPicked) =>
      _sourcePicks.add(onPicked);

  void _registerFieldRebuild(void Function() rebuild) =>
      _fieldRebuilds.add(rebuild);

  void _registerMessageRebuild(void Function() rebuild) =>
      _messageRebuilds.add(rebuild);

  void _registerFileRebuild(void Function() rebuild) =>
      _fileRebuilds.add(rebuild);

  void _imagesChanged() {
    for (final rebuild in _imageRebuilds) {
      rebuild();
    }
  }

  void _sourceChanged() {
    for (final rebuild in _sourceRebuilds) {
      rebuild();
    }
  }

  /// The source was chosen through the picker, which is the point the size
  /// check is asked for (`ai/torrents.md` §The size check).
  void _sourcePicked() {
    for (final onPicked in _sourcePicks) {
      onPicked();
    }
  }

  /// A field, or the block shape, was written through the single write path.
  /// Only the Message section shows something that depends on the values, and
  /// it is not the widget that builds the rows, so the notice goes to it alone
  /// (rule 3).
  void _fieldsChanged() {
    for (final rebuild in _fieldRebuilds) {
      rebuild();
    }
  }

  /// The Message section wrote or cleared the two text files. Only the Upload
  /// draft section shows something that depends on them, and it is not the
  /// widget that writes them, so the notice goes to it alone (rule 3).
  void _messageChanged() {
    for (final rebuild in _messageRebuilds) {
      rebuild();
    }
  }

  /// A Torrent run wrote the file. Only the Upload draft section shows
  /// something that depends on the file being there — its publish action is
  /// gated on it — and it is not the widget that writes the file, so the notice
  /// goes to it alone (rule 3). The gate is read while the widget builds, so
  /// without this a file a run made would not be seen until the section built
  /// again.
  void _fileWritten() {
    for (final rebuild in _fileRebuilds) {
      rebuild();
    }
  }

  /// Which fields are in which column is the widget's layout, not the field
  /// model. The switch is exhaustive over the release types, so a type added to
  /// `ReleaseType` has to be given a layout here; the compiler says so, which
  /// is what a runtime fallback used to do silently.
  ///
  /// Every stacked type has the fields the user writes split between its two
  /// Release Info columns, with description and additionalInfo in the second
  /// (`ai/doc.md` §2). What the scan or the probe counted is not a column: for
  /// the types whose source is a folder it is the Source folder section's
  /// block, and for single video it is the Video section's rows. The image
  /// folder has no field the user writes, so its second column is what the scan
  /// counted, and it is the only type whose form still has a column of values.
  List<List<FieldSpec>> _columns() {
    List<FieldSpec> rows(List<String> names) => [
      for (final name in names) _fieldList.field(name),
    ];

    return switch (_fieldList.releaseType) {
      ReleaseType.singleVideo => [
        rows(_singleVideoLeft),
        rows(_singleVideoRight),
      ],
      ReleaseType.photosetPack => [
        rows(_photosetPackLeft),
        rows(_photosetPackRight),
      ],
      ReleaseType.videoPack => [rows(_videoPackLeft), rows(_videoPackRight)],
      ReleaseType.singlePhotoset => [
        rows(_singlePhotosetLeft),
        rows(_singlePhotosetRight),
      ],
      // Its first column is the poster box and nothing else; the values the
      // scan counted are its second (`ai/image_folder_upload.md` §4).
      ReleaseType.imageFolderUpload => [const [], rows(_imageFolderRight)],
    };
  }

  /// The title each column of the form has: what its rows are. A switch, like
  /// `fieldLabel`, so a type added to `ReleaseType` has to say what its columns
  /// are called. A stacked type's second column holds only the two optional
  /// fields, so it has no title, and the sections below the form title
  /// themselves. The image folder has no column of fields, so its first column
  /// — the poster box and nothing else — has no title.
  List<String?> _columnTitles(AppLocalizations l10n) =>
      switch (_fieldList.releaseType) {
        ReleaseType.singleVideo ||
        ReleaseType.photosetPack ||
        ReleaseType.videoPack ||
        ReleaseType.singlePhotoset => [l10n.columnTitleReleaseInfo, null],
        ReleaseType.imageFolderUpload => [null, l10n.columnTitleImages],
      };

  static const _singleVideoLeft = [
    'videoTitle',
    'cast',
    'subsiteAndSite',
    'siteNumber',
    'productionDate',
    'genreTags',
  ];

  static const _singleVideoRight = [
    'videoQuality',
    'description',
    'additionalInfo',
  ];

  static const _singleVideoVideo = [
    'fileSize',
    'duration',
    'videoType',
    'videoFormat',
    'videoStream',
    'audioStream',
  ];

  // The name the post is titled with is the first row of the column, because it
  // is the first name the field list lists (`ai/photoset_pack.md` §3). The two
  // optional fields are the second column's rows, as they are for every stacked
  // type, and the counts the scan took are the Source folder section's block
  // (`ai/doc.md` §2, `ai/picking.md` §7).
  static const _photosetPackLeft = [
    'titleOrActress',
    'siteOrJournal',
    'period',
    'genreTags',
  ];

  static const _photosetPackRight = ['description', 'additionalInfo'];

  static const _photosetPackAggregates = [
    'photosetCount',
    'totalPhotoCount',
    // What the pick wrote, next to the count the scan took, because the two are
    // read together (`ai/picking.md` §7).
    'pickedPhotoCount',
    'totalSize',
    'minResolution',
    'maxResolution',
  ];

  // The user-provided fields are split between the two Release Info columns;
  // description and additionalInfo are the only rows in the second. The
  // aggregates move to the Source folder section below its path row
  // (`ai/video_pack.md` §3).
  static const _videoPackLeft = [
    'subsiteAndSite',
    'cast',
    'period',
    'genreTags',
  ];

  static const _videoPackRight = ['description', 'additionalInfo'];

  static const _videoPackAggregates = [
    'totalSize',
    'videoCount',
    'videoResolutions',
    'videoFormats',
  ];

  // The same shape as the pack's: the fields the user writes on the left, the
  // two optional ones on the right, and the values the scan counted in the
  // Source folder section (`ai/single_photoset.md` §3). The names are the ones
  // the other types already have, so the left column reads like them.
  static const _singlePhotosetLeft = [
    'cast',
    'videoTitle',
    'siteOrJournal',
    'productionDate',
    'genreTags',
  ];

  static const _singlePhotosetRight = ['description', 'additionalInfo'];

  static const _singlePhotosetAggregates = [
    'totalPhotoCount',
    // The same row the pack has, because for this type the item is the folder
    // the pick wrote into, so the two counts are the same pair (`ai/picking.md`
    // §7, `ai/single_photoset.md` §3).
    'pickedPhotoCount',
    'totalSize',
    'minResolution',
    'maxResolution',
    'imageFormats',
  ];

  // The names are the ones the photoset types already have, so this is the same
  // column of values; only the words differ, and those are `fieldLabel`'s
  // (`ai/image_folder_upload.md` §4). There is no column of fields: this type
  // has no field the user writes, and its path row is a row of this column.
  static const _imageFolderRight = [
    'totalPhotoCount',
    'minResolution',
    'maxResolution',
    'imageFormats',
  ];

  /// The values the Source folder section shows below its path row: what the
  /// scan or the probe counted for the folder the user picked. A switch, like
  /// the other per-type rules. Single video has no Source folder section,
  /// because its source is one file and its values are the rows of its Video
  /// section, and the image folder keeps its path row and its counts as rows of
  /// the form, because its scan is the section that shows its pictures
  /// (`ai/image_folder_upload.md` §4).
  List<String>? _sourceFolderFields(ReleaseType type) => switch (type) {
    ReleaseType.singleVideo => null,
    ReleaseType.photosetPack => _photosetPackAggregates,
    ReleaseType.videoPack => _videoPackAggregates,
    ReleaseType.singlePhotoset => _singlePhotosetAggregates,
    ReleaseType.imageFolderUpload => null,
  };

  @override
  void initState() {
    super.initState();
    _controller = ReleaseEditorController(
      release: widget.release,
      store: context.read<ReleaseStore>(),
      tabManager: context.read<TabManager>(),
      ffprobe: context.read<Ffprobe>(),
      ffmpeg: context.read<Ffmpeg>(),
      downloader: context.read<ImageDownloader>(),
      images: context.read<ImagesStore>(),
      urlOpener: context.read<UrlOpener>(),
      pathOpener: context.read<PathOpener>(),
      tabId: widget.tabId,
    );

    // A text controller only for the fields the form shows. `sceneUrl` is a
    // field, but its row is the StashDB section's, and that widget owns its own
    // input, so it has no row here.
    final fieldList = _fieldList;

    for (final field in fieldList.formRows) {
      _textControllers[field.name] = TextEditingController(
        text: _controller.fields.value(field.name),
      );
    }

    _sourceController = TextEditingController(text: _controller.release.source);

    // The state the two photoset widgets share. Only the photoset types have
    // one: the other types show their pictures with the Screenshots, Video pack
    // and Image folder sections, and each of those builds its own controller.
    final hasPhotosets = switch (widget.release.releaseType) {
      ReleaseType.photosetPack || ReleaseType.singlePhotoset => true,
      ReleaseType.singleVideo ||
      ReleaseType.videoPack ||
      ReleaseType.imageFolderUpload => false,
    };

    if (hasPhotosets) {
      _photosets = PhotosetState(
        controller: PhotosetController(
          release: widget.release,
          scanner: context.read<PhotosetScanner>(),
          converter: context.read<PhotosetConverter>(),
          ffmpeg: context.read<Ffmpeg>(),
          store: context.read<ImagesStore>(),
          releaseStore: context.read<ReleaseStore>(),
          tabManager: context.read<TabManager>(),
          tabId: widget.tabId,
          log: context.read<ToolLog>(),
        ),
        // The runs are not inside a widget any more, so the write path and the
        //
        // notice are given to the state the three places the feature draws
        // read. The runs themselves are recorded on the shared state, which is
        // what the panel draws.
        progress: context.read<ProgressController>(),
        onApplyValues: _applyFieldValues,
        onImagesChanged: _imagesChanged,
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // A byte-count field is the kind of field whose text is not the value the
    // model holds: it shows the bytes in a human-friendly form as well.
    // Localizations cannot be read in initState, so that text is put in here —
    // on the first build and whenever the app's language changes. A type with
    // no such field has nothing to derive, so it is not reached here.
    final l10n = AppLocalizations.of(context)!;

    for (final field in _fieldList.formRows) {
      if (!field.isByteCount) {
        continue;
      }

      final textController = _textControllers[field.name];

      if (textController == null) {
        continue;
      }

      final display = _displayValue(
        field,
        _controller.fields.value(field.name),
        l10n,
      );

      if (textController.text != display) {
        textController.text = display;
      }
    }
  }

  @override
  void dispose() {
    for (final textController in _textControllers.values) {
      textController.dispose();
    }

    _sourceController.dispose();
    _navigationController.dispose();

    // The state is built here, so it is disposed here (`AGENTS.md` §5). It is a
    //
    // `Listenable` now, because the three places the photoset feature draws
    // watch
    //
    // what a run reports.
    _photosets?.dispose();

    super.dispose();
  }

  /// Scrolls the content area's page to the section the rail names. The move
  /// uses the same short, gentle animation as the page's keyboard navigation.
  void _scrollToSection(String name) {
    final targetContext = _navigationTargets[name]!.currentContext;

    if (targetContext == null) {
      return;
    }

    unawaited(
      Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        alignment: 0,
      ),
    );
  }

  /// Whether the type's page is the stacked layout: the Release Info fields as
  /// two columns, then its sections below them in the order the rail lists
  /// them. A switch, like the other per-type rules, so a type added to
  /// `ReleaseType` has to say. Only the image folder is not: its form has no
  /// fields the user writes, and its pictures are a masonry that cannot be read
  /// at one column width, so it keeps the whole width below the form
  /// (`ai/image_folder_upload.md` §5).
  bool _isStacked(ReleaseType type) => switch (type) {
    ReleaseType.singleVideo => true,
    ReleaseType.photosetPack => true,
    ReleaseType.videoPack => true,
    ReleaseType.singlePhotoset => true,
    ReleaseType.imageFolderUpload => false,
  };

  /// The key the rail is drawn with, per type. The photoset types are the same
  /// feature, so they share one key (`ai/single_photoset.md` §7).
  String _navigationKey(ReleaseType type) => switch (type) {
    ReleaseType.singleVideo => 'singleVideoNavigation',
    ReleaseType.photosetPack ||
    ReleaseType.singlePhotoset => 'photosetNavigation',
    ReleaseType.videoPack => 'videoPackNavigation',
    ReleaseType.imageFolderUpload => 'imageFolderNavigation',
  };

  Widget _navigationRow(String label, String target, String prefix) {
    return InkWell(
      key: ValueKey('$prefix-$target'),
      onTap: () => _scrollToSection(target),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
      ),
    );
  }

  /// The rail for a stacked type: the titles of the sections the page stacks,
  /// in the order the page stacks them, reusing the titles those sections
  /// already draw (`ai/doc.md` §2). A switch, like the other per-type rules, so
  /// a type added to `ReleaseType` has to say what its rail lists. Single video
  /// lists its Video section and its Screenshots section; the three types whose
  /// source is a folder list the Source folder section, then the section that
  /// shows what their scan read. The two photoset types list the same rows,
  /// because the same feature draws both, and the section showing their
  /// pictures is named with the word the app uses for every release's pictures.
  /// The pack has one row more, because a pack is the type with a list of sets:
  /// a single photoset is one set, so there is nothing to list
  /// (`ai/single_photoset.md` §4, `ai/picking.md` §7).
  Widget _navigationList(AppLocalizations l10n) {
    final type = _controller.release.releaseType;
    final prefix = _navigationKey(type);

    final entries = switch (type) {
      ReleaseType.singleVideo => [
        (l10n.columnTitleReleaseInfo, 'releaseInfo'),
        (l10n.columnTitleVideo, 'video'),
        (l10n.screenshotsSectionTitle, 'screenshots'),
        (l10n.uploadSectionTitle, 'upload'),
        (l10n.messageSectionTitle, 'message'),
        (l10n.torrentSectionTitle, 'torrent'),
      ],
      ReleaseType.videoPack => [
        (l10n.columnTitleReleaseInfo, 'releaseInfo'),
        (l10n.columnTitleSourceFolder, 'sourceFolder'),
        (l10n.videoPackSectionTitle, 'video'),
        (l10n.uploadSectionTitle, 'upload'),
        (l10n.messageSectionTitle, 'message'),
        (l10n.torrentSectionTitle, 'torrent'),
      ],
      ReleaseType.photosetPack => [
        (l10n.columnTitleReleaseInfo, 'releaseInfo'),
        (l10n.columnTitleSourceFolder, 'sourceFolder'),
        (l10n.photosetListSectionTitle, 'photosetList'),
        (l10n.screenshotsSectionTitle, 'photosets'),
        (l10n.uploadSectionTitle, 'upload'),
        (l10n.messageSectionTitle, 'message'),
        (l10n.torrentSectionTitle, 'torrent'),
      ],
      ReleaseType.singlePhotoset => [
        (l10n.columnTitleReleaseInfo, 'releaseInfo'),
        (l10n.columnTitleSourceFolder, 'sourceFolder'),
        (l10n.screenshotsSectionTitle, 'photosets'),
        (l10n.uploadSectionTitle, 'upload'),
        (l10n.messageSectionTitle, 'message'),
        (l10n.torrentSectionTitle, 'torrent'),
      ],
      // The image folder: its section is a masonry at the whole width below the
      // form, so the rail names the rows the page has: the section, the Message
      // section, and the draft where the type has one
      // (`ai/image_folder_upload.md` §5). The rail is what the page is read by,
      // and the panel at its bottom shows the run this type can be asked for.
      ReleaseType.imageFolderUpload => [
        (l10n.columnTitleImages, 'images'),
        (l10n.messageSectionTitle, 'message'),
      ],
    };

    return Column(
      key: ValueKey('${prefix}List'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, target) in entries)
          _navigationRow(label, target, prefix),
        if (_hasDraftSection(_controller.release))
          _navigationRow(l10n.draftSectionTitle, 'draft', prefix),
      ],
    );
  }

  /// The single write path for the source row, the same rule as for a field:
  /// the model first, then the row showing it, and a value the row already
  /// shows is not written back for the same reason typing must not stop after
  /// one character.
  bool _writeSource(String value) {
    if (!_controller.setSource(value)) {
      return false;
    }

    if (_sourceController.text != value) {
      _sourceController.text = value;
    }

    // The row is the only place the source is written to, and the sections that
    // show what it is cannot see it, so the notice goes out from here.
    _sourceChanged();

    return true;
  }

  /// The single write path: the model first, then the field showing it. Returns
  /// whether the value changed.
  ///
  /// A value that came from the field itself is already shown there, so it is
  /// not written back: writing it would move the caret to the end and clear the
  /// IME composition, which stops typing after one character. Only writes that
  /// come from outside the field — the probe, the date picker, the file picker
  /// — update it.
  bool _writeField(FieldSpec field, String value) {
    if (!_controller.setField(field.name, value)) {
      return false;
    }

    // The notice goes out for every field the message is built from, including
    // one whose row is another widget's, because the Message section reads the
    // values and not the rows. A field no template reads — the two draft names
    // — is not something a render would change, so the notice does not go out
    // for it (`ai/uploading_draft.md` §4).
    if (field.readByTemplate) {
      _fieldsChanged();
    }

    final textController = _textControllers[field.name];

    // A field whose widget is not in this form — the scene link is the StashDB
    // section's input — has no row to update.
    if (textController == null) {
      return true;
    }

    final display = _displayValue(field, value, AppLocalizations.of(context)!);

    if (textController.text != display) {
      textController.text = display;
    }

    return true;
  }

  /// The single write path for the block shape, the same rule as for a field:
  /// the model first, then the row showing it. The row is the Message
  /// section's, so the notice is what updates it, and the same notice is what
  /// clears the box, because the shape is what the block inside the message is
  /// built with.
  bool _writeScreenshotLayout(ScreenshotLayout layout) {
    if (!_controller.setScreenshotLayout(layout)) {
      return false;
    }

    _fieldsChanged();

    return true;
  }

  /// The single write path for the signature flag, the same rule as for a field
  /// and for the block shape: the model first, then the row showing it. The row
  /// is the Message section's, so the notice is what updates it, and the same
  /// notice is what clears the box, because the flag is what a render would
  /// produce the signature with.
  bool _writeIncludeAppSignature(bool include) {
    if (!_controller.setIncludeAppSignature(include)) {
      return false;
    }

    _fieldsChanged();

    return true;
  }

  /// The single write path for the torrent's Private flag, the same rule as for
  /// a field and for the two above: the model first, then the row showing it.
  /// The row is the Torrent section's, so the write is this widget's. Nothing
  /// is noticed here: the flag is not something a render reads, so the section
  /// that wrote it is the only row it changes.
  ///
  /// This is the path for the case where there is no file, so the write is a
  /// change and the tab becomes dirty.
  bool _writeTorrentPrivate(bool private) =>
      _controller.setTorrentPrivate(private);

  /// The same flag for the case where a run changed the file it describes: the
  /// record has to agree with the file at once, so this is a save rather than a
  /// change and the tab does not become dirty.
  Future<void> _saveTorrentPrivate(bool private) async =>
      await _controller.saveTorrentPrivate(private);

  /// The text a field shows. For every field but a byte count that is the value
  /// itself; a size field shows the byte count in a human-friendly form as
  /// well, so its text is derived from the value rather than being the value.
  /// Which fields are sizes is the field list's, not a list of names this
  /// widget knows.
  String _displayValue(FieldSpec field, String value, AppLocalizations l10n) =>
      field.isByteCount ? formatFileSize(value, l10n) : value;

  /// The fields ffprobe fills (items 8, 9, 11, 12, 13, 16) through that same
  /// write path, so the tab becomes dirty and Ctrl+S saves them.
  void _applyMediaInfo(MediaInfo info) {
    void write(String name, String value) =>
        _writeField(_fieldList.field(name), value);

    write('fileSize', info.fileSize);
    write('duration', info.duration);
    write('videoType', info.videoType);
    write('videoFormat', info.videoFormat);
    write('videoStream', info.videoStream);
    write('audioStream', info.audioStream);
  }

  /// The values a section has to write — the Stash section's chosen values, the
  /// values the scan counted — through the single write path, so the tab
  /// becomes dirty and Ctrl+S saves them. The sections have no write path of
  /// their own.
  void _applyFieldValues(Map<String, String> values) {
    for (final entry in values.entries) {
      _writeField(_fieldList.field(entry.key), entry.value);
    }
  }

  /// One text box in the form. Every row is this widget; what differs is the
  /// label, the controller, and where a change is written to. A field writes to
  /// the field model; the source row writes to the release record, because the
  /// path the user picked is not a field (`ai/release_structure.md` §2).
  Widget _textField({
    required Key key,
    required String label,
    required TextEditingController controller,
    required void Function(String) onChanged,
    String? hint,
    String? errorText,
    bool multiline = false,
    bool grows = false,
    bool readOnly = false,
    void Function(String)? onSubmitted,
  }) {
    final theme = Theme.of(context);

    return TextFormField(
      key: key,
      controller: controller,
      readOnly: readOnly,
      minLines: multiline ? 4 : 1,
      // A one-line field that grows below when the text does not fit.
      maxLines: multiline || grows ? null : 1,
      decoration: readOnly
          // A field the app fills is not editable, so it does not look like an
          // input either: no border, a muted background, the value as plain
          // text. It is still a text box, so the value can be selected and
          // copied.
          ? InputDecoration(
              labelText: label,
              hintText: hint,
              filled: true,
              fillColor: theme.colorScheme.surfaceContainerHigh,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            )
          : InputDecoration(
              labelText: label,
              hintText: hint,
              // The words for the problem this row has, when the last
              // The words for the problem this row has, when the last
              // generation refused the field. `InputDecoration` draws them
              // under the field and turns the border red, which is the
              // highlight. A row the app fills is never given one, because
              // the user cannot fix it here.
              errorText: errorText,
              border: const OutlineInputBorder(),
            ),
      onChanged: onChanged,
      onFieldSubmitted: onSubmitted,
    );
  }

  Widget _field(
    FieldSpec field,
    AppLocalizations l10n, {
    String? hint,
    bool multiline = false,
    bool grows = false,
    void Function(String)? onSubmitted,
  }) {
    final problem = _refusedFields[field.name];

    // Only a row the user can type into shows the error. A row the app fills is
    // not something the user can fix here, so it is said in the message the
    // section shows instead.
    final errorText = problem == null || field.filledByApp
        ? null
        : fieldProblemText(problem, l10n, _fieldList.releaseType);

    return _textField(
      key: ValueKey(field.name),
      label: fieldLabel(field.name, l10n, _fieldList.releaseType),
      controller: _textControllers[field.name]!,
      onChanged: (value) {
        if (!_writeField(field, value)) {
          return;
        }

        // Nothing was refused, so no row shows an error and a keystroke cannot
        // change what is drawn.
        if (_refusedFields.isEmpty) {
          return;
        }

        // The row shows the rule as it stands, so a field that becomes
        // correct has to be redrawn, and one that becomes wrong as well.
        // Only when the answer for this field changes: a keystroke in a
        // field that was already fine needs no rebuild.
        final problems = _fieldProblems();

        if (problems.containsKey(field.name) !=
            _refusedFields.containsKey(field.name)) {
          _refusedFields = problems;
          setState(() {});
        }
      },
      // A field the app fills is not editable: the probe for a video, the scan
      // for a pack.
      readOnly: field.filledByApp,
      hint: hint,
      errorText: errorText,
      multiline: multiline,
      grows: grows,
      onSubmitted: onSubmitted,
    );
  }

  /// The label of the source row. The row is not a field, so it is not in
  /// `fieldLabel`; and the label cannot come from `sourceKind` alone, because
  /// "folder with the photosets" and "folder with the videos" are different
  /// things to pick. It is the label the release type has.
  String _sourceLabel(AppLocalizations l10n) =>
      switch (_fieldList.releaseType) {
        ReleaseType.singleVideo => l10n.movieFilePathLabel,
        ReleaseType.photosetPack => l10n.photosetPackFolderLabel,
        ReleaseType.videoPack => l10n.videoFolderLabel,
        ReleaseType.singlePhotoset => l10n.singlePhotosetFolderLabel,
        ReleaseType.imageFolderUpload => l10n.imageFolderFolderLabel,
      };

  /// The row for the path the user picked. For a video the picked file is the
  /// release, so this row is what creates the item it is. For a pack the picked
  /// folder contains the items, and the items are what the scan writes.
  Widget _sourceRow(AppLocalizations l10n) {
    final isDirectory = _fieldList.sourceKind == SourceKind.directory;

    return _rowWithButton(
      _textField(
        key: sourceRowKey,
        label: _sourceLabel(l10n),
        controller: _sourceController,
        onChanged: (value) => _writeSource(value),
        onSubmitted: isDirectory ? null : (_) => _probeMovieFile(l10n),
      ),
      tooltip: isDirectory ? l10n.chooseFolder : l10n.chooseFile,
      icon: isDirectory ? Icons.folder_outlined : Icons.file_open,
      onPressed: () => _pickSource(l10n),
      busy: _probing,
    );
  }

  /// The scene link field as the form shows it: the StashDB widget is the
  /// widget that field has, so its row is the row the form shows for it, and it
  /// starts with what the release stores. It is drawn for the types whose field
  /// list names the field; a pack is not one scene, so it has no row
  /// (`ai/single_photoset.md` §9).
  Widget _stashRow(AppLocalizations l10n) {
    return StashSection(
      releaseType: _fieldList.releaseType,
      onApply: _applyFieldValues,
      onPoster: (url) => _applyPosterFromUrl(url, l10n),
      initialUrl: _controller.fields.value('sceneUrl'),
    );
  }

  /// One field as the form shows it: the ones with a button, the one with a
  /// link under it, the one that grows, and the plain text boxes. These are the
  /// shapes a row can have, so they are the widget's, not the field model's.
  Widget _fieldWidget(FieldSpec field, AppLocalizations l10n) {
    switch (field.name) {
      case 'productionDate':
        return _rowWithButton(
          _field(field, l10n),
          tooltip: l10n.chooseDate,
          icon: Icons.event,
          onPressed: () => _pickProductionDate(l10n),
        );
      case 'genreTags':
        // The link is under the box rather than a button beside it: the tag
        // line can be several lines long, and a button on the row takes the
        // width the text needs. The link takes none, being a line of its own.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _field(field, l10n, grows: true),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => _sortTags(field),
              child: Text(l10n.sortAndDeduplicateTags),
            ),
          ],
        );
      case 'duration':
        return _field(field, l10n, hint: l10n.durationHint);
      case 'description':
      case 'additionalInfo':
        return _field(field, l10n, multiline: true);
      default:
        return _field(field, l10n);
    }
  }

  /// The link under the tag row: the line as the model holds it, in
  /// alphabetical order. The value is read from the model rather than from the
  /// row, and the answer is written back through the single write path, so the
  /// tab becomes dirty and the sections that read the values are told, exactly
  /// as for a keystroke. A line already in order is the same value, so nothing
  /// is written: a control that changed nothing does not make the tab dirty.
  void _sortTags(FieldSpec field) {
    _writeField(field, sortedTagLine(_controller.fields.value(field.name)));
  }

  Widget _rowWithButton(
    Widget field, {
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
    bool busy = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: field),
        const SizedBox(width: 8),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: busy
              ? SizedBox(
                  width: 24,
                  height: 24,
                  child: const CircularProgressIndicator(strokeWidth: 2),
                )
              : IconButton(
                  tooltip: tooltip,
                  onPressed: onPressed,
                  icon: Icon(icon),
                ),
        ),
      ],
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Drops the image the widget has cached for a file it is about to show
  /// again.
  ///
  /// The image cache is keyed by the file path, so a file the app rewrites is
  /// still shown as the image decoded from it the first time: a poster that
  /// replaces one already shown would not appear. The entry has to be dropped
  /// before the widget builds again.
  void _evictCachedImage(String? path) {
    if (path == null) return;

    PaintingBinding.instance.imageCache.evict(FileImage(File(path)));
  }

  Future<void> _save(AppLocalizations l10n) async {
    if (!await _controller.save()) {
      _showMessage(l10n.releaseSaveFailed);
    }
  }

  Future<void> _pickSource(AppLocalizations l10n) async {
    try {
      final path = _controller.release.source.trim();
      var initialDirectory = '';

      if (path.isNotEmpty) {
        // The picker opens where the source is: for a picked directory that is
        // the directory itself, for a picked file its parent.
        final directory = Directory(path);
        final parent = directory.existsSync()
            ? directory
            : Directory(p.dirname(path));

        if (await parent.exists()) {
          initialDirectory = parent.path;
        }
      }

      final isDirectory = _fieldList.sourceKind == SourceKind.directory;
      final start = initialDirectory.isEmpty ? null : initialDirectory;
      String? pickedPath;

      if (isDirectory) {
        pickedPath = await FilePicker.getDirectoryPath(
          dialogTitle: l10n.chooseFolder,
          initialDirectory: start,
        );
      } else {
        pickedPath = (await FilePicker.pickFile(
          dialogTitle: l10n.chooseFile,
          initialDirectory: start,
        ))?.path;
      }

      if (!mounted || pickedPath == null || pickedPath.isEmpty) return;

      if (_writeSource(pickedPath)) {
        // The pick is the point the size check is asked for, so the notice goes
        // out before anything is planned for what the user chose.
        _sourcePicked();

        if (!isDirectory) {
          await _probeMovieFile(l10n);
        }
      }
    } catch (_) {
      _showMessage(l10n.filePickerFailed);
    }
  }

  Future<void> _probeMovieFile(AppLocalizations l10n) async {
    setState(() => _probing = true);

    final result = await _controller.probeMovieFile();

    if (!mounted) return;

    switch (result) {
      case MediaProbeSuccess(info: final info):
        _applyMediaInfo(info);
        await _generateThumbnail(l10n, info.durationSeconds);
      case MediaProbeFailure(kind: final kind):
        _showMessage(switch (kind) {
          MediaProbeFailureKind.fileNotFound => l10n.movieFileNotFound,
          MediaProbeFailureKind.toolNotAvailable => l10n.probeToolNotAvailable,
          MediaProbeFailureKind.probeFailed => l10n.probeFailed,
        });
    }

    if (!mounted) return;
    setState(() => _probing = false);
  }

  /// The frame ffmpeg writes for the video. On success the box shows the file,
  /// so the widget only needs to build again; a failure is mapped to localized
  /// text.
  Future<void> _generateThumbnail(
    AppLocalizations l10n,
    double? durationSeconds,
  ) async {
    switch (await _controller.generateThumbnail(durationSeconds)) {
      case ThumbnailSuccess():
        if (!mounted) return;
        _evictCachedImage(_controller.thumbnailPath());
        setState(() {});
      case ThumbnailFailure(kind: final kind):
        _showMessage(switch (kind) {
          ThumbnailFailureKind.fileNotFound => l10n.movieFileNotFound,
          ThumbnailFailureKind.toolNotAvailable => l10n.ffmpegNotAvailable,
          ThumbnailFailureKind.failed => l10n.thumbnailFailed,
        });
    }
  }

  /// The poster the user chose. The picker is filtered to the formats a poster
  /// may be; the controller writes it into the release directory. On success
  /// the box shows the thumbnail it wrote, so the widget only needs to build
  /// again; a failure is mapped to localized text.
  Future<void> _choosePoster(AppLocalizations l10n) async {
    PlatformFile? picked;

    try {
      picked = await FilePicker.pickFile(
        dialogTitle: l10n.chooseImage,
        type: FileType.custom,
        allowedExtensions: ReleaseEditorController.posterExtensions.toList(),
      );
    } catch (_) {
      _showMessage(l10n.filePickerFailed);
      return;
    }

    if (!mounted || picked?.path == null) return;

    setState(() => _posterBusy = true);

    _finishPoster(await _controller.setPoster(picked!.path!), l10n);
  }

  /// What happens after a poster is written: the box shows the file the tool
  /// wrote, so the image cached for that path is dropped first and the
  /// generation the image is keyed with changes, so the widget resolves against
  /// the now-empty cache. The widget builds again. A failure is mapped to
  /// localized text.
  ///
  /// A poster that was written is a record in `images.json`, so it is something
  /// the sections that read that file show: the Upload section's placeholder
  /// waits for the poster, and the counters count it. Only a write that
  /// succeeded is such a change, because a failed one leaves the manifest as it
  /// was.
  void _finishPoster(PosterResult result, AppLocalizations l10n) {
    if (!mounted) return;

    switch (result) {
      case PosterSuccess():
        _evictCachedImage(_controller.posterPath());
        _posterGeneration += 1;
        _imagesChanged();
      case PosterFailure(kind: final kind):
        _showMessage(_posterMessage(l10n, kind));
    }

    setState(() => _posterBusy = false);
  }

  /// What a poster failure says. One mapping for the picked file and the pasted
  /// link, because after the file is there both go through the same path.
  String _posterMessage(AppLocalizations l10n, PosterFailureKind kind) =>
      switch (kind) {
        PosterFailureKind.fileNotFound => l10n.posterFileNotFound,
        PosterFailureKind.wrongFormat => l10n.posterWrongFormat,
        PosterFailureKind.invalidUrl => l10n.posterUrlInvalid,
        PosterFailureKind.downloadFailed => l10n.posterDownloadFailed,
        PosterFailureKind.toolNotAvailable => l10n.ffmpegNotAvailable,
        PosterFailureKind.failed => l10n.posterWriteFailed,
        PosterFailureKind.manifestFailed => l10n.imagesManifestFailed,
      };

  /// A poster URL, through the path a pasted link uses: the same format check
  /// and the same write. The StashDB section applies its poster here, and the
  /// paste button reads the clipboard and calls the same method.
  Future<void> _applyPosterFromUrl(String url, AppLocalizations l10n) async {
    setState(() => _posterBusy = true);

    _finishPoster(await _controller.setPosterFromUrl(url), l10n);
  }

  /// The link in the clipboard. The image it points at is processed exactly
  /// like a file the user picked, so the same format check and the same write
  /// apply. Flutter's clipboard API reads text, which is what a link is.
  Future<void> _pastePosterFromUrl(AppLocalizations l10n) async {
    final url = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();

    if (url == null || url.isEmpty) {
      _showMessage(l10n.nothingToPaste);
      return;
    }

    await _applyPosterFromUrl(url, l10n);
  }

  /// Removes both poster files. The box shows nothing again once they are gone.
  /// The record goes with them, so the sections that read it are told, the same
  /// as for a write: without the notice the Upload section keeps showing the
  /// list for an image the release no longer has.
  Future<void> _removePoster(AppLocalizations l10n) async {
    if (!await _controller.removePoster()) {
      _showMessage(l10n.posterRemoveFailed);
      return;
    }

    if (!mounted) return;

    _imagesChanged();
    setState(() {});
  }

  void _addPosterSlot() {
    setState(() {
      if (_fieldList.releaseType == ReleaseType.videoPack) {
        _videoPackPosterPlaceholders.add(_nextVideoPackPosterSlot++);
      } else {
        _secondPosterSlot = true;
      }
    });
  }

  void _removeSecondPoster() {
    setState(() => _secondPosterSlot = false);
  }

  void _removeVideoPackPosterSlot(int slot) {
    setState(() => _videoPackPosterPlaceholders.remove(slot));
  }

  /// The second slot for single video is deliberately only a placeholder.
  /// Its trashcan removes the slot; a real second poster record is future work
  /// (`lib/TODO.MD`).
  Widget _secondPosterPlaceholder(AppLocalizations l10n) {
    return SizedBox(
      key: const ValueKey('secondPosterSlot'),
      child: _imageBox(
        l10n.posterImageLabel,
        Icons.image_outlined,
        l10n.noImageSelected,
        maxImageHeight: _imageMaxHeight,
        actions: IconButton(
          key: const ValueKey('removeSecondPosterButton'),
          tooltip: l10n.removeImage,
          onPressed: _removeSecondPoster,
          icon: const Icon(Icons.delete_outline),
        ),
      ),
    );
  }

  /// One additional video-pack placeholder. The second keeps the existing key
  /// so the original slot tests remain useful; later slots get their own keys.
  Widget _videoPackPosterPlaceholder(AppLocalizations l10n, int slot) {
    return SizedBox(
      key: ValueKey(slot == 1 ? 'secondPosterSlot' : 'posterSlot-${slot + 1}'),
      child: _imageBox(
        l10n.posterImageLabel,
        Icons.image_outlined,
        l10n.noImageSelected,
        maxImageHeight: _imageMaxHeight,
        actions: IconButton(
          key: ValueKey(
            slot == 1
                ? 'removeSecondPosterButton'
                : 'removePosterSlot-${slot + 1}',
          ),
          tooltip: l10n.removeImage,
          onPressed: () => _removeVideoPackPosterSlot(slot),
          icon: const Icon(Icons.delete_outline),
        ),
      ),
    );
  }

  DateTime? _parseDate(String value) {
    try {
      return DateTime.parse(value.trim());
    } catch (_) {
      return null;
    }
  }

  Future<void> _pickProductionDate(AppLocalizations l10n) async {
    final firstDate = DateTime(1900);
    final lastDate = DateTime.now();

    // A date typed into the field can be outside the picker's range, and
    // showDatePicker asserts that initialDate is inside it.
    var initialDate =
        _parseDate(_controller.fields.value('productionDate')) ?? lastDate;

    if (initialDate.isBefore(firstDate)) initialDate = firstDate;
    if (initialDate.isAfter(lastDate)) initialDate = lastDate;

    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
    );

    if (!mounted || picked == null) return;
    _writeField(_fieldList.field('productionDate'), _formatDate(picked));
  }

  static String _formatDate(DateTime date) {
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.keyS ||
        !HardwareKeyboard.instance.isControlPressed) {
      return KeyEventResult.ignored;
    }

    _save(AppLocalizations.of(context)!);
    return KeyEventResult.handled;
  }

  /// What a box shows when there is nothing to show. The message is the
  /// caller's, because an empty box says what that box is for, and the two
  /// video cases read differently: no video is picked, versus a video that is
  /// there with no frame.
  Widget _noImageContent(IconData icon, String message, {String? hint}) {
    final theme = Theme.of(context);

    final content = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 32, color: theme.colorScheme.outline),
        const SizedBox(height: 8),
        Text(message, style: theme.textTheme.bodySmall),
        if (hint != null) ...[
          const SizedBox(height: 4),
          Text(
            hint,
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // The icon, message and optional hint need more than a short 16:9 box
        // can hold. Scale only that case; normal placeholders keep their
        // layout.
        if (constraints.maxHeight < 140) {
          return FittedBox(fit: BoxFit.scaleDown, child: content);
        }

        return content;
      },
    );
  }

  /// The poster or thumbnail box: an optional label with its buttons, then the
  /// space the image takes.
  ///
  /// The box is 16:9, the shape of the frames it shows, so a video frame fills
  /// it without being cropped. Its height comes from the width the column gives
  /// it, unless a display cap limits the image area. A height-matched thumbnail
  /// instead uses available height, lowering it when width requires a shorter
  /// box.
  ///
  /// The label row is the same height with or without buttons, so the two boxes
  /// in the two columns start at the same height: a row sizes itself to its
  /// tallest child, and an icon button is taller than a label. The height of an
  /// image box's label row, with or without buttons.
  static const _labelRowHeight = 48.0;

  /// The poster's displayed image area is at most 35% of the screen height. The
  /// label row and its gap are additional, and image processing is unchanged.
  double get _imageMaxHeight => MediaQuery.sizeOf(context).height * 0.35;

  Widget _imageBox(
    String label,
    IconData icon,
    String message, {
    Widget? image,
    Widget? actions,
    VoidCallback? onTap,
    String? hint,
    double? maxImageHeight,
    bool showLabel = true,
    bool matchHeight = false,
  }) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(8);

    final box = Container(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: radius,
      ),
      child: image == null
          ? _noImageContent(icon, message, hint: hint)
          : ClipRRect(borderRadius: radius, child: image),
    );

    final imageBox = AspectRatio(
      aspectRatio: 16 / 9,
      child: onTap == null ? box : InkWell(onTap: onTap, child: box),
    );
    final labelRow = SizedBox(
      height: _labelRowHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: Text(label, style: theme.textTheme.labelMedium)),
          ?actions,
        ],
      ),
    );

    if (matchHeight) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final imageHeight = math.min(
            constraints.maxHeight,
            constraints.maxWidth * 9 / 16,
          );
          final imageWidth = imageHeight * 16 / 9;

          return Align(
            alignment: Alignment.center,
            child: SizedBox(
              width: imageWidth,
              height: imageHeight,
              child: imageBox,
            ),
          );
        },
      );
    }

    if (maxImageHeight == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showLabel) labelRow,
          if (showLabel) const SizedBox(height: 8),
          imageBox,
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final imageHeight = math.min(
          constraints.maxWidth * 9 / 16,
          maxImageHeight,
        );
        final imageWidth = imageHeight * 16 / 9;

        return Align(
          alignment: Alignment.center,
          child: SizedBox(
            width: imageWidth,
            height: imageHeight + (showLabel ? _labelRowHeight + 8 : 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showLabel) labelRow,
                if (showLabel) const SizedBox(height: 8),
                SizedBox(
                  width: imageWidth,
                  height: imageHeight,
                  child: imageBox,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The poster box: the label with its buttons, then the poster itself.
  /// The remove button is there only when a poster is.
  Widget _posterBox(
    AppLocalizations l10n, {
    bool showAdd = false,
    double? maxImageHeight,
  }) {
    final posterPath = _controller.posterOnDisk();

    final image = posterPath == null
        ? null
        : Image.file(
            File(posterPath),
            // The key carries the generation, so a poster written over one
            // already shown is re-resolved — the file keeps the same name.
            key: ValueKey('poster-$_posterGeneration-$posterPath'),
            width: double.infinity,
            // A poster is usually portrait, so it is fitted inside the box
            // rather than cropped to it.
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => _noImageContent(
              Icons.image_outlined,
              l10n.noImageSelected,
              hint: l10n.posterHint,
            ),
          );

    return _imageBox(
      l10n.posterImageLabel,
      Icons.image_outlined,
      l10n.noImageSelected,
      image: image,
      hint: l10n.posterHint,
      maxImageHeight: maxImageHeight,
      actions: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_posterBusy)
            SizedBox(
              width: 24,
              height: 24,
              child: const CircularProgressIndicator(strokeWidth: 2),
            )
          else ...[
            IconButton(
              tooltip: l10n.chooseImage,
              onPressed: () => _choosePoster(l10n),
              icon: const Icon(Icons.image_outlined),
            ),
            IconButton(
              tooltip: l10n.pasteFromUrl,
              onPressed: () => _pastePosterFromUrl(l10n),
              icon: const Icon(Icons.link_outlined),
            ),
          ],
          if (showAdd) ...[
            IconButton(
              key: const ValueKey('addPosterButton'),
              tooltip: l10n.addPoster,
              onPressed: _addPosterSlot,
              icon: const Icon(Icons.add),
            ),
          ],
          if (posterPath != null)
            IconButton(
              tooltip: l10n.removeImage,
              onPressed: () => _removePoster(l10n),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      onTap: _posterBusy ? null : () => _choosePoster(l10n),
    );
  }

  /// The gaps the heading draws its parts with: the one after the name, and the
  /// one between the parts of a group. The vertical one is the gap between the
  /// two lines when the row cannot hold them, so a row that stops reads as the
  /// same row.
  static const _headingNameGap = 12.0;
  static const _headingItemGap = 8.0;

  /// What a badge takes beyond its label: the padding the box draws the label
  /// with, and the glyph with the gap between the glyph and the label, and the
  /// border on both sides. These are the numbers `_badge` draws with, so the
  /// point where the heading stops fitting is measured with the same numbers
  /// the row uses.
  static const _badgePadding = 10.0;
  static const _badgeIconSize = 16.0;
  static const _badgeIconGap = 6.0;
  static const _badgeBorderWidth = 1.0;

  /// What a button takes beyond its label: the padding it draws the label with,
  /// and the narrowest it is drawn at. The app's theme overrides neither, so
  /// these are the values the `FilledButton` the heading draws with, and they
  /// are what the point where the row stops is measured from.
  static const _buttonPadding = 24.0;
  static const _buttonMinWidth = 64.0;

  /// The width a badge takes at a label: the label measured at the style the
  /// theme gives it, plus what the box draws around it.
  double _badgeWidth(String text, {required bool hasIcon}) =>
      measuredTextWidth(
        context,
        text,
        Theme.of(context).textTheme.labelLarge!,
      ) +
      _badgePadding * 2 +
      _badgeBorderWidth * 2 +
      (hasIcon ? _badgeIconSize + _badgeIconGap : 0);

  /// The width a button takes at a label: the label measured at the style the
  /// theme gives buttons, plus the padding it draws it with, and never less
  /// than the width a button is drawn at whatever its label is.
  double _buttonWidth(String label) => math.max(
    _buttonMinWidth,
    measuredTextWidth(context, label, Theme.of(context).textTheme.labelLarge!) +
        _buttonPadding * 2,
  );

  /// A badge next to the title: the tracker with its icon, and the release
  /// type.
  Widget _badge({Widget? icon, required String text}) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: _badgePadding,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        border: Border.all(
          color: theme.colorScheme.outlineVariant,
          width: _badgeBorderWidth,
        ),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[icon, SizedBox(width: _badgeIconGap)],
          Text(text, style: theme.textTheme.labelLarge),
        ],
      ),
    );
  }

  /// One of the three buttons the heading row has. It is drawn disabled while
  /// the record has no value for it: a post that did not happen left nothing to
  /// open, and the record is the only thing that says it did.
  Widget _openButton(
    String label, {
    required Key key,
    required bool hasValue,
    required void Function() onPressed,
  }) => FilledButton(
    key: key,
    onPressed: hasValue ? onPressed : null,
    child: Text(label),
  );

  Future<void> _openTopic(AppLocalizations l10n) async {
    if (await _controller.openTopic() is UrlOpenFailed) {
      _sayOpenFailed(l10n.linkOpenFailed);
    }
  }

  Future<void> _openTorrentFile(AppLocalizations l10n) async {
    if (await _controller.openTorrentFile() is PathOpenFailed) {
      _sayOpenFailed(l10n.fileOpenFailed);
    }
  }

  Future<void> _openTorrentFolder(AppLocalizations l10n) async {
    if (await _controller.openTorrentFolder() is PathOpenFailed) {
      _sayOpenFailed(l10n.folderOpenFailed);
    }
  }

  /// A failed open is said in a snackbar, because the heading is the page's
  /// title rather than a section that has a place for an outcome: a section
  /// says what its run ended with in itself, and this row has no body to say it
  /// in (`ai/torrents.md`).
  void _sayOpenFailed(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// The heading: the name, the two badges that say what the name is for, and
  /// the three buttons that are what can be done with the release. The buttons
  /// are at the right edge of the row, the same way a section puts its action
  /// at the right of its title row, and each is drawn disabled while the record
  /// has no value for it, because the record is the only thing that says a post
  /// happened, as the publish button is disabled while its field is empty
  /// (`ai/pornolab_upload.md` §11).
  ///
  /// The parts are one line when the page has room for all of them; where the
  /// line stops is what the parts need rather than a page breakpoint, so a
  /// window narrower than that puts the buttons on the line below, in the order
  /// the record's values are read — the same rule the settings page's rows
  /// follow (`ai/doc.md` §3). The widths are measured with the styles the theme
  /// gives them, so the point where the row stops is that point in the language
  /// the app is in.
  Widget _heading(AppLocalizations l10n, double width) {
    final theme = Theme.of(context);
    final release = _controller.release;

    Widget name() => Text(release.name, style: theme.textTheme.headlineMedium);

    final hasPath = _controller.fields.value('trackerTorrentFile').isNotEmpty;

    final badges = [
      SizedBox(width: _headingNameGap),
      _badge(
        icon: TrackerIcon(tracker: release.tracker, size: _badgeIconSize),
        text: release.tracker.displayName,
      ),
      SizedBox(width: _headingItemGap),
      _badge(text: releaseTypeLabel(release.releaseType, l10n)),
    ];

    final buttons = [
      _openButton(
        l10n.openReleaseOnTracker,
        key: const ValueKey('openTopicButton'),
        hasValue: _controller.fields.value('topicUrl').isNotEmpty,
        onPressed: () => _openTopic(l10n),
      ),
      SizedBox(width: _headingItemGap),
      _openButton(
        l10n.openTorrentFile,
        key: const ValueKey('openTorrentFileButton'),
        hasValue: hasPath,
        onPressed: () => _openTorrentFile(l10n),
      ),
      SizedBox(width: _headingItemGap),
      _openButton(
        l10n.openTorrentFolder,
        key: const ValueKey('openTorrentFolderButton'),
        hasValue: hasPath,
        onPressed: () => _openTorrentFolder(l10n),
      ),
    ];

    // The name, the two badges, the three buttons, and the gaps the row draws
    // between them.
    final needs =
        measuredTextWidth(
          context,
          release.name,
          theme.textTheme.headlineMedium!,
        ) +
        _headingNameGap +
        _badgeWidth(release.tracker.displayName, hasIcon: true) +
        _headingItemGap +
        _badgeWidth(
          releaseTypeLabel(release.releaseType, l10n),
          hasIcon: false,
        ) +
        _headingNameGap +
        _buttonWidth(l10n.openReleaseOnTracker) +
        _headingItemGap +
        _buttonWidth(l10n.openTorrentFile) +
        _headingItemGap +
        _buttonWidth(l10n.openTorrentFolder);

    if (needs <= width) {
      return Row(
        children: [
          // The name takes only the width its name needs, so the badges come
          // after it, and the single flex child — the gap before the buttons —
          // is what puts them at the right edge. Nothing here is capped: the
          // measured point is what keeps the row from overflowing, so a name
          // long enough to need more than the row has is the case below.
          name(),
          ...badges,
          const Spacer(),
          SizedBox(width: _headingNameGap),
          ...buttons,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [name(), ...badges],
        ),
        // The gap between the two lines is the one the row uses between its
        // parts, so a row that stopped reads as the same row.
        SizedBox(height: _headingItemGap),
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: buttons),
      ],
    );
  }

  /// The gap between the columns and between the sections, and the narrowest a
  /// column may be. Both are the shared values in
  /// `lib/service/images/masonry.dart`, so the form's columns and the grid the
  /// photoset section draws are read from the same two widths as the rest of
  /// the page (`ai/picking.md` §7).
  static const _columnGap = columnGap;
  static const _minColumnWidth = minColumnWidth;

  /// How many columns of at least the minimum width fit in the space the page
  /// has, which is two at most: the two of the form. The only type that is
  /// asked is the image folder, because a stacked type's Release Info is the
  /// fixed two columns and its section is a masonry that cannot be read at one
  /// column width (`ai/image_folder_upload.md` §5).
  int _columnCount(double width) {
    var count = 1;

    while (count < 2 &&
        width >= (count + 1) * _minColumnWidth + count * _columnGap) {
      count += 1;
    }

    return count;
  }

  /// One column of the form: its title, then the image box at the top when this
  /// type has one, then its rows. The title is drawn the same way the sections
  /// draw theirs, so a column and a section read the same.
  ///
  /// The gap after the title is smaller than the one a section has: the first
  /// thing in a form column is an image box, and its label row has its own
  /// space above the label, so the same gap would read as a bigger one here
  /// than in a section whose first content is plain text.
  Widget _column(List<Widget> rows, {String? title, Widget? imageBox}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) ...[
          Text(
            title,
            key: const ValueKey('columnTitle'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
        ],
        ?imageBox,
        for (final row in rows) ...[const SizedBox(height: 16), row],
      ],
    );
  }

  /// The sections stacked with the gap between them, as the page places them
  /// below Release Info. No gap before the first one, because the gap after the
  /// form is the one the page adds there.
  Widget _stack(List<Widget> sections) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < sections.length; i++) ...[
          if (i > 0) const SizedBox(height: _columnGap),
          sections[i],
        ],
      ],
    );
  }

  /// The section the release type has. The Upload section is not part of it,
  /// because the two are placed separately: the Upload section is the only
  /// place it and the sections that write images can meet, so the editor passes
  /// it the callback that tells it when a run ends (`ai/upload_images.md`).
  Widget _typeSection(AppLocalizations l10n) {
    final release = _controller.release;

    return switch (_fieldList.releaseType) {
      ReleaseType.singleVideo => ScreenshotsSection(
        release: release,
        onImagesChanged: _imagesChanged,
      ),
      // The section that draws the pictures a pick wrote, as the grid the
      // feature
      //
      // fits from the two widths it gives (`ai/picking.md` §7). It is the same
      //
      // section for both photoset types, and both name it with the same word;
      // only
      //
      // the strings for a list differ, and those are the list section's
      //
      // (`ai/single_photoset.md` §4). The runs are not asked for here: they go
      //
      // through the state the editor built, which is the state the three places
      // the
      //
      // feature draws read.
      ReleaseType.photosetPack ||
      ReleaseType.singlePhotoset => PhotosetSection(state: _photosets!),
      ReleaseType.videoPack => VideoPackSection(
        release: release,
        tabId: widget.tabId,
        onApplyValues: _applyFieldValues,
        onImagesChanged: _imagesChanged,
      ),
      ReleaseType.imageFolderUpload => ImageFolderSection(
        release: release,
        tabId: widget.tabId,
        onApplyValues: _applyFieldValues,
      ),
    };
  }

  /// The video thumbnail box: the frame ffmpeg wrote for the item. Only a file
  /// that is on disk is shown as an image; a failed load is remembered for the
  /// same path, so building an image for a missing file would stay empty after
  /// the tool writes it.
  ///
  /// An empty box says what it is missing, because the two cases are different
  /// things: no video is picked, versus a video that is there with no frame.
  /// Clicking it does the same as the pick button on the source row, because
  /// that is where the user is looking; the row's spinner is already the busy
  /// display, so the box does not show a second one.
  Widget _thumbnailBox(AppLocalizations l10n) {
    final hasVideo = _controller.release.source.trim().isNotEmpty;
    final thumbnailPath = _controller.thumbnailOnDisk();

    final message = hasVideo ? l10n.noImageSelected : l10n.noVideoSelected;

    final image = thumbnailPath == null
        ? null
        : Image.file(
            File(thumbnailPath),
            width: double.infinity,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) =>
                _noImageContent(Icons.smart_display_outlined, message),
          );

    return _imageBox(
      l10n.videoThumbnailLabel,
      Icons.smart_display_outlined,
      message,
      image: image,
      showLabel: false,
      matchHeight: true,
      // The hint is only for the box that has nothing in it, and only for the
      // case where clicking it is what fills it.
      hint: hasVideo ? null : l10n.videoHint,
      onTap: _probing ? null : () => _pickSource(l10n),
    );
  }

  /// Whether this release has the Upload draft section. The field list is what
  /// says which types have the field — the image folder type has no title to
  /// send — and the tracker is what says whether the release is on the site the
  /// feature belongs to (`ai/uploading_draft.md` §4).
  bool _hasDraftSection(Release release) =>
      release.tracker == Tracker.pornolab &&
      fieldListFor(release.releaseType).hasField('parentForum');

  /// The single-video Video section: thumbnail and specs side by side, with
  /// the wide path row below both. The specs column determines the height;
  /// the thumbnail fills that height without its label row.
  Widget _singleVideoVideoSection({
    required Widget thumbnail,
    required List<Widget> rows,
    required Widget source,
    required String? title,
    required double columnWidth,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) ...[
          Row(
            children: [
              SizedBox(
                width: columnWidth,
                child: Text(
                  title,
                  key: const ValueKey('columnTitle'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
        ],
        Stack(
          alignment: Alignment.topLeft,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: columnWidth + _columnGap),
                SizedBox(width: columnWidth, child: _column(rows, title: null)),
              ],
            ),
            Positioned(
              left: 0,
              top: 0,
              width: columnWidth,
              bottom: 0,
              child: thumbnail,
            ),
          ],
        ),
        SizedBox(height: _columnGap),
        source,
      ],
    );
  }

  /// The Source folder section, below Release Info, for the types whose source
  /// is a folder. The path row keeps the full section width; only the values
  /// the scan or the probe counted are capped at the shared 1000 px section
  /// width, because that is what a section that is not a page column is capped
  /// at (`ai/doc.md` §2, `ai/video_pack.md` §3, `ai/picking.md` §7).
  ///
  /// The two photoset types give it an action: the run that counted those
  /// values is asked for at the end of the section they are written in, below
  /// them, as the Screenshots section asks for its run below the values it
  /// controls. The other types have no action here, because the section that
  /// shows what their scan read is the one that runs it (`ai/picking.md` §7).
  Widget _sourceFolderSection(
    AppLocalizations l10n,
    List<String> names, {
    Widget? action,
  }) {
    return Column(
      key: const ValueKey('sourceFolderSection'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(title: l10n.columnTitleSourceFolder),
        const SizedBox(height: 12),
        _sourceRow(l10n),
        const SizedBox(height: 12),
        capSectionWidth(
          _column(
            [
              for (final name in names)
                _fieldWidget(_fieldList.field(name), l10n),
            ],
            title: null,
            imageBox: null,
          ),
        ),
        if (action != null) ...[
          // The gap a row of the form has, because the action is the last row
          // of
          //
          // this section rather than a section of its own.
          const SizedBox(height: 16),
          capSectionWidth(action),
        ],
      ],
    );
  }

  /// The shared title above the stacked Release Info columns. The Stash row
  /// stays in the first column, so the second column starts on that same row
  /// when the first column has a Stash row.
  Widget _stackedColumnHeader(String? title) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) ...[
          Text(
            title,
            key: const ValueKey('columnTitle'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
        ],
      ],
    );
  }

  /// The stacked Release Info poster area and its two field columns. A single
  /// poster slot is centered; additional slots wrap at the column width. The
  /// shared title is above the field row, so the second column starts on the
  /// first column's StashDB row when there is one; otherwise the first fields
  /// start together.
  Widget _stackedReleaseInfo({
    required List<Widget> posters,
    required Widget leftHeader,
    required Widget left,
    required Widget right,
    required double columnWidth,
  }) {
    final posterArea = posters.length == 1
        ? Row(
            children: [
              const Spacer(),
              SizedBox(width: columnWidth, child: posters.single),
              const Spacer(),
            ],
          )
        : Wrap(
            alignment: WrapAlignment.center,
            spacing: _columnGap,
            runSpacing: _columnGap,
            children: [
              for (final poster in posters)
                SizedBox(width: columnWidth, child: poster),
            ],
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        posterArea,
        const SizedBox(height: _columnGap),
        Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(width: columnWidth, child: leftHeader),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: columnWidth, child: left),
            const SizedBox(width: _columnGap),
            SizedBox(width: columnWidth, child: right),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final release = _controller.release;
    final fieldList = _fieldList;
    final type = fieldList.releaseType;

    // The Stash row is drawn for the types whose field list names the scene
    // link, because that widget is the row the field has — the single video and
    // the single photoset (`ai/single_photoset.md` §9). The video pack has the
    // name in its per-item list, so it has no row until that form exists
    // (`ai/release_structure.md` §3). The video thumbnail belongs to a release
    // whose source is one file, so no pack has one. The poster belongs to the
    // release rather than to an item, so every type has it
    // (`ai/release_structure.md` §4, `ai/video_pack.md` §6).
    final hasStashRow = fieldList.hasField('sceneUrl');
    final stacked = _isStacked(type);
    final hasDraftSection = _hasDraftSection(release);
    final columns = _columns();

    // A keyed SizedBox gives ensureVisible a render object to scroll to. Every
    // type has a rail, so every section a rail names is keyed.
    Widget target(String name, Widget child) =>
        SizedBox(key: _navigationTargets[name]!, child: child);

    final content = SingleChildScrollView(
      key: stacked ? const ValueKey('releaseEditorContent') : null,
      padding: const EdgeInsets.all(24),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          // A stacked type's Release Info is the fixed two columns, because its
          // sections are below the form rather than beside it. The image folder
          // keeps the responsive count, and stops at two because its section is
          // a masonry that cannot be read at one column width
          // (`ai/image_folder_upload.md` §5).
          final count = stacked ? 2 : _columnCount(width);
          final columnWidth = (width - _columnGap * (count - 1)) / count;
          final titles = _columnTitles(l10n);

          // The section the type has, at the width the page gives a section.
          // The photoset grid is not told how many columns the page has,
          // because it fits its own from the space it is placed in
          // (`ai/picking.md` §7).
          final typeSection = _typeSection(l10n);
          final upload = target(
            'upload',
            UploadSection(
              release: release,
              subscribeImagesChanged: _registerImageRebuild,
              onImagesChanged: _imagesChanged,
            ),
          );
          final message = target(
            'message',
            MessageSection(
              release: release,
              subscribeImagesChanged: _registerImageRebuild,
              subscribeFieldsChanged: _registerFieldRebuild,
              onFieldsRefused: _fieldsRefused,
              onScreenshotLayoutChanged: _writeScreenshotLayout,
              onAppSignatureChanged: _writeIncludeAppSignature,
              onMessageChanged: _messageChanged,
            ),
          );
          // The Upload draft section is drawn for the types its field list has
          // the field for, and only for the site it is the site's feature
          // (`ai/uploading_draft.md` §4).
          final draft = hasDraftSection
              ? target(
                  'draft',
                  DraftSection(
                    release: release,
                    onApply: _applyFieldValues,
                    subscribeMessageChanged: _registerMessageRebuild,
                    subscribeFileWritten: _registerFileRebuild,
                  ),
                )
              : null;
          final torrent = target(
            'torrent',
            TorrentSection(
              release: release,
              subscribeSourceChanged: _registerSourceRebuild,
              subscribeSourcePick: _registerSourcePick,
              onPrivateChanged: _writeTorrentPrivate,
              onPrivateSaved: _saveTorrentPrivate,
              onFileWritten: _fileWritten,
            ),
          );

          // The Source folder section: the path row at the full width, then the
          // values the scan or the probe counted at the shared cap. It is the
          // section the types whose source is a folder have, and it is what the
          // rail lists before the section that shows what the scan read. The
          // two photoset types ask for their scan here, below the values the
          // run writes, because a run belongs with the values it counted
          // (`ai/picking.md` §7). The other types have no action here: their
          // run is asked for in the section that shows what it read.
          final sourceFields = _sourceFolderFields(type);
          final sourceAction = switch (type) {
            ReleaseType.photosetPack || ReleaseType.singlePhotoset =>
              PhotosetScanAction(state: _photosets!),
            ReleaseType.singleVideo ||
            ReleaseType.videoPack ||
            ReleaseType.imageFolderUpload => null,
          };
          final sourceFolder = sourceFields == null
              ? null
              : target(
                  'sourceFolder',
                  _sourceFolderSection(
                    l10n,
                    sourceFields,
                    action: sourceAction,
                  ),
                );

          final stash = hasStashRow ? _stashRow(l10n) : null;
          final leftColumn = _column(
            [
              // The scene link row is the first one, because it is what the
              // form is filled from. A stacked type has the poster area above
              // the columns instead, so its title is the shared header above
              // both.
              if (stash != null) ...[stash],
              for (final field in columns[0]) _fieldWidget(field, l10n),
            ],
            title: stacked ? null : titles[0],
            imageBox: stacked ? null : _posterBox(l10n),
          );
          final leftHeader = stacked ? _stackedColumnHeader(titles[0]) : null;
          final left = stacked ? leftColumn : target('releaseInfo', leftColumn);

          // The form's second column: the two optional fields for a stacked
          // type, and for the image folder the path row with what its scan
          // counted, because that is the only block its form has. The image
          // folder is the one type not stacked below the form, so the general
          // rule of `ai/torrents.md` still applies to it: its Torrent section
          // is the last thing in this column, while a stacked type has it after
          // Message, in the order its rail lists it.
          final valuesColumn = _column(
            [
              if (!stacked) ...[_sourceRow(l10n)],
              for (final field in columns[1]) _fieldWidget(field, l10n),
            ],
            title: stacked ? null : titles[1],
            imageBox: null,
          );
          final rightColumn = stacked
              ? valuesColumn
              : _stack([valuesColumn, torrent]);

          // The sections below the form for a stacked type, in the order the
          // rail lists them (`ai/doc.md` §2). The Source folder section comes
          // first for the types whose source is a folder. Single video's Video
          // section is its own, because the thumbnail and the rows the probe
          // read are one section, and the Screenshots section follows it. The
          // photoset list is a section of its own for the pack, because a pack
          // is the type with a list of sets, and it is placed before the
          // section drawing the pictures; both are at the full width like the
          // other sections, and the single photoset has no list to place
          // (`ai/picking.md` §7).
          final stackedSections = switch (type) {
            ReleaseType.singleVideo => [
              // The rows the probe read with the thumbnail beside them, and the
              // wide path row below both.
              target(
                'video',
                _singleVideoVideoSection(
                  thumbnail: _thumbnailBox(l10n),
                  rows: [
                    for (final name in _singleVideoVideo)
                      _fieldWidget(_fieldList.field(name), l10n),
                  ],
                  source: _sourceRow(l10n),
                  title: l10n.columnTitleVideo,
                  columnWidth: columnWidth,
                ),
              ),
              target('screenshots', typeSection),
            ],
            ReleaseType.videoPack => [target('video', typeSection)],
            ReleaseType.photosetPack => [
              target('photosetList', PhotosetListSection(state: _photosets!)),
              target('photosets', typeSection),
            ],
            ReleaseType.singlePhotoset => [target('photosets', typeSection)],
            // Not reached: the image folder is not stacked, and its section is
            // placed below the form at the whole width.
            ReleaseType.imageFolderUpload => const <Widget>[],
          };

          final posters = [
            SizedBox(
              key: const ValueKey('posterSlot'),
              child: _posterBox(
                l10n,
                // Only the types that can show another poster slot have the
                // plus button: single video's is the placeholder for a second
                // poster record, and a video pack can add more, each with its
                // own remove button. The photoset types have one poster, so
                // there is nothing to add here, and the image folder's poster
                // box is drawn with its column (`ai/doc.md` §2).
                showAdd: switch (type) {
                  ReleaseType.singleVideo => !_secondPosterSlot,
                  ReleaseType.videoPack => true,
                  ReleaseType.photosetPack ||
                  ReleaseType.singlePhotoset => false,
                  ReleaseType.imageFolderUpload => false,
                },
                maxImageHeight: _imageMaxHeight,
              ),
            ),
            if (type == ReleaseType.singleVideo && _secondPosterSlot)
              _secondPosterPlaceholder(l10n),
            if (type == ReleaseType.videoPack)
              for (final slot in _videoPackPosterPlaceholders)
                _videoPackPosterPlaceholder(l10n, slot),
          ];

          final form = stacked
              ? target(
                  'releaseInfo',
                  _stackedReleaseInfo(
                    posters: posters,
                    leftHeader: leftHeader!,
                    left: left,
                    right: rightColumn,
                    columnWidth: columnWidth,
                  ),
                )
              : count == 1
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    left,
                    SizedBox(height: _columnGap),
                    rightColumn,
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: columnWidth, child: left),
                    SizedBox(width: _columnGap),
                    SizedBox(width: columnWidth, child: rightColumn),
                  ],
                );

          final Widget grid;

          if (stacked) {
            // Release Info is the two columns, and every section stays intact
            // below it at the full width, in the order the rail lists them.
            grid = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                form,
                const SizedBox(height: 24),
                _stack([
                  ?sourceFolder,
                  ...stackedSections,
                  upload,
                  message,
                  torrent,
                  ?draft,
                ]),
              ],
            );
          } else {
            // The image folder: the poster column and the column of values,
            // then its section at the whole width below the form, because a
            // masonry is read at the whole width (`ai/image_folder_upload.md`
            // §5). The section is keyed for the rail, like the sections every
            // other type's rail names.
            grid = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                form,
                SizedBox(height: _columnGap),
                _stack([target('images', typeSection), upload]),
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _heading(l10n, width),
              // The heading is the title of the page rather than of a column,
              // so it keeps the gap a section title has before its content.
              const SizedBox(height: 12),
              grid,
              // For the image folder the Message section is below the form and
              // the sections, at the whole width, because it is not one of the
              // columns; a stacked type has it in the order the rail lists it,
              // and the Upload draft section follows it in both.
              if (!stacked) ...[
                const SizedBox(height: 24),
                message,
                if (draft != null) ...[const SizedBox(height: 24), draft],
              ],
            ],
          );
        },
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxHeight = math.min(
          constraints.maxHeight,
          MediaQuery.sizeOf(context).height,
        );

        final navigationKey = ValueKey(_navigationKey(type));

        return Focus(
          onKeyEvent: _handleKey,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                key: navigationKey,
                width: _navigationWidth,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxHeight),
                  // The rail lists the sections, which scroll; the runs are
                  // shown at the bottom of the rail and do not scroll away with
                  // the rows, because a run is what the page is read by while
                  // it is going (`ai/progress_runs.md`, `ai/release_editor.md`
                  // §2).
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            controller: _navigationController,
                            child: _navigationList(l10n),
                          ),
                        ),
                        ProgressPanel(release: _controller.release),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: _columnGap),
              Expanded(child: content),
            ],
          ),
        );
      },
    );
  }
}
