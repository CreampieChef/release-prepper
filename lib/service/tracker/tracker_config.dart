import '../../feature/release/tracker.dart';

/// The rules one tracker has for the torrent the app builds
/// (`ai/torrents.md`).
///
/// Both are byte counts, the kind of value the app keeps for a size everywhere
/// else (`ai/doc.md` §7). A unit is not part of the format: `16MB` is a string
/// that needs a parser and a base, and the same size written two ways is not
/// one rule.
///
/// The rules are a map of the key the file writes to the value rather than two
/// fields, because the reading is a rule about keys: the file is asked for the
/// keys the app has a rule for, and a value has to be put back on the key it
/// was read from. Naming the keys twice would be two rules about the same
/// thing, so the constants below are the names and [maxPieceLength] and
/// [maxFileSize] are how a caller reads them.
///
/// A rule the app does not have for a tracker is nothing, not a number it made
/// up, so a caller can tell a cap it must respect from the absence of one. The
/// file changes the values of rules the app already has; it cannot add one, so
/// a block lists only the keys the app knows for that tracker.
class TrackerConfig {
  const TrackerConfig(this.rules);

  const TrackerConfig.empty() : rules = const {};

  final Map<String, int> rules;

  /// The largest piece a torrent may be built from, in bytes, or null when the
  /// tracker has no rule for it. It is a maximum, so a smaller piece is always
  /// allowed.
  ///
  /// The reader only keeps values that are a power of two the tool can be
  /// asked for, so a value here is one the call can state as it is, as
  /// [isExpressiblePieceLength] states the rule.
  int? get maxPieceLength => rules[maxPieceLengthKey];

  /// The largest file the tracker accepts, in bytes, or null when the tracker
  /// has no rule for it.
  ///
  /// This is not a piece length. A file is the pieces' hashes plus the rest of
  /// the info dictionary, so for one release the cap says a piece cannot be
  /// smaller than the release divided by the file, and a release big enough to
  /// need a piece above [maxPieceLength] cannot meet both rules at once. That
  /// is a rule about one release rather than about a tracker, so nothing here
  /// holds it: the two maxima are the tracker's, and the minimum belongs to the
  /// release.
  int? get maxFileSize => rules[maxFileSizeKey];

  Map<String, Object?> toJson() => {
    for (final entry in rules.entries) entry.key: entry.value,
  };
}

/// The keys the format writes the two rules under. They are the names, so the
/// map above and the file cannot disagree about what a rule is called.
const maxPieceLengthKey = 'maxPieceLength';
const maxFileSizeKey = 'maxFileSize';

/// The exponent range the tool accepts, observed as exit 1 with `Error: max
/// piece length exponent must be between 16 (64 KiB) and 27 (128 MiB)` for
/// anything outside it.
const firstPieceLengthExponent = 16;
const lastPieceLengthExponent = 27;

/// The tool takes the piece length as 2^n, so a byte count is the shape the
/// format states for the piece length key only when it is a power of two with
/// an exponent in the range above — the value a run can be asked for, as
/// written (`ai/torrents.md` §The rules a tracker has). `bitLength - 1` is the
/// exponent of a power of two, so a value whose own power is not itself is not
/// the shape.
bool isExpressiblePieceLength(int bytes) {
  final exponent = bytes.bitLength - 1;

  return bytes == 1 << exponent &&
      exponent >= firstPieceLengthExponent &&
      exponent <= lastPieceLengthExponent;
}

/// The values [isExpressiblePieceLength] accepts, which is what the words for a
/// value that is not one of them list. It is built from the same two constants,
/// so the rule and the list it shows cannot disagree.
List<int> expressiblePieceLengths() => [
  for (
    var exponent = firstPieceLengthExponent;
    exponent <= lastPieceLengthExponent;
    exponent++
  )
    1 << exponent,
];

/// The rules the app knows for each tracker. They are what the file is written
/// with when it is not there, and what a file that can be read but does not
/// name a tracker falls back to, so the file is an override rather than the
/// whole answer (`ai/doc.md` §7). A rejected file is not read as these rules:
/// the run that needed them is refused. A tracker this version has no rules for
/// has no entry, and the file is not asked for a block for it.
const trackerRules = <Tracker, TrackerConfig>{
  Tracker.pornolab: TrackerConfig({
    maxPieceLengthKey: 16 * 1024 * 1024,
    maxFileSizeKey: 1024 * 1024,
  }),
};

