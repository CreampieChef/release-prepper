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
  /// [maxPieceLength] is the tracker's maximum, in bytes, or null when the
  /// tracker has no rule for it, which is the tool's unlimited and what the
  /// app passed before the rules existed. The tool takes the piece length as
  /// 2^n, so a value is asked for as its exponent (`ai/torrents.md` §The rules
  /// a tracker has), which `bitLength - 1` is for a power of two.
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
    required void Function(MkbrrProgress progress) onProgress,
    int? maxPieceLength,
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
      '--private=true',
      '--output',
      outputPath,
    ];

    if (exponent != null) {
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
