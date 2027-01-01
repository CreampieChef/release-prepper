import 'dart:io';

import '../../service/launcher/path_opener.dart';
import '../../service/native_tools/mkbrr.dart';
import '../../service/torrent/piece_length.dart';
import '../../service/torrent/torrent_file.dart';
import '../../service/torrent/torrent_path.dart';
import '../../service/tracker/tracker_config.dart';
import '../../service/tracker/tracker_config_store.dart';
import '../release/release.dart';

/// The Torrent feature: a torrent for what the release is made of
/// (`ai/torrents.md`).
///
/// The controller owns the calls, the paths, and the check for what is already
/// on disk; the widget shows the progress and the size check's answer and maps
/// the results to localized text (rule 13). It is per-release, so the widget
/// builds it, as the Upload section does.
///
/// The tracker's rules are what every call is built from, so the controller
/// asks the store for them at the point of a call. The store keeps its answer
/// for the life of the app, which is what the rule in `ai/torrents.md` states:
/// a change to the file is what the next start uses. A file the reader rejects
/// gates the call: nothing is asked for, and the call answers with the case the
/// reader states, which is the same rule the store follows.
class TorrentController {
  TorrentController({
    required this.release,
    required this.mkbrr,
    required this.pathOpener,
    required this.trackerConfigStore,
  });

  final Release release;
  final Mkbrr mkbrr;
  final PathOpener pathOpener;
  final TrackerConfigStore trackerConfigStore;

  /// The file the app writes: `<release name>.torrent` in the release
  /// directory. The name is the release name rather than the source basename,
  /// so a torrent made from a picked folder is named after the release.
  ///
  /// The file is an output, not a record: nothing is written to `release.json`
  /// or `images.json` about whether a run happened, so the file is the only
  /// thing that says one did, and a run writes over whatever is there. The
  /// Private flag is the one thing the app does record for this feature,
  /// because it is a choice the user makes rather than a result of a run
  /// (`ai/torrents.md`).
  ///
  /// After a post the release also has the file the tracker served, under the
  /// name the site gives it (`ai/pornolab_upload.md` §6). This is still the
  /// name this feature writes and shows, because the file it made is not taken
  /// away by a post.
  String outputPath() => torrentPath(release.directoryPath, release.name);

  /// The same file when it is already there, which is what a release opened
  /// again can have: the app records nothing for it, so the file is the only
  /// thing that says a run happened. A synchronous check, because the widget
  /// asks while it builds, the same way the poster box asks for its file.
  ///
  /// It is the path the app would write, not any `.torrent` in the folder: a
  /// file left under an older release name is not the one this release would
  /// write, and a run would write over it.
  String? existingTorrent() =>
      existingTorrentFile(release.directoryPath, release.name);

  /// The folder the file is in, for the link the section shows next to the
  /// path.
  Future<OpenPathResult> openDirectory() =>
      pathOpener.open(release.directoryPath);

  /// The Private flag as the file on disk states it (`ai/torrents.md`).
  ///
  /// A read, not a change: nothing is written, so a release opened again shows
  /// the flag its file has rather than the one the record holds. A synchronous
  /// read, because the widget asks while it builds, the same way the check
  /// above does. A file that is not a bencoded torrent is reported as such
  /// rather than guessed at.
  TorrentFlag privateFlag(String path) {
    try {
      return readPrivateFlag(File(path).readAsBytesSync());
    } catch (_) {
      // The file was there when the widget asked, but it may have gone or been
      // left unreadable between the two.
      return const TorrentFlagUnreadable();
    }
  }

  /// Change the flag of the file that is already there. The tool is asked for
  /// the name the app writes, so the file the run changes is the one the
  /// section shows. The answer is the tool's own, put in the same shape the
  /// widget reads every answer in; it cannot be the config case, because a flag
  /// change builds no run's arguments from the rules.
  Future<TorrentResult> modify({
    required String torrentPath,
    required bool private,
  }) async => ToolAnswer(
    await mkbrr.modify(
      releaseDirectory: release.directoryPath,
      torrentPath: torrentPath,
      outputName: release.name,
      private: private,
    ),
  );

  /// The size check (`ai/torrents.md` §The size check): what the tool plans for
  /// the source, and the piece length a run would be built from.
  ///
  /// The first answer is the one a run would be built from — the tool's own
  /// choice, capped at the tracker's maximum. When the file it predicts is over
  /// the tracker's limit, the piece length is raised one exponent at a time
  /// through the range `searchExponents` states, and the first answer the rule
  /// accepts is the one a run is asked for. Nothing is hashed: the plan is the
  /// tool walking the files, so the size is known before a run that reads every
  /// byte.
  ///
  /// The source is whatever the user picked — a file or a directory, which is
  /// what the tool accepts. A source that no longer exists is not checked here:
  /// the tool reports it as a failed run, and the widget shows that.
  ///
  /// The rules are what the call is built from, so the read happens here, at
  /// the point of the call. A file the reader rejects gates it, and the answer
  /// is the case the reader states, which is what the words for a config
  /// problem name.
  Future<TorrentResult> check() async {
    final config = await trackerConfigStore.load();

    return switch (config) {
      TrackerConfigRejected problem => ConfigRejected(
        problem: problem.problem,
        detail: problem.detail,
      ),
      TrackerConfigRead read => await _check(read.rules(release.tracker)),
    };
  }

