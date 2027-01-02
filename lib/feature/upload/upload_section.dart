import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../service/native_tools/uptooda.dart';
import '../progress/progress_controller.dart';
import '../progress/run_kind.dart';
import '../progress/run_result.dart';
import '../release/release.dart';
import '../release/release_store.dart';
import '../release/release_type.dart';
import '../screenshots/images_store.dart';
import '../section_layout.dart';
import '../section_title.dart';
import '../settings/settings_controller.dart';
import 'hoster_icon.dart';
import 'hosters.dart';
import 'upload_controller.dart';

/// The Upload images section below the Screenshots section
/// (`ai/upload_images.md`): its title row, the hoster list with checkboxes, and
/// a progress bar per hoster, with the Upload button below those bars. A bar is
/// there for every hoster, whether or not it can run and whether or not it has
/// anything to do, because the section shows what each hoster has from the
/// moment the release is opened. Until the release has a poster and an image of
/// the kind its type produces there is nothing to upload, so the section shows
/// the placeholder saying what has to happen first instead of the list. The
/// words name that kind, so a pack names the screenlist. The widget owns the
/// hoster selection and the layout; the controller owns the side effects. It
/// resolves its dependencies from the provider scope and builds its own
/// per-widget controller, as the editor and the Screenshots section do.
///
/// This is the first iteration of the UI. Per-image upload failures are not
/// shown: the bar shows them by staying below full, and the log is what the
/// user and the developer read. Only the cases where nothing can happen at all
/// — the tool is not in the bundle, or the manifest could not be written — get
/// a message, because a bar stuck at 0 with no explanation is not enough.
///
/// The count is the count the release has, so a generation run that adds images
/// changes it. The Screenshots section and this one cannot see each other, so
/// the editor — the widget that places both — is where they meet: this section
/// registers its rebuild with the editor, and the editor calls it when a run
/// ends. A run of this section is itself such a change, because it writes
/// `images.json`, so it tells the editor when one of its own runs ends; that
/// notice rebuilds every registered section, this one included. A plain
/// callback, not a listener (rule 3).
///
/// The numbers a row shows are the shared state (`ai/progress_runs.md`) while
/// that hoster's part of a run is going, and what `images.json` holds
/// otherwise: the state read at open is the same measure as a report, so a bar
/// does not start empty for a release that already has images. Reading the
/// state rather than a field of this widget is what keeps the numbers when the
/// tab is switched away and comes back.
class UploadSection extends StatefulWidget {
  const UploadSection({
    required this.release,
    required this.subscribeImagesChanged,
    required this.onImagesChanged,
    super.key,
  });

  final Release release;

  /// Registers this section's rebuild with the editor, which calls it when a
  /// generation run ends.
  final void Function(void Function() rebuild) subscribeImagesChanged;

  /// Tells the editor that a run of this section ended, which is what rebuilds
  /// the sections that show what `images.json` holds.
  final void Function() onImagesChanged;

  @override
  State<UploadSection> createState() => _UploadSectionState();
}

class _UploadSectionState extends State<UploadSection> {
  late final UploadController _controller;

  /// The selected hosters. Widget state: it decides what the section shows and
  /// is passed to the controller, which does not hold it. Every hoster the app
  /// has is checked at first — the real ones, or the mock ones of a `--dev` run
  /// — and the selection is not stored between runs.
  final Set<String> _selected = {for (final hoster in hosters) hoster.name};

  /// Whether the release has the poster and an image of the kind its type
  /// produces. Widget state: it decides whether the section shows the hoster
  /// list or the placeholder saying what has to happen first, and a generation
  /// run changes it, so the rebuild the editor calls reads it again.
  bool _hasImages = false;

  @override
  void initState() {
    super.initState();

    _controller = UploadController(
      release: widget.release,
      uptooda: context.read<Uptooda>(),
      store: context.read<ImagesStore>(),
      releaseStore: context.read<ReleaseStore>(),
    );

    _hasImages = _controller.hasUploadableImages();

    widget.subscribeImagesChanged(_rebuildCounters);
  }

