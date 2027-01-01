import 'dart:convert';

import 'tool_locator.dart';
import 'tool_runner.dart';

/// mkbrr. Only the commands the app uses are listed here.
///
/// The app ships this tool, so it is resolved from the bundle only
/// (`ai/bundled_native_tools.md`).
class Mkbrr {
  Mkbrr({required this.runner});

  static const tool = NativeTool(name: 'mkbrr', bundleDirectory: 'mkbrr');

  final ToolRunner runner;

  /// The window a create call is given. Hashing a release is not an upload with
  /// retries: it is one call that reads every file, and a large release takes
  /// longer than the runner's default, so this is the wrapper's own. The
  /// version call is not given one and uses the default.
  static const createTimeout = Duration(minutes: 60);

  /// The version line the tool prints, used by the System Check tab.
  /// The bare command prints its banner and its usage without a version, so the
  /// check uses the `version` subcommand: its first line is the version and it
  /// exits 0, which is what the existing rule needs.
  Future<ToolRunResult> version({required String releaseDirectory}) =>
      runner.run(tool, const ['version'], releaseDirectory: releaseDirectory);

  /// Create a torrent from [sourcePath] and write it to [outputPath].
  ///
  /// `--private=true` is what the app always asks for. `--output` is given
  /// explicitly rather than left to the default, because the default is
  /// `<source basename>.torrent` written in the working directory, and the
  /// runner does not set one.
  ///
  /// [onProgress] is called with what each progress segment says. The tool
  /// writes progress as segments separated by carriage returns, with ANSI
  /// colour codes even when its output is not a terminal, so the reader takes
  /// one segment at a time and reads the fields in it; a segment with no
  /// percentage is not progress. A run that finishes in a few milliseconds
  /// reports only the final 100, so a caller cannot assume the numbers arrive
  /// in steps.
  ///
  /// The tool does not say which file it is on: it hashes pieces from every
  /// file at once, and the names it prints are the list before the first
  /// segment. So there is no current file to read here.
  ///
  /// The Private flag is the flag the release has, because it is a choice the
  /// user makes rather than a result of a run (`ai/torrents.md` §The Private
  /// flag), and it is inside the info dictionary, so a run that was asked for a
  /// different flag writes a different file.
  ///
  /// [maxPieceLength] is the tracker's maximum, in bytes, or null when the
  /// tracker has no rule for it, which is the tool's unlimited and what the
  /// app passed before the rules existed. The tool takes the piece length as
  /// 2^n, so a value is asked for as its exponent (`ai/torrents.md` §The rules
  /// a tracker has), which `bitLength - 1` is for a power of two.
  ///
  /// [pieceLengthExponent] is the piece length the size check found for this
  /// release, asked for as an explicit value rather than left to the tool,
  /// which is what makes a run write a file the tracker would accept
  /// (`ai/torrents.md` §The size check). It is null when the check accepted the
  /// tool's own choice, because the app does not override a choice that fits.
  ///
  /// A value reaching here is one the reader accepted, and the reader only
  /// accepts powers of two whose exponent is in the range the tool accepts —
  /// 16 to 27, observed as exit 1 with `Error: max piece length exponent must
  /// be between 16 (64 KiB) and 27 (128 MiB)` for anything outside it — so the
  /// exponent is the value's own and nothing can be refused here.
  Future<MkbrrResult> create({
    required String releaseDirectory,
    required String sourcePath,
    required String outputPath,
    required bool private,
    required void Function(MkbrrProgress progress) onProgress,
    int? maxPieceLength,
    int? pieceLengthExponent,
  }) async {
    int? exponent;

    if (maxPieceLength != null) {
      exponent = maxPieceLength.bitLength - 1;
    }

    // A segment can arrive in two reads, so the part that has not ended yet is
    // kept between them, the same way the runner keeps a partial line.
    final pending = StringBuffer();

    void read(String chunk) {
      pending.write(chunk);

      var text = pending.toString();
      var end = text.indexOf('\r');

      while (end >= 0) {
        final progress = _progress(text.substring(0, end));
        if (progress != null) onProgress(progress);

        text = text.substring(end + 1);
        end = text.indexOf('\r');
      }

      pending.clear();
      pending.write(text);
    }

    final arguments = [
      'create',
      sourcePath,
      '--private=$private',
      '--output',
      outputPath,
    ];

    // An explicit piece length and the maximum are the two forms the tool
    // takes, and the app passes one of them: the value the check found, or the
    // tracker's maximum when the tool's own choice was accepted.
    if (pieceLengthExponent != null) {
      arguments.addAll(['--piece-length', '$pieceLengthExponent']);
    } else if (exponent != null) {
      arguments.addAll(['--max-piece-length', '$exponent']);
    }

    final result = await runner.run(
      tool,
      arguments,
      releaseDirectory: releaseDirectory,
      onOutput: read,
      timeout: createTimeout,
    );

    // The last segment has no carriage return after it, so it is read after the
    // process has gone.
    final progress = _progress(pending.toString());
    if (progress != null) onProgress(progress);

    return switch (result) {
      ToolRunNotAvailable() => const MkbrrNotPresent(),
      ToolRunFailure(exitCode: final exitCode) => MkbrrRunFailed(
        exitCode: exitCode,
      ),
      ToolRunTimeout() => const MkbrrRunTimeout(),
      ToolRunSuccess() => MkbrrCreated(path: outputPath),
    };
  }