  Future<TorrentResult> _check(TrackerConfig rules) async {
    final first = await _plan(rules, null);

    if (first is! MkbrrPlanned) {
      return ToolAnswer(first);
    }

    // The tool's own choice is not overridden for a release that fits, so the
    // answer is not the app's piece length and a run states only the maximum.
    if (planIsAccepted(rules, first)) {
      return CheckAccepted(plan: first, explicit: false);
    }

    var best = first;

    for (final exponent in searchExponents(rules, first.pieceLengthExponent)) {
      final answer = await _plan(rules, exponent);

      if (answer is! MkbrrPlanned) {
        return ToolAnswer(answer);
      }

      best = answer;

      if (planIsAccepted(rules, answer)) {
        return CheckAccepted(plan: answer, explicit: true);
      }
    }

    // Nothing fits. [best] is the answer for the largest piece length the rules
    // allow, which is the smallest file these files can give, and the limit is
    // what made the search run at all.
    return CheckRefused(plan: best, limit: rules.maxFileSize!);
  }

  Future<MkbrrResult> _plan(TrackerConfig rules, int? exponent) => mkbrr.plan(
    releaseDirectory: release.directoryPath,
    sourcePath: release.source,
    private: release.torrentPrivate,
    maxPieceLength: rules.maxPieceLength,
    pieceLengthExponent: exponent,
  );

  /// The run. [pieceLengthExponent] is the piece length the size check found,
  /// asked for as an explicit value when the check raised it, which is what
  /// makes the file the run writes the one the tracker would accept. The tool's
  /// own choice is not passed here: the app states the maximum and lets the
  /// tool pick, as its rule states it (`ai/torrents.md` §The rules a tracker
  /// has). A type the check does not run for has no answer, so the run is built
  /// from the maximum alone.
  ///
  /// The Private flag is the flag the record has, because the file the run
  /// writes is the thing the flag describes and there is no file yet
  /// (`ai/torrents.md` §The Private flag).
  Future<TorrentResult> create({
    required void Function(MkbrrProgress progress) onProgress,
    int? pieceLengthExponent,
  }) async {
    final config = await trackerConfigStore.load();

    return switch (config) {
      TrackerConfigRejected problem => ConfigRejected(
        problem: problem.problem,
        detail: problem.detail,
      ),
      TrackerConfigRead read => ToolAnswer(
        await mkbrr.create(
          releaseDirectory: release.directoryPath,
          sourcePath: release.source,
          outputPath: outputPath(),
          private: release.torrentPrivate,
          onProgress: onProgress,
          maxPieceLength: read.rules(release.tracker).maxPieceLength,
          pieceLengthExponent: pieceLengthExponent,
        ),
      ),
    };
  }
}

/// What a call answers with: the config gate first, then the tool. The gate is
/// the same rule for a size check and for a run — both build their arguments
/// from the rules, and nothing is asked for when they cannot be read — so the
/// case is one, not two. The words for each case are the widget's (rule 13).
sealed class TorrentResult {
  const TorrentResult();
}

/// The call was refused before it started: the rules it was to be built from
/// cannot be read. [problem] and [detail] are what the reader states, the key
/// it named, and the shape the file writes it in.
final class ConfigRejected extends TorrentResult {
  const ConfigRejected({required this.problem, required this.detail});

  final TrackerConfigProblem problem;
  final String detail;
}

/// The tool answered with one of its own cases.
final class ToolAnswer extends TorrentResult {
  const ToolAnswer(this.result);

  final MkbrrResult result;
}

/// The plan was accepted: [plan] is the answer a run is built from. [explicit]
/// is whether that piece length is the app's own choice rather than the tool's,
/// which is what decides whether a run is asked for it as a value.
final class CheckAccepted extends TorrentResult {
  const CheckAccepted({required this.plan, required this.explicit});

  final MkbrrPlanned plan;
  final bool explicit;
}

/// No piece length the rules allow gives a file the tracker would accept, so no
/// run can be asked for. [plan] is the answer for the largest piece length that
/// could be asked for, and [limit] is the tracker's maximum — the two numbers
/// the line names.
final class CheckRefused extends TorrentResult {
  const CheckRefused({required this.plan, required this.limit});

  final MkbrrPlanned plan;
  final int limit;
}
