import '../native_tools/mkbrr.dart';
import '../tracker/tracker_config.dart';

/// The piece length a release's files can be built at (`ai/torrents.md` §The
/// size check).
///
/// A pure function over the plan answer and the tracker's rules, as
/// `tracker_config.dart` is over the decoded file and `torrent_file.dart` is
/// over the bytes, so the rule can be tested without running the tool.

/// Whether the file a plan predicts is one the tracker would accept.
///
/// A rule the app does not have for a tracker is nothing, so an answer cannot
/// be refused by a limit the app does not have, and both rules are maxima: a
/// smaller piece is always allowed (`ai/torrents.md` §The rules a tracker has).
bool planIsAccepted(TrackerConfig rules, MkbrrPlanned plan) {
  final limit = rules.maxFileSize;

  if (limit == null) {
    return true;
  }

  return plan.predictedSize <= limit;
}

/// The piece length an exponent is, in bytes: 2^n, the form the tool takes a
/// piece length in. It is the same rule as `expressiblePieceLengths()` in
/// `tracker_config.dart` builds the list from, stated for one exponent.
int pieceLengthBytes(int exponent) => 1 << exponent;

/// The exponents a search can ask for, in the order it tries them, given the
/// one the tool chose for the files.
///
/// The file is the pieces' hashes plus the rest of the info dictionary, so for
/// one set of files a bigger piece means fewer pieces and a smaller file: the
/// predicted size falls as the exponent rises. So the first exponent the rule
/// accepts is the smallest the app can be asked for, and a search stops at the
/// first answer it accepts — nothing here chooses a length for a release that
/// fits under both rules (`ai/torrents.md` §The rules a tracker has). The list
/// is the range, not the answers: a search cannot know a size without asking
/// the tool, because the rest of the info dictionary is the file names.
///
/// The upper end is the tracker's maximum when it has one, because a piece
/// above it is not a piece the app may ask for. Otherwise it is the tool's own
/// maximum, the largest piece it can be asked for at all.
///
/// The lower end is the exponent above the tool's own choice, and never below
/// the first exponent the tool accepts as an explicit value: its automatic
/// choice can be below that range, and a value it refused there cannot be asked
/// for.
List<int> searchExponents(TrackerConfig rules, int chosen) {
  final maximum = rules.maxPieceLength == null
      ? lastPieceLengthExponent
      : rules.maxPieceLength!.bitLength - 1;

  var lower = chosen + 1;

  if (lower < firstPieceLengthExponent) {
    lower = firstPieceLengthExponent;
  }

  if (lower > maximum) {
    return const [];
  }

  return [for (var exponent = lower; exponent <= maximum; exponent++) exponent];
}
