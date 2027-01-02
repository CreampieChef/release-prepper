import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import 'package:release_prepper/feature/message/message_controller.dart';
import 'package:release_prepper/feature/message/message_store.dart';
import 'package:release_prepper/feature/message/screenshot_layout.dart';
import 'package:release_prepper/feature/progress/progress_controller.dart';
import 'package:release_prepper/feature/progress/run_kind.dart';
import 'package:release_prepper/feature/release/release.dart';
import 'package:release_prepper/feature/release/release_editor.dart';
import 'package:release_prepper/feature/release/release_editor_controller.dart';
import 'package:release_prepper/feature/release/release_fields.dart';
import 'package:release_prepper/feature/release/release_store.dart';
import 'package:release_prepper/feature/release/release_type.dart';
import 'package:release_prepper/feature/release/tracker.dart';
import 'package:release_prepper/feature/screenshots/images.dart';
import 'package:release_prepper/feature/screenshots/images_store.dart';
import 'package:release_prepper/feature/section_title.dart';
import 'package:release_prepper/feature/settings/secret_store.dart';
import 'package:release_prepper/feature/settings/settings.dart';
import 'package:release_prepper/feature/settings/settings_controller.dart';
import 'package:release_prepper/feature/settings/settings_store.dart';
import 'package:release_prepper/feature/tab/tab_manager.dart';
import 'package:release_prepper/feature/tab/tab_navigation.dart';
import 'package:release_prepper/l10n/app_localizations.dart';
import 'package:release_prepper/service/launcher/path_opener.dart';
import 'package:release_prepper/service/launcher/url_opener.dart';
import 'package:release_prepper/service/logging/tool_log.dart';
import 'package:release_prepper/service/native_tools/ffmpeg.dart';
import 'package:release_prepper/service/native_tools/ffprobe.dart';
import 'package:release_prepper/service/native_tools/media_info.dart';
import 'package:release_prepper/service/native_tools/mkbrr.dart';
import 'package:release_prepper/service/native_tools/mtn.dart';
import 'package:release_prepper/service/native_tools/tool_runner.dart';
import 'package:release_prepper/service/native_tools/uptooda.dart';
import 'package:release_prepper/service/network/image_downloader.dart';
import 'package:release_prepper/service/network/pornolab_client.dart';
import 'package:release_prepper/service/network/stash_client.dart';
import 'package:release_prepper/service/photosets/converter.dart';
import 'package:release_prepper/service/photosets/directory_reader.dart';
import 'package:release_prepper/service/photosets/photoset_scanner.dart';
import 'package:release_prepper/service/stashdb/domain_map.dart';
import 'package:release_prepper/service/template/template_renderer.dart';
import 'package:release_prepper/service/template/template_store.dart';
import 'package:release_prepper/service/torrent/torrent_path.dart';
import 'package:release_prepper/service/tracker/tracker_config_store.dart';
import 'package:release_prepper/service/videos/image_generator.dart';
import 'package:release_prepper/service/videos/video_scanner.dart';

import 'fake_pornolab_client.dart';
import 'fake_tool_log.dart';
import 'test_fields.dart';
import 'test_font_store.dart';
import 'test_photo.dart';
import 'test_runner.dart';
import 'test_waits.dart';

// The editor also draws the Upload section's hoster icons, and those are
// `Image` widgets too, so a test that looks at one of the boxes has to look
// past them. A box shows a file from disk, so a `FileImage` is what identifies
// the image a box shows.
Finder boxImage() => find.byWidgetPredicate(
  (widget) => widget is Image && widget.image is FileImage,
);

// The poster box and the video box are the same widget, so a test that looks at
// one has to say which one it means; an empty box draws its own icon, so the
// box is found through it.
Finder videoBox(WidgetTester tester) => find.ancestor(
  of: find.byIcon(Icons.smart_display_outlined),
  matching: find.byType(AspectRatio),
);

// The editor renders the Message section, so every test that builds it has to
// provide its dependencies. The bundle answers with nothing, so the section
// shows an empty box: none of these tests reach the Generate button, and the
// Message behaviour is in `test/message_section_test.dart`. A test that does
// reach it — the one about the rows a refused generation marks, which this
// widget draws — gives a bundle with a template. The editor draws the panel at
// the bottom of the rail and the sections read the runs state for their rows,
// so every test that builds the editor provides it. None of these tests start a
// run; the state and the panel are tested in
// `test/progress_controller_test.dart` and `test/progress_panel_test.dart`. A
// test that wants the state to hold a run gives the one it reads.
List<SingleChildWidget> progressProviders([ProgressController? progress]) => [
  progress == null
      ? ChangeNotifierProvider<ProgressController>(
          create: (_) => ProgressController(),
        )
      : ChangeNotifierProvider<ProgressController>.value(value: progress),
];

List<SingleChildWidget> messageProviders([AssetBundle? bundle]) => [
  Provider<TemplateStore>(
    create: (_) => TemplateStore(bundle: bundle ?? _EmptyBundle()),
  ),
  Provider<TemplateRenderer>(create: (_) => const TemplateRenderer()),
  Provider<MessageStore>(create: (_) => MessageStore()),
];

// The editor renders the StashDB section, so every test that builds it provides
// its dependencies too. The client answers with nothing, the settings hold no
// key and the bundle has no mapping, so none of these tests reach the Fetch
// button; the Stash behaviour is in `test/stash_section_test.dart`.
List<SingleChildWidget> stashProviders() => [
  Provider<StashClient>(create: (_) => _FakeStashClient()),
  Provider<DomainMap>(create: (_) => DomainMap(bundle: _EmptyBundle())),
  ChangeNotifierProvider<SettingsController>(
    create: (_) => SettingsController(
      store: _FakeSettingsStore(),
      secretStore: _FakeSecretStore(),
      homeDirectory: '',
      pathContext: p.context,
      client: FakePornolabClient(),
      appDirectory: () async => Directory.systemTemp,
    ),
  ),
];

// The editor renders the Upload draft section, so every test that builds it has
// to provide its client and the launcher the draft link uses. The client
// answers with nothing and the settings hold no credentials, so none of these
// tests reach the Upload button or the link; the draft behaviour is in
// `test/draft_section_test.dart`. The same launcher is what the heading's
// buttons call, so a test that presses one gives the fake that says what the
// handler answered.
List<SingleChildWidget> draftProviders({UrlOpener? urlOpener}) => [
  Provider<PornolabClient>(create: (_) => FakePornolabClient()),
  Provider<UrlOpener>(create: (_) => urlOpener ?? const UrlOpener()),
];

// The Screenshots section and the Video pack section build their controllers
// from the generator, so every test that builds the editor has to provide it.
// It is the same test runner the tools these tests already provide, so a call
// through it is a call through the same fake. None of these tests reach a
// Generate button; the generation behaviour is in `test/screenshots_test.dart`
// and `test/video_pack_test.dart`.
List<SingleChildWidget> imageGeneratorProviders() => [
  Provider<ImageGenerator>(
    create: (context) => ImageGenerator(
      ffmpeg: context.read<Ffmpeg>(),
      ffprobe: context.read<Ffprobe>(),
      mtn: context.read<Mtn>(),
      fonts: testFontStore(),
    ),
  ),
];

// The editor renders the Torrent section, so every test that builds it has to
// provide its tool, the opener its link and the heading's buttons use, and the
// rules store its runs read. The test runner resolves nothing, so a call
// through the tool says it is not present, and the test binding has no OS
// handler, so an opener answers with what the test gives it. The store is
// pointed at the temp directory, as the tests point it elsewhere, and none of
// these tests reach the Create button, so nothing reads it; the torrent
// behaviour is in `test/torrent_section_test.dart`.
List<SingleChildWidget> torrentProviders({PathOpener? pathOpener}) => [
  Provider<Mkbrr>(create: (_) => Mkbrr(runner: testRunner())),
  Provider<PathOpener>(create: (_) => pathOpener ?? const PathOpener()),
  Provider<TrackerConfigStore>(
    create: (_) =>
        TrackerConfigStore(appDirectory: () async => Directory.systemTemp),
  ),
];

// The two openers call the OS handlers, which the test binding cannot answer
// for. A fake answers with the result the test gives and records what each call
// asked for.
class _FakePathOpener extends PathOpener {
  _FakePathOpener(this.result);

  final OpenPathResult result;

  final calls = <String>[];

  @override
  Future<OpenPathResult> open(String path) async {
    calls.add(path);

    return result;
  }
}

class _FakeUrlOpener extends UrlOpener {
  _FakeUrlOpener(this.result);

  final OpenUrlResult result;

  final calls = <String>[];

  @override
  Future<OpenUrlResult> open(String url) async {
    calls.add(url);

    return result;
  }
}

class _FakeStashClient implements StashClient {
  @override
  HttpClient get client => HttpClient();

  @override
  Future<StashResult> findScene({
    required String sceneId,
    required String apiKey,
  }) async => const StashFailure(StashFailureKind.noApiKey);
}

class _FakeSecretStore implements SecretStore {
  @override
  Future<Map<String, String>> readAll() async => {};

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> delete(String key) async {}
}

class _FakeSettingsStore implements SettingsStore {
  @override
  Future<Directory> Function() get appDirectory =>
      () async => Directory.systemTemp;

  @override
  Future<String> filePath() async => 'settings.json';

  @override
  Future<Settings> load() async => Settings.defaults();

  @override
  Future<void> save(Settings settings) async {}
}

class _EmptyBundle extends AssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      throw Exception('missing asset: $key');
}

// A bundle that answers with one template, for the test that reaches the
// Generate button. The style is the one the renderer reads, so the answer is
// the same as the real one.
class _FakeBundle extends AssetBundle {
  _FakeBundle(this.template);

  final String template;

  @override
  Future<ByteData> load(String key) async {
    if (key.endsWith('.style')) {
      return ByteData.sublistView(utf8.encode('text = {content}'));
    }

    return ByteData.sublistView(utf8.encode(template));
  }
}

