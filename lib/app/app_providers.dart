import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:window_manager/window_manager.dart';

import '../feature/main_menu_controller.dart';
import '../feature/message/message_store.dart';
import '../feature/progress/progress_controller.dart';
import '../feature/recent_releases/recent_releases_controller.dart';
import '../feature/recent_releases/recent_releases_store.dart';
import '../feature/release/release_open_controller.dart';
import '../feature/release/release_store.dart';
import '../feature/screenshots/images_store.dart';
import '../feature/settings/secret_store.dart';
import '../feature/settings/settings_controller.dart';
import '../feature/settings/settings_store.dart';
import '../feature/system_check/system_check_controller.dart';
import '../feature/tab/tab_close_controller.dart';
import '../feature/tab/tab_manager.dart';
import '../feature/window/window_controller.dart';
import '../feature/window/window_gateway.dart';
import '../feature/window/window_record_store.dart';
import '../service/fonts/font_store.dart';
import '../service/launcher/path_opener.dart';
import '../service/launcher/url_opener.dart';
import '../service/logging/debug_text_log.dart';
import '../service/logging/tool_log.dart';

import '../service/native_tools/ffprobe.dart';
import '../service/native_tools/ffmpeg.dart';
import '../service/native_tools/mkbrr.dart';
import '../service/native_tools/mtn.dart';
import '../service/native_tools/tool_locator.dart';
import '../service/native_tools/tool_runner.dart';
import '../service/native_tools/uptooda.dart';
import '../service/network/image_downloader.dart';
import '../service/network/pornolab_client.dart';
import '../service/network/stash_client.dart';
import '../service/photosets/converter.dart';
import '../service/photosets/directory_reader.dart';
import '../service/photosets/photoset_scanner.dart';
import '../service/photosets/zip_reader.dart';
import '../service/stashdb/domain_map.dart';
import '../service/template/template_renderer.dart';
import '../service/template/template_store.dart';
import '../service/tracker/tracker_config_store.dart';
import '../service/videos/image_generator.dart';
import '../service/videos/video_scanner.dart';