/// Reads the decoded file. It is a pure function over the decoded JSON, like
/// `image_dimensions.dart` is over a file header, so the rule can be tested
/// without a file (`ai/doc.md` §7).
///
/// The whole file or none of it: a key the format requires is not read as the
/// app's rule for that tracker, because a config the user edits is something
/// they wrote on purpose, and half a file is not the config they wrote. A
/// value that is not the shape the format states is the same case, and a key
/// the app has no rule for is not the shape either — there is nothing it could
/// be used for. A piece length the tool cannot be asked for is not the shape
/// either, because the call cannot state it: the value has to be one
/// [isExpressiblePieceLength] accepts.
///
/// The `schema` value is written by the app and not read, as the other files
/// do.
TrackerConfigResult readTrackerConfig(Object? decoded) {
  if (decoded is! Map) {
    return const TrackerConfigRejected(
      problem: TrackerConfigProblem.notJson,
      detail: '',
    );
  }

  if (!decoded.containsKey('trackers')) {
    return const TrackerConfigRejected(
      problem: TrackerConfigProblem.missingKey,
      detail: 'trackers',
    );
  }

  final trackers = decoded['trackers'];

  if (trackers is! Map) {
    return const TrackerConfigRejected(
      problem: TrackerConfigProblem.wrongShape,
      detail: 'trackers',
    );
  }

  final configs = <Tracker, TrackerConfig>{};

  for (final entry in trackers.entries) {
    final name = entry.key;

    if (name is! String) {
      return const TrackerConfigRejected(
        problem: TrackerConfigProblem.wrongShape,
        detail: 'trackers',
      );
    }

    final tracker = trackerFromName(name);

    if (tracker == null) {
      return TrackerConfigRejected(
        problem: TrackerConfigProblem.unknownTracker,
        detail: 'trackers.$name',
      );
    }

    final block = entry.value;

    if (block is! Map) {
      return TrackerConfigRejected(
        problem: TrackerConfigProblem.wrongShape,
        detail: 'trackers.$name',
      );
    }

    // The keys the format requires for a tracker are the rules the app has for
    // it, which is what `trackerRules` states. A rule the app does not have is
    // not a key the file can be asked for, and it cannot give one.
    final known = trackerRules[tracker] ?? TrackerConfig.empty();

    for (final key in block.keys) {
      if (!known.rules.containsKey(key)) {
        return TrackerConfigRejected(
          problem: TrackerConfigProblem.wrongShape,
          detail: 'trackers.$name.$key',
        );
      }
    }

    final read = <String, int>{};

    for (final key in known.rules.keys) {
      if (!block.containsKey(key)) {
        return TrackerConfigRejected(
          problem: TrackerConfigProblem.missingKey,
          detail: 'trackers.$name.$key',
        );
      }

      // A byte count is a whole number of bytes. A string, a fraction, a zero
      // or a negative is not one, so it is not a rule.
      final value = block[key];

      if (value is! int || value <= 0) {
        return TrackerConfigRejected(
          problem: TrackerConfigProblem.wrongShape,
          detail: 'trackers.$name.$key',
        );
      }

      // The piece length is the rule the tool is asked for as 2^n, so a value
      // it cannot state is not the shape the format states for that key.
      if (key == maxPieceLengthKey && !isExpressiblePieceLength(value)) {
        return TrackerConfigRejected(
          problem: TrackerConfigProblem.notExpressible,
          detail: 'trackers.$name.$key',
        );
      }

      read[key] = value;
    }

    configs[tracker] = TrackerConfig(read);
  }

  return TrackerConfigRead(configs: configs);
}

/// What a read of the config file answers with. A file that can be read is
/// what a caller uses: the file's value for a tracker, otherwise the app's own,
/// because the file is an override of what the app knows rather than the whole
/// answer. A file that cannot be read is not used at all: the run that needed
/// it is refused, and the words for that are the widget's, as for every result
/// (rule 13). So the rules are what the read case answers with, and the
/// rejected case names the problem instead.
sealed class TrackerConfigResult {
  const TrackerConfigResult();
}

/// The file was read as the format states it, or was not there and the app
/// wrote it with the rules it knows. [configs] is what the file states, so a
/// tracker the file does not name is not in it.
final class TrackerConfigRead extends TrackerConfigResult {
  const TrackerConfigRead({required this.configs});

  final Map<Tracker, TrackerConfig> configs;

  TrackerConfig rules(Tracker tracker) =>
      configs[tracker] ?? trackerRules[tracker] ?? TrackerConfig.empty();
}

/// The file cannot be read as the format states it, so nothing from it is used
/// and the file is left as the user wrote it. [problem] is the case, and the
/// run that needed the rules is refused until the file is changed.
final class TrackerConfigRejected extends TrackerConfigResult {
  const TrackerConfigRejected({required this.problem, required this.detail});

  final TrackerConfigProblem problem;

  /// The key the file got wrong, in the shape the file writes it
  /// (`trackers.pornolab.maxPieceLength`), or nothing when no key is named.
  final String detail;
}

/// What a file can fail to be. These are not messages: the words for a result
/// are a widget's, so the reader states which case it is (rule 13).
enum TrackerConfigProblem {
  /// The file is there but could not be read at all, so there are no bytes to
  /// read as the format states. The words for this name the file rather than
  /// its contents, which is what the other cases do.
  notReadable,

  /// The bytes are not JSON, or the top level of the file is not an object.
  notJson,

  /// A key the format requires is not there.
  missingKey,

  /// A value is not the shape the format states for it, which includes a key
  /// the app has no rule for.
  wrongShape,

  /// A piece length is not a power of two with an exponent between 16 and 27,
  /// so it cannot be stated in the form the tool takes, which is 2^n
  /// (`ai/torrents.md` §The rules a tracker has).
  notExpressible,

  /// A name the file uses is not a tracker this version knows, so there is no
  /// entry, template, label or icon for it — the same rule as a manifest naming
  /// a tracker the app does not have.
  unknownTracker,

  /// The file could not be written when the app created it, which is the only
  /// point this feature writes anything.
  writeFailed,
}
