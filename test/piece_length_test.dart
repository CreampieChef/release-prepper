import 'package:flutter_test/flutter_test.dart';

import 'package:release_prepper/service/native_tools/mkbrr.dart';
import 'package:release_prepper/service/torrent/piece_length.dart';
import 'package:release_prepper/service/tracker/tracker_config.dart';

void main() {
  // The rules as the reader would answer with them for a tracker, without a
  // file. A rule the app does not have is nothing, so it is not in the map.
  TrackerConfig rules({int? pieceLength, int? fileSize}) => TrackerConfig({
    maxPieceLengthKey: ?pieceLength,
    maxFileSizeKey: ?fileSize,
  });

  MkbrrPlanned plan(int exponent, int predictedSize) =>
      MkbrrPlanned(pieceLengthExponent: exponent, predictedSize: predictedSize);

  // The two rules are maxima, so a value at the limit is accepted and one above
  // it is not.
  test(
    'the answer is accepted under the maximum file size and refused over it',
    () async {
      expect(
        planIsAccepted(rules(fileSize: 1024 * 1024), plan(20, 1024 * 1024)),
        isTrue,
      );
      expect(
        planIsAccepted(rules(fileSize: 1024 * 1024), plan(20, 1024 * 1024 + 1)),
        isFalse,
      );
    },
  );

  // A rule the app does not have for a tracker is nothing, so an answer cannot
  // be refused by a limit the app does not have.
  test('a tracker with no file size rule cannot refuse an answer', () async {
    expect(planIsAccepted(rules(), plan(18, 512 * 1024 * 1024)), isTrue);
  });

  // The predicted size falls as the piece length rises, so the search goes
  // upward from the exponent the tool chose for the files, and the first answer
  // it accepts is the smallest the app can be asked for. The upper end is the
  // tracker's maximum when it has one, and the tool's own maximum otherwise.
  test('the range is the exponents above the one the tool chose, up to the maximum', () async {
    expect(searchExponents(rules(pieceLength: 16 * 1024 * 1024), 18), [
      19,
      20,
      21,
      22,
      23,
      24,
    ]);

    expect(searchExponents(rules(), 20), [21, 22, 23, 24, 25, 26, 27]);
  });

  // The tool's own automatic choice can be below the range it accepts as an
  // explicit value, so a search starts at the first exponent it can be asked
  // for rather than at the value it was given.
  test(
    'the range never goes below the first exponent the tool can be asked for',
    () async {
      expect(searchExponents(rules(), 15), [
        16,
        17,
        18,
        19,
        20,
        21,
        22,
        23,
        24,
        25,
        26,
        27,
      ]);

      expect(searchExponents(rules(), 16), [
        17,
        18,
        19,
        20,
        21,
        22,
        23,
        24,
        25,
        26,
        27,
      ]);
    },
  );

  // Nothing can be asked for above the tracker's maximum, so an answer at it
  // has no range to search: a search that cannot run is an empty one, and the
  // answer the tool gave is the whole answer.
  test('there is nothing to search when the tool chose the maximum', () async {
    expect(searchExponents(rules(pieceLength: 1 << 22), 22), isEmpty);

    expect(searchExponents(rules(pieceLength: 1 << 20), 22), isEmpty);
  });

  // An exponent is the piece length as the tool takes it, which is what the
  // lines name.
  test('an exponent is the piece length as 2^n', () async {
    expect(pieceLengthBytes(16), 64 * 1024);
    expect(pieceLengthBytes(22), 4 * 1024 * 1024);
    expect(pieceLengthBytes(27), 128 * 1024 * 1024);
  });
}
