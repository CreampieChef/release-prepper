import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../feature/release/release.dart';
import 'tracker_config.dart';

/// Reads `tracker_config.json` in the app data directory — the one
/// `path_provider` gives and `settings.json` already lives in (`ai/doc.md` §7).
/// It is the app's first file the user can change without building the app
/// again, which is why the rules are values in a file rather than numbers in
/// the code.
///
/// The first read writes the file with the rules the app knows, so there is
/// something to edit. That is the only point this feature writes: a read does
/// not put a file right, and a file the reader rejects is left as the user
/// wrote it rather than replaced with what the app would have written for it.
///
/// The rules are read once per application run, on the first use, and the
/// answer is kept for the life of the app, so a change made to the file is
/// what the next start uses rather than what the next run uses
/// (`ai/torrents.md` §The rules a tracker has). The generation call is what
/// reads them.
///
/// The directory is passed as a function rather than resolved inside the store,
/// because `path_provider` is async and a store builds no dependency of its own
/// (rule 4). A test points it at a temp directory.
class TrackerConfigStore {
  TrackerConfigStore({required this.appDirectory});

  final Future<Directory> Function() appDirectory;

  static const _fileName = 'tracker_config.json';

  /// What the first read answered with, kept for the life of the app. This is
  /// the only state the store holds, and it is what the rule above means: a
  /// second read is not a second read of the file.
  TrackerConfigResult? _cached;

  Future<String> filePath() async =>
      p.join((await appDirectory()).path, _fileName);

  Future<TrackerConfigResult> load() async {
    final cached = _cached;

    if (cached != null) {
      return cached;
    }

    final result = await _read();
    _cached = result;

    return result;
  }

  Future<TrackerConfigResult> _read() async {
    final file = File(await filePath());

    if (!await file.exists()) {
      return _seed(file);
    }

    String contents;

    try {
      contents = await file.readAsString();
    } catch (_) {
      // A file that is there but cannot be read is not a file whose contents
      // are wrong, so it is a case of its own: the words for it name the file.
      return const TrackerConfigRejected(
        problem: TrackerConfigProblem.notReadable,
        detail: '',
      );
    }

    try {
      return readTrackerConfig(jsonDecode(contents));
    } catch (_) {
      return const TrackerConfigRejected(
        problem: TrackerConfigProblem.notJson,
        detail: '',
      );
    }
  }

  /// The first read: the file is written with the rules the app knows, in the
  /// shape the format states, pretty-printed with 2-space indent and a trailing
  /// newline like the other files. A file that cannot be written is reported,
  /// because the file is the thing the user wants to change and nothing can be
  /// read from it until it is there.
  Future<TrackerConfigResult> _seed(File file) async {
    try {
      final prettyJson = const JsonEncoder.withIndent('  ').convert({
        'schema': schemaVersion,
        'trackers': {
          for (final entry in trackerRules.entries)
            entry.key.name: entry.value.toJson(),
        },
      });

      await file.writeAsString('$prettyJson\n', flush: true);
    } catch (_) {
      return const TrackerConfigRejected(
        problem: TrackerConfigProblem.writeFailed,
        detail: '',
      );
    }

    return const TrackerConfigRead(configs: trackerRules);
  }
}
