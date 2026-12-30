import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:release_prepper/service/native_tools/ffprobe.dart';
import 'package:release_prepper/service/native_tools/ffmpeg.dart';
import 'package:release_prepper/service/native_tools/tool_runner.dart';

import '../test_runner.dart';

void main() {
  // Plain tests, not widget tests: the body does not run in a fake-async zone,
  // so a real process call completes normally. The precondition is ffmpeg and
  // ffprobe on PATH.

  // The whole feature against the real binary: one call, then the values the
  // editor shows. Bitrates depend on the encoder, so the test asserts the parts
  // that follow from the parameters it passes. This is the heavy video-metadata
  // case: the synthetic source is 3840x2160 at 30 fps.
  test('one probe call gives the values the editor shows', () async {
    final directory = Directory.systemTemp.createTempSync(
      'release_prepper_test',
    );
    final path = p.join(directory.path, 'movie.mp4');

    final runner = testRunner();

    final generated = await runner.run(Ffmpeg.tool, [
      '-hide_banner',
      '-y',
      '-f',
      'lavfi',
      '-i',
      'testsrc=duration=2:size=3840x2160:rate=30000/1001',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=1000:duration=2',
      '-c:v',
      'libx264',
      '-ar',
      '48000',
      '-ac',
      '2',
      '-c:a',
      'aac',
      '-b:a',
      '128k',
      path,
    ], releaseDirectory: directory.path);

    expect(generated, isA<ToolRunSuccess>());

    final result = await Ffprobe(runner: runner)
        .probe(releaseDirectory: directory.path, filePath: path);

    expect(
      result,
      isA<MediaProbeSuccess>(),
      reason: 'the file was just written',
    );

    final info = (result as MediaProbeSuccess).info;

    expect(info.duration, '00:00:02');
    expect(info.videoType, '2160p');
    expect(info.videoFormat, 'MP4');
    expect(
      info.videoStream,
      startsWith('AVC, 3840x2160, 29.970 (30000/1001) FPS'),
    );
    expect(info.audioStream, startsWith('AAC LC, 48.0 kHz, 2 channels'));

    directory.deleteSync(recursive: true);
  }, tags: ['heavy']);
}
