import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:release_prepper/feature/release/tracker.dart';
import 'package:release_prepper/service/tracker/tracker_config.dart';
import 'package:release_prepper/service/tracker/tracker_config_store.dart';

// The reader on its own, without a file: it is the same rule the store uses, so
// a test of the rule does not need the filesystem.
TrackerConfigResult read(String contents) =>
    readTrackerConfig(jsonDecode(contents));

// Which case the reader answered with, so a test asserts the case rather than
// the words a widget would make from it.
TrackerConfigProblem? problem(TrackerConfigResult result) =>
    result is TrackerConfigRejected ? result.problem : null;

// The key the reader named, in the shape the file writes it.
String detail(TrackerConfigResult result) =>
    result is TrackerConfigRejected ? result.detail : '';

// The rules a read answers with, which is what only the read case has: a file
// the reader rejects is not used at all, so a test that gets a rejection
// asserts the problem and the key instead of asking for rules.
TrackerConfig rules(TrackerConfigResult result, Tracker tracker) =>
    (result as TrackerConfigRead).rules(tracker);

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('tracker_config_test');
  });

  tearDown(() {
    if (directory.existsSync()) {
      directory.deleteSync(recursive: true);
    }
  });

  TrackerConfigStore store(String path) =>
      TrackerConfigStore(appDirectory: () async => Directory(path));

  String path() => p.join(directory.path, 'tracker_config.json');

  void writeFile(Map<String, dynamic> contents) =>
      File(path()).writeAsStringSync(jsonEncode(contents));

  Map<String, dynamic> readFile() =>
      jsonDecode(File(path()).readAsStringSync()) as Map<String, dynamic>;

  test('the first read writes the file with the rules the app knows', () async {
    final result = await store(directory.path).load();

    expect(problem(result), isNull);
    expect(readFile(), {
      'schema': 1,
      'trackers': {
        'pornolab': {'maxPieceLength': 16777216, 'maxFileSize': 1048576},
      },
    });

    expect(rules(result, Tracker.pornolab).maxPieceLength, 16777216);
    expect(rules(result, Tracker.pornolab).maxFileSize, 1048576);
  });

  // The file is the thing the user edits, so the values in it are what a read
  // gets, not the ones the app wrote the first time. Each call here is its own
  // store, which is what a start of the app is: the rule about the first read
  // being kept is tested below.
  test('a file that states a rule is read as the file states it', () async {
    writeFile({
      'schema': 1,
      'trackers': {
        'pornolab': {'maxPieceLength': 262144, 'maxFileSize': 524288},
      },
    });

    final result = await store(directory.path).load();

    expect(problem(result), isNull);
    expect(rules(result, Tracker.pornolab).maxPieceLength, 262144);
    expect(rules(result, Tracker.pornolab).maxFileSize, 524288);
  });

  test(
    'a file the app wrote is read again as it is, not written again',
    () async {
      await store(directory.path).load();

      writeFile({
        'schema': 1,
        'trackers': {
          'pornolab': {'maxPieceLength': 131072, 'maxFileSize': 1048576},
        },
      });

      final result = await store(directory.path).load();

      expect(rules(result, Tracker.pornolab).maxPieceLength, 131072);
    },
  );

  // The rules are read once per application run, so the second read of the
  // same store is the first answer rather than the file again: a change made
  // while the app is open is what the next start uses. A new store is a start
  // of the app, which is what the test can show.
  test('the first read is kept for the life of the app, so a change to the '
      'file is what the next start uses', () async {
    final running = store(directory.path);

    final first = await running.load();
    expect(rules(first, Tracker.pornolab).maxPieceLength, 16777216);

    writeFile({
      'schema': 1,
      'trackers': {
        'pornolab': {'maxPieceLength': 262144, 'maxFileSize': 1048576},
      },
    });

    final sameRun = await running.load();
    expect(rules(sameRun, Tracker.pornolab).maxPieceLength, 16777216);

    final nextStart = store(directory.path);
    expect(
      rules(await nextStart.load(), Tracker.pornolab).maxPieceLength,
      262144,
    );
  });

  // A read does not put a file right: a file the reader rejects stays as the
  // user wrote it, so the next read sees the same file and the same problem.
  test('a rejected file is left as the user wrote it', () async {
    final written = {
      'schema': 1,
      'trackers': {
        'pornolab': {'maxFileSize': 1048576},
      },
    };

    writeFile(written);

    final result = await store(directory.path).load();

    expect(problem(result), TrackerConfigProblem.missingKey);
    expect(detail(result), 'trackers.pornolab.maxPieceLength');
    expect(readFile(), written);
  });

  // Half a file is not the config the user wrote, so nothing from it is used,
  // and a file that was not read has no rules to answer with.
  test('a value is not read when the file is rejected for a missing key', () {
    final result = read(
      jsonEncode({
        'schema': 1,
        'trackers': {
          'pornolab': {'maxFileSize': 524288},
        },
      }),
    );

    expect(problem(result), TrackerConfigProblem.missingKey);
    expect(detail(result), 'trackers.pornolab.maxPieceLength');
    expect(result, isNot(isA<TrackerConfigRead>()));
  });

  test('the trackers section is a key the format requires', () async {
    expect(
      problem(read(jsonEncode({'schema': 1}))),
      TrackerConfigProblem.missingKey,
    );
    expect(detail(read(jsonEncode({'schema': 1}))), 'trackers');

    expect(
      problem(read(jsonEncode({'schema': 1, 'trackers': []}))),
      TrackerConfigProblem.wrongShape,
    );
  });

  test('a value that is not a byte count is not a rule', () {
    for (final value in ['16MB', '1048576', 0, -1, 1024.5, null, true]) {
      final result = read(
        jsonEncode({
          'schema': 1,
          'trackers': {
            'pornolab': {'maxPieceLength': value, 'maxFileSize': 1048576},
          },
        }),
      );

      expect(
        problem(result),
        TrackerConfigProblem.wrongShape,
        reason: 'a value of $value',
      );
      expect(detail(result), 'trackers.pornolab.maxPieceLength');
    }
  });

  // The piece length is the rule the tool is asked for as 2^n, so a whole
  // number of bytes that is not a power of two is not the shape the format
  // states for that key, even though the shape for every other byte count is
  // only that it is a whole number.
  test('a piece length that is not a power of two is not the shape the format '
      'states', () {
    for (final value in [48 * 1024 * 1024, 16777217, 10485761, 262143]) {
      final result = read(
        jsonEncode({
          'schema': 1,
          'trackers': {
            'pornolab': {'maxPieceLength': value, 'maxFileSize': 1048576},
          },
        }),
      );

      expect(
        problem(result),
        TrackerConfigProblem.notExpressible,
        reason: 'a value of $value',
      );
      expect(detail(result), 'trackers.pornolab.maxPieceLength');
    }
  });

  // A power of two outside the exponent range the tool takes cannot be asked
  // for, which is what an observed run answers with exit 1. The two ends of the
  // range are inside it, so they are read as the file states them.
  test(
    'a piece length outside the exponent range the tool takes is not the shape '
    'the format states',
    () {
      for (final value in [16384, 32768, 268435456, 536870912]) {
        final result = read(
          jsonEncode({
            'schema': 1,
            'trackers': {
              'pornolab': {'maxPieceLength': value, 'maxFileSize': 1048576},
            },
          }),
        );

        expect(
          problem(result),
          TrackerConfigProblem.notExpressible,
          reason: 'a value of $value',
        );
      }

      for (final value in [65536, 134217728]) {
        final result = read(
          jsonEncode({
            'schema': 1,
            'trackers': {
              'pornolab': {'maxPieceLength': value, 'maxFileSize': 1048576},
            },
          }),
        );

        expect(
          problem(result),
          isNull,
          reason: 'a value of $value, an end of the range',
        );
        expect(rules(result, Tracker.pornolab).maxPieceLength, value);
      }
    },
  );

  // The file size is a size, not an exponent: nothing turns it into 2^n, so the
  // shape rule for it is the one every byte count has, and it is not asked to
  // be a power of two or to be inside the piece length range.
  test('the file size rule is not asked to be a power of two', () {
    for (final value in [1500000, 1048577, 1024, 32768, 268435456]) {
      final result = read(
        jsonEncode({
          'schema': 1,
          'trackers': {
            'pornolab': {'maxPieceLength': 16777216, 'maxFileSize': value},
          },
        }),
      );

      expect(problem(result), isNull, reason: 'a value of $value');
      expect(rules(result, Tracker.pornolab).maxFileSize, value);
    }
  });

  // A key the app has no rule for is nothing it could act on, so it is not the
  // shape the format states for a block.
  test('a key the app has no rule for is not the shape the format states', () {
    final result = read(
      jsonEncode({
        'schema': 1,
        'trackers': {
          'pornolab': {
            'maxPieceLength': 1048576,
            'maxFileSize': 1048576,
            'comment': 'a name the app has no rule for',
          },
        },
      }),
    );

    expect(problem(result), TrackerConfigProblem.wrongShape);
    expect(detail(result), 'trackers.pornolab.comment');
  });

  test('a tracker the file names that the app does not know is reported', () {
    final result = read(
      jsonEncode({
        'schema': 1,
        'trackers': {
          'pornolab': {'maxPieceLength': 16777216, 'maxFileSize': 1048576},
          'shelfservice': {'maxPieceLength': 16777216, 'maxFileSize': 1048576},
        },
      }),
    );

    expect(problem(result), TrackerConfigProblem.unknownTracker);
    expect(detail(result), 'trackers.shelfservice');
  });

  test('a block that is not an object is reported', () {
    final result = read(
      jsonEncode({
        'schema': 1,
        'trackers': {'pornolab': 1048576},
      }),
    );

    expect(problem(result), TrackerConfigProblem.wrongShape);
    expect(detail(result), 'trackers.pornolab');
  });

  // A tracker the app has no rules for is not something the file can be asked
  // for, so a file that names none is read as the rules the app knows.
  test('a file that names no tracker is read as the rules the app knows', () {
    final result = read(jsonEncode({'schema': 1, 'trackers': {}}));

    expect(problem(result), isNull);
    expect(rules(result, Tracker.pornolab).maxPieceLength, 16777216);
  });

  test('a file that is not JSON is reported by the store', () async {
    File(path()).writeAsStringSync('maxPieceLength = 16MB\n');

    final result = await store(directory.path).load();

    expect(problem(result), TrackerConfigProblem.notJson);
  });

  test('a top level that is not an object is reported', () {
    expect(
      problem(read(jsonEncode([16777216, 1048576]))),
      TrackerConfigProblem.notJson,
    );
  });

  // A file that is there but cannot be read is not a file whose contents are
  // wrong, so it is a case of its own: the words for it name the file. The
  // precondition is POSIX permission bits, which `dart:io` cannot set, so the
  // test asks `chmod` for them as `test/tool_locator_test.dart` does; on
  // Windows the file is readable and the case cannot be reached.
  //
  // The precondition is also stated as a probe, because it is not something the
  // test can assume: a process that is not subject to the permission bits —
  // root, which has CAP_DAC_OVERRIDE — reads a mode-000 file, so a run as root
  // never reaches the case. The test reads after the chmod and says the
  // precondition is not met when the read succeeds, rather than asserting a
  // case it never had.
  test('a file that cannot be read is reported as itself', () async {
    File(path()).writeAsStringSync('{"schema": 1, "trackers": {}}');

    Process.runSync('chmod', ['000', path()]);

    final result = await store(directory.path).load();

    if (result is TrackerConfigRead) {
      markTestSkipped('the permission bits do not apply to this process');

      return;
    }

    expect(problem(result), TrackerConfigProblem.notReadable);

    // A read does not put a file right: it is still what the user wrote.
    Process.runSync('chmod', ['600', path()]);
    expect(readFile(), {'schema': 1, 'trackers': {}});
  }, skip: Platform.isWindows ? 'Windows has no permission bits' : false);

  // The file is the thing the user wants to change, so a file that cannot be
  // written is the one write failure this feature reports rather than swallows.
  test('a file that cannot be written is reported', () async {
    final result = await store(p.join(directory.path, 'not_there')).load();

    expect(problem(result), TrackerConfigProblem.writeFailed);
  });
}
