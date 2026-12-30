import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:release_prepper/service/images/image_dimensions.dart';
import 'package:release_prepper/service/native_tools/ffmpeg.dart';
import 'package:release_prepper/service/native_tools/tool_runner.dart';

import '../test_runner.dart';

void main() {
  // Plain tests, not widget tests: the body does not run in a fake-async zone,
  // so a real process call completes normally. The precondition is ffmpeg on
  // PATH.

  // The frame feature against the real binary: one key frame written at the
  // source resolution, which is what both the Screenshots section and the video
  // thumbnail write. `-g 1` makes every frame a key frame, so the seek lands on
  // one. The dimensions are read from the JPEG header with the same reader the
  // scans use, so the test asserts the picture is not scaled down.
  //
  // This is the heavy image-generation case: the source is 3840x2160.
  test('one screenshot call writes a full-resolution JPEG', () async {
    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );
    final runner = testRunner();

    final videoPath = p.join(directory.path, 'movie.mp4');
    final outputPath = p.join(
      directory.path,
      'images/movie.mp4/_rp_screenshot01.jpg',
    );

    Directory(p.dirname(outputPath)).createSync(recursive: true);

    final generated = await runner.run(Ffmpeg.tool, [
      '-hide_banner',
      '-y',
      '-f',
      'lavfi',
      '-i',
      'testsrc=duration=4:size=3840x2160:rate=30',
      '-g',
      '1',
      videoPath,
    ], releaseDirectory: directory.path);

    expect(generated, isA<ToolRunSuccess>());

    final result = await Ffmpeg(runner: runner).screenshot(
      releaseDirectory: directory.path,
      inputPath: videoPath,
      outputPath: outputPath,
      seekSeconds: 2,
    );

    expect(result, isA<ToolRunSuccess>(), reason: 'the file was just written');

    final bytes = File(outputPath).readAsBytesSync();

    expect(bytes.length, greaterThan(0));
    // A JPEG starts with the SOI marker.
    expect(bytes.sublist(0, 2), [0xFF, 0xD8]);

    // The picture is the size the source is, not a scaled-down copy of it.
    final dimensions = (await readImageDimensions(outputPath)).dimensions;

    expect(dimensions?.width, 3840);
    expect(dimensions?.height, 2160);

    directory.deleteSync(recursive: true);
  }, tags: ['heavy']);
}