void main() {
  // A release as the app builds it: the item is the file the user picked, so
  // its path is the filename (`ai/release_structure.md` §2). No source means no
  // item.
  Release testRelease(
    String directoryPath, {
    String source = '/home/user/videos',
    FieldValues? fields,
  }) => Release(
    name: 'x',
    directoryPath: directoryPath,
    tracker: Tracker.pornolab,
    releaseType: ReleaseType.singleVideo,
    source: source,
    fields: fields ?? FieldValues(),
    items: source.isEmpty
        ? []
        : [
            ReleaseItem(
              path: p.basename(source),
              type: itemTypeVideo,
              fields: FieldValues(),
            ),
          ],
  );

  // A photoset pack as the app builds it: the source is the folder the user
  // picked and the items are what the scan writes, so a new pack has none.
  Release testPackRelease(String directoryPath, {String source = ''}) =>
      Release(
        name: 'x',
        directoryPath: directoryPath,
        tracker: Tracker.pornolab,
        releaseType: ReleaseType.photosetPack,
        source: source,
        fields: FieldValues(),
        items: [],
      );

  // A video pack as the app builds it: the source is the folder the user picked
  // and the items are what the scan writes, so a new pack has none.
  Release testVideoPackRelease(String directoryPath, {String source = ''}) =>
      Release(
        name: 'x',
        directoryPath: directoryPath,
        tracker: Tracker.pornolab,
        releaseType: ReleaseType.videoPack,
        source: source,
        fields: FieldValues(),
        items: [],
      );

  // A single photoset as the app builds it: the source is the folder the user
  // picked and it is the item itself, so a new one has no items until the scan
  // runs.
  Release testSinglePhotosetRelease(
    String directoryPath, {
    String source = '',
  }) => Release(
    name: 'x',
    directoryPath: directoryPath,
    tracker: Tracker.pornolab,
    releaseType: ReleaseType.singlePhotoset,
    source: source,
    fields: FieldValues(),
    items: [],
  );

  // An image folder as the app builds it: the source is the folder the user
  // picked and it is the item itself, so a new one has no items until the scan
  // runs.
  Release testImageFolderRelease(String directoryPath, {String source = ''}) =>
      Release(
        name: 'x',
        directoryPath: directoryPath,
        tracker: Tracker.pornolab,
        releaseType: ReleaseType.imageFolderUpload,
        source: source,
        fields: FieldValues(),
        items: [],
      );

  // The editor with the providers its sections read.
  Future<void> openEditor(
    WidgetTester tester,
    Release release, {
    // The bundle the Message section reads. The default is the empty one
    // above, so a test that does not generate is not also about a template.
    AssetBundle? messageBundle,
    // The tool the poster path calls. The default is the test runner, which
    // resolves nothing, so a test that writes a poster has to give the fake.
    Ffmpeg? ffmpeg,
    // The same for the download a pasted link goes through: the default client
    // answers with nothing under the test binding, so a test that reaches the
    // poster path through a link has to give the fake.
    ImageDownloader? downloader,
    // The two openers the heading's buttons call. The defaults are the real
    // ones, which answer with a failure under the test binding, so a test that
    // presses a button gives the fake.
    UrlOpener? urlOpener,
    PathOpener? pathOpener,
    // The tab record the editor reports the dirty flag to. The default is a
    // manager with the tab the release has in it, and that tab is the id the
    // widget is built with, so a test that reads the flag gives the manager it
    // reads.
    TabManager? tabManager,
    // The runs state the panel and the sections read. A test that wants a run
    // to be in it gives the one it will read; otherwise the editor gets its
    // own.
    ProgressController? progress,
    bool useTabNavigation = false,
  }) async {
    final tabs = tabManager ?? TabManager();
    final tabId = tabs.addReleaseEditor(release);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ...progressProviders(progress),
          Provider<ReleaseStore>(create: (_) => ReleaseStore()),
          ChangeNotifierProvider<TabManager>(create: (_) => tabs),
          Provider<ImagesStore>(create: (_) => ImagesStore()),
          Provider<ToolLog>(create: (_) => FakeToolLog()),
          ...messageProviders(messageBundle),
          ...stashProviders(),
          ...draftProviders(urlOpener: urlOpener),
          ...torrentProviders(pathOpener: pathOpener),
          Provider<Uptooda>(create: (_) => Uptooda(runner: testRunner())),
          Provider<Ffprobe>(create: (_) => Ffprobe(runner: testRunner())),
          Provider<Ffmpeg>(
            create: (_) => ffmpeg ?? Ffmpeg(runner: testRunner()),
          ),
          Provider<Mtn>(create: (_) => Mtn(runner: testRunner())),
          ...imageGeneratorProviders(),
          Provider<ImageDownloader>(
            create: (_) => downloader ?? ImageDownloader(client: HttpClient()),
          ),
          Provider<PhotosetScanner>(
            create: (_) =>
                PhotosetScanner(readers: [const DirectoryPhotosetReader()]),
          ),
          Provider<PhotosetConverter>(create: (_) => const PhotosetConverter()),
          Provider<VideoScanner>(
            create: (context) => VideoScanner(probe: context.read<Ffprobe>()),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: useTabNavigation
                ? Column(
                    children: [
                      Expanded(
                        child: TabNavigation(
                          child: ReleaseEditor(release: release, tabId: tabId),
                        ),
                      ),
                    ],
                  )
                : ReleaseEditor(release: release, tabId: tabId),
          ),
        ),
      ),
    );
  }

  testWidgets(
    'single video has a sticky navigation rail capped to the window',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 300);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testRelease('/tmp/x'), useTabNavigation: true);
      await tester.pumpAndSettle();

      final navigation = find.byKey(const ValueKey('singleVideoNavigation'));
      final content = find.byKey(const ValueKey('releaseEditorContent'));
      final navigationScroll = tester.state<ScrollableState>(
        find.descendant(of: navigation, matching: find.byType(Scrollable)),
      );
      final contentController = PrimaryScrollController.maybeOf(
        tester.element(content),
      )!;

      expect(
        find.byKey(const ValueKey('singleVideoNavigationList')),
        findsOneWidget,
      );
      for (final target in [
        'releaseInfo',
        'video',
        'screenshots',
        'upload',
        'message',
        'torrent',
        'draft',
      ]) {
        expect(
          find.byKey(ValueKey('singleVideoNavigation-$target')),
          findsOneWidget,
        );
      }

      expect(
        tester.getRect(navigation).height,
        lessThanOrEqualTo(300),
        reason: 'the rail cannot be taller than the content area',
      );
      expect(navigationScroll.position.maxScrollExtent, greaterThan(0));
      expect(contentController.position.pixels, 0);

      await tester.tap(
        find.byKey(const ValueKey('singleVideoNavigation-message')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(contentController.position.pixels, greaterThan(0));
      await tester.pumpAndSettle();
      final message = tester.getRect(
        find.byKey(const ValueKey('messageSection')),
      );
      final contentRect = tester.getRect(content);
      expect(message.top, closeTo(contentRect.top, 0.5));

      await tester.tap(
        find.byKey(const ValueKey('singleVideoNavigation-releaseInfo')),
      );
      await tester.pumpAndSettle();
      expect(
        contentController.position.pixels,
        lessThan(contentController.position.maxScrollExtent),
      );
    },
  );

  testWidgets('the video pack has its own navigation rail', (tester) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testVideoPackRelease('/tmp/x'));

    expect(find.byKey(const ValueKey('videoPackNavigation')), findsOneWidget);
    expect(find.byKey(const ValueKey('singleVideoNavigation')), findsNothing);
    expect(find.byKey(const ValueKey('releaseEditorContent')), findsOneWidget);
  });

  // The image folder has a rail like the other types, because the panel at the
  // bottom of the rail is where a run is shown, and the run this type can be
  // asked for is its copy (`ai/image_folder_upload.md` §5,
  // `ai/progress_runs.md`). The panel is pinned: the rows of the rail scroll,
  // the run does not scroll away with them.
  testWidgets(
    'the image folder has a rail, with the panel pinned at its bottom',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1.0;

      final progress = ProgressController();
      addTearDown(progress.dispose);

      progress.report('/tmp/x', RunKind.imageCopy, done: 1, total: 3);

      await openEditor(
        tester,
        testImageFolderRelease('/tmp/x'),
        progress: progress,
      );

      final rail = find.byKey(const ValueKey('imageFolderNavigation'));

      expect(rail, findsOneWidget);

      // The rail lists the rows the page has, with the same words the sections
      // title themselves with (`ai/doc.md` §2).
      for (final label in ['Images', 'Message']) {
        expect(
          find.descendant(of: rail, matching: find.text(label)),
          findsOneWidget,
        );
      }

      final panel = find.descendant(
        of: rail,
        matching: find.byKey(const ValueKey('progressPanel')),
      );

      expect(panel, findsOneWidget);
      expect(
        find.descendant(of: panel, matching: find.text('Image copy')),
        findsOneWidget,
      );

      // The panel is below the list of rows, and the list is what scrolls, so a
      // long rail does not push the run off the page.
      expect(
        tester.getRect(panel).top,
        greaterThan(
          tester
              .getRect(find.byKey(const ValueKey('imageFolderNavigationList')))
              .bottom,
        ),
      );

      expect(
        find.descendant(of: rail, matching: find.byType(Scrollable)),
        findsOneWidget,
      );
    },
  );

  testWidgets('video pack sections and navigation use the same order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testVideoPackRelease('/tmp/x'));

    final navigationRects = <Rect>[
      for (final label in [
        'Release Info',
        'Source folder',
        'Videos and screenshots',
        'Upload images',
        'Message',
        'Torrent',
        'Upload draft to tracker',
      ])
        tester.getRect(
          find.descendant(
            of: find.byKey(const ValueKey('videoPackNavigationList')),
            matching: find.text(label),
          ),
        ),
    ];
    for (var i = 1; i < navigationRects.length; i++) {
      expect(
        navigationRects[i].top,
        greaterThan(navigationRects[i - 1].bottom),
      );
    }

    final lastLeftField = tester.getRect(
      find.byKey(const ValueKey('genreTags')),
    );
    final lastRightField = tester.getRect(
      find.byKey(const ValueKey('additionalInfo')),
    );
    final source = tester.getRect(
      find.byKey(const ValueKey('sourceFolderSection')),
    );
    final videos = tester.getRect(
      find.byKey(const ValueKey('videoPackSection')),
    );
    final upload = tester.getRect(find.byKey(ValueKey('uploadSection')));
    final message = tester.getRect(find.byKey(ValueKey('messageSection')));
    final torrent = tester.getRect(find.byKey(ValueKey('torrentSection')));
    final draft = tester.getRect(find.byKey(ValueKey('draftSection')));

    expect(source.top, greaterThan(lastLeftField.bottom));
    expect(source.top, greaterThan(lastRightField.bottom));
    expect(videos.top, greaterThan(source.bottom));
    expect(upload.top, greaterThan(videos.bottom));
    expect(message.top, greaterThan(upload.bottom));
    expect(torrent.top, greaterThan(message.bottom));
    expect(draft.top, greaterThan(torrent.bottom));
    expect(find.byKey(const ValueKey('screenshotsSection')), findsNothing);
    expect(
      find.byKey(const ValueKey('videoPackNavigation-screenshots')),
      findsNothing,
    );
  });

  testWidgets('video pack navigation scrolls to a section', (tester) async {
    tester.view.physicalSize = const Size(1200, 300);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(
      tester,
      testVideoPackRelease('/tmp/x'),
      useTabNavigation: true,
    );
    await tester.pumpAndSettle();

    final navigation = find.byKey(const ValueKey('videoPackNavigation'));
    final content = find.byKey(const ValueKey('releaseEditorContent'));
    final navigationScroll = tester.state<ScrollableState>(
      find.descendant(of: navigation, matching: find.byType(Scrollable)),
    );
    final contentController = PrimaryScrollController.maybeOf(
      tester.element(content),
    )!;

    expect(
      find.byKey(const ValueKey('videoPackNavigationList')),
      findsOneWidget,
    );
    for (final target in [
      'releaseInfo',
      'sourceFolder',
      'video',
      'upload',
      'message',
      'torrent',
      'draft',
    ]) {
      expect(
        find.byKey(ValueKey('videoPackNavigation-$target')),
        findsOneWidget,
      );
    }

    expect(tester.getRect(navigation).height, lessThanOrEqualTo(300));
    expect(navigationScroll.position.maxScrollExtent, greaterThan(0));

    navigationScroll.position.jumpTo(navigationScroll.position.maxScrollExtent);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('videoPackNavigation-message')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    final message = tester.getRect(
      find.byKey(const ValueKey('messageSection')),
    );
    final contentRect = tester.getRect(content);
    expect(message.top, greaterThanOrEqualTo(contentRect.top));
    expect(message.bottom, lessThanOrEqualTo(contentRect.bottom));
    expect(contentController.position.pixels, greaterThan(0));
  });

  testWidgets('single video sections and navigation use the same order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testRelease('/tmp/x'));

    final navigationRects = <Rect>[
      for (final label in [
        'Release Info',
        'Video',
        'Screenshots',
        'Upload images',
        'Message',
        'Torrent',
        'Upload draft to tracker',
      ])
        tester.getRect(
          find.descendant(
            of: find.byKey(const ValueKey('singleVideoNavigationList')),
            matching: find.text(label),
          ),
        ),
    ];
    for (var i = 1; i < navigationRects.length; i++) {
      expect(
        navigationRects[i].top,
        greaterThan(navigationRects[i - 1].bottom),
      );
    }

    final videoPath = tester.getRect(
      find
          .ancestor(of: find.byKey(sourceRowKey), matching: find.byType(Row))
          .first,
    );
    final screenshots = tester.getRect(
      find.byKey(const ValueKey('screenshotsSection')),
    );
    final upload = tester.getRect(find.byKey(ValueKey('uploadSection')));
    final message = tester.getRect(find.byKey(ValueKey('messageSection')));
    final torrent = tester.getRect(find.byKey(ValueKey('torrentSection')));
    final draft = tester.getRect(find.byKey(ValueKey('draftSection')));

    expect(screenshots.top, greaterThan(videoPath.bottom));
    expect(upload.top, greaterThan(screenshots.bottom));
    expect(message.top, greaterThan(upload.bottom));
    expect(torrent.top, greaterThan(message.bottom));
    expect(draft.top, greaterThan(torrent.bottom));
  });

  // The two photoset types are one feature, so they share the navigation rail:
  //
  // the same key for both, the same rows, and the same order, and the same word
  //
  // for the section showing the pictures, because that word is the shared one
  // the
  //
  // app uses for a release's pictures (`ai/picking.md` §7, `ai/doc.md` §2). The
  //
  // pack lists one row more, for the list it is the type that has, and the row
  // is
  //
  // in the order the page stacks the sections. The checks are one helper
  // because a
  //
  // test opens one release: the editor builds its field list once in
  // `initState`,
  //
  // so a second `openEditor` in the same test reads the form the first one
  // built.
  Future<void> checkPhotosetOrder(
    WidgetTester tester,
    Release release, {
    bool hasList = false,
  }) async {
    await openEditor(tester, release);

    expect(find.byKey(const ValueKey('photosetNavigation')), findsOneWidget);
    expect(find.byKey(const ValueKey('singleVideoNavigation')), findsNothing);
    expect(find.byKey(const ValueKey('videoPackNavigation')), findsNothing);
    expect(find.byKey(const ValueKey('releaseEditorContent')), findsOneWidget);

    final rail = find.byKey(const ValueKey('photosetNavigationList'));
    final navigationRects = <Rect>[
      for (final label in [
        'Release Info',
        'Source folder',
        if (hasList) 'Photoset List',
        'Screenshots',
        'Upload images',
        'Message',
        'Torrent',
        'Upload draft to tracker',
      ])
        tester.getRect(find.descendant(of: rail, matching: find.text(label))),
    ];
    for (var i = 1; i < navigationRects.length; i++) {
      expect(
        navigationRects[i].top,
        greaterThan(navigationRects[i - 1].bottom),
      );
    }

    // The rail's rows are in the order the page stacks the sections, so the two
    //
    // cannot disagree about where the images section is.
    final lastLeftField = tester.getRect(
      find.byKey(const ValueKey('genreTags')),
    );
    final lastRightField = tester.getRect(
      find.byKey(const ValueKey('additionalInfo')),
    );
    final source = tester.getRect(
      find.byKey(const ValueKey('sourceFolderSection')),
    );
    final section = tester.getRect(
      find.byKey(const ValueKey('photosetSection')),
    );
    final upload = tester.getRect(find.byKey(ValueKey('uploadSection')));
    final message = tester.getRect(find.byKey(ValueKey('messageSection')));
    final torrent = tester.getRect(find.byKey(ValueKey('torrentSection')));
    final draft = tester.getRect(find.byKey(ValueKey('draftSection')));

    expect(source.top, greaterThan(lastLeftField.bottom));
    expect(source.top, greaterThan(lastRightField.bottom));

    if (hasList) {
      final list = tester.getRect(
        find.byKey(const ValueKey('photosetListSection')),
      );

      expect(list.top, greaterThan(source.bottom));
      expect(section.top, greaterThan(list.bottom));
    } else {
      // One set is nothing to list, so the type has no list to place
      // (`ai/picking.md` §7).
      expect(find.byKey(const ValueKey('photosetListSection')), findsNothing);
      expect(section.top, greaterThan(source.bottom));
    }

    expect(upload.top, greaterThan(section.bottom));
    expect(message.top, greaterThan(upload.bottom));
    expect(torrent.top, greaterThan(message.bottom));
    expect(draft.top, greaterThan(torrent.bottom));
  }

  testWidgets('photoset pack sections and navigation use the same order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await checkPhotosetOrder(tester, testPackRelease('/tmp/x'), hasList: true);
  });

  testWidgets('single photoset sections and navigation use the same order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await checkPhotosetOrder(tester, testSinglePhotosetRelease('/tmp/x'));
  });

  // The run is asked for at the end of the section whose rows it writes, below
  //
  // the values it counted, as the Screenshots section asks for its run below
  // the
  //
  // values it controls (`ai/picking.md` §7, `ai/doc.md` §2). One helper, called
  //
  // from one test per type, for the same reason as `checkPhotosetOrder`.
  Future<void> checkScanIsTheLastRow(
    WidgetTester tester,
    Release release,
  ) async {
    await openEditor(tester, release);

    final source = find.byKey(const ValueKey('sourceFolderSection'));

    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('photosetScanButton')),
        matching: source,
      ),
      findsOneWidget,
    );

    final lastCounted = tester.getRect(
      find.byKey(const ValueKey('totalPhotoCount')),
    );
    final button = tester.getRect(
      find.descendant(
        of: source,
        matching: find.byKey(const ValueKey('photosetScanButton')),
      ),
    );

    expect(button.top, greaterThan(lastCounted.bottom));

    // The button is the width an action is drawn at, at the left of the row,
    // and not the width the section gives it (`ai/doc.md` §2). The section is
    // capped at 1000 px in this test, so a stretched button would read as that
    // wide rather than as an action.
    expect(button.width, equals(SectionTitle.actionMinWidth));
    expect(button.left, closeTo(tester.getRect(source).left, 0.5));
  }

  testWidgets('the pack asks for its scan at the end of the source section', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await checkScanIsTheLastRow(tester, testPackRelease('/tmp/x'));
  });

  testWidgets(
    'the single photoset asks for its scan at the end of the source section',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      await checkScanIsTheLastRow(tester, testSinglePhotosetRelease('/tmp/x'));
    },
  );

  // The row for the images section scrolls the page to the widget it names,
  // which is the target the rail holds for it (`ai/doc.md` §2).
  testWidgets('photoset navigation scrolls to the photoset section', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 300);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testPackRelease('/tmp/x'), useTabNavigation: true);
    await tester.pumpAndSettle();

    final navigation = find.byKey(const ValueKey('photosetNavigation'));
    final content = find.byKey(const ValueKey('releaseEditorContent'));
    final navigationScroll = tester.state<ScrollableState>(
      find.descendant(of: navigation, matching: find.byType(Scrollable)),
    );
    final contentController = PrimaryScrollController.maybeOf(
      tester.element(content),
    )!;

    expect(
      find.byKey(const ValueKey('photosetNavigationList')),
      findsOneWidget,
    );
    for (final target in [
      'releaseInfo',
      'sourceFolder',
      'photosets',
      'upload',
      'message',
      'torrent',
      'draft',
    ]) {
      expect(
        find.byKey(ValueKey('photosetNavigation-$target')),
        findsOneWidget,
      );
    }

    expect(tester.getRect(navigation).height, lessThanOrEqualTo(300));
    expect(navigationScroll.position.maxScrollExtent, greaterThan(0));

    await tester.tap(
      find.byKey(const ValueKey('photosetNavigation-photosets')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    final section = tester.getRect(
      find.byKey(const ValueKey('photosetSection')),
    );
    final contentRect = tester.getRect(content);
    expect(section.top, greaterThanOrEqualTo(contentRect.top));
    expect(contentController.position.pixels, greaterThan(0));
  });

  testWidgets(
    'single video release info starts with one centered poster slot',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testRelease('/tmp/x'));

      final slot = tester.getRect(find.byKey(const ValueKey('posterSlot')));
      final viewport = tester.getRect(
        find.byKey(const ValueKey('releaseEditorContent')),
      );
      final image = tester.getRect(
        find.descendant(
          of: find.byKey(const ValueKey('posterSlot')),
          matching: find.byType(AspectRatio),
        ),
      );
      final labelRow = tester.getRect(
        find.descendant(
          of: find.byKey(const ValueKey('posterSlot')),
          matching: find.ancestor(
            of: find.text('Poster image'),
            matching: find.byWidgetPredicate(
              (widget) => widget is SizedBox && widget.height == 48,
            ),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('secondPosterSlot')), findsNothing);
      expect(find.byKey(const ValueKey('addPosterButton')), findsOneWidget);
      expect(slot.center.dx, closeTo(viewport.center.dx, 0.5));
      expect(slot.width, lessThan(viewport.width));
      expect(slot.height, lessThanOrEqualTo(2000 * 0.35 + 56));
      expect(image.height, lessThanOrEqualTo(2000 * 0.35));
      expect(labelRow.width, closeTo(image.width, 0.5));
      expect(labelRow.left, closeTo(image.left, 0.5));
    },
  );

  testWidgets('video pack release info uses the stacked poster layout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testVideoPackRelease('/tmp/x'));

    final slot = tester.getRect(find.byKey(const ValueKey('posterSlot')));
    final viewport = tester.getRect(
      find.byKey(const ValueKey('releaseEditorContent')),
    );
    final image = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('posterSlot')),
        matching: find.byType(AspectRatio),
      ),
    );
    final firstField = tester.getRect(
      find.byKey(const ValueKey('subsiteAndSite')),
    );

    expect(find.byKey(const ValueKey('secondPosterSlot')), findsNothing);
    expect(find.byKey(const ValueKey('addPosterButton')), findsOneWidget);
    expect(slot.center.dx, closeTo(viewport.center.dx, 0.5));
    expect(slot.width, lessThan(viewport.width));
    expect(slot.bottom, lessThan(firstField.top));
    expect(image.height, lessThanOrEqualTo(2000 * 0.35));

    await tester.tap(find.byKey(const ValueKey('addPosterButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('secondPosterSlot')), findsOneWidget);
  });

  testWidgets('single video stacked columns start their fields together', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testRelease('/tmp/x'));

    final stash = tester.getRect(find.byKey(const ValueKey('stashSection')));
    final first = tester.getRect(find.byKey(const ValueKey('videoTitle')));
    final second = tester.getRect(find.byKey(const ValueKey('videoQuality')));
    final description = tester.getRect(
      find.byKey(const ValueKey('description')),
    );

    expect(second.top, closeTo(stash.top, 0.5));
    expect(first.top, greaterThan(stash.bottom));
    expect(description.left, greaterThan(first.right));
  });

  testWidgets('video pack stacked columns start their fields together', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testVideoPackRelease('/tmp/x'));

    final first = tester.getRect(find.byKey(const ValueKey('subsiteAndSite')));
    final second = tester.getRect(find.byKey(const ValueKey('description')));

    expect(second.top, closeTo(first.top, 0.5));
    expect(first.right, lessThan(second.left));
  });

  testWidgets('video pack can add more than two poster placeholders', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testVideoPackRelease('/tmp/x'));

    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const ValueKey('addPosterButton')));
      await tester.pumpAndSettle();
    }

    expect(find.byKey(const ValueKey('posterSlot')), findsOneWidget);
    expect(find.byKey(const ValueKey('secondPosterSlot')), findsOneWidget);
    expect(find.byKey(const ValueKey('posterSlot-3')), findsOneWidget);
    expect(find.byKey(const ValueKey('posterSlot-4')), findsOneWidget);
    expect(find.byKey(const ValueKey('addPosterButton')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('removeSecondPosterButton')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('secondPosterSlot')), findsNothing);
    expect(find.byKey(const ValueKey('posterSlot-3')), findsOneWidget);
    expect(find.byKey(const ValueKey('posterSlot-4')), findsOneWidget);
  });

  testWidgets('plus adds a second poster slot and its trashcan removes it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testRelease('/tmp/x'));
    await tester.tap(find.byKey(const ValueKey('addPosterButton')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('secondPosterSlot')), findsOneWidget);

    final first = tester.getRect(find.byKey(const ValueKey('posterSlot')));
    final second = tester.getRect(
      find.byKey(const ValueKey('secondPosterSlot')),
    );
    final secondImage = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('secondPosterSlot')),
        matching: find.byType(AspectRatio),
      ),
    );
    final secondLabelRow = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('secondPosterSlot')),
        matching: find.ancestor(
          of: find.text('Poster image'),
          matching: find.byWidgetPredicate(
            (widget) => widget is SizedBox && widget.height == 48,
          ),
        ),
      ),
    );
    final firstField = tester.getRect(find.byKey(ValueKey('videoTitle')));
    final secondField = tester.getRect(find.byKey(ValueKey('description')));

    expect(first.height, lessThanOrEqualTo(2000 * 0.35 + 56));
    expect(second.height, lessThanOrEqualTo(2000 * 0.35 + 56));
    expect(secondImage.height, lessThanOrEqualTo(2000 * 0.35));
    expect(secondLabelRow.width, closeTo(secondImage.width, 0.5));
    expect(secondLabelRow.left, closeTo(secondImage.left, 0.5));
    expect(first.left, closeTo(firstField.left, 0.5));
    expect(second.left, closeTo(secondField.left, 0.5));
    expect(first.bottom, lessThan(firstField.top));
    expect(second.bottom, lessThan(secondField.top));
    expect(
      tester.getRect(find.byKey(ValueKey('description'))).left,
      greaterThan(firstField.right),
    );
    final quality = tester.getRect(find.byKey(ValueKey('videoQuality')));
    final description = tester.getRect(find.byKey(ValueKey('description')));
    expect(quality.top, lessThan(description.top));
    expect(quality.left, closeTo(description.left, 0.5));

    await tester.tap(find.byKey(const ValueKey('removeSecondPosterButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('secondPosterSlot')), findsNothing);
    expect(find.byKey(const ValueKey('addPosterButton')), findsOneWidget);
  });

  testWidgets('single video sections keep their width and section caps', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testRelease('/tmp/x'));

    final content = tester.getRect(
      find.byKey(const ValueKey('releaseEditorContent')),
    );
    final releaseInfoBottom = tester
        .getRect(find.byKey(const ValueKey('additionalInfo')))
        .bottom;
    final video = tester.getRect(find.byKey(ValueKey('fileSize')));
    final quality = tester.getRect(find.byKey(ValueKey('videoQuality')));
    final description = tester.getRect(find.byKey(ValueKey('description')));
    final path = tester.getRect(
      find
          .ancestor(of: find.byKey(sourceRowKey), matching: find.byType(Row))
          .first,
    );
    final thumbnail = tester.getRect(videoBox(tester));
    expect(video.top, greaterThan(releaseInfoBottom));
    expect(video.left, greaterThan(thumbnail.right));
    expect(quality.top, lessThan(description.top));
    expect(quality.left, closeTo(description.left, 0.5));
    expect(path.width, closeTo(content.width - 48, 0.5));
    expect(path.top, greaterThan(thumbnail.bottom));
    expect(path.top, greaterThan(video.bottom));

    for (final key in [
      'screenshotsSection',
      'messageSection',
      'draftSection',
    ]) {
      final section = tester.getRect(find.byKey(ValueKey(key)));
      expect(section.width, closeTo(content.width - 48, 0.5));
      expect(section.left, closeTo(content.left + 24, 0.5));
      expect(section.top, greaterThan(releaseInfoBottom));
    }

    for (final key in ['uploadSection', 'torrentSection']) {
      final section = tester.getRect(find.byKey(ValueKey(key)));
      expect(section.width, closeTo(1000, 0.5));
      expect(section.left, closeTo(content.left + 24, 0.5));
      expect(section.top, greaterThan(releaseInfoBottom));
    }
  });

  // A poster record, because the record is what says where the image is
  // (`ai/release_structure.md` §4). Real IO, so the caller runs it in runAsync.
  // No URLs by default, because a test that looks at the box is not about the
  // upload; a test that reaches the Generate button has to say the poster is
  // on the poster hoster, because that is what the generation gate reads.
  Future<void> writePosterRecord(
    String directoryPath, {
    Map<String, Map<String, String>> urls = const {},
  }) => ImagesStore().save(
    directoryPath,
    ImagesManifest(
      images: [
        ImageRecord(
          item: null,
          kind: ImageKind.poster,
          file: '_rp_poster.jpg',
          urls: urls,
        ),
      ],
    ),
  );

  // The editor gives every field a key, so a test finds it by the field name
  // rather than by its position in the form, which the two columns change.
  TextField fieldOf(WidgetTester tester, String name) =>
      tester.widget<TextField>(
        find.descendant(
          of: find.byKey(ValueKey(name)),
          matching: find.byType(TextField),
        ),
      );

  // The titles are read from the editor's State, and a pump reuses the State of
  // a widget that is in the same place, so a test cannot open two release types
  // in one run.
  Future<List<String>> titlesOf(WidgetTester tester, Release release) async {
    await openEditor(tester, release);

    return find
        .byKey(const ValueKey('columnTitle'))
        .evaluate()
        .map((element) => (element.widget as Text).data!)
        .toList();
  }

  // A scan and a pick run on another isolate and write files, so a test that
  // clicks one can only wait for it inside `runAsync`, where the event loop is
  // real, and with a bound: a fixed delay is what fails when the whole suite
  // runs at once (`test/test_waits.dart`). What these tests wait for is a state
  // rather than a widget, because the states are what the runs reach: Pick
  // being enabled is the end of a scan, and what the Upload section shows is
  // the end of the notice a pick sent. A run that never reaches it is the
  // failure this test is about, so it reports the bound rather than passing by
  // luck.

  // Pick is disabled until a scan has run, so its button being enabled is the
  // end of the scan.
  bool pickEnabled(WidgetTester tester) {
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey('photosetPickButton')),
    );

    return button.onPressed != null;
  }

  // Real file IO cannot be awaited inside a widget test: the test body runs in
  // a fake-async zone, so an IO completion never arrives. Every disk access
  // here goes through tester.runAsync.
  testWidgets('a picked date is written into its field', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final release = testRelease('/tmp/x', fields: FieldValues());

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ...progressProviders(),
          Provider<ReleaseStore>(create: (_) => ReleaseStore()),
          ChangeNotifierProvider<TabManager>(create: (_) => TabManager()),
          Provider<ImagesStore>(create: (_) => ImagesStore()),
          ...messageProviders(),
          ...stashProviders(),
          ...draftProviders(),
          ...torrentProviders(),
          Provider<Uptooda>(create: (_) => Uptooda(runner: testRunner())),
          Provider<Ffprobe>(create: (_) => Ffprobe(runner: testRunner())),
          Provider<Ffmpeg>(create: (_) => Ffmpeg(runner: testRunner())),
          Provider<Mtn>(create: (_) => Mtn(runner: testRunner())),
          ...imageGeneratorProviders(),
          Provider<ImageDownloader>(
            create: (_) => ImageDownloader(client: HttpClient()),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReleaseEditor(release: release, tabId: 'tab-1'),
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Choose date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(fieldOf(tester, 'productionDate').controller?.text, isNotEmpty);
  });

  testWidgets(
    'the form fills from the manifest, marks the tab dirty, and saves',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      final directory = Directory.systemTemp.createTempSync(
        'release_prepper_test',
      );
      final store = ReleaseStore();

      await tester.runAsync(() async {
        await File(p.join(directory.path, 'release.json')).writeAsString(
          jsonEncode({
            'schema': schemaVersion,
            'tracker': 'pornolab',
            'releaseType': 'singleVideo',
            'source': '/home/user/videos',
            'fields': {
              'videoTitle': 'Loaded title',
              'productionDate': '2024-05-06',
            },
            'items': [
              {'path': 'movie.mp4', 'type': 'video', 'fields': {}},
            ],
          }),
        );
      });

      late final Release release;

      await tester.runAsync(() async {
        release = await store.load(directory.path);
      });

      final tabManager = TabManager();
      final tabId = tabManager.addReleaseEditor(release);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ...progressProviders(),
            Provider<ReleaseStore>(create: (_) => store),
            ChangeNotifierProvider<TabManager>(create: (_) => tabManager),
            Provider<ImagesStore>(create: (_) => ImagesStore()),
            ...messageProviders(),
            ...stashProviders(),
            ...draftProviders(),
            ...torrentProviders(),
            Provider<Uptooda>(create: (_) => Uptooda(runner: testRunner())),
            Provider<Ffprobe>(create: (_) => Ffprobe(runner: testRunner())),
            Provider<Ffmpeg>(create: (_) => Ffmpeg(runner: testRunner())),
            Provider<Mtn>(create: (_) => Mtn(runner: testRunner())),
            ...imageGeneratorProviders(),
            Provider<ImageDownloader>(
              create: (_) => ImageDownloader(client: HttpClient()),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ReleaseEditor(release: release, tabId: tabId),
            ),
          ),
        ),
      );

      expect(fieldOf(tester, 'videoTitle').controller?.text, 'Loaded title');
      expect(fieldOf(tester, 'productionDate').controller?.text, '2024-05-06');

      expect(tabManager.tabs.single.hasUnsavedChanges, isFalse);

      await tester.enterText(
        find.byKey(const ValueKey('videoTitle')),
        'Edited title',
      );
      await tester.pump();

      expect(tabManager.tabs.single.hasUnsavedChanges, isTrue);

      late final Map<String, dynamic> saved;

      await tester.runAsync(() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyS);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyS);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

        // The save is real IO, and its end is the flag being cleared, which the
        // controller does after the write returns. Waiting for the file instead
        // would be satisfied half way through the write, before the flag is
        // cleared, so the wait is on the end of the save.
        await waitUntil(
          tester,
          () => !tabManager.tabs.single.hasUnsavedChanges,
          'the save clearing the tab flag',
        );

        saved = jsonDecode(
          File(p.join(directory.path, 'release.json')).readAsStringSync(),
        ) as Map<String, dynamic>;
      });

      expect(saved['fields']['videoTitle'], 'Edited title');

      // The record is the shape `release.json` writes
      // (`ai/release_structure.md`), and the path the user picked is part of
      // it, so saving writes it too.
      expect(saved['schema'], schemaVersion);
      expect(saved['source'], '/home/user/videos');
      expect(saved['items'], [
        {'path': 'movie.mp4', 'type': 'video', 'fields': {}},
      ]);

      expect(tabManager.tabs.single.hasUnsavedChanges, isFalse);

      directory.deleteSync(recursive: true);
    },
  );

  // The scene link is a field, so a manifest holds it like any other field
  // value. Its row is the Stash row at the top of the form's left column, and
  // that widget keys its own input, so the field name is not a key in the form.
  testWidgets('the scene link a manifest holds is what the Stash input shows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );
    final store = ReleaseStore();

    await tester.runAsync(() async {
      await File(p.join(directory.path, 'release.json')).writeAsString(
        jsonEncode({
          'schema': schemaVersion,
          'tracker': 'pornolab',
          'releaseType': 'singleVideo',
          'source': '/home/user/videos',
          'fields': {'sceneUrl': 'https://stashdb.org/scenes/abc'},
          'items': [],
        }),
      );
    });

    late final Release release;

    await tester.runAsync(() async {
      release = await store.load(directory.path);
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ...progressProviders(),
          Provider<ReleaseStore>(create: (_) => store),
          ChangeNotifierProvider<TabManager>(create: (_) => TabManager()),
          Provider<ImagesStore>(create: (_) => ImagesStore()),
          ...messageProviders(),
          ...stashProviders(),
          ...draftProviders(),
          ...torrentProviders(),
          Provider<Uptooda>(create: (_) => Uptooda(runner: testRunner())),
          Provider<Ffprobe>(create: (_) => Ffprobe(runner: testRunner())),
          Provider<Ffmpeg>(create: (_) => Ffmpeg(runner: testRunner())),
          Provider<Mtn>(create: (_) => Mtn(runner: testRunner())),
          ...imageGeneratorProviders(),
          Provider<ImageDownloader>(
            create: (_) => ImageDownloader(client: HttpClient()),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReleaseEditor(release: release, tabId: 'tab-1'),
          ),
        ),
      ),
    );

    expect(
      tester
          .widget<TextFormField>(find.byKey(const ValueKey('stashSceneInput')))
          .controller
          ?.text,
      'https://stashdb.org/scenes/abc',
    );
    expect(find.byKey(const ValueKey('sceneUrl')), findsNothing);

    directory.deleteSync(recursive: true);
  });

  // Items 8, 9, 11, 12, 13 and 16 of ai/release_editor.md are filled from the
  // movie file, so they are read-only.
  testWidgets('the fields ffprobe fills are read-only', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final release = testRelease('/tmp/x', fields: FieldValues());

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ...progressProviders(),
          Provider<ReleaseStore>(create: (_) => ReleaseStore()),
          ChangeNotifierProvider<TabManager>(create: (_) => TabManager()),
          Provider<ImagesStore>(create: (_) => ImagesStore()),
          ...messageProviders(),
          ...stashProviders(),
          ...draftProviders(),
          ...torrentProviders(),
          Provider<Uptooda>(create: (_) => Uptooda(runner: testRunner())),
          Provider<Ffprobe>(create: (_) => Ffprobe(runner: testRunner())),
          Provider<Ffmpeg>(create: (_) => Ffmpeg(runner: testRunner())),
          Provider<Mtn>(create: (_) => Mtn(runner: testRunner())),
          ...imageGeneratorProviders(),
          Provider<ImageDownloader>(
            create: (_) => ImageDownloader(client: HttpClient()),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReleaseEditor(release: release, tabId: 'tab-1'),
          ),
        ),
      ),
    );

    for (final field in singleVideoFieldList.fields) {
      // A field whose row is another widget's is edited there: the scene link
      // is the Stash row, and its input is keyed by the widget, not by the
      // field name.
      if (!field.hasFormRow) {
        expect(find.byKey(ValueKey(field.name)), findsNothing);
        continue;
      }

      expect(
        fieldOf(tester, field.name).readOnly,
        field.filledByApp,
        reason: field.name,
      );
    }
  });

  // Item 16: the model stores the byte count, and the field shows it in a
  // human-friendly form as well. A manifest holds the byte count, so a release
  // opened from disk shows the same text as one the probe just read.
  testWidgets(
    'the size field shows the byte count formatted, and the model keeps '
    'the bytes',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      final directory = Directory.systemTemp.createTempSync(
        'release_prepper_test',
      );
      final store = ReleaseStore();

      await tester.runAsync(() async {
        await File(p.join(directory.path, 'release.json')).writeAsString(
          jsonEncode({
            'schema': schemaVersion,
            'tracker': 'pornolab',
            'releaseType': 'singleVideo',
            'source': '/home/user/videos',
            'fields': {'fileSize': '10200000000'},
            'items': [],
          }),
        );
      });

      late final Release release;

      await tester.runAsync(() async {
        release = await store.load(directory.path);
      });

      final tabManager = TabManager();
      final tabId = tabManager.addReleaseEditor(release);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ...progressProviders(),
            Provider<ReleaseStore>(create: (_) => store),
            ChangeNotifierProvider<TabManager>(create: (_) => tabManager),
            Provider<ImagesStore>(create: (_) => ImagesStore()),
            ...messageProviders(),
            ...stashProviders(),
            ...draftProviders(),
            ...torrentProviders(),
            Provider<Uptooda>(create: (_) => Uptooda(runner: testRunner())),
            Provider<Ffprobe>(create: (_) => Ffprobe(runner: testRunner())),
            Provider<Ffmpeg>(create: (_) => Ffmpeg(runner: testRunner())),
            Provider<Mtn>(create: (_) => Mtn(runner: testRunner())),
            ...imageGeneratorProviders(),
            Provider<ImageDownloader>(
              create: (_) => ImageDownloader(client: HttpClient()),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ReleaseEditor(release: release, tabId: tabId),
            ),
          ),
        ),
      );

      expect(
        fieldOf(tester, 'fileSize').controller?.text,
        '9.5 GiB (10200000000 bytes)',
      );
      expect(
        release.fields.value('fileSize'),
        '10200000000',
        reason: 'the value that is saved is the byte count, not the text shown',
      );

      directory.deleteSync(recursive: true);
    },
  );

  // The same field filled by the probe goes through the single write path, so
  // the model gets the byte count and the field shows the derived text.
  testWidgets(
    'the size the probe reports is stored as bytes and shown formatted',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      final directory = Directory.systemTemp.createTempSync(
        'release_prepper_test',
      );
      final video = File(p.join(directory.path, 'movie.mp4'));
      video.writeAsStringSync('not a real video file');

      final fields = FieldValues();
      final release = testRelease(
        directory.path,
        source: video.path,
        fields: fields,
      );

      final probe = _FakeProbe(
        const MediaInfo(
          fileSize: '10200000000',
          duration: '',
          durationSeconds: null,
          videoType: '',
          videoFormat: '',
          videoStream: '',
          audioStream: '',
        ),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ...progressProviders(),
            Provider<ReleaseStore>(create: (_) => ReleaseStore()),
            ChangeNotifierProvider<TabManager>(create: (_) => TabManager()),
            Provider<ImagesStore>(create: (_) => ImagesStore()),
            ...messageProviders(),
            ...stashProviders(),
            ...draftProviders(),
            ...torrentProviders(),
            Provider<Uptooda>(create: (_) => Uptooda(runner: testRunner())),
            Provider<Ffprobe>(create: (_) => probe),
            Provider<Ffmpeg>(create: (_) => _FakeFfmpeg()),
            Provider<Mtn>(create: (_) => Mtn(runner: testRunner())),
            ...imageGeneratorProviders(),
            Provider<ImageDownloader>(
              create: (_) => ImageDownloader(client: HttpClient()),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ReleaseEditor(release: release, tabId: 'tab-1'),
            ),
          ),
        ),
      );

      await tester.runAsync(() async {
        await tester.enterText(find.byKey(sourceRowKey), video.path);
        await tester.testTextInput.receiveAction(TextInputAction.done);

        // The size is what the probe answers with, so the field shows it only
        // after the real read.
        await waitUntil(
          tester,
          () =>
              fieldOf(tester, 'fileSize').controller?.text ==
              '9.5 GiB (10200000000 bytes)',
          'the field showing the size the probe reported',
        );
      });

      expect(release.fields.value('fileSize'), '10200000000');
      expect(
        fieldOf(tester, 'fileSize').controller?.text,
        '9.5 GiB (10200000000 bytes)',
      );

      directory.deleteSync(recursive: true);
    },
  );

  // Typing must not be echoed back into the field. Writing the value the field
  // already shows moves the caret to the end and clears the IME composition,
  // which is what made typing stop after one character.
  testWidgets('typing keeps the caret where the user put it', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final release = testRelease('/tmp/x', fields: FieldValues());

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ...progressProviders(),
          Provider<ReleaseStore>(create: (_) => ReleaseStore()),
          ChangeNotifierProvider<TabManager>(create: (_) => TabManager()),
          Provider<ImagesStore>(create: (_) => ImagesStore()),
          ...messageProviders(),
          ...stashProviders(),
          ...draftProviders(),
          ...torrentProviders(),
          Provider<Uptooda>(create: (_) => Uptooda(runner: testRunner())),
          Provider<Ffprobe>(create: (_) => Ffprobe(runner: testRunner())),
          Provider<Ffmpeg>(create: (_) => Ffmpeg(runner: testRunner())),
          Provider<Mtn>(create: (_) => Mtn(runner: testRunner())),
          ...imageGeneratorProviders(),
          Provider<ImageDownloader>(
            create: (_) => ImageDownloader(client: HttpClient()),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReleaseEditor(release: release, tabId: 'tab-1'),
          ),
        ),
      ),
    );

    final field = find.byKey(const ValueKey('videoTitle'));
    await tester.showKeyboard(field);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'hello',
        selection: TextSelection.collapsed(offset: 5),
      ),
    );
    await tester.pump();

    // The user moves the caret into the middle of the word and types.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'heXllo',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    await tester.pump();

    final controller = fieldOf(tester, 'videoTitle').controller!;

    expect(controller.text, 'heXllo');
    expect(controller.selection, const TextSelection.collapsed(offset: 3));
  });

  // The link under the tag row. It is under the box rather than beside it, so
  // a line that takes several lines keeps its whole width, and the test says
  // the shape as well as the write. The line is read from the model and the
  // answer is written back through the single write path, so the row shows it,
  // the model holds it, and the tab becomes dirty as it would for a keystroke.
  testWidgets(
    'the link under the tag row writes the line in alphabetical order',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      final fields = FieldValues();
      fields.setValue('genreTags', 'solo, Battle , anal,');

      final tabManager = TabManager();

      await openEditor(
        tester,
        testRelease('/tmp/x', fields: fields),
        tabManager: tabManager,
      );

      final link = find.text('Sort and deduplicate tags');
      final box = tester.getRect(find.byKey(const ValueKey('genreTags')));

      // Below the box, not beside it: the box is as wide as the column.
      expect(link, findsOneWidget);
      expect(tester.getRect(link).top, greaterThanOrEqualTo(box.bottom));

      await tester.tap(link);
      await tester.pump();

      expect(
        fieldOf(tester, 'genreTags').controller?.text,
        'anal, Battle, solo',
      );
      expect(fields.value('genreTags'), 'anal, Battle, solo');
      expect(tabManager.tabs.single.hasUnsavedChanges, isTrue);
    },
  );

  // A line that is already in order is the same value, so nothing is written: a
  // control that changed nothing does not mark the tab dirty, the same rule as
  // writing a field the same value again.
  testWidgets(
    'the link under the tag row writes nothing for a line already in order',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      final fields = FieldValues();
      fields.setValue('genreTags', 'anal, solo');

      final tabManager = TabManager();

      await openEditor(
        tester,
        testRelease('/tmp/x', fields: fields),
        tabManager: tabManager,
      );

      await tester.tap(find.text('Sort and deduplicate tags'));
      await tester.pump();

      expect(fieldOf(tester, 'genreTags').controller?.text, 'anal, solo');
      expect(tabManager.tabs.single.hasUnsavedChanges, isFalse);
    },
  );

  // The user's scenario: the path is submitted, the tool writes the file, and
  // the box shows it. The box builds an image only for a file that is on disk,
  // because Flutter remembers a failed load for the same path — an image built
  // for a file that is not there stays empty even after the tool writes it.
  testWidgets('the thumbnail box shows the file the tool writes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );
    final video = File(p.join(directory.path, 'movie.mp4'));
    video.writeAsStringSync('not a real video file');

    final fields = FieldValues();
    final release = testRelease(
      directory.path,
      source: video.path,
      fields: fields,
    );

    final probe = _FakeProbe(
      const MediaInfo(
        fileSize: '',
        duration: '00:00:08',
        durationSeconds: 8,
        videoType: '',
        videoFormat: '',
        videoStream: '',
        audioStream: '',
      ),
    );
    final ffmpeg = _FakeFfmpeg();
    final downloader = _FakeDownloader(
      DownloadSuccess('', ContentType('image', 'jpeg')),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ...progressProviders(),
          Provider<ReleaseStore>(create: (_) => ReleaseStore()),
          ChangeNotifierProvider<TabManager>(create: (_) => TabManager()),
          Provider<ImagesStore>(create: (_) => ImagesStore()),
          ...messageProviders(),
          ...stashProviders(),
          ...draftProviders(),
          ...torrentProviders(),
          Provider<Uptooda>(create: (_) => Uptooda(runner: testRunner())),
          Provider<Ffprobe>(create: (_) => probe),
          Provider<Ffmpeg>(create: (_) => ffmpeg),
          Provider<Mtn>(create: (_) => Mtn(runner: testRunner())),
          ...imageGeneratorProviders(),
          Provider<ImageDownloader>(create: (_) => downloader),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReleaseEditor(release: release, tabId: 'tab-1'),
          ),
        ),
      ),
    );

    // Nothing is on disk yet, so the box shows no image.
    expect(boxImage(), findsNothing);

    // The controller reads the disk, which only completes outside the
    // fake-async zone, so the whole flow runs in runAsync.
    await tester.runAsync(() async {
      await tester.enterText(find.byKey(sourceRowKey), video.path);
      await tester.testTextInput.receiveAction(TextInputAction.done);

      // The box shows the image only when the file the tool wrote is on disk,
      // so that is the state the test waits for.
      await waitUntilFound(tester, boxImage());
    });

    expect(boxImage(), findsOneWidget);
    expect(
      (tester.widget<Image>(boxImage()).image as FileImage).file.path,
      p.join(directory.path, 'images/movie.mp4/_rp_thumbnail.jpg'),
      reason: 'the box shows the file the tool wrote',
    );

    directory.deleteSync(recursive: true);
  });

  // An empty video box says what it is missing, because the two empty cases are
  // different things: no video is picked, versus a video that is there with no
  // frame. Clicking the box does the same as the pick button on the source row,
  // because that is where the user is looking — the same shape the poster box
  // has.
  testWidgets(
    'the empty video box says no video is selected and can be clicked',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      final release = testRelease('/tmp/x', source: '', fields: FieldValues());

      await openEditor(tester, release);

      expect(find.text('No video selected'), findsOneWidget);
      expect(find.text('Click to choose a video.'), findsOneWidget);

      final well = tester.widget<InkWell>(
        find.descendant(of: videoBox(tester), matching: find.byType(InkWell)),
      );
      expect(
        well.onTap,
        isNotNull,
        reason: 'the box is the place the user is looking at',
      );

      // The poster box is not a box for a video, so it still says no image.
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.byIcon(Icons.image_outlined),
            matching: find.byType(AspectRatio),
          ),
          matching: find.text('No image selected'),
        ),
        findsOneWidget,
      );
    },
  );

  // A video that is there with no frame is not a video that is not there, so
  // the box says no image and does not invite the user to pick a file they have
  // already picked.
  testWidgets('a video with no frame says no image, not no video', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final release = testRelease(
      '/tmp/x',
      source: '/home/user/videos/movie.mp4',
      fields: FieldValues(),
    );

    await openEditor(tester, release);

    expect(
      find.descendant(
        of: videoBox(tester),
        matching: find.text('No image selected'),
      ),
      findsOneWidget,
    );
    expect(find.text('No video selected'), findsNothing);
    expect(
      find.text('Click to choose a video.'),
      findsNothing,
      reason: 'the video is already picked',
    );
  });

  // Clicking the box reaches the picker through the same method the button on
  // the source row uses, so the two cannot disagree about what a click does.
  // The picker is a plugin, so the test puts a fake platform in for the
  // duration of the test; what the pick then does — write the source, probe,
  // write the frame — is the path the test above covers.
  testWidgets('clicking the video box opens the picker', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final original = FilePickerPlatform.instance;
    final picker = _FakeFilePicker();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = original);

    final release = testRelease('/tmp/x', source: '', fields: FieldValues());

    await openEditor(tester, release);

    await tester.runAsync(() async {
      await tapInView(
        tester,
        find.descendant(of: videoBox(tester), matching: find.byType(InkWell)),
      );

      // The picker is asked on the real event loop, so the call is the state to
      // wait for.
      await waitUntil(tester, () => picker.calls == 1, 'the box being picked');
    });

    expect(
      picker.calls,
      1,
      reason: 'the box is the place the user is looking at',
    );
  });

  // The poster box shows the poster's UI thumbnail, and only for a file that is
  // on disk, for the same reason the thumbnail box does. A poster is usually
  // portrait, so it is fitted inside the box rather than cropped to it.
  testWidgets('the poster box shows nothing while no poster file is on disk', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final release = testRelease('/tmp/x', fields: FieldValues());

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ...progressProviders(),
          Provider<ReleaseStore>(create: (_) => ReleaseStore()),
          ChangeNotifierProvider<TabManager>(create: (_) => TabManager()),
          Provider<ImagesStore>(create: (_) => ImagesStore()),
          ...messageProviders(),
          ...stashProviders(),
          ...draftProviders(),
          ...torrentProviders(),
          Provider<Uptooda>(create: (_) => Uptooda(runner: testRunner())),
          Provider<Ffprobe>(create: (_) => Ffprobe(runner: testRunner())),
          Provider<Ffmpeg>(create: (_) => _FakeFfmpeg()),
          Provider<Mtn>(create: (_) => Mtn(runner: testRunner())),
          ...imageGeneratorProviders(),
          Provider<ImageDownloader>(
            create: (_) => ImageDownloader(client: HttpClient()),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReleaseEditor(release: release, tabId: 'tab-1'),
          ),
        ),
      ),
    );

    expect(boxImage(), findsNothing);
    expect(find.byTooltip('Choose image'), findsOneWidget);
    expect(find.byTooltip('Paste from URL'), findsOneWidget);
    expect(
      find.byTooltip('Remove image'),
      findsNothing,
      reason: 'there is no poster to remove',
    );
  });

  testWidgets('the poster box shows the poster file that is on disk', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    File(p.join(directory.path, '_rp_poster.jpg'))
        .writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);

    final release = testRelease(directory.path, fields: FieldValues());

    // The box shows the image its record points at, so the record has to be
    // there.
    await tester.runAsync(() => writePosterRecord(directory.path));

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ...progressProviders(),
          Provider<ReleaseStore>(create: (_) => ReleaseStore()),
          ChangeNotifierProvider<TabManager>(create: (_) => TabManager()),
          Provider<ImagesStore>(create: (_) => ImagesStore()),
          ...messageProviders(),
          ...stashProviders(),
          ...draftProviders(),
          ...torrentProviders(),
          Provider<Uptooda>(create: (_) => Uptooda(runner: testRunner())),
          Provider<Ffprobe>(create: (_) => Ffprobe(runner: testRunner())),
          Provider<Ffmpeg>(create: (_) => _FakeFfmpeg()),
          Provider<Mtn>(create: (_) => Mtn(runner: testRunner())),
          ...imageGeneratorProviders(),
          Provider<ImageDownloader>(
            create: (_) => ImageDownloader(client: HttpClient()),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReleaseEditor(release: release, tabId: 'tab-1'),
          ),
        ),
      ),
    );

    expect(boxImage(), findsOneWidget);

    final image = tester.widget<Image>(boxImage());
    expect(
      (image.image as FileImage).file.path,
      p.join(directory.path, '_rp_poster.jpg'),
    );
    expect(
      image.fit,
      BoxFit.contain,
      reason: 'a portrait poster is not cropped',
    );

    expect(find.byTooltip('Remove image'), findsOneWidget);

    // Removing it takes the file away, so the box shows nothing again. The file
    // going is the state to wait for, and the frame the wait pumps is what
    // shows the box without it.
    await tester.runAsync(() async {
      await tapInView(tester, find.byTooltip('Remove image'));

      await waitUntil(
        tester,
        () => !File(p.join(directory.path, '_rp_poster.jpg')).existsSync(),
        'the poster file being removed',
      );
    });

    expect(boxImage(), findsNothing);
    expect(
      File(p.join(directory.path, '_rp_poster.jpg')).existsSync(),
      isFalse,
    );

    // Removing the poster removes its record too, so the Upload section no
    // longer has an image that is not on disk.
    final manifest = await tester.runAsync(
      () => ImagesStore().load(directory.path),
    );
    expect(manifest!.of(ImageKind.poster), isEmpty);

    directory.deleteSync(recursive: true);
  });

  // The image cache is keyed by the file path, so a poster that replaces one
  // already shown would still be displayed as the image decoded from the file
  // the first time. The widget drops the cached image for the path it writes,
  // and the image is keyed with a generation that changes on every write so the
  // widget resolves against the now-empty cache. The test puts a real image in
  // the cache for the path, then lets the widget write over it, and checks both
  // halves.
  testWidgets('a poster written over one already shown is shown again', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );
    final posterPath = p.join(directory.path, '_rp_poster.jpg');

    // A real image, so the box decodes it and the cache keeps it.
    File(posterPath).writeAsBytesSync(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGM4kWIEAANWAV/oF4RSAAAAAElFTkSuQmCC',
      ),
    );

    final downloader = _FakeDownloader(
      DownloadSuccess('', ContentType('image', 'jpeg')),
    );

    final release = testRelease(directory.path, fields: FieldValues());

    // The box shows the image its record points at, so the record has to be
    // there.
    await tester.runAsync(() => writePosterRecord(directory.path));

    // The link the clipboard holds.
    final channel = SystemChannels.platform;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'Clipboard.getData'
          ? {'text': 'https://example.com/poster.jpg'}
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ...progressProviders(),
          Provider<ReleaseStore>(create: (_) => ReleaseStore()),
          ChangeNotifierProvider<TabManager>(create: (_) => TabManager()),
          Provider<ImagesStore>(create: (_) => ImagesStore()),
          ...messageProviders(),
          ...stashProviders(),
          ...draftProviders(),
          ...torrentProviders(),
          Provider<Uptooda>(create: (_) => Uptooda(runner: testRunner())),
          Provider<Ffprobe>(create: (_) => Ffprobe(runner: testRunner())),
          Provider<Ffmpeg>(create: (_) => _FakeFfmpeg()),
          Provider<Mtn>(create: (_) => Mtn(runner: testRunner())),
          ...imageGeneratorProviders(),
          Provider<ImageDownloader>(create: (_) => downloader),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReleaseEditor(release: release, tabId: 'tab-1'),
          ),
        ),
      ),
    );

    final provider = FileImage(File(posterPath));
    final sentinel = _SentinelCompleter();
    final cache = PaintingBinding.instance.imageCache;

    await tester.runAsync(() async {
      await tester.pumpAndSettle();

      final first = cache.putIfAbsent(provider, () => sentinel);
      expect(
        first,
        isNot(same(sentinel)),
        reason: 'the box put the image for that path in the cache',
      );

      final keyBefore = tester.widget<Image>(boxImage()).key;

      // The paste button returns when the write ends, so the cache and
      // generation assertions below run after the write (`ai/doc.md` §9).
      await tester.tap(find.byTooltip('Paste from URL'));
      await waitUntil(
        tester,
        () => find.byTooltip('Paste from URL').evaluate().isNotEmpty,
        'the paste write ending, which is the button working again',
      );

      // The fake tool writes a different image at the same path.
      expect(
        cache.putIfAbsent(provider, () => sentinel),
        isNot(same(first)),
        reason: 'the image cached for the file the widget wrote is gone',
      );

      // Evicting is only half of it. The key the image is built with has to
      // change too, otherwise the mounted widget keeps the stream it resolved
      // the first time.
      expect(
        tester.widget<Image>(boxImage()).key,
        isNot(same(keyBefore)),
        reason: 'the box resolves the rewritten file rather than showing the first image',
      );
    });

    directory.deleteSync(recursive: true);
  });

  // The poster is a record in `images.json`, so writing one is a change the
  // Upload section shows: the pair its placeholder waits for is complete when
  // the poster arrives. The two widgets cannot see each other, so the editor —
  // the one that places both — tells the section (`ai/upload_images.md`).
  testWidgets('a poster added after screenshots shows the hoster list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    // The screenshots half of the pair is already there, so the poster is the
    // only thing the section is waiting for.
    await tester.runAsync(
      () => ImagesStore().save(
        directory.path,
        ImagesManifest(
          images: [
            ImageRecord(
              item: 'movie.mp4',
              kind: ImageKind.screenshot,
              file: 'images/movie.mp4/_rp_screenshot01.jpg',
              urls: const {},
            ),
          ],
        ),
      ),
    );

    final release = testRelease(directory.path, fields: FieldValues());

    // The link the clipboard holds, so the poster goes through the editor's
    // poster path. The download and the tool are the fakes the other poster
    // tests use, because under the test binding neither gives anything.
    final channel = SystemChannels.platform;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'Clipboard.getData'
          ? {'text': 'https://example.com/poster.jpg'}
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );

    await openEditor(
      tester,
      release,
      ffmpeg: _FakeFfmpeg(),
      downloader: _FakeDownloader(
        DownloadSuccess('', ContentType('image', 'jpeg')),
      ),
    );

    expect(
      find.text('Add a poster and generate screenshots first'),
      findsOneWidget,
    );

    await tester.runAsync(() async {
      await tapInView(tester, find.byTooltip('Paste from URL'));

      // The record the write path took is what the section shows as its list,
      // so the list appearing is the end of the write.
      await waitUntil(
        tester,
        () => find.byType(LinearProgressIndicator).evaluate().isNotEmpty,
        'the poster record reaching the Upload section',
      );
    });

    expect(
      find.text('Add a poster and generate screenshots first'),
      findsNothing,
      reason: 'the poster the editor wrote completes the pair',
    );
    expect(find.byType(LinearProgressIndicator), findsWidgets);

    directory.deleteSync(recursive: true);
  });

  // The other half of the same notice: removing the poster takes its record
  // away, so the pair is incomplete again and the section goes back to saying
  // what has to happen first.
  testWidgets('removing the poster hides the hoster list again', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    // The box shows a file that is on disk, so the Remove button is there only
    // when the poster file is.
    File(p.join(directory.path, '_rp_poster.jpg'))
        .writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);

    await tester.runAsync(
      () => ImagesStore().save(
        directory.path,
        ImagesManifest(
          images: [
            ImageRecord(
              item: null,
              kind: ImageKind.poster,
              file: '_rp_poster.jpg',
              urls: const {},
            ),
            ImageRecord(
              item: 'movie.mp4',
              kind: ImageKind.screenshot,
              file: 'images/movie.mp4/_rp_screenshot01.jpg',
              urls: const {},
            ),
          ],
        ),
      ),
    );

    final release = testRelease(directory.path, fields: FieldValues());

    await openEditor(tester, release);

    expect(find.byType(LinearProgressIndicator), findsWidgets);

    await tester.runAsync(() async {
      await tapInView(tester, find.byTooltip('Remove image'));

      // The record going is what the section shows as the notice again, so the
      // notice is the end of the removal.
      await waitUntilFound(
        tester,
        find.text('Add a poster and generate screenshots first'),
      );
    });

    expect(
      find.text('Add a poster and generate screenshots first'),
      findsOneWidget,
      reason: 'the release no longer has the poster the pair waits for',
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);

    directory.deleteSync(recursive: true);
  });

  // A pick run records photos, so it is a change the Upload section shows as
  // well as the pictures the gallery draws: the block reports each photo
  // through the editor's notice, and that is the path the section reads its
  // gate through (`ai/picking.md` §7). A notice that only rebuilds the editor —
  // which is what the gallery needs — leaves the section saying what has to
  // happen first after a run that wrote photos.
  testWidgets('a pick run shows the hoster list for a single photoset', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    // The poster half is already recorded, so the run is the only thing the
    // section is waiting for. The write goes through `runAsync` like every disk
    // access here, because the test body runs in a fake-async zone.
    await tester.runAsync(() => writePosterRecord(directory.path));

    // For this type the folder the user picked is the set itself, so the
    // fixture is what the scan reads and what the pick copies. Its header is
    // one the reader understands, so the run is not also about a photo it
    // could not read.
    final source = p.join(directory.path, 'set01');
    Directory(source).createSync(recursive: true);
    File(p.join(source, 'a.png')).writeAsBytesSync(pngPhoto(100, 100));

    final release = testSinglePhotosetRelease(directory.path, source: source);

    await openEditor(tester, release);

    // The search is scoped to the section. The bar a run of the block draws
    // while it is going is the same widget the section draws per hoster, so an
    // unscoped search would find the run rather than the section.
    final upload = find.byKey(const ValueKey('uploadSection'));
    final placeholder = find.descendant(
      of: upload,
      matching: find.text('Add a poster and generate screenshots first'),
    );
    final hosters = find.descendant(
      of: upload,
      matching: find.byType(LinearProgressIndicator),
    );

    expect(placeholder, findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('photosetScanButton')));

      await waitUntil(tester, () => pickEnabled(tester), 'the end of the scan');

      await tester.tap(find.byKey(const ValueKey('photosetPickButton')));

      await waitUntilFound(
        tester,
        find.byKey(const ValueKey('pickOptionsDialog')),
      );

      await tester.tap(find.byKey(const ValueKey('pickConfirmButton')));

      // The end of the run is the point the notice reaches the section, so the
      // hoster list appearing is the whole run plus the notice, and nothing
      // before it: the records a run wrote are not in `images.json` until the
      // run ends, so the placeholder is still what the section shows while it
      // goes.
      await waitUntil(
        tester,
        () => hosters.evaluate().isNotEmpty,
        'the run that recorded the photos reaching the Upload section',
      );

      expect(placeholder, findsNothing);
    });

    directory.deleteSync(recursive: true);
  });

  // Most videos are 16:9, so the boxes that show a frame are 16:9 too and the
  // frame is not cropped. The height comes from the width the column gives the
  // box, so the test checks the rendered size rather than a fixed number.
  //
  // The two boxes are in two columns, so they line up only when the label rows
  // above them are the same height. A row sizes itself to its tallest child,
  // and an icon button is taller than a label, so the box with buttons started
  // lower than the one without them.
  testWidgets(
    'the poster and thumbnail boxes are 16:9 with the poster area above the columns',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      final release = testRelease('/tmp/x', fields: FieldValues());

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ...progressProviders(),
            Provider<ReleaseStore>(create: (_) => ReleaseStore()),
            ChangeNotifierProvider<TabManager>(create: (_) => TabManager()),
            Provider<ImagesStore>(create: (_) => ImagesStore()),
            ...messageProviders(),
            ...stashProviders(),
            ...draftProviders(),
            ...torrentProviders(),
            Provider<Uptooda>(create: (_) => Uptooda(runner: testRunner())),
            Provider<Ffprobe>(create: (_) => Ffprobe(runner: testRunner())),
            Provider<Ffmpeg>(create: (_) => Ffmpeg(runner: testRunner())),
            Provider<Mtn>(create: (_) => Mtn(runner: testRunner())),
            ...imageGeneratorProviders(),
            Provider<ImageDownloader>(
              create: (_) => ImageDownloader(client: HttpClient()),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ReleaseEditor(release: release, tabId: 'tab-1'),
            ),
          ),
        ),
      );

      final boxes = find.byType(AspectRatio);
      expect(
        boxes,
        findsNWidgets(2),
        reason: 'the poster box and the thumbnail box',
      );

      final rects = <Rect>[];

      for (final box in tester.widgetList<AspectRatio>(boxes)) {
        expect(box.aspectRatio, 16 / 9);
        rects.add(tester.getRect(find.byWidget(box)));
      }

      for (final rect in rects) {
        expect(rect.height, closeTo(rect.width * 9 / 16, 0.5));
      }

      expect(find.text('Video thumbnail'), findsNothing);
      final thumbnail = tester.getRect(videoBox(tester));
      final specs = tester.getRect(
        find
            .ancestor(
              of: find.byKey(ValueKey('fileSize')),
              matching: find.byType(Column),
            )
            .first,
      );
      expect(thumbnail.height, closeTo(specs.height, 0.5));

      expect(
        rects[0].bottom,
        lessThan(rects[1].top),
        reason: 'the poster area is above the field columns',
      );
    },
  );

  testWidgets(
    'video thumbnail lowers its height when its width is too narrow',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 300);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testRelease('/tmp/x'));

      final thumbnail = tester.getRect(videoBox(tester));
      final specs = tester.getRect(
        find
            .ancestor(
              of: find.byKey(ValueKey('fileSize')),
              matching: find.byType(Column),
            )
            .first,
      );

      expect(find.text('Video thumbnail'), findsNothing);
      expect(thumbnail.height, lessThan(specs.height));
      expect(thumbnail.height, closeTo(thumbnail.width * 9 / 16, 0.5));
    },
  );

  // The scene link row is below the poster area and above the first field in
  // the first column, because the values a fetch gives are what the form is
  // filled with.
  testWidgets(
    'the scene row is below the poster area and above the first field',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testRelease('/tmp/x'));

      final poster = tester.getRect(find.byKey(const ValueKey('posterSlot')));
      final row = tester.getRect(find.byKey(const ValueKey('stashSection')));
      final firstField = tester.getRect(find.byKey(ValueKey('videoTitle')));

      expect(row.width, closeTo(firstField.width, 0.5));
      expect(row.left, closeTo(firstField.left, 0.5));
      expect(row.top, greaterThan(poster.bottom));
      expect(row.top, lessThan(firstField.top));
    },
  );

  // Single video's other sections are below the two-column Release Info at
  // full width. Screenshots and Message stay full width; Upload uses the cap.
  testWidgets(
    'single video sections are below release info with section caps',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testRelease('/tmp/x'));

      final content = tester.getRect(
        find.byKey(const ValueKey('releaseEditorContent')),
      );
      final releaseInfoBottom = tester
          .getRect(find.byKey(const ValueKey('additionalInfo')))
          .bottom;
      final screenshots = tester.getRect(
        find.byKey(const ValueKey('screenshotsSection')),
      );
      final upload = tester.getRect(find.byKey(ValueKey('uploadSection')));
      final message = tester.getRect(
        find.byKey(const ValueKey('messageSection')),
      );

      for (final section in [screenshots, message]) {
        expect(section.width, closeTo(content.width - 48, 0.5));
        expect(section.left, closeTo(content.left + 24, 0.5));
        expect(section.top, greaterThan(releaseInfoBottom));
      }
      expect(upload.width, closeTo(1000, 0.5));
      expect(upload.left, closeTo(content.left + 24, 0.5));
      expect(upload.top, greaterThan(releaseInfoBottom));

      expect(upload.top, greaterThan(screenshots.bottom));
      expect(message.left, closeTo(upload.left, 0.5));
      expect(message.top, greaterThan(upload.bottom));
    },
  );

  // The narrow window keeps the same full-width placement below Release Info.
  testWidgets(
    'single video sections are full width below release info when narrow',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testRelease('/tmp/x'));

      final content = tester.getRect(
        find.byKey(const ValueKey('releaseEditorContent')),
      );
      final releaseInfoBottom = tester
          .getRect(find.byKey(const ValueKey('additionalInfo')))
          .bottom;
      final screenshots = tester.getRect(
        find.byKey(const ValueKey('screenshotsSection')),
      );
      final upload = tester.getRect(find.byKey(ValueKey('uploadSection')));

      for (final section in [screenshots, upload]) {
        expect(section.width, closeTo(content.width - 48, 0.5));
        expect(section.left, closeTo(content.left + 24, 0.5));
        expect(section.top, greaterThan(releaseInfoBottom));
      }

      expect(upload.top, greaterThan(screenshots.bottom));
    },
  );

  // The video pack uses the same stacked shape as single video: Release Info
  // first, then the combined videos and screenshots section, Upload, Message,
  // Torrent and the draft. Upload and Torrent keep their section cap.
  testWidgets('a video pack stacks its sections below release info', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testVideoPackRelease('/tmp/x'));

    final content = tester.getRect(
      find.byKey(const ValueKey('releaseEditorContent')),
    );
    final lastLeftField = tester.getRect(
      find.byKey(const ValueKey('additionalInfo')),
    );
    final lastRightField = tester.getRect(
      find.byKey(const ValueKey('videoFormats')),
    );
    final videos = tester.getRect(
      find.byKey(const ValueKey('videoPackSection')),
    );
    final upload = tester.getRect(find.byKey(ValueKey('uploadSection')));
    final message = tester.getRect(find.byKey(ValueKey('messageSection')));
    final torrent = tester.getRect(find.byKey(ValueKey('torrentSection')));
    final draft = tester.getRect(find.byKey(ValueKey('draftSection')));

    final fullWidth = content.width - 48;
    expect(videos.width, closeTo(fullWidth, 0.5));
    expect(videos.top, greaterThan(lastLeftField.bottom));
    expect(videos.top, greaterThan(lastRightField.bottom));
    expect(upload.width, closeTo(1000, 0.5));
    expect(message.width, closeTo(fullWidth, 0.5));
    expect(torrent.width, closeTo(1000, 0.5));
    expect(draft.width, closeTo(content.width - 48, 0.5));

    expect(upload.top, greaterThan(videos.bottom));
    expect(message.top, greaterThan(upload.bottom));
    expect(torrent.top, greaterThan(message.bottom));
    expect(draft.top, greaterThan(torrent.bottom));
    expect(message.left, closeTo(content.left + 24, 0.5));
    expect(upload.left, closeTo(content.left + 24, 0.5));
    expect(torrent.left, closeTo(content.left + 24, 0.5));
    expect(draft.left, closeTo(content.left + 24, 0.5));
  });

  testWidgets('video pack source folder caps only its aggregates', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testVideoPackRelease('/tmp/x'));

    final content = tester.getRect(
      find.byKey(const ValueKey('releaseEditorContent')),
    );
    final path = tester.getRect(find.byKey(sourceRowKey));
    final source = tester.getRect(
      find.byKey(const ValueKey('sourceFolderSection')),
    );
    final description = tester.getRect(
      find.byKey(const ValueKey('description')),
    );
    final additional = tester.getRect(
      find.byKey(const ValueKey('additionalInfo')),
    );
    final total = tester.getRect(find.byKey(const ValueKey('totalSize')));
    final count = tester.getRect(find.byKey(const ValueKey('videoCount')));
    final resolutions = tester.getRect(
      find.byKey(const ValueKey('videoResolutions')),
    );
    final formats = tester.getRect(find.byKey(const ValueKey('videoFormats')));

    expect(source.width, closeTo(content.width - 48, 0.5));
    expect(path.width, greaterThan(1000));
    expect(description.bottom, lessThan(source.top));
    expect(additional.bottom, lessThan(source.top));
    expect(total.top, greaterThan(path.bottom));
    expect(total.left, closeTo(source.left, 0.5));
    for (final field in [total, count, resolutions, formats]) {
      expect(field.width, lessThanOrEqualTo(1000));
    }
    expect(total.width, closeTo(1000, 0.5));
  });

  // The narrow window keeps the same stacked placement below Release Info.
  testWidgets(
    'a video pack stacks its sections below release info when narrow',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testVideoPackRelease('/tmp/x'));

      final content = tester.getRect(
        find.byKey(const ValueKey('releaseEditorContent')),
      );
      final lastLeftField = tester.getRect(
        find.byKey(const ValueKey('additionalInfo')),
      );
      final lastRightField = tester.getRect(
        find.byKey(const ValueKey('videoFormats')),
      );
      final videos = tester.getRect(
        find.byKey(const ValueKey('videoPackSection')),
      );
      final upload = tester.getRect(
        find.byKey(const ValueKey('uploadSection')),
      );
      final message = tester.getRect(find.byKey(ValueKey('messageSection')));
      final torrent = tester.getRect(find.byKey(ValueKey('torrentSection')));
      final draft = tester.getRect(find.byKey(ValueKey('draftSection')));

      final fullWidth = content.width - 48;
      expect(videos.width, closeTo(fullWidth, 0.5));
      expect(videos.top, greaterThan(lastLeftField.bottom));
      expect(videos.top, greaterThan(lastRightField.bottom));
      expect(upload.width, closeTo(fullWidth, 0.5));
      expect(message.width, closeTo(fullWidth, 0.5));
      expect(torrent.width, closeTo(fullWidth, 0.5));
      expect(draft.width, closeTo(fullWidth, 0.5));

      expect(upload.top, greaterThan(videos.bottom));
      expect(message.top, greaterThan(upload.bottom));
      expect(torrent.top, greaterThan(message.bottom));
      expect(draft.top, greaterThan(torrent.bottom));
    },
  );
  // The two photoset types are the same feature, so the placement is the same
  // for both: the stacked shape the video pack has — Release Info, then the
  // Source folder section with the values the scan counted, then the section
  // that lists the sets and draws the pictures, then Upload, Message, Torrent
  // and the draft (`ai/picking.md` §7, `ai/torrents.md`). Upload and Torrent
  // keep the shared section cap; the photoset section and the list of sets keep
  // the width the page gives them, the section because its grid is fitted from
  // the space it is placed in and the list because nothing in it is drawn at
  // the cap (`ai/picking.md` §7).
  testWidgets('a photoset pack stacks its sections below release info', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testPackRelease('/tmp/x'));

    final content = tester.getRect(
      find.byKey(const ValueKey('releaseEditorContent')),
    );
    final lastLeftField = tester.getRect(
      find.byKey(const ValueKey('genreTags')),
    );
    final lastRightField = tester.getRect(
      find.byKey(const ValueKey('additionalInfo')),
    );
    final source = tester.getRect(
      find.byKey(const ValueKey('sourceFolderSection')),
    );
    final photosets = tester.getRect(
      find.byKey(const ValueKey('photosetSection')),
    );
    final list = tester.getRect(
      find.byKey(const ValueKey('photosetListSection')),
    );
    final upload = tester.getRect(find.byKey(ValueKey('uploadSection')));
    final message = tester.getRect(find.byKey(ValueKey('messageSection')));
    final torrent = tester.getRect(find.byKey(ValueKey('torrentSection')));
    final draft = tester.getRect(find.byKey(ValueKey('draftSection')));

    final fullWidth = content.width - 48;
    expect(source.width, closeTo(fullWidth, 0.5));
    expect(list.width, closeTo(fullWidth, 0.5));
    expect(photosets.width, closeTo(fullWidth, 0.5));
    expect(message.width, closeTo(fullWidth, 0.5));
    expect(draft.width, closeTo(fullWidth, 0.5));
    expect(upload.width, closeTo(1000, 0.5));
    expect(torrent.width, closeTo(1000, 0.5));

    expect(source.top, greaterThan(lastLeftField.bottom));
    expect(source.top, greaterThan(lastRightField.bottom));
    expect(list.top, greaterThan(source.bottom));
    expect(photosets.top, greaterThan(list.bottom));
    expect(upload.top, greaterThan(photosets.bottom));
    expect(message.top, greaterThan(upload.bottom));
    expect(torrent.top, greaterThan(message.bottom));
    expect(draft.top, greaterThan(torrent.bottom));

    for (final rect in [source, photosets, message, draft]) {
      expect(rect.left, closeTo(content.left + 24, 0.5));
    }
  });

  // The same at a narrow window, where the two columns are what the page has:
  // nothing moves, and the sections that are capped take the width they are
  // given because the cap is a maximum, not a fixed width.
  testWidgets(
    'a photoset pack stacks its sections below release info when narrow',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testPackRelease('/tmp/x'));

      final content = tester.getRect(
        find.byKey(const ValueKey('releaseEditorContent')),
      );
      final lastLeftField = tester.getRect(
        find.byKey(const ValueKey('genreTags')),
      );
      final lastRightField = tester.getRect(
        find.byKey(const ValueKey('additionalInfo')),
      );
      final source = tester.getRect(
        find.byKey(const ValueKey('sourceFolderSection')),
      );
      final photosets = tester.getRect(
        find.byKey(const ValueKey('photosetSection')),
      );
      final list = tester.getRect(
        find.byKey(const ValueKey('photosetListSection')),
      );
      final upload = tester.getRect(find.byKey(ValueKey('uploadSection')));
      final message = tester.getRect(find.byKey(ValueKey('messageSection')));
      final torrent = tester.getRect(find.byKey(ValueKey('torrentSection')));
      final draft = tester.getRect(find.byKey(ValueKey('draftSection')));

      final fullWidth = content.width - 48;
      expect(list.width, closeTo(fullWidth, 0.5));
      expect(photosets.width, closeTo(fullWidth, 0.5));
      expect(upload.width, closeTo(fullWidth, 0.5));
      expect(message.width, closeTo(fullWidth, 0.5));
      expect(torrent.width, closeTo(fullWidth, 0.5));
      expect(draft.width, closeTo(fullWidth, 0.5));

      expect(source.top, greaterThan(lastLeftField.bottom));
      expect(source.top, greaterThan(lastRightField.bottom));
      expect(photosets.top, greaterThan(source.bottom));
      expect(upload.top, greaterThan(photosets.bottom));
      expect(message.top, greaterThan(upload.bottom));
      expect(torrent.top, greaterThan(message.bottom));
      expect(draft.top, greaterThan(torrent.bottom));
    },
  );

  // A single photoset is placed the same way, because the placement does not
  // branch on the type; only the words the section titles itself with do
  // (`ai/single_photoset.md` §7, `ai/single_photoset.md` §4).
  testWidgets('a single photoset is placed like the pack', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testSinglePhotosetRelease('/tmp/x'));

    final content = tester.getRect(
      find.byKey(const ValueKey('releaseEditorContent')),
    );
    final lastLeftField = tester.getRect(
      find.byKey(const ValueKey('genreTags')),
    );
    final lastRightField = tester.getRect(
      find.byKey(const ValueKey('additionalInfo')),
    );
    final source = tester.getRect(
      find.byKey(const ValueKey('sourceFolderSection')),
    );
    final photosets = tester.getRect(
      find.byKey(const ValueKey('photosetSection')),
    );
    final upload = tester.getRect(find.byKey(ValueKey('uploadSection')));
    final message = tester.getRect(find.byKey(ValueKey('messageSection')));
    final torrent = tester.getRect(find.byKey(ValueKey('torrentSection')));

    final fullWidth = content.width - 48;
    expect(photosets.width, closeTo(fullWidth, 0.5));

    expect(source.top, greaterThan(lastLeftField.bottom));
    expect(source.top, greaterThan(lastRightField.bottom));
    expect(photosets.top, greaterThan(source.bottom));
    expect(upload.top, greaterThan(photosets.bottom));
    expect(message.top, greaterThan(upload.bottom));
    expect(torrent.top, greaterThan(message.bottom));

    // It titles itself with the word the app uses for a release's pictures, the
    //
    // same word the other type has, and it has no list: one set is nothing to
    //
    // list, so there is no section to place (`ai/picking.md` §7).
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('photosetSection')),
        matching: find.text('Screenshots'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('photosetListSection')), findsNothing);
  });

  // The values the scan counted are rows of the Source folder section, as they
  // are for every type whose source is a folder: the path row keeps the whole
  // width, and only the counts are capped at the shared section width. They are
  // not rows of the section showing the pictures, which draws its title row,
  // the row its run reports on, and the grid (`ai/doc.md` §2, `ai/picking.md`
  // §7).
  testWidgets('a photoset pack caps its counts but not its path row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testPackRelease('/tmp/x'));

    final content = tester.getRect(
      find.byKey(const ValueKey('releaseEditorContent')),
    );
    final path = tester.getRect(find.byKey(sourceRowKey));
    final source = tester.getRect(
      find.byKey(const ValueKey('sourceFolderSection')),
    );
    final additional = tester.getRect(
      find.byKey(const ValueKey('additionalInfo')),
    );
    final photosets = tester.getRect(
      find.byKey(const ValueKey('photosetSection')),
    );

    expect(source.width, closeTo(content.width - 48, 0.5));
    expect(path.width, greaterThan(1000));
    expect(additional.bottom, lessThan(source.top));
    expect(photosets.top, greaterThan(source.bottom));

    for (final name in [
      'photosetCount',
      'totalPhotoCount',
      'pickedPhotoCount',
      'totalSize',
      'minResolution',
      'maxResolution',
    ]) {
      final field = tester.getRect(find.byKey(ValueKey(name)));
      expect(field.width, lessThanOrEqualTo(1000), reason: name);
      expect(field.top, greaterThan(path.bottom), reason: name);
      expect(
        find.ancestor(
          of: find.byKey(ValueKey(name)),
          matching: find.byKey(const ValueKey('sourceFolderSection')),
        ),
        findsOneWidget,
        reason: name,
      );
    }

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('photosetSection')),
        matching: find.byKey(const ValueKey('totalPhotoCount')),
      ),
      findsNothing,
    );
  });

  // The Upload draft section is the part of the Message section that sends what
  // it shows, so it follows it in whichever place that one is: the fourth
  // column when there is room for four (`ai/uploading_draft.md` §4).
  testWidgets('the Upload draft section is below the Message section', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testRelease('/tmp/x'));

    final message = tester.getRect(
      find.byKey(const ValueKey('messageSection')),
    );
    final draft = tester.getRect(find.byKey(const ValueKey('draftSection')));

    // The same column, so the same width and the same left edge.
    expect(draft.width, closeTo(message.width, 0.5));
    expect(draft.left, closeTo(message.left, 0.5));
    expect(draft.top, greaterThan(message.bottom));
  });

  // And the same in the layout where the Message section is not a column: the
  // section that sends what it shows is still below it, at the same width.
  testWidgets(
    'the Upload draft section is below the Message section when that is the whole width',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testRelease('/tmp/x'));

      final message = tester.getRect(
        find.byKey(const ValueKey('messageSection')),
      );
      final draft = tester.getRect(find.byKey(const ValueKey('draftSection')));

      expect(draft.width, closeTo(message.width, 0.5));
      expect(draft.left, closeTo(message.left, 0.5));
      expect(draft.top, greaterThan(message.bottom));
    },
  );

  // Single video's Torrent section is below Release Info with the shared
  // section cap, rather than inside the second field column.
  testWidgets(
    'the torrent section is below single video release info with a section cap',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testRelease('/tmp/x'));

      final content = tester.getRect(
        find.byKey(const ValueKey('releaseEditorContent')),
      );
      final lastField = tester.getRect(
        find.byKey(const ValueKey('additionalInfo')),
      );
      final section = tester.getRect(
        find.byKey(const ValueKey('torrentSection')),
      );

      expect(section.width, closeTo(1000, 0.5));
      expect(section.left, closeTo(content.left + 24, 0.5));
      expect(section.top, greaterThan(lastField.bottom));
      expect(section.width, greaterThan(lastField.width));
    },
  );

  // The narrow video pack keeps Torrent after Message in the stacked layout.
  testWidgets('the torrent section follows message in a narrow video pack', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testVideoPackRelease('/tmp/x'));

    final content = tester.getRect(
      find.byKey(const ValueKey('releaseEditorContent')),
    );
    final message = tester.getRect(find.byKey(ValueKey('messageSection')));
    final section = tester.getRect(find.byKey(ValueKey('torrentSection')));

    expect(section.width, closeTo(content.width - 48, 0.5));
    expect(section.left, closeTo(content.left + 24, 0.5));
    expect(section.top, greaterThan(message.bottom));
  });

  // The wide video pack keeps Torrent after Message at the shared cap.
  testWidgets('the torrent section follows message in a video pack', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testVideoPackRelease('/tmp/x'));

    final content = tester.getRect(
      find.byKey(const ValueKey('releaseEditorContent')),
    );
    final message = tester.getRect(find.byKey(ValueKey('messageSection')));
    final section = tester.getRect(find.byKey(ValueKey('torrentSection')));

    expect(section.width, closeTo(1000, 0.5));
    expect(section.left, closeTo(content.left + 24, 0.5));
    expect(section.top, greaterThan(message.bottom));
  });

  // Both photoset types are stacked, so the section follows Message for them as
  // it does for the two video types: the rule that put it at the end of the
  // block's column is gone with the block's column (`ai/torrents.md`). One
  // helper for both, for the same reason the navigation checks are one: a test
  // opens one release, because the editor builds its field list once, in
  // `initState`.
  Future<void> checkTorrentFollowsMessage(
    WidgetTester tester,
    Release release,
  ) async {
    await openEditor(tester, release);

    final content = tester.getRect(
      find.byKey(const ValueKey('releaseEditorContent')),
    );
    final message = tester.getRect(find.byKey(ValueKey('messageSection')));
    final section = tester.getRect(find.byKey(ValueKey('torrentSection')));

    expect(section.width, closeTo(1000, 0.5));
    expect(section.left, closeTo(content.left + 24, 0.5));
    expect(section.top, greaterThan(message.bottom));
  }

  testWidgets('the torrent section follows message in a photoset pack', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await checkTorrentFollowsMessage(tester, testPackRelease('/tmp/x'));
  });

  testWidgets('the torrent section follows message in a single photoset', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await checkTorrentFollowsMessage(
      tester,
      testSinglePhotosetRelease('/tmp/x'),
    );
  });

  // The image folder is the one type that is not stacked below the form, so the
  // general rule of `ai/torrents.md` still applies to it: the section is the
  // last thing in its values column, under the rows that column holds, at that
  // column's width rather than at the cap.
  testWidgets(
    'the image folder keeps its torrent section in its values column',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testImageFolderRelease('/tmp/x'));

      final title = tester.getRect(find.byKey(const ValueKey('columnTitle')));
      final lastValue = tester.getRect(find.byKey(ValueKey('imageFormats')));
      final section = tester.getRect(find.byKey(ValueKey('torrentSection')));

      expect(section.width, closeTo(title.width, 0.5));
      expect(section.left, closeTo(title.left, 0.5));
      expect(section.top - lastValue.bottom, closeTo(24, 0.5));
    },
  );

  testWidgets('the badges come after the release name', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testRelease('/tmp/x'));

    // A badge is the bordered box, not its label, so the gap is measured to the
    // box.
    Rect badge(String text) => tester.getRect(
      find.ancestor(of: find.text(text), matching: find.byType(Container)),
    );

    final name = tester.getRect(find.text('x'));
    final tracker = badge('PornoLab');
    final type = badge('Single video');

    // Right after the name, at the gap, not at the end of the row.
    expect(tracker.left, closeTo(name.right + 12, 0.5));
    expect(type.left, closeTo(tracker.right + 8, 0.5));

    // The row is not filled: what is left after the badges is far more than the
    // gap before them.
    expect(2000 - type.right, greaterThan(100));
  });

  // The heading is the title of the page rather than of a column, so the gap
  // below it is the one a section title has before its content, not the smaller
  // one a form column has.
  testWidgets('the gap below the release name is the section one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testRelease('/tmp/x'));

    // The gap is below the heading row rather than below the name text: the
    // badges are taller than the text, so the row is as tall as they are. The
    // first thing below it is the poster area.
    final heading = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('releaseEditorContent')),
        matching: find.ancestor(of: find.text('x'), matching: find.byType(Row)),
      ),
    );
    final poster = tester.getRect(find.byKey(const ValueKey('posterSlot')));

    expect(poster.top - heading.bottom, 12);
  });

  // A post's two recorded values. A test about the buttons is not also about
  // the run that writes them, so the values are put on the record directly.
  const topicUrl = 'https://pornolab.net/forum/viewtopic.php?t=3000111';
  const recordedPath = '_rp_torrent/[pornolab.net].t3000111.torrent';

  // The three buttons the heading row offers for the release: the link a post
  // made, the file it wrote, and the folder that file is in. They read the two
  // values a post records rather than anything the user typed, so a release
  // that has not been posted has nothing to open (`ai/pornolab_upload.md` §11).
  //
  // Setting the values is the state a run leaves, so these tests do not run
  // one: the record is the only thing that says a post happened, and the write
  // path a run goes through is tested in `test/draft_section_test.dart`.
  FieldValues postedFields() {
    final fields = FieldValues();

    fields.setValue('topicUrl', topicUrl);
    fields.setValue('trackerTorrentFile', recordedPath);

    return fields;
  }

  FilledButton openButton(WidgetTester tester, String key) =>
      tester.widget<FilledButton>(find.byKey(ValueKey(key)));

  // The order the record's two values are read: the link, then the file, then
  // the folder the file is in, so the buttons are in that order at the right.
  testWidgets('the heading row offers the three open buttons at its right edge', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testRelease('/tmp/x', fields: postedFields()));

    Rect button(String key) => tester.getRect(find.byKey(ValueKey(key)));
    Rect badge(String text) => tester.getRect(
      find.ancestor(of: find.text(text), matching: find.byType(Container)),
    );

    final type = badge('Single video');

    expect(button('openTopicButton').left, greaterThan(type.right));
    expect(
      button('openTorrentFileButton').left,
      greaterThan(button('openTopicButton').right),
    );
    expect(
      button('openTorrentFolderButton').left,
      greaterThan(button('openTorrentFileButton').right),
    );

    // The spacer pushes them to the right edge of the row, which is the content
    // width inside the page padding the editor draws with.
    // The spacer pushes them to the right edge of the row, which is the content
    // width inside the page padding the editor draws with.
    expect(button('openTorrentFolderButton').right, closeTo(2000 - 24, 0.5));
  });

  // Below the width where the parts fit, the buttons are the line below, in the
  // same order. The width where the row stops is what the parts need rather
  // than a page breakpoint, so it is the same width in the language the app is
  // in, and a row that stops does not overflow (`ai/doc.md` §3).
  testWidgets('the buttons are the line below when the row cannot hold them', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testRelease('/tmp/x', fields: postedFields()));

    Rect button(String key) => tester.getRect(find.byKey(ValueKey(key)));
    Rect badge(String text) => tester.getRect(
      find.ancestor(of: find.text(text), matching: find.byType(Container)),
    );

    final name = tester.getRect(find.text('x'));
    final tracker = badge('PornoLab');
    final type = badge('Single video');

    // The name and the badges do fit, so they are still one line.
    expect(tracker.center.dy, equals(name.center.dy));
    expect(type.center.dy, equals(tracker.center.dy));

    expect(button('openTopicButton').top, greaterThan(type.bottom));

    // The line below is the three buttons in the order the record's values are
    // read.
    expect(
      button('openTorrentFileButton').top,
      equals(button('openTopicButton').top),
    );
    expect(
      button('openTorrentFileButton').left,
      greaterThan(button('openTopicButton').right),
    );
    expect(
      button('openTorrentFolderButton').left,
      greaterThan(button('openTorrentFileButton').right),
    );
  });

  // The badge border is part of the width the heading draws. At this width the
  // row must stop before the buttons instead of overflowing by the border.
  testWidgets('the heading includes badge borders in its fit measurement', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1513, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testVideoPackRelease('/tmp/x'));
    await tester.pump();

    final typeBadge = tester.getRect(
      find
          .ancestor(
            of: find.text('Video pack (Beta)'),
            matching: find.byType(Container),
          )
          .first,
    );
    final topic = tester.getRect(find.byKey(const ValueKey('openTopicButton')));

    expect(topic.top, greaterThan(typeBadge.bottom));
  });

  // A button is drawn disabled while the record has no value for it, because a
  // post that did not happen left nothing to open.
  testWidgets('the open buttons are disabled while the record is empty', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testRelease('/tmp/x'));

    for (final key in [
      'openTopicButton',
      'openTorrentFileButton',
      'openTorrentFolderButton',
    ]) {
      expect(
        openButton(tester, key).onPressed,
        isNull,
        reason: 'the record has no value for $key',
      );
    }
  });

  // A run that made the topic and failed at the file left nothing on disk, so
  // the link alone does not make the two file buttons usable (`§8`).
  testWidgets('the file buttons are disabled when only the link is recorded', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final fields = FieldValues();
    fields.setValue('topicUrl', topicUrl);

    await openEditor(tester, testRelease('/tmp/x', fields: fields));

    expect(openButton(tester, 'openTopicButton').onPressed, isNotNull);

    for (final key in ['openTorrentFileButton', 'openTorrentFolderButton']) {
      expect(
        openButton(tester, key).onPressed,
        isNull,
        reason: 'no file was written',
      );
    }
  });

  // Pressing a button opens what the record names, and a run that opened
  // something has nothing to say about it.
  testWidgets('the release button opens the link the record holds', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final urlOpener = _FakeUrlOpener(const UrlOpened());
    final pathOpener = _FakePathOpener(const PathOpened());

    await openEditor(
      tester,
      testRelease('/tmp/x', fields: postedFields()),
      urlOpener: urlOpener,
      pathOpener: pathOpener,
    );

    await tester.tap(find.byKey(const ValueKey('openTopicButton')));
    await tester.pumpAndSettle();

    expect(urlOpener.calls, [topicUrl]);
    expect(pathOpener.calls, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  // The recorded path is relative to the release directory, so the widget joins
  // it before it asks the handler for it (`ai/release_structure.md` §2).
  testWidgets('the torrent buttons open the recorded path and its folder', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final pathOpener = _FakePathOpener(const PathOpened());

    await openEditor(
      tester,
      testRelease('/tmp/x', fields: postedFields()),
      pathOpener: pathOpener,
    );

    await tester.tap(find.byKey(const ValueKey('openTorrentFileButton')));
    await tester.pumpAndSettle();

    expect(pathOpener.calls, [p.join('/tmp/x', recordedPath)]);

    await tester.tap(find.byKey(const ValueKey('openTorrentFolderButton')));
    await tester.pumpAndSettle();

    expect(pathOpener.calls, [
      p.join('/tmp/x', recordedPath),
      p.join('/tmp/x', trackerDirectory),
    ]);
  });

  // A failed open is said, and the words name what was attempted, because the
  // three buttons open three different things. The heading is the page's title
  // rather than a section with a body to say an outcome in, so this is the one
  // place the app says a result in a snackbar for an action in the page
  // (`ai/torrents.md`).
  testWidgets('a failed open from the heading names what was attempted', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(
      tester,
      testRelease('/tmp/x', fields: postedFields()),
      urlOpener: _FakeUrlOpener(const UrlOpenFailed()),
      pathOpener: _FakePathOpener(const PathOpenFailed()),
    );

    await tester.tap(find.byKey(const ValueKey('openTopicButton')));
    await tester.pumpAndSettle();

    expect(
      find.text('Could not open the link in the browser.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('openTorrentFileButton')));
    await tester.pumpAndSettle();

    expect(find.text('Could not open the file.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('openTorrentFolderButton')));
    await tester.pumpAndSettle();

    expect(find.text('Could not open the folder.'), findsOneWidget);
  });

  // Each column of the form is titled by what it holds, with the same title
  // style the sections use: at the top of the column and as wide as it. A
  // column has no action, so it is the text on its own.
  testWidgets('the form columns are titled by what they hold', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testRelease('/tmp/x'));

    final titles = find.byKey(const ValueKey('columnTitle'));
    expect(titles, findsNWidgets(2));

    expect(tester.widget<Text>(titles.at(0)).data, 'Release Info');
    expect(tester.widget<Text>(titles.at(1)).data, 'Video');

    final leftTitle = tester.getRect(titles.at(0));
    final rightTitle = tester.getRect(titles.at(1));
    final leftField = tester.getRect(find.byKey(const ValueKey('videoTitle')));
    final rightField = tester.getRect(find.byKey(const ValueKey('fileSize')));

    expect(
      leftTitle.width,
      closeTo(leftField.width, 0.5),
      reason: 'the width of its column',
    );
    expect(leftTitle.left, closeTo(leftField.left, 0.5));
    expect(
      leftTitle.top,
      lessThan(leftField.top),
      reason: 'above the first field of the column',
    );

    expect(rightTitle.width, closeTo(rightField.width, 0.5));
    expect(rightTitle.left, lessThan(rightField.left));
    expect(rightTitle.top, lessThan(rightField.top));
  });

  // The first column has no image box inside it in the new layout, so its title
  // is followed by the ordinary row gap. The second keeps the thumbnail's gap.
  testWidgets('single video column title gaps follow the first row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testRelease('/tmp/x'));

    final firstTitle = tester.getRect(
      find.byKey(const ValueKey('columnTitle')).at(0),
    );
    final firstRow = tester.getRect(find.byKey(const ValueKey('stashSection')));
    expect(firstRow.top - firstTitle.bottom, 20);

    final secondTitle = tester.getRect(
      find.byKey(const ValueKey('columnTitle')).at(1),
    );
    expect(find.text('Video thumbnail'), findsNothing);
    final thumbnail = tester.getRect(videoBox(tester));
    expect(thumbnail.top - secondTitle.bottom, 4);
  });

  // The right column is what the scan or the probe read, so its title names
  // what that type holds. A single video's is one video, so it names a video; a
  // video pack's is the folder the user picked and the counts taken from it, so
  // it names the folder. The image folder type has no column of fields, so the
  // column that is the poster box and nothing else has no title.
  testWidgets('a single video titles its right column Video', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    expect(await titlesOf(tester, testRelease('/tmp/x')), [
      'Release Info',
      'Video',
    ]);
  });

  // A stacked form titles its first column and not its second, because the
  // second holds only the two optional fields and the sections below the form
  // title themselves; the photoset section is one of those, so it titles itself
  // (`ai/doc.md` §2, `ai/design_system.md` §3).
  testWidgets('a photoset pack titles only its first column', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    expect(await titlesOf(tester, testPackRelease('/tmp/x')), ['Release Info']);
  });

  testWidgets('a video pack titles only its Release Info column', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    expect(await titlesOf(tester, testVideoPackRelease('/tmp/x')), [
      'Release Info',
    ]);
    expect(find.byKey(const ValueKey('sourceFolderSection')), findsOneWidget);
  });

  // A stacked form has one titled column, the first, and the sections below it
  // title themselves; the section showing the pictures is one of those, so the
  // word it titles itself with is said twice — as its title and as the rail row
  // that names it. It is the word the app uses for a release's pictures, the
  // same for both photoset types (`ai/picking.md` §7, `ai/doc.md` §2).
  testWidgets('a single photoset titles only its first column', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    expect(await titlesOf(tester, testSinglePhotosetRelease('/tmp/x')), [
      'Release Info',
    ]);

    expect(find.text('Screenshots'), findsNWidgets(2));
    expect(find.text('Photoset List'), findsNothing);
  });

  testWidgets(
    'an image folder titles its right column and not its poster column',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      expect(await titlesOf(tester, testImageFolderRelease('/tmp/x')), [
        'Images',
      ]);
    },
  );

  test('the probe is called with the path in the field', () async {
    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );
    final file = File(p.join(directory.path, 'movie.mp4'));
    file.writeAsStringSync('not a real video file');

    final tabManager = TabManager();
    final release = testRelease(directory.path, fields: FieldValues());
    final tabId = tabManager.addReleaseEditor(release);

    final probe = _FakeProbe(
      const MediaInfo(
        fileSize: '',
        duration: '00:01:23',
        durationSeconds: 83.45,
        videoType: '2160p',
        videoFormat: 'MP4',
        videoStream: 'AVC',
        audioStream: 'AAC LC',
      ),
    );

    final controller = ReleaseEditorController(
      release: release,
      store: ReleaseStore(),
      tabManager: tabManager,
      ffprobe: probe,
      ffmpeg: _FakeFfmpeg(),
      downloader: _FakeDownloader(
        DownloadSuccess('', ContentType('image', 'jpeg')),
      ),
      images: ImagesStore(),
      urlOpener: _FakeUrlOpener(const UrlOpened()),
      pathOpener: _FakePathOpener(const PathOpened()),
      tabId: tabId,
    );

    final empty = await controller.probeMovieFile();

    expect(
      (empty as MediaProbeFailure).kind,
      MediaProbeFailureKind.fileNotFound,
      reason: 'an empty path is not a file',
    );

    controller.setSource(file.path);

    final result = await controller.probeMovieFile();

    expect(result, isA<MediaProbeSuccess>());
    expect((result as MediaProbeSuccess).info.duration, '00:01:23');
    expect(probe.probedPath, file.path);

    controller.setSource(p.join(directory.path, 'missing.mp4'));

    final missing = await controller.probeMovieFile();

    expect(missing, isA<MediaProbeFailure>());
    expect(
      (missing as MediaProbeFailure).kind,
      MediaProbeFailureKind.fileNotFound,
    );

    directory.deleteSync(recursive: true);
  });

  // The thumbnail is not stored in release.json: its path comes from the
  // release directory and the item path, and the frame is written at half the
  // duration through the same call the Screenshots section uses, so it is the
  // source resolution.
  test('the thumbnail is written under images/<item path>', () async {
    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );
    final file = File(p.join(directory.path, 'movie.mp4'));
    file.writeAsStringSync('not a real video file');

    final tabManager = TabManager();
    final release = testRelease(directory.path, source: '');
    final tabId = tabManager.addReleaseEditor(release);

    final ffmpeg = _FakeFfmpeg();
    final controller = ReleaseEditorController(
      release: release,
      store: ReleaseStore(),
      tabManager: tabManager,
      ffprobe: _FakeProbe(
        const MediaInfo(
          fileSize: '',
          duration: '',
          durationSeconds: null,
          videoType: '',
          videoFormat: '',
          videoStream: '',
          audioStream: '',
        ),
      ),
      ffmpeg: ffmpeg,
      downloader: _FakeDownloader(
        DownloadSuccess('', ContentType('image', 'jpeg')),
      ),
      images: ImagesStore(),
      urlOpener: _FakeUrlOpener(const UrlOpened()),
      pathOpener: _FakePathOpener(const PathOpened()),
      tabId: tabId,
    );

    expect(controller.thumbnailPath(), isNull, reason: 'no video is set');

    expect(
      (await controller.generateThumbnail(null) as ThumbnailFailure).kind,
      ThumbnailFailureKind.fileNotFound,
      reason: 'an empty path is not a file',
    );

    controller.setSource(file.path);

    expect(
      controller.thumbnailPath(),
      p.join(directory.path, 'images/movie.mp4/_rp_thumbnail.jpg'),
    );

    final result = await controller.generateThumbnail(83.45);

    expect(result, isA<ThumbnailSuccess>());

    final frame = ffmpeg.screenshotCalls.first;
    expect(frame.outputPath, controller.thumbnailPath());
    expect(frame.seekSeconds, 41.725, reason: 'the middle of the video');

    // A file ffprobe did not report a duration for is read from the start.
    await controller.generateThumbnail(null);
    expect(ffmpeg.screenshotCalls.last.seekSeconds, 0);

    directory.deleteSync(recursive: true);
  });

  // The poster's path comes from its record, because two posters cannot share
  // one derived name (`ai/release_structure.md` §4). The first poster record is
  // the primary one, and a poster that has no record yet gets one at the
  // release directory root, where the first poster of a release has always
  // been. The file is written with neither dimension larger than 1200 px, and
  // that file is what the box shows — there is no second, smaller copy of it.
  test('the poster is written at the path its record gives', () async {
    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    final tabManager = TabManager();
    final release = testRelease(directory.path, fields: FieldValues());
    final tabId = tabManager.addReleaseEditor(release);

    final ffmpeg = _FakeFfmpeg();
    final images = ImagesStore();
    final controller = ReleaseEditorController(
      release: release,
      store: ReleaseStore(),
      tabManager: tabManager,
      ffprobe: _FakeProbe(
        const MediaInfo(
          fileSize: '',
          duration: '',
          durationSeconds: null,
          videoType: '',
          videoFormat: '',
          videoStream: '',
          audioStream: '',
        ),
      ),
      ffmpeg: ffmpeg,
      downloader: _FakeDownloader(
        DownloadSuccess('', ContentType('image', 'jpeg')),
      ),
      images: images,
      urlOpener: _FakeUrlOpener(const UrlOpened()),
      pathOpener: _FakePathOpener(const PathOpened()),
      tabId: tabId,
    );

    expect(
      controller.posterPath(),
      isNull,
      reason: 'no poster is recorded yet',
    );

    final missing = await controller.setPoster(
      p.join(directory.path, 'missing.jpg'),
    );
    expect((missing as PosterFailure).kind, PosterFailureKind.fileNotFound);

    final png = File(p.join(directory.path, 'poster.png'));
    png.writeAsStringSync('not a real image');

    final wrongFormat = await controller.setPoster(png.path);
    expect((wrongFormat as PosterFailure).kind, PosterFailureKind.wrongFormat);
    expect(
      ffmpeg.resizeCalls,
      isEmpty,
      reason: 'a rejected file is not resized',
    );
    expect(images.loadSync(directory.path).of(ImageKind.poster), isEmpty);

    // The source is a real image, so ffmpeg does the work: the stored file at
    // most 1200 px on the bigger dimension, and nothing else.
    final poster = File(p.join(directory.path, 'poster.jpg'));
    poster.writeAsStringSync('not a real image');

    expect(await controller.setPoster(poster.path), isA<PosterSuccess>());

    // Writing a poster records it, so the Upload section has an image to send.
    expect(
      images.loadSync(directory.path).of(ImageKind.poster).single.item,
      isNull,
    );

    expect(ffmpeg.resizeCalls, [
      (
        inputPath: poster.path,
        outputPath: p.join(directory.path, '_rp_poster.jpg'),
        maxSize: 1200,
      ),
    ]);

    expect(controller.posterOnDisk(), controller.posterPath());

    expect(await controller.removePoster(), isTrue);
    expect(controller.posterOnDisk(), isNull);
    expect(images.loadSync(directory.path).of(ImageKind.poster), isEmpty);

    directory.deleteSync(recursive: true);
  });

  // A pasted link is processed exactly like a file the user picked: the same
  // format check, the same resize. The download itself goes to a temporary
  // file, because ffmpeg reads files, and is removed afterwards.
  test('a pasted link is processed like a picked file', () async {
    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    final tabManager = TabManager();
    final release = testRelease(directory.path, fields: FieldValues());
    final tabId = tabManager.addReleaseEditor(release);

    final ffmpeg = _FakeFfmpeg();
    final downloader = _FakeDownloader(
      DownloadSuccess('', ContentType('image', 'jpeg')),
    );
    final controller = ReleaseEditorController(
      release: release,
      store: ReleaseStore(),
      tabManager: tabManager,
      ffprobe: _FakeProbe(
        const MediaInfo(
          fileSize: '',
          duration: '',
          durationSeconds: null,
          videoType: '',
          videoFormat: '',
          videoStream: '',
          audioStream: '',
        ),
      ),
      ffmpeg: ffmpeg,
      downloader: downloader,
      images: ImagesStore(),
      urlOpener: _FakeUrlOpener(const UrlOpened()),
      pathOpener: _FakePathOpener(const PathOpened()),
      tabId: tabId,
    );

    expect(
      (await controller.setPosterFromUrl('not a link') as PosterFailure).kind,
      PosterFailureKind.invalidUrl,
    );

    expect(
      (await controller.setPosterFromUrl(
        'ftp://example.com/poster.jpg',
      ) as PosterFailure).kind,
      PosterFailureKind.invalidUrl,
      reason: 'only http and https',
    );

    expect(
      (await controller.setPosterFromUrl(
        'https://example.com/poster.png',
      ) as PosterFailure).kind,
      PosterFailureKind.wrongFormat,
      reason: 'a link that names a format is judged from its path, not from its query',
    );

    expect(
      downloader.requestedUrl,
      isNull,
      reason: 'a link that is rejected is not downloaded',
    );

    downloader.result = const DownloadFailure(DownloadFailureKind.failed);

    expect(
      (await controller.setPosterFromUrl(
        'https://example.com/poster.jpg',
      ) as PosterFailure).kind,
      PosterFailureKind.downloadFailed,
    );

    // The same path as a picked file: the poster at most 1200 px, and the
    // temporary download is not left behind.
    downloader.result = DownloadSuccess('', ContentType('image', 'jpeg'));

    expect(
      await controller.setPosterFromUrl(
        'https://example.com/images/poster.jpg?width=800',
      ),
      isA<PosterSuccess>(),
    );

    expect(
      downloader.requestedUrl,
      Uri.parse('https://example.com/images/poster.jpg?width=800'),
    );

    expect(ffmpeg.resizeCalls, [
      (
        inputPath: downloader.destinationPath,
        outputPath: controller.posterPath(),
        maxSize: 1200,
      ),
    ]);

    expect(
      File(downloader.destinationPath!).existsSync(),
      isFalse,
      reason: 'the download is not part of the release',
    );

    directory.deleteSync(recursive: true);
  });

  // A link that names no format is judged by what its response says. A StashDB
  // image is `stashdb.org/images/<uuid>`, which is such a link.
  test('a link that names no format is judged by its response', () async {
    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    final tabManager = TabManager();
    final release = testRelease(directory.path, fields: FieldValues());
    final tabId = tabManager.addReleaseEditor(release);

    final ffmpeg = _FakeFfmpeg();
    final downloader = _FakeDownloader(
      DownloadSuccess('', ContentType('image', 'jpeg')),
    );
    final controller = ReleaseEditorController(
      release: release,
      store: ReleaseStore(),
      tabManager: tabManager,
      ffprobe: _FakeProbe(
        const MediaInfo(
          fileSize: '',
          duration: '',
          durationSeconds: null,
          videoType: '',
          videoFormat: '',
          videoStream: '',
          audioStream: '',
        ),
      ),
      ffmpeg: ffmpeg,
      downloader: downloader,
      images: ImagesStore(),
      urlOpener: _FakeUrlOpener(const UrlOpened()),
      pathOpener: _FakePathOpener(const PathOpened()),
      tabId: tabId,
    );

    const link =
        'https://stashdb.org/images/0f9d6b7c-8a2e-4c1b-9d3f-6e5a4b3c2d1e';

    expect(await controller.setPosterFromUrl(link), isA<PosterSuccess>());

    expect(
      p.extension(downloader.destinationPath!),
      isEmpty,
      reason: 'the name of the temporary file carries no format',
    );

    // The same link answered with something the app does not accept is
    // rejected, even though its path would have passed.
    downloader.result = DownloadSuccess('', ContentType('image', 'png'));

    expect(
      (await controller.setPosterFromUrl(link) as PosterFailure).kind,
      PosterFailureKind.wrongFormat,
    );

    // A response that says nothing is rejected too.
    downloader.result = DownloadSuccess('', null);

    expect(
      (await controller.setPosterFromUrl(link) as PosterFailure).kind,
      PosterFailureKind.wrongFormat,
    );

    expect(
      ffmpeg.resizeCalls.length,
      1,
      reason: 'only the accepted link reached ffmpeg',
    );

    directory.deleteSync(recursive: true);
  });

  // The defaults belong to the field list, not to the values, so a new release
  // gets them when the store creates it and a loaded one shows what its file
  // contains.
  test('a new release starts with the default video quality', () async {
    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    final release = await ReleaseStore().create(
      savePath: directory.path,
      name: 'x',
      tracker: Tracker.pornolab,
      releaseType: ReleaseType.singleVideo,
      torrentPrivate: true,
      includeAppSignature: true,
    );

    expect(release.fields.value('videoQuality'), 'SiteRip');

    // A loaded release shows what its manifest contains, not the default.
    expect(
      FieldValues.fromJson({'videoQuality': 'BDRip'}).value('videoQuality'),
      'BDRip',
    );
    expect(FieldValues.fromJson({}).value('videoQuality'), '');

    directory.deleteSync(recursive: true);
  });

  // Nothing is picked when a release is created, so there is no source and no
  // item: an item is a real file on disk (`ai/release_structure.md` §2).
  test('a new release has no source and no item', () async {
    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    final release = await ReleaseStore().create(
      savePath: directory.path,
      name: 'x',
      tracker: Tracker.pornolab,
      releaseType: ReleaseType.singleVideo,
      torrentPrivate: true,
      includeAppSignature: true,
    );

    expect(release.source, '');
    expect(release.items, isEmpty);

    directory.deleteSync(recursive: true);
  });

  // Picking a file records what was picked and the item it is. A picked file is
  // treated as a directory containing only itself, so the item path is the
  // filename, and that path is the record id the image records link to.
  test('picking a file records the source and the item it is', () async {
    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );
    final file = File(p.join(directory.path, 'movie.mp4'));
    file.writeAsStringSync('not a real video file');

    final tabManager = TabManager();
    final release = testRelease(directory.path);
    final tabId = tabManager.addReleaseEditor(release);

    final controller = ReleaseEditorController(
      release: release,
      store: ReleaseStore(),
      tabManager: tabManager,
      ffprobe: _FakeProbe(
        const MediaInfo(
          fileSize: '',
          duration: '',
          durationSeconds: null,
          videoType: '',
          videoFormat: '',
          videoStream: '',
          audioStream: '',
        ),
      ),
      ffmpeg: _FakeFfmpeg(),
      downloader: _FakeDownloader(
        DownloadSuccess('', ContentType('image', 'jpeg')),
      ),
      images: ImagesStore(),
      urlOpener: _FakeUrlOpener(const UrlOpened()),
      pathOpener: _FakePathOpener(const PathOpened()),
      tabId: tabId,
    );

    expect(controller.setSource(file.path), isTrue);
    expect(release.source, file.path);
    expect(release.items.single.path, 'movie.mp4');
    expect(release.items.single.type, itemTypeVideo);
    expect(release.absolutePath(release.items.single), file.path);
    expect(tabManager.tabs.single.hasUnsavedChanges, isTrue);

    // The same path again is not a change, so it does not mark the tab dirty
    // again.
    expect(controller.setSource(file.path), isFalse);

    directory.deleteSync(recursive: true);
  });

  // The shape the block has is part of `release.json`, so it is part of the
  // save and marks the tab dirty the same way a field does.
  test(
    'the block shape marks the tab dirty, and the same shape again does not',
    () {
      final tabManager = TabManager();
      final release = testVideoPackRelease('/tmp/x');
      final tabId = tabManager.addReleaseEditor(release);

      final controller = ReleaseEditorController(
        release: release,
        store: ReleaseStore(),
        tabManager: tabManager,
        ffprobe: _FakeProbe(
          const MediaInfo(
            fileSize: '',
            duration: '',
            durationSeconds: null,
            videoType: '',
            videoFormat: '',
            videoStream: '',
            audioStream: '',
          ),
        ),
        ffmpeg: _FakeFfmpeg(),
        downloader: _FakeDownloader(
          DownloadSuccess('', ContentType('image', 'jpeg')),
        ),
        images: ImagesStore(),
        urlOpener: _FakeUrlOpener(const UrlOpened()),
        pathOpener: _FakePathOpener(const PathOpened()),
        tabId: tabId,
      );

      expect(controller.setScreenshotLayout(ScreenshotLayout.byItem), isTrue);
      expect(release.screenshotLayout, ScreenshotLayout.byItem);
      expect(tabManager.tabs.single.hasUnsavedChanges, isTrue);

      expect(controller.setScreenshotLayout(ScreenshotLayout.byItem), isFalse);
    },
  );

  // The signature flag is part of `release.json` for the same reason the block
  // shape is, so it marks the tab dirty the same way a field does.
  test(
    'the signature flag marks the tab dirty, and the same flag again does not',
    () {
      final tabManager = TabManager();
      final release = testVideoPackRelease('/tmp/x');
      final tabId = tabManager.addReleaseEditor(release);

      final controller = ReleaseEditorController(
        release: release,
        store: ReleaseStore(),
        tabManager: tabManager,
        ffprobe: _FakeProbe(
          const MediaInfo(
            fileSize: '',
            duration: '',
            durationSeconds: null,
            videoType: '',
            videoFormat: '',
            videoStream: '',
            audioStream: '',
          ),
        ),
        ffmpeg: _FakeFfmpeg(),
        downloader: _FakeDownloader(
          DownloadSuccess('', ContentType('image', 'jpeg')),
        ),
        images: ImagesStore(),
        urlOpener: _FakeUrlOpener(const UrlOpened()),
        pathOpener: _FakePathOpener(const PathOpened()),
        tabId: tabId,
      );

      expect(controller.setIncludeAppSignature(false), isTrue);
      expect(release.includeAppSignature, isFalse);
      expect(tabManager.tabs.single.hasUnsavedChanges, isTrue);

      expect(controller.setIncludeAppSignature(false), isFalse);
    },
  );

  // The Private flag is part of `release.json` for the same reason the
  // signature flag is, so it marks the tab dirty the same way a field does. The
  // row is the Torrent section's, so the write is the controller's and the
  // section reports it.
  test(
    'the private flag marks the tab dirty, and the same flag again does not',
    () {
      final tabManager = TabManager();
      final release = testVideoPackRelease('/tmp/x');
      final tabId = tabManager.addReleaseEditor(release);

      final controller = ReleaseEditorController(
        release: release,
        store: ReleaseStore(),
        tabManager: tabManager,
        ffprobe: _FakeProbe(
          const MediaInfo(
            fileSize: '',
            duration: '',
            durationSeconds: null,
            videoType: '',
            videoFormat: '',
            videoStream: '',
            audioStream: '',
          ),
        ),
        ffmpeg: _FakeFfmpeg(),
        downloader: _FakeDownloader(
          DownloadSuccess('', ContentType('image', 'jpeg')),
        ),
        images: ImagesStore(),
        urlOpener: _FakeUrlOpener(const UrlOpened()),
        pathOpener: _FakePathOpener(const PathOpened()),
        tabId: tabId,
      );

      expect(controller.setTorrentPrivate(false), isTrue);
      expect(release.torrentPrivate, isFalse);
      expect(tabManager.tabs.single.hasUnsavedChanges, isTrue);

      expect(controller.setTorrentPrivate(false), isFalse);
    },
  );

  // A confirmed change is a run that already changed the file the flag
  // describes, so the record has to agree with it at once: the value is written
  // there and then, and the tab is not marked dirty, because there is nothing
  // left to save.
  test(
    'the flag a run changed is written to the manifest and does not mark the '
    'tab dirty',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'release_prepper_test',
      );

      final store = ReleaseStore();
      final release = await store.create(
        savePath: directory.path,
        name: 'release',
        tracker: Tracker.pornolab,
        releaseType: ReleaseType.singleVideo,
        torrentPrivate: true,
        includeAppSignature: true,
      );

      final tabManager = TabManager();
      final tabId = tabManager.addReleaseEditor(release);

      final controller = ReleaseEditorController(
        release: release,
        store: store,
        tabManager: tabManager,
        ffprobe: _FakeProbe(
          const MediaInfo(
            fileSize: '',
            duration: '',
            durationSeconds: null,
            videoType: '',
            videoFormat: '',
            videoStream: '',
            audioStream: '',
          ),
        ),
        ffmpeg: _FakeFfmpeg(),
        downloader: _FakeDownloader(
          DownloadSuccess('', ContentType('image', 'jpeg')),
        ),
        images: ImagesStore(),
        urlOpener: _FakeUrlOpener(const UrlOpened()),
        pathOpener: _FakePathOpener(const PathOpened()),
        tabId: tabId,
      );

      await controller.saveTorrentPrivate(false);

      final written = jsonDecode(
        File(p.join(release.directoryPath, 'release.json')).readAsStringSync(),
      ) as Map<String, dynamic>;

      expect(written['torrentPrivate'], isFalse);
      expect(tabManager.tabs.single.hasUnsavedChanges, isFalse);

      directory.deleteSync(recursive: true);
    },
  );

  // A manifest that could not be written is not reported, the same rule as
  // the stamp: the file the run changed is the thing the flag describes, and
  // the next write puts the record right.
  test('a manifest that cannot be written is not reported', () async {
    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    final store = ReleaseStore();
    final release = await store.create(
      savePath: directory.path,
      name: 'release',
      tracker: Tracker.pornolab,
      releaseType: ReleaseType.singleVideo,
      torrentPrivate: true,
      includeAppSignature: true,
    );

    final tabManager = TabManager();
    final tabId = tabManager.addReleaseEditor(release);

    final controller = ReleaseEditorController(
      release: release,
      store: store,
      tabManager: tabManager,
      ffprobe: _FakeProbe(
        const MediaInfo(
          fileSize: '',
          duration: '',
          durationSeconds: null,
          videoType: '',
          videoFormat: '',
          videoStream: '',
          audioStream: '',
        ),
      ),
      ffmpeg: _FakeFfmpeg(),
      downloader: _FakeDownloader(
        DownloadSuccess('', ContentType('image', 'jpeg')),
      ),
      images: ImagesStore(),
      urlOpener: _FakeUrlOpener(const UrlOpened()),
      pathOpener: _FakePathOpener(const PathOpened()),
      tabId: tabId,
    );

    directory.deleteSync(recursive: true);

    await controller.saveTorrentPrivate(false);

    expect(release.torrentPrivate, isFalse);
    expect(tabManager.tabs.single.hasUnsavedChanges, isFalse);
  });

  // For a picked directory the item is under it, which is what a pack needs. A
  // picked file is treated as a directory containing only itself, so the item
  // is the source.
  test('an item path is relative to the source', () {
    final pickedDirectory = Release(
      name: 'x',
      directoryPath: '/tmp/x',
      tracker: Tracker.pornolab,
      releaseType: ReleaseType.photosetPack,
      source: '/home/user/videos',
      fields: FieldValues(),
      items: [
        ReleaseItem(
          path: 'movie.mp4',
          type: itemTypeVideo,
          fields: FieldValues(),
        ),
      ],
    );

    expect(
      pickedDirectory.absolutePath(pickedDirectory.items.single),
      p.join('/home/user/videos', 'movie.mp4'),
    );

    final pickedFile = testRelease(
      '/tmp/x',
      source: '/home/user/videos/movie.mp4',
    );

    expect(
      pickedFile.absolutePath(pickedFile.items.single),
      '/home/user/videos/movie.mp4',
    );
  });

  // A photoset pack has its own field list, so the form shows those names and
  // none of the video ones. The values the scan counts are read-only, because
  // the user cannot edit what the app fills. The name the post is titled with
  // is this type's own, because a pack has no title for one set, so the words
  // for it are this type's and not the ones the shared names resolve to
  // (`ai/photoset_pack.md` §3, `ai/single_photoset.md` §4).
  testWidgets('a photoset pack shows its own fields', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testPackRelease('/tmp/x'));

    for (final name in [
      'titleOrActress',
      'siteOrJournal',
      'period',
      'genreTags',
      'description',
      'additionalInfo',
    ]) {
      expect(fieldOf(tester, name).readOnly, isFalse, reason: name);
    }

    for (final name in [
      'photosetCount',
      'totalPhotoCount',
      'pickedPhotoCount',
      'totalSize',
      'minResolution',
      'maxResolution',
    ]) {
      expect(fieldOf(tester, name).readOnly, isTrue, reason: name);
    }

    // The words this type's own name resolves to. The single photoset's words
    // for the names this form does not have are not shown here, and neither are
    // the words the other types use for them.
    expect(find.text('Title (or actress name)'), findsOneWidget);

    // The video field list is not part of a pack form.
    for (final name in ['videoTitle', 'cast', 'videoQuality', 'fileSize']) {
      expect(find.byKey(ValueKey(name)), findsNothing, reason: name);
    }
  });

  // The name the post is titled with is the first name of this type's field
  // list, and the form draws its rows in the order the list gives them, so its
  // row is the first row of fields in the form's first column, below the poster
  // box and above the site row (`ai/photoset_pack.md` §3).
  testWidgets('the title row is the first row of a pack form', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testPackRelease('/tmp/x'));

    final title = tester.getRect(find.byKey(const ValueKey('titleOrActress')));
    final site = tester.getRect(find.byKey(const ValueKey('siteOrJournal')));

    // A row is as wide as the column it is in, so the two are the same width.
    expect(title.width, closeTo(site.width, 0.5));
    expect(title.left, closeTo(site.left, 0.5));

    // The row before the site, with the gap between the rows of a column.
    expect(site.top - title.bottom, closeTo(16, 0.5));
  });

  // The count the pick wrote is a field row like the counts the scan took, and
  // it is drawn after the total, because the two are read together as the pair
  // the post shows (`ai/picking.md` §7, `ai/single_photoset.md` §3). The two
  // are rows of the Source folder section, as the values the scan counted are
  // for every type whose source is a folder (`ai/doc.md` §2). One helper for
  // both types, for the same reason the navigation checks are one.
  Future<void> checkPickedAfterTotal(
    WidgetTester tester,
    Release release,
  ) async {
    await openEditor(tester, release);

    final total = tester.getRect(find.byKey(const ValueKey('totalPhotoCount')));
    final picked = tester.getRect(
      find.byKey(const ValueKey('pickedPhotoCount')),
    );

    // A row is as wide as the column it is in, so the two are the same width.
    expect(picked.width, closeTo(total.width, 0.5));
    expect(picked.left, closeTo(total.left, 0.5));

    // The row after the total, with the gap between the rows of a column.
    expect(picked.top - total.bottom, closeTo(16, 0.5));
  }

  testWidgets('a pack form draws the picked count after the total count', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await checkPickedAfterTotal(tester, testPackRelease('/tmp/x'));
  });

  testWidgets(
    'a single photoset form draws the picked count after the total count',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      await checkPickedAfterTotal(tester, testSinglePhotosetRelease('/tmp/x'));
    },
  );

  // A photoset is not a StashDB scene and a pack has no frames to generate, so
  //
  // the Stash section is not part of its form. The sections it does have are
  // the
  //
  // list of sets and the one drawing the picked pictures; the second titles
  // itself
  //
  // with the word the app uses for a release's pictures, which is the same for
  //
  // both types, and the first is the list this type has (`ai/picking.md` §7).
  // The
  //
  // poster belongs to the release rather than to an item, so a pack still has
  // it.
  testWidgets(
    'a pack form shows the list and the pictures, not the video sections',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testPackRelease('/tmp/x'));

      expect(find.byKey(const ValueKey('stashSection')), findsNothing);
      expect(find.byKey(const ValueKey('photosetListSection')), findsOneWidget);
      expect(find.byKey(const ValueKey('photosetSection')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('photosetSection')),
          matching: find.text('Screenshots'),
        ),
        findsOneWidget,
      );
      expect(find.text('Poster image'), findsOneWidget);
    },
  );

  // The other way round: the section list is per release type, not one list for
  // everything.
  testWidgets(
    'a video form shows the Screenshots section and not the photoset section',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testRelease('/tmp/x'));

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('screenshotsSection')),
          matching: find.text('Screenshots'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('photosetSection')), findsNothing);
    },
  );

  // The defaults belong to the field list, so a type with no defaults of its
  // own starts with empty values.
  test('a new pack release starts with no values', () async {
    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    final release = await ReleaseStore().create(
      savePath: directory.path,
      name: 'x',
      tracker: Tracker.pornolab,
      releaseType: ReleaseType.photosetPack,
      torrentPrivate: true,
      includeAppSignature: true,
    );

    for (final name in [
      'siteOrJournal',
      'period',
      'genreTags',
      'photosetCount',
    ]) {
      expect(release.fields.value(name), '', reason: name);
    }

    directory.deleteSync(recursive: true);
  });

  // A video pack has its own field list. The names it reuses are the ones the
  // other types already have, so they are editable here as everywhere; the
  // three aggregates are what the scan writes, so they read as text the app
  // wrote (`ai/video_pack.md` §3, §6).
  testWidgets('a video pack shows its own fields', (tester) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testVideoPackRelease('/tmp/x'));

    for (final name in [
      'subsiteAndSite',
      'cast',
      'period',
      'genreTags',
      'description',
      'additionalInfo',
    ]) {
      expect(fieldOf(tester, name).readOnly, isFalse, reason: name);
    }

    for (final name in [
      'totalSize',
      'videoCount',
      'videoResolutions',
      'videoFormats',
    ]) {
      expect(fieldOf(tester, name).readOnly, isTrue, reason: name);
    }

    // The names another type has are not part of this form.
    for (final name in ['photosetCount', 'siteOrJournal', 'videoQuality']) {
      expect(find.byKey(ValueKey(name)), findsNothing, reason: name);
    }
  });

  // The Source folder section puts the path first, then the aggregates in field
  // list order, with the total first among the aggregates.
  testWidgets(
    'the total size row is the first aggregate in the Source folder section',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testVideoPackRelease('/tmp/x'));

      final path = tester.getRect(find.byKey(sourceRowKey));
      final total = tester.getRect(find.byKey(const ValueKey('totalSize')));
      final count = tester.getRect(find.byKey(const ValueKey('videoCount')));

      expect(total.top, greaterThan(path.bottom));
      expect(total.left, closeTo(count.left, 0.5), reason: 'one column');
      expect(total.top, lessThan(count.top));
    },
  );

  // The same rule as the size field's: the model stores the byte count and the
  // row shows the human form as well. Which fields do that is the field list's,
  // so the total is shown the same way as a single video's size.
  testWidgets('the total size row shows the byte count formatted', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final release = testVideoPackRelease('/tmp/x');
    release.fields.setValue('totalSize', '10200000000');

    await openEditor(tester, release);

    expect(
      fieldOf(tester, 'totalSize').controller?.text,
      '9.5 GiB (10200000000 bytes)',
    );
    expect(
      release.fields.value('totalSize'),
      '10200000000',
      reason: 'the value that is saved is the byte count, not the text shown',
    );
  });

  // A pack is not one scene and has no single video to take a frame from, so
  // the Stash section and the video thumbnail are not part of its form, and the
  // Video pack section takes the place of the Screenshots one. The poster
  // belongs to the release rather than to an item, so a pack still has it
  // (`ai/video_pack.md` §6).
  testWidgets(
    'a video pack form shows the Video pack section and not the video sections',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testVideoPackRelease('/tmp/x'));

      expect(find.byKey(const ValueKey('stashSection')), findsNothing);
      expect(find.text('Screenshots'), findsNothing);
      expect(find.text('Video thumbnail'), findsNothing);
      expect(find.byKey(const ValueKey('photosetBlock')), findsNothing);
      expect(find.byKey(const ValueKey('videoPackSection')), findsOneWidget);
      expect(find.text('Poster image'), findsOneWidget);
    },
  );

  // The source row is not a field, so its label is the one the release type
  // has: a folder with videos is a different thing to pick than a folder with
  // photosets.
  testWidgets('a video pack form labels its source row as the video folder', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testVideoPackRelease('/tmp/x'));

    expect(find.text('Folder with the videos'), findsOneWidget);
    expect(find.text('Folder with the photosets'), findsNothing);
  });

  // The names a single photoset has are the ones the other types already have,
  // so the form is the same shape; only the words differ, because a model is
  // the same value as a cast and a set name the same value as a title
  // (`ai/single_photoset.md` §4).
  testWidgets('a single photoset shows its own fields and its own labels', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testSinglePhotosetRelease('/tmp/x'));

    for (final name in [
      'cast',
      'videoTitle',
      'siteOrJournal',
      'productionDate',
      'genreTags',
      'description',
      'additionalInfo',
    ]) {
      expect(fieldOf(tester, name).readOnly, isFalse, reason: name);
    }

    for (final name in [
      'totalPhotoCount',
      'pickedPhotoCount',
      'totalSize',
      'minResolution',
      'maxResolution',
      'imageFormats',
    ]) {
      expect(fieldOf(tester, name).readOnly, isTrue, reason: name);
    }

    // One set has no count of sets, and a photoset has no period.
    for (final name in ['photosetCount', 'period']) {
      expect(find.byKey(ValueKey(name)), findsNothing, reason: name);
    }

    expect(find.text('Model'), findsOneWidget);
    expect(find.text('Set name'), findsOneWidget);
    expect(find.text('Cast'), findsNothing);
    expect(find.text('Video title'), findsNothing);
  });

  // The same section as a pack, because nothing in the layout branches on the
  // type: the one widget that lists the sets and draws the pictures, with only
  // the words differing (`ai/single_photoset.md` §7, `ai/picking.md` §7). The
  // Stash row is drawn here, because this type's field list names the scene
  // link the row is (`ai/single_photoset.md` §9), and the video sections are
  // not, because there is no video to take a frame from.
  testWidgets(
    'a single photoset form shows the photoset section, not the video sections',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testSinglePhotosetRelease('/tmp/x'));

      // The row this type's field list names, so the row is drawn.
      expect(find.byKey(const ValueKey('stashSection')), findsOneWidget);
      expect(find.byKey(const ValueKey('photosetSection')), findsOneWidget);

      // The word for the pictures is said twice: as the section's title and as
      //
      // the rail row that names it. It is the same word the pack has, and there
      //
      // is no list for this type, so no row names one (`ai/picking.md` §7).
      expect(find.text('Screenshots'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('photosetListSection')), findsNothing);

      expect(find.text('Poster image'), findsOneWidget);
    },
  );

  // The same placement as the single video form: the scene link row is the
  // first row of the column this type's fields are in, under its poster box,
  // because it is what the form is filled from (`ai/single_photoset.md` §9).
  testWidgets('the scene row is the first row of the single photoset form', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testSinglePhotosetRelease('/tmp/x'));

    final content = tester.getRect(
      find.byKey(const ValueKey('releaseEditorContent')),
    );
    final poster = tester.getRect(find.byType(AspectRatio).first);
    final row = tester.getRect(find.byKey(const ValueKey('stashSection')));
    final firstField = find.byKey(const ValueKey('siteOrJournal'));

    // A row is as wide as the column it is in.
    expect(row.width, closeTo(tester.getRect(firstField).width, 0.5));

    // The poster is the area above the columns, so the row is not under it at
    // its left edge but at the left edge of the first column, and it is the
    // first row of that column.
    expect(row.left, closeTo(content.left + 24, 0.5));
    expect(row.top, greaterThan(poster.bottom));
    expect(row.top, lessThan(tester.getRect(firstField).top));
  });

  // A single set is a folder with photos in it, not a folder with sets in it,
  // so the source row says which one it is.
  testWidgets(
    'a single photoset form labels its source row as the folder with the photos',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testSinglePhotosetRelease('/tmp/x'));

      expect(find.text('Folder with the photos'), findsOneWidget);
      expect(find.text('Folder with the photosets'), findsNothing);
    },
  );

  // The catch-all type has no field the user writes, so the form is the poster
  // box and the values the scan counted. The names are the ones the photoset
  // types already have; only the words differ, because a folder of images is
  // not a set of photos (`ai/release_structure.md` §6,
  // `ai/image_folder_upload.md` §4).
  testWidgets('an image folder shows its own fields and its own labels', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    await openEditor(tester, testImageFolderRelease('/tmp/x'));

    for (final name in [
      'totalPhotoCount',
      'minResolution',
      'maxResolution',
      'imageFormats',
    ]) {
      expect(fieldOf(tester, name).readOnly, isTrue, reason: name);
    }

    // There is no left column: this type has no field the user writes.
    for (final name in [
      'cast',
      'videoTitle',
      'siteOrJournal',
      'productionDate',
      'genreTags',
      'description',
      'photosetCount',
      'period',
    ]) {
      expect(find.byKey(ValueKey(name)), findsNothing, reason: name);
    }

    expect(find.text('Images (total)'), findsOneWidget);
    expect(find.text('Minimum image resolution'), findsOneWidget);
    expect(find.text('Maximum image resolution'), findsOneWidget);
    expect(find.text('Photos (total)'), findsNothing);
    expect(find.text('Minimum photo resolution'), findsNothing);
  });

  // The section the type has is its own, and the poster belongs to the release
  // rather than to an item, so this type has it too (`ai/doc.md` §5).
  testWidgets(
    'an image folder form shows the Image folder section and not the other sections',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testImageFolderRelease('/tmp/x'));

      expect(find.byKey(const ValueKey('stashSection')), findsNothing);
      expect(find.text('Screenshots'), findsNothing);
      expect(find.byKey(const ValueKey('photosetBlock')), findsNothing);
      expect(find.byKey(const ValueKey('videoPackSection')), findsNothing);
      expect(find.byKey(const ValueKey('imageFolderSection')), findsOneWidget);
      expect(find.text('Poster image'), findsOneWidget);

      // The image folder type has no title to send, so it is not one of the
      // types the Upload draft feature covers (`ai/uploading_draft.md` §4).
      expect(find.byKey(const ValueKey('draftSection')), findsNothing);
    },
  );

  // A folder with images in it is a different thing to pick than a folder with
  // photosets, so the source row says which one it is.
  testWidgets(
    'an image folder form labels its source row as the folder with the images',
    (tester) async {
      tester.view.physicalSize = const Size(2000, 2000);
      tester.view.devicePixelRatio = 1.0;

      await openEditor(tester, testImageFolderRelease('/tmp/x'));

      expect(find.text('Folder with the images'), findsOneWidget);
      expect(find.text('Folder with the photosets'), findsNothing);
    },
  );

  // A picked directory is the source the scan writes its items from, so picking
  // one records the source and creates no item (`ai/photoset_pack.md` §4).
  test('picking a directory records the source but creates no item', () {
    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    final tabManager = TabManager();
    final release = testPackRelease(directory.path);
    final tabId = tabManager.addReleaseEditor(release);

    final controller = ReleaseEditorController(
      release: release,
      store: ReleaseStore(),
      tabManager: tabManager,
      ffprobe: _FakeProbe(
        const MediaInfo(
          fileSize: '',
          duration: '',
          durationSeconds: null,
          videoType: '',
          videoFormat: '',
          videoStream: '',
          audioStream: '',
        ),
      ),
      ffmpeg: _FakeFfmpeg(),
      downloader: _FakeDownloader(
        DownloadSuccess('', ContentType('image', 'jpeg')),
      ),
      images: ImagesStore(),
      urlOpener: _FakeUrlOpener(const UrlOpened()),
      pathOpener: _FakePathOpener(const PathOpened()),
      tabId: tabId,
    );

    expect(controller.setSource(directory.path), isTrue);
    expect(release.source, directory.path);
    expect(release.items, isEmpty);

    directory.deleteSync(recursive: true);
  });

  // The Message section shows the message and the editor marks the row, so the
  // two are tested together: the section is the widget that runs the check,
  // this widget is the one that builds the rows. Only a row the user can type
  // into is marked; the ones the app fills are not, because the user cannot
  // fix them here.
  testWidgets('a field a generation refused is marked on its row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    // The Generate button is drawn only when the poster is on the poster
    // hoster, so the record has to say it is.
    await tester.runAsync(
      () => writePosterRecord(
        directory.path,
        urls: {
          posterHoster: {'direct_url': 'https://example.test/poster.jpg'},
        },
      ),
    );

    final fields = completeFields();
    fields.setValue('cast', '');

    await openEditor(
      tester,
      testRelease(directory.path, fields: fields),
      messageBundle: _FakeBundle('{{videoTitle}}'),
    );

    final generate = find.descendant(
      of: find.byKey(const ValueKey('messageSection')),
      matching: find.widgetWithText(FilledButton, 'Generate'),
    );
    await tester.ensureVisible(generate);
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await tapInView(tester, generate);

      // The generation is real IO, so the row it writes is what the test waits
      // for.
      await waitUntilFound(tester, find.text('Cast is required.'));
    });

    // The row shows the words for the problem, the same ones the message
    // shows. The message is the joined lines, so this finds the row rather
    // than the message.
    expect(find.text('Cast is required.'), findsOneWidget);

    // Filling the field takes the error away, because the row shows the rule
    // as it stands rather than what was reported once.
    await tester.enterText(find.byKey(const ValueKey('cast')), 'Jane Doe');
    await tester.pump();

    expect(find.text('Cast is required.'), findsNothing);

    directory.deleteSync(recursive: true);
  });

  // What the Message section shows is a render of the values the form holds, so
  // a field this widget writes makes it stale. The section is not the widget
  // that builds the rows, so the notice goes out from the single write path
  // (rule 3).
  testWidgets('typing in a field clears what the Message section shows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2000, 2000);
    tester.view.devicePixelRatio = 1.0;

    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );

    // The box is drawn only when there is something in it, and the generation
    // gate needs the poster on the poster hoster.
    await tester.runAsync(() async {
      await writePosterRecord(
        directory.path,
        urls: {
          posterHoster: {'direct_url': 'https://example.test/poster.jpg'},
        },
      );
      await MessageStore().save(
        directory.path,
        MessageStore.messageFile,
        'a generated message',
      );
    });

    await openEditor(
      tester,
      testRelease(directory.path),
      messageBundle: _FakeBundle('{{videoTitle}}'),
    );

    final box = find.byKey(const ValueKey('messageText'));

    expect(
      tester.widget<TextField>(box).controller!.text,
      'a generated message',
    );

    await tester.runAsync(() async {
      await tester.enterText(find.byKey(const ValueKey('cast')), 'Jane Doe');

      // Typing makes what the section shows stale, and the message file goes
      // with it, which is real IO. The placeholder coming back is the point the
      // invalidation reached the section.
      await waitUntilFound(tester, find.text('Nothing generated yet.'));
    });

    // An empty box is not drawn: the section shows its placeholder instead,
    // which is what an empty message looks like.
    expect(find.byKey(const ValueKey('messageText')), findsNothing);
    expect(find.text('Nothing generated yet.'), findsOneWidget);

    // The files go with the box, because the files always match what the
    // section shows.
    expect(
      File(p.join(directory.path, MessageStore.messageFile)).existsSync(),
      isFalse,
    );

    directory.deleteSync(recursive: true);
  });
}