  /// Plan a torrent without hashing content or writing a file (`--plan`).
  ///
  /// The tool walks and filters the source exactly as a create does, chooses
  /// the piece length, and prints one JSON object to stdout, so the size the
  /// file would be is known before a run that reads every byte. Nothing is
  /// written and the output folder is not created, so a plan is not an output:
  /// its answer is what the size check is built from (`ai/torrents.md` §The
  /// size check).
  ///
  /// [maxPieceLength] is the tracker's maximum, in bytes, as `create` states
  /// it, because the first plan has to be the one a run would be built from.
  /// [pieceLengthExponent] is the value a search raises the piece length to.
  /// The tool takes an explicit piece length as 2^n and accepts an exponent
  /// between 16 and 27, so a value asked for here is one the tool can state —
  /// its own automatic choice can be below that range, which is why a search
  /// starts at 16 rather than at the value it was given.
  ///
  /// The window is the runner's default: a plan reads directory entries, not
  /// content, so it is not the 60 minute hashing call.
  ///
  /// Only the fields the app acts on are read. `tracker_size_limit` is 0 in
  /// every answer here, because the app passes no tracker URL and the tool has
  /// no tracker rule to apply — the rules in `tracker_config.dart` are the only
  /// ones the app knows, so the comparison is the app's (`ai/torrents.md` §The
  /// rules a tracker has). The other fields — the content size, the piece
  /// length as bytes, the notices, the output path — say nothing the app uses.
  Future<MkbrrResult> plan({
    required String releaseDirectory,
    required String sourcePath,
    required bool private,
    int? maxPieceLength,
    int? pieceLengthExponent,
  }) async {
    int? maximum;

    if (maxPieceLength != null) {
      maximum = maxPieceLength.bitLength - 1;
    }

    final arguments = ['create', sourcePath, '--private=$private', '--plan'];

    if (pieceLengthExponent != null) {
      arguments.addAll(['--piece-length', '$pieceLengthExponent']);
    } else if (maximum != null) {
      arguments.addAll(['--max-piece-length', '$maximum']);
    }

    final result = await runner.run(
      tool,
      arguments,
      releaseDirectory: releaseDirectory,
    );

    return switch (result) {
      ToolRunNotAvailable() => const MkbrrNotPresent(),
      ToolRunFailure(exitCode: final exitCode) => MkbrrRunFailed(
        exitCode: exitCode,
      ),
      ToolRunTimeout() => const MkbrrRunTimeout(),
      ToolRunSuccess(stdout: final stdout) => _planResult(stdout),
    };
  }