  /// The gate is read again, because a generation run can be what makes the
  /// release have the images the placeholder is waiting for. The counters are
  /// not held here: they are read when the rows are built, so a run that
  /// changed them is what the rows show. The editor calls this when one of its
  /// runs ends.
  void _rebuildCounters() {
    if (!mounted) return;

    setState(() {
      _hasImages = _controller.hasUploadableImages();
    });
  }

  /// Whether this hoster can take part in a run. A hoster whose script reads a
  /// credential cannot run without one, so its checkbox is inactive and says
  /// where the value is set. This is the same rule the controller applies when
  /// it builds the environment (`ai/bundled_native_tools.md`): the app never
  /// calls a hoster with an empty credential, so the section does not offer one
  /// as selected.
  bool _canRun(Hoster hoster, SettingsController settings) {
    final field = hoster.field;

    return field == null ||
        (settings.secretValues[field.name] ?? '').isNotEmpty;
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _upload(
    AppLocalizations l10n,
    SettingsController settings,
  ) async {
    // The values are read here, from the settings, so the controller builds no
    // dependency of its own (rule 4), and the hosters are passed as the
    // registry records rather than as names, because the call needs to know
    // which of them reads a credential.
    final selected = [
      for (final hoster in hosters)
        if (_selected.contains(hoster.name) && _canRun(hoster, settings))
          hoster,
    ];

    // The run is recorded on the shared state before it starts, so its parts
    // are shown from the first moment, and each report is recorded as it
    // arrives (`ai/progress_runs.md`). The state is not read through `context`
    // after the run, so the recording does not depend on this widget still
    // being there.
    final progress = context.read<ProgressController>();
    final releasePath = widget.release.directoryPath;

    for (final hoster in selected) {
      progress.report(releasePath, RunKind.upload, hoster: hoster.name);
    }

    final result = await _controller.upload(
      selected: selected,
      secrets: settings.secretValues,
      // The controller reports progress through a plain callback (rule 3); the
      // widget records what it reports rather than keeping a copy of it.
      onProgress: (report) => progress.report(
        releasePath,
        RunKind.upload,
        hoster: report.hoster,
        done: report.done,
        total: report.total,
      ),
    );

    // Recorded whatever the answer was, and before the `mounted` checks: the
    // row for a hoster may be gone when the run finishes, and the end is what
    // records how it ended for the block that shows it. A run that could not be
    // done is failed for every hoster in it, and a hoster whose count did not
    // reach its total is one whose uploads failed — the same measure its bar
    // shows (`ai/upload_images.md`).
    for (final hoster in selected) {
      final entry = progress.entryFor(
        releasePath,
        RunKind.upload,
        hoster: hoster.name,
      );

      final runFailed =
          result is UploadFailure ||
          (entry != null &&
              entry.done != null &&
              entry.total != null &&
              entry.done! < entry.total!);

      progress.end(
        releasePath,
        RunKind.upload,
        hoster: hoster.name,
        result: runFailed ? RunResult.failed : RunResult.completed,
      );
    }

    if (!mounted) return;

    if (result case UploadFailure failure) {
      _showMessage(switch (failure.kind) {
        UploadFailureKind.toolNotAvailable => l10n.uptoodaNotAvailable,
        UploadFailureKind.manifestFailed => l10n.imagesManifestFailed,
      });
    }

    if (!mounted) return;

    // The run wrote `images.json`, so the sections that show what it holds are
    // told: the editor rebuilds every registered one, this section included.
    widget.onImagesChanged();
  }

  /// One hoster: its icon, its checkbox, its name, and its bar. The bar is
  /// there for every hoster the section shows, because it shows what each
  /// hoster has from the moment the release is opened (`ai/upload_images.md`).
  /// A hoster with none of the release's images is an empty bar: the bar is the
  /// share of those images this hoster has, and it has none, so it shows none.
  /// Whether there is anything left to do is what the count next to it says. A
  /// release with no images at all does not reach this row; the section shows
  /// the placeholder instead.
  Widget _hosterRow(
    Hoster hoster,
    SettingsController settings,
    AppLocalizations l10n,
    ThemeData theme,
    ProgressController progress,
  ) {
    // The numbers for this hoster: the shared state while its part of the run
    // is going, otherwise what `images.json` holds for it. Both are the same
    // measure, so a bar does not move when a run starts.
    final entry = progress.entryFor(
      widget.release.directoryPath,
      RunKind.upload,
      hoster: hoster.name,
    );
    final counters = _controller.progress()[hoster.name]!;
    final done = entry?.done ?? counters.done;
    final total = entry?.total ?? counters.total;
    final canRun = _canRun(hoster, settings);

    final checkbox = Checkbox(
      value: canRun && _selected.contains(hoster.name),
      // Inactive while the credential this hoster needs is missing, with the
      // tooltip saying where to set it. A hoster that cannot run is not part of
      // the run.
      onChanged: canRun
          ? (value) => setState(() {
              if (value == true) {
                _selected.add(hoster.name);
              } else {
                _selected.remove(hoster.name);
              }
            })
          : null,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        HosterIcon(assetPath: hoster.iconAsset),
        const SizedBox(width: 8),
        if (canRun)
          checkbox
        else
          Tooltip(message: l10n.hosterApiKeyRequired, child: checkbox),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(hoster.name, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 4),
              LinearProgressIndicator(value: total == 0 ? 0 : done / total),
              const SizedBox(height: 4),
              Text(
                l10n.progressCounter(done, total),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The words the placeholder says: what has to happen first. A switch, like
  /// the other per-type rules. Only the pack names the kind its run can write
  /// on its own, because a run over a pack can be asked to write only the
  /// screenlist (`ai/video_pack.md` §5). The other types keep the wording that
  /// names screenshots, which for the two photoset types and the image folder
  /// is not what the gate requires.
  String _placeholderText(AppLocalizations l10n) =>
      switch (widget.release.releaseType) {
        ReleaseType.videoPack => l10n.uploadNeedsScreenlistsFirst,
        ReleaseType.singleVideo ||
        ReleaseType.photosetPack ||
        ReleaseType.singlePhotoset ||
        ReleaseType.imageFolderUpload => l10n.uploadNeedsImagesFirst,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    // Watched, not read: the checkbox for a hoster that needs a credential
    // changes when the value changes, and `SettingsController` is the
    // Listenable that says it did. The runs state is watched for the same
    // reason here: the bars show what a run reports.
    final settings = context.watch<SettingsController>();
    final progress = context.watch<ProgressController>();

    return capSectionWidth(
      Column(
        key: const ValueKey('uploadSection'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(title: l10n.uploadSectionTitle),
          const SizedBox(height: 12),
          // A release that does not have the images a run here could upload
          // says what has to happen first instead of listing hosters with empty
          // bars.
          if (!_hasImages)
            Text(_placeholderText(l10n), style: theme.textTheme.bodySmall)
          else
            for (final hoster in hosters) ...[
              _hosterRow(hoster, settings, l10n, theme, progress),
              const SizedBox(height: 8),
            ],
          // The Upload button follows the hoster progress bars. It is not drawn
          // when there is nothing to upload, the same as the list is not drawn.
          if (_hasImages) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: _uploadButton(l10n, settings, progress),
            ),
          ],
        ],
      ),
    );
  }

  /// Disabled while a run is going, which is the state's answer rather than a
  /// field of this widget: the run belongs to the release, so a section built
  /// again while a run it had started is still going says the same thing the
  /// section that started it says.
  Widget _uploadButton(
    AppLocalizations l10n,
    SettingsController settings,
    ProgressController progress,
  ) {
    return FilledButton(
      onPressed:
          progress.isRunning(widget.release.directoryPath, RunKind.upload)
          ? null
          : () => _upload(l10n, settings),
      child: Text(l10n.uploadButton),
    );
  }
}