/// Composition root: the whole object graph is built here. A new feature adds
/// one entry to this list; `app.dart` does not change.
List<SingleChildWidget> appProviders() => [
  // Where a tool comes from: the app bundle first, then PATH. The install step
  // puts each bundled tool in a directory of its own next to the app
  // executable, so the directory the app runs from is the bundle.
  Provider<ToolLocator>(
    create: (_) => ToolLocator(
      bundleDirectory: Directory(p.dirname(Platform.resolvedExecutable)),
      pathVariable: Platform.environment['PATH'] ?? '',
      isWindows: Platform.isWindows,
    ),
  ),

  // The tool log, `<release_dir>/_rp_logs/`. `ToolRunner` writes it.
  Provider<ToolLog>(create: (_) => ToolLog()),

  Provider<ToolRunner>(
    create: (context) => ToolRunner(
      locator: context.read<ToolLocator>(),
      log: context.read<ToolLog>(),
    ),
  ),

  Provider<Ffmpeg>(
    create: (context) => Ffmpeg(runner: context.read<ToolRunner>()),
  ),

  Provider<Ffprobe>(
    create: (context) => Ffprobe(runner: context.read<ToolRunner>()),
  ),

  Provider<Mtn>(create: (context) => Mtn(runner: context.read<ToolRunner>())),

  // The tool the app ships, because its upload scripts are the modified ones.
  Provider<Uptooda>(
    create: (context) => Uptooda(runner: context.read<ToolRunner>()),
  ),

  // The other tool the app ships. It is not on PATH, so it is resolved from the
  // bundle only (`ai/bundled_native_tools.md`).
  Provider<Mkbrr>(
    create: (context) => Mkbrr(runner: context.read<ToolRunner>()),
  ),

  // The credential store. The plugin instance is built here rather than inside
  // the store, so the store builds no dependency of its own (rule 4). It is the
  // settings feature's store, and the System Check page's store check reads it
  // too, so the entry is above the page that uses it.
  Provider<SecretStore>(
    create: (_) => PluginSecretStore(storage: FlutterSecureStorage()),
  ),

  // The System Check tab. It is app-level, so it is a provider entry like the
  // recent list. `ToolRunner` needs a directory to write the tool log to, and
  // outside a release there is no release directory, so the check's calls are
  // logged under the app data directory; the function is given here, the same
  // reason `SettingsStore` is given one. The platform is read here and passed
  // to the controller, the same reason `ToolLocator`'s is read here, so the
  // Linux-only part of the page can be tested on a machine that is not Linux.
  Provider<SystemCheckController>(
    create: (context) => SystemCheckController(
      ffmpeg: context.read<Ffmpeg>(),
      ffprobe: context.read<Ffprobe>(),
      mtn: context.read<Mtn>(),
      uptooda: context.read<Uptooda>(),
      mkbrr: context.read<Mkbrr>(),
      appDirectory: getApplicationSupportDirectory,
      secretStore: context.read<SecretStore>(),
      log: context.read<ToolLog>(),
      isLinux: Platform.isLinux,
    ),
  ),

  // The only network user. Provider closes the client when the scope ends.
  Provider<HttpClient>(
    create: (_) => HttpClient(),
    dispose: (_, client) => client.close(),
  ),

  Provider<ImageDownloader>(
    create: (context) => ImageDownloader(client: context.read<HttpClient>()),
  ),

  // StashDB, over the same client. The API key is not a dependency of the
  // client: the widget reads it from the settings and passes it to the call, so
  // the client does not hold a value that can change while the app is open.
  Provider<StashClient>(
    create: (context) => StashClient(client: context.read<HttpClient>()),
  ),

  // The domains the StashDB import writes in a form of its own, from the
  // bundled asset. The asset bundle is passed in rather than read as
  // `rootBundle` inside the service, for the same reason `TemplateStore` is
  // given it.
  Provider<DomainMap>(create: (_) => DomainMap(bundle: rootBundle)),

  // The plain text copy of the same calls, for reading a run against the site
  // by hand (`ai/uploading_draft.md` §8). It writes nothing unless the app was
  // started with `--unsafe-verbose-tracker-logging`, so a normal run has only
  // the app's log. The flag is read by the service itself, as rule 10 records
  // for the flags read in `main()`. It is a separate service so that the
  // decision to write is one place and the call sites stay with the client that
  // makes the calls.
  Provider<DebugTextLog>(create: (_) => DebugTextLog()),

  // PornoLab, over the same client, for the Upload draft section
  // (`ai/uploading_draft.md`). The cookie is not a dependency of the client for
  // the same reason the API key is not one. This is the first stateful service
  // in the app: the form token it caches is the app's session on the site
  // rather than something a release owns, so it is one instance for the whole
  // app.
  Provider<PornolabClient>(
    create: (context) => HttpPornolabClient(
      client: context.read<HttpClient>(),
      log: context.read<ToolLog>(),
      debug: context.read<DebugTextLog>(),
    ),
  ),

  // Opening a path with the handler the OS uses for it — a folder in the file
  // manager, a file in the application registered for its type — for the link
  // the Torrent section shows next to the path and for the three buttons the
  // editor's heading has (`ai/torrents.md`, `ai/pornolab_upload.md` §11).
  Provider<PathOpener>(create: (_) => const PathOpener()),

  // Opening a link in the browser the OS uses, for the draft link the Upload
  // draft section shows and for the topic link the editor's heading opens
  // (`ai/uploading_draft.md` §5). The second use of url_launcher, after
  // `PathOpener`.
  Provider<UrlOpener>(create: (_) => const UrlOpener()),

  Provider<ReleaseStore>(create: (_) => ReleaseStore()),

  // The images.json tracking file for the Screenshots section.
  Provider<ImagesStore>(create: (_) => ImagesStore()),

  // The scan that reads the picked folder (`ai/photoset_pack.md` §4). The
  // readers are the containers it can read; the archive reader is the second
  // one, so the scan does not change when a format is added.
  Provider<PhotosetScanner>(
    create: (_) => PhotosetScanner(
      readers: [const DirectoryPhotosetReader(), const ZipPhotosetReader()],
    ),
  ),

  // The run that turns a photoset pack into the other form
  // (`ai/photoset_pack.md` §11). It holds nothing between two items, so there
  // is no state here to build: the entry is the service itself.
  Provider<PhotosetConverter>(create: (_) => const PhotosetConverter()),

  // The scan that reads the picked folder for a video pack (`ai/video_pack.md`
  // §4). It is the filesystem walk plus the probe the app already has; there is
  // no container format here to put behind a reader interface.
  Provider<VideoScanner>(
    create: (context) => VideoScanner(probe: context.read<Ffprobe>()),
  ),

  // The font the app ships, materialised into the app data directory so the
  // tool can open it by path (`ai/bundled_native_tools.md`). The asset bundle
  // and the directory are passed in for the same reason `TemplateStore` and
  // `SettingsStore` are.
  Provider<FontStore>(
    create: (_) => FontStore(
      bundle: rootBundle,
      appDirectory: getApplicationSupportDirectory,
    ),
  ),

  // The rules that write the images (`ai/doc.md` §2). It is the
  // three tools the app already provides; the feature controllers call it per
  // item and record what it wrote.
  Provider<ImageGenerator>(
    create: (context) => ImageGenerator(
      ffmpeg: context.read<Ffmpeg>(),
      ffprobe: context.read<Ffprobe>(),
      mtn: context.read<Mtn>(),
      fonts: context.read<FontStore>(),
    ),
  ),

  // The description templates and styles (`ai/description_template.md`). The
  // asset bundle is passed in rather than read as `rootBundle` inside the
  // service, so the service reads no static. It is the framework's own bundle,
  // so it is not disposed.
  Provider<TemplateStore>(create: (_) => TemplateStore(bundle: rootBundle)),

  Provider<TemplateRenderer>(create: (_) => const TemplateRenderer()),

  // The message.txt file the Message section writes.
  Provider<MessageStore>(create: (_) => MessageStore()),

  // The app settings, `settings.json` in the app data directory (`ai/doc.md`
  // §7): the app's first app-level state. `path_provider` is async, so the
  // store is given the function that resolves the directory instead of
  // resolving it itself.
  Provider<SettingsStore>(
    create: (_) => SettingsStore(appDirectory: getApplicationSupportDirectory),
  ),

  // The recent releases list, `recent_releases.json` in the same app data
  // directory. It is not a field inside settings.json: settings are the user's
  // choices, this is a record of what happened (`ai/recent_releases.md` §2).
  Provider<RecentReleasesStore>(
    create: (_) =>
        RecentReleasesStore(appDirectory: getApplicationSupportDirectory),
  ),

  // The tracker rules, `tracker_config.json` in the same app data directory
  // (`ai/doc.md` §7). The read happens on the first use, at the point the
  // Torrent feature builds a create call, and its answer is kept for the life
  // of the app, so a change to the file is what the next start uses.
  Provider<TrackerConfigStore>(
    create: (_) =>
        TrackerConfigStore(appDirectory: getApplicationSupportDirectory),
  ),

  // The credential store. The plugin instance is built here rather than inside
  // the store, so the store builds no dependency of its own (rule 4).
  // The credential store itself is the entry above, where the System Check page
  // can read it.

  // The second Listenable in the app, recorded as a deviation in `ai/doc.md`
  // §4: the app language is read by `AppRoot`, and what the app shows cannot
  // change unless something notifies.
  ChangeNotifierProvider<SettingsController>(
    create: (context) {
      final controller = SettingsController(
        store: context.read<SettingsStore>(),
        secretStore: context.read<SecretStore>(),
        homeDirectory: _homeDirectory(),
        pathContext: p.context,
        client: context.read<PornolabClient>(),
        appDirectory: getApplicationSupportDirectory,
      );

      // The first frames use the defaults, and the stored values apply when the
      // read completes.
      unawaited(controller.load());

      return controller;
    },
  ),

  // The tab state. It was the only Listenable in the app; `SettingsController`
  // is the second, `RecentReleasesController` the third and
  // `ProgressController` the fourth, all recorded as deviations in `ai/doc.md`
  // §4.
  ChangeNotifierProvider<TabManager>(create: (_) => TabManager()),

  // The runs that are going. It is app-level state because the widget that
  // shows it is not the widget that starts a run: a tab's page is thrown away
  // when another tab is selected, so progress held by a page would be gone by
  // the time the user comes back (`ai/doc.md` §2).
  ChangeNotifierProvider<ProgressController>(
    create: (_) => ProgressController(),
  ),

  // The recent list. It is app-level state shown in a table, so it notifies —
  // the same reason `SettingsController` does (`ai/recent_releases.md` §7).
  ChangeNotifierProvider<RecentReleasesController>(
    create: (context) {
      final controller = RecentReleasesController(
        store: context.read<RecentReleasesStore>(),
        tabManager: context.read<TabManager>(),
      );

      // The startup read, then the tab the app opens at startup as the first
      // tab. Opening a tab is a side effect, so it is the controller's, not
      // `app.dart`'s (rule 8).
      unawaited(controller.start());

      return controller;
    },
  ),

  // The window. It has no widget and shows nothing, so the entries here are
  // the whole feature (`ai/doc.md` §4): the record is written at the point the
  // close flow decides the app is closing for real and at the window's events —
  // its size changing, and its state changing. The runners apply the record
  // before the window is created; the app asks the window for a size at the one
  // point where the window may be at a size the record does not hold, the
  // un-maximize.
  //
  // The gateway is the plugin seam, the same reason `SecretStore` is one, and
  // the plugin instance is read here for the same reason its instance is.
  Provider<WindowGateway>(
    create: (_) => PluginWindowGateway(windowManager: windowManager),
  ),

  // `window_size.txt` in the same app data directory. It is not a field inside
  // settings.json, because settings are the user's choices and this is a record
  // of what the window was (`ai/doc.md` §7). The Linux and Windows runners read
  // the same file before they create the window.
  Provider<WindowRecordStore>(
    create: (_) =>
        WindowRecordStore(appDirectory: getApplicationSupportDirectory),
  ),

  // Nothing is read here at startup, because the app does not apply the record.
  // This entry is the shape of the other controllers': the close flow is what
  // calls it. Registering the state-change callback here is where the
  // feature's wiring is, because the controller has no widget to register it
  // in — the same deviation rule 2 already records for it.
  Provider<WindowController>(
    create: (context) {
      final controller = WindowController(
        store: context.read<WindowRecordStore>(),
        gateway: context.read<WindowGateway>(),
      );

      context.read<WindowGateway>().addEventListener(controller.record);

      return controller;
    },
  ),

  Provider<TabCloseController>(
    create: (context) => TabCloseController(
      store: context.read<ReleaseStore>(),
      tabManager: context.read<TabManager>(),
      recentReleases: context.read<RecentReleasesController>(),
    ),
  ),

  Provider<ReleaseOpenController>(
    create: (context) =>
        ReleaseOpenController(store: context.read<ReleaseStore>()),
  ),

  Provider<MainMenuController>(
    create: (context) => MainMenuController(
      tabManager: context.read<TabManager>(),
      releaseOpenController: context.read<ReleaseOpenController>(),
      tabCloseController: context.read<TabCloseController>(),
      recentReleases: context.read<RecentReleasesController>(),
    ),
  ),
];

/// The user's home, for expanding a `~` in a stored path. This is the one place
/// that reads the environment — the same kind of exception as `rootBundle`: a
/// top-level the OS owns, read here so the controller does not build a
/// dependency of its own.
String _homeDirectory() =>
    Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '';