  /// What a plan run says. The JSON object is the answer, and the exit code is
  /// not enough on its own: a path the tool cannot walk is a non-zero exit, but
  /// a run that prints no plan is not a run that answered with one. The reading
  /// is the wrapper's, because it is the tool's format.
  static MkbrrResult _planResult(String stdout) {
    final start = stdout.indexOf('{');

    if (start < 0) {
      return const MkbrrPlanUnreadable();
    }

    Object? decoded;

    try {
      decoded = jsonDecode(stdout.substring(start));
    } catch (_) {
      return const MkbrrPlanUnreadable();
    }

    if (decoded is! Map) {
      return const MkbrrPlanUnreadable();
    }

    final exponent = decoded['piece_length_exponent'];
    final predicted = decoded['predicted_torrent_size'];

    if (exponent is! int || predicted is! int) {
      return const MkbrrPlanUnreadable();
    }

    return MkbrrPlanned(
      pieceLengthExponent: exponent,
      predictedSize: predicted,
    );
  }

  /// Change the Private flag of the existing torrent file at [torrentPath].
  ///
  /// `--output` is a filename without an extension, not a path: a leading path
  /// is taken as part of the name, and the runner sets no working directory, so
  /// the name and the directory are given separately. Without them the tool
  /// writes `modified_<name>.torrent` beside the file rather than the file
  /// itself.
  ///
  /// The exit code is not enough here, unlike create: the tool prints `Error
  /// processing <file>: <reason>` and still exits 0. So the reading is the
  /// wrapper's, because it is the tool's format. `--quiet` is not used, because
  /// it hides that line.
  ///
  /// The tool rewrites the file rather than editing it in place: it keeps the
  /// standard keys and drops the ones the format does not define, and the flag
  /// is inside the info dictionary, so the info hash changes with it.
  Future<MkbrrResult> modify({
    required String releaseDirectory,
    required String torrentPath,
    required String outputName,
    required bool private,
  }) async {
    final result = await runner.run(tool, [
      'modify',
      torrentPath,
      '--private=$private',
      '--output',
      outputName,
      '--output-dir',
      releaseDirectory,
    ], releaseDirectory: releaseDirectory);

    return switch (result) {
      ToolRunNotAvailable() => const MkbrrNotPresent(),
      ToolRunFailure(exitCode: final exitCode) => MkbrrRunFailed(
        exitCode: exitCode,
      ),
      ToolRunTimeout() => const MkbrrRunTimeout(),
      ToolRunSuccess(stdout: final stdout) => _modifyResult(
        stdout,
        outputPath: torrentPath,
      ),
    };
  }

  /// What a modify run says about the file. The line naming the failure is read
  /// as the tool wrote it; the file it names is the one the app asked for, so
  /// the first colon after `Error processing` is what separates the name from
  /// the reason.
  static MkbrrResult _modifyResult(
    String stdout, {
    required String outputPath,
  }) {
    for (final line in stdout.split('\n')) {
      if (!line.startsWith(_errorPrefix)) {
        continue;
      }

      final rest = line.substring(_errorPrefix.length);
      final colon = rest.indexOf(':');

      return MkbrrModifyFailed(
        reason: colon < 0 ? rest : rest.substring(colon + 1).trim(),
      );
    }

    return MkbrrModified(path: outputPath);
  }

  static const _errorPrefix = 'Error processing ';