class _FakeProbe implements Ffprobe {
  _FakeProbe(this.info);

  final MediaInfo info;

  String? probedPath;

  @override
  ToolRunner get runner => testRunner();

  @override
  Future<ToolRunResult> version({required String releaseDirectory}) async =>
      const ToolRunSuccess(stdout: '', stderr: '');

  @override
  Future<MediaProbeResult> probe({
    required String releaseDirectory,
    required String filePath,
  }) async {
    probedPath = filePath;

    return MediaProbeSuccess(info);
  }
}

class _FakeFfmpeg implements Ffmpeg {
  /// Every resize call, in the order the controller made them.
  final resizeCalls = <({String inputPath, String outputPath, int maxSize})>[];

  /// Every screenshot call, in the order the controller made them.
  final screenshotCalls =
      <({String inputPath, String outputPath, double seekSeconds})>[];

  @override
  ToolRunner get runner => testRunner();

  @override
  Future<ToolRunResult> version({required String releaseDirectory}) async =>
      const ToolRunSuccess(stdout: '', stderr: '');

  @override
  Future<ToolRunResult> resizeImage({
    required String releaseDirectory,
    required String inputPath,
    required String outputPath,
    required int maxSize,
  }) async {
    resizeCalls.add((
      inputPath: inputPath,
      outputPath: outputPath,
      maxSize: maxSize,
    ));

    writeImage(outputPath);

    return const ToolRunSuccess(stdout: '', stderr: '');
  }