  /// What one segment says, or null when the segment is not a progress line.
  /// The escape codes are not removed: the fields are read from the text as the
  /// tool wrote them, and only a progress segment has a percentage in it.
  ///
  /// The segment is the redrawn line: the description, then the percentage,
  /// then the bar, then the elapsed and remaining pair. The rate is in a
  /// bracket before the percentage and only appears once the tool has one; the
  /// pair is the first bracket with a colon after it. A segment that is only
  /// the spaces the tool writes to clear the line has neither.
  static MkbrrProgress? _progress(String segment) {
    final percent = RegExp(r'(\d+)%').firstMatch(segment);

    if (percent == null) {
      return null;
    }

    final value = int.tryParse(percent.group(1)!);

    if (value == null) {
      return null;
    }

    return MkbrrProgress(
      percent: value,
      speed: _first(_speedPattern, segment.substring(0, percent.start)),
      eta: _pair(segment.substring(percent.end)),
    );
  }

  /// A bracket whose content has a slash: the rate. A colour code is an opening
  /// bracket that nothing closes, so the content cannot cross one — that is
  /// what keeps the pattern from reading one as a rate.
  static final _speedPattern = RegExp(r'\[([^\[\]]+/[^\[\]]*)\]');

  /// The elapsed and remaining pair, which is the first bracket with a colon.
  static final _pairPattern = RegExp(r'\[([^\[\]]+):([^\[\]]+)\]');

  static String? _first(RegExp pattern, String text) =>
      pattern.firstMatch(text)?.group(1);

  /// The remaining time, which is the second half of the pair. The first half
  /// is what the run has already taken, and the app does not show it.
  static String? _pair(String text) => _pairPattern.firstMatch(text)?.group(2);
}

/// One progress segment, as the tool wrote it. A field is null when the segment
/// did not have it, so a caller cannot assume all three arrive together.
final class MkbrrProgress {
  const MkbrrProgress({required this.percent, this.speed, this.eta});

  final int percent;

  /// The rate, in the tool's own units (`3.7 GiB/s`), or null before it has
  /// one.
  final String? speed;

  /// The time the tool thinks is left, as it wrote it (`0s`, `2m 3s`), or null
  /// when the segment had no pair.
  final String? eta;
}

sealed class MkbrrResult {
  const MkbrrResult();
}

/// Ran and wrote the file. [path] is where the app asked for it to be written.
final class MkbrrCreated extends MkbrrResult {
  const MkbrrCreated({required this.path});

  final String path;
}

/// Ran and wrote the file with the flag changed. [path] is the file the app
/// asked for, which is the one the tool was given.
final class MkbrrModified extends MkbrrResult {
  const MkbrrModified({required this.path});

  final String path;
}

/// Ran and could not process the file. [reason] is what the tool said after the
/// name it printed, because a run like this exits 0 and the exit code says
/// nothing.
final class MkbrrModifyFailed extends MkbrrResult {
  const MkbrrModifyFailed({required this.reason});

  final String reason;
}

/// What a plan answered with: the piece length it chose for these files, and
/// the size the file it would write has. The two fields the size check reads
/// (`ai/torrents.md` §The size check); nothing else in the answer is read.
final class MkbrrPlanned extends MkbrrResult {
  const MkbrrPlanned({
    required this.pieceLengthExponent,
    required this.predictedSize,
  });

  final int pieceLengthExponent;

  /// The predicted size, in bytes. It is exact for the piece length the tool
  /// states with it: the pieces' hashes plus the rest of the info dictionary,
  /// so the number falls as the piece length rises.
  final int predictedSize;
}

/// A plan run that printed nothing that can be read as the tool writes a plan,
/// so the size is not known. The tool writes the plan as one JSON object;
/// anything else — no object, or one without the two fields the app reads — is
/// this case.
final class MkbrrPlanUnreadable extends MkbrrResult {
  const MkbrrPlanUnreadable();
}

/// Could not be started: not in the bundle.
final class MkbrrNotPresent extends MkbrrResult {
  const MkbrrNotPresent();
}

/// Ran and exited with a non-zero code.
final class MkbrrRunFailed extends MkbrrResult {
  const MkbrrRunFailed({required this.exitCode});

  final int exitCode;
}

/// Ran for longer than the runner's timeout and was stopped.
final class MkbrrRunTimeout extends MkbrrResult {
  const MkbrrRunTimeout();
}