  @override
  Future<ToolRunResult> screenshot({
    required String releaseDirectory,
    required String inputPath,
    required String outputPath,
    required double seekSeconds,
  }) async {
    screenshotCalls.add((
      inputPath: inputPath,
      outputPath: outputPath,
      seekSeconds: seekSeconds,
    ));

    writeImage(outputPath);

    return const ToolRunSuccess(stdout: '', stderr: '');
  }

  /// The widget test needs a file to be there. Its contents are not a real
  /// image: that test checks that the box shows an image for this path, not
  /// that it decodes one.
  void writeImage(String path) {
    File(path).writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);
  }
}

/// A completer the test can tell apart from the ones the image cache holds, so
/// it can tell whether a path is in the cache.
class _SentinelCompleter extends ImageStreamCompleter {}

class _FakeDownloader implements ImageDownloader {
  _FakeDownloader(this.result);

  /// What the next call answers with.
  DownloadResult result;

  Uri? requestedUrl;
  String? destinationPath;

  @override
  HttpClient get client => HttpClient();

  @override
  Future<DownloadResult> download(Uri url, String destinationPath) async {
    requestedUrl = url;
    this.destinationPath = destinationPath;

    // A failure means nothing was written, so the caller can tell the two
    // apart.
    if (result is DownloadSuccess) {
      File(destinationPath).writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);
    }

    return result;
  }
}

// The picker is a plugin, so a test that reaches it installs its platform
// interface. Nothing is returned, so the widget stops after the pick and the
// test only sees that the pick was asked for.
class _FakeFilePicker extends FilePickerPlatform {
  int calls = 0;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    calls += 1;

    return null;
  }
}
