import 'package:flutter_test/flutter_test.dart';

/// The house way to wait in a widget test: wait for the state the test is
/// asserting about, up to a bound, rather than for a fixed time. A fixed delay
/// is an assumption about the machine, so a slow machine fails a test whose
/// code is correct; a bounded wait says what the test depends on, so a slow
/// machine is only slower, and a state that never arrives is a real failure
/// rather than a lost race. The bound is under the 30 s per-test timeout
/// `dart_test.yaml` sets, so a test that hangs is reported as the state not
/// being reached.
///
/// Only works inside `tester.runAsync`: the test body runs in a fake-async
/// zone, where real file IO and a real tool run do not complete. Each turn of
/// the loop is one frame, which is what shows the state, and a turn of the real
/// event loop, which is what lets a pending call finish.
///
/// `ai/doc.md` §9 states this as the rule. Prefer these to a `Future.delayed`
/// before an assertion; a `Future.delayed` is still the right thing where a
/// test asserts that something did *not* happen — an absent state has no moment
/// to wait for — and where two timestamps have to differ.
///
/// A condition that reads a file the app is writing answers with nothing for a
/// file that is not there or not complete yet: a write can be read half way
/// through, so only a complete file is a state the wait can be satisfied by. A
/// file appearing is not the end of the work, because the code that asked for
/// the write is not done when the bytes are on disk; the end is what it does
/// after the write returns.

/// Waits until [reached] is true, and fails with [what] — the words the test
/// would use for the state it wants — if the bound passes first.
Future<void> waitUntil(
  WidgetTester tester,
  bool Function() reached,
  String what, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  if (await settleUntil(tester, reached, timeout)) return;

  throw StateError(
    'the test did not reach $what within ${timeout.inSeconds} seconds',
  );
}

/// The same for a finder: the state is that the finder matches, so the words
/// for the failure are the finder's own.
Future<void> waitUntilFound(
  WidgetTester tester,
  Finder until, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  if (await settleUntil(tester, () => until.evaluate().isNotEmpty, timeout)) {
    return;
  }

  throw StateError(
    '${until.describeMatch(Plurality.one)} did not appear within '
    '${timeout.inSeconds} seconds',
  );
}

/// The same for the other direction: what a run takes away. A run's end is what
/// the widget shows when it is over, so a test that asserts what a run leaves
/// behind waits for that and not for the last thing the run drew while it went.
Future<void> waitUntilGone(
  WidgetTester tester,
  Finder until, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  if (await settleUntil(tester, () => until.evaluate().isEmpty, timeout)) {
    return;
  }

  throw StateError(
    '${until.describeMatch(Plurality.one)} was still there after '
    '${timeout.inSeconds} seconds',
  );
}

/// One frame, then a turn of the real event loop, until [reached] is true or
/// the bound passes. Returns whether it became true; the waits above turn that
/// into the words they report.
Future<bool> settleUntil(
  WidgetTester tester,
  bool Function() reached,
  Duration timeout,
) async {
  final deadline = DateTime.now().add(timeout);

  while (DateTime.now().isBefore(deadline)) {
    await tester.pump();

    if (reached()) {
      return true;
    }

    await Future.delayed(const Duration(milliseconds: 10));
  }

  return false;
}

/// Taps with the target in view, so the tap reaches it. A tap inside a scroll
/// view can resolve to the viewport instead of to the widget the finder found,
/// and then nothing the test waits for is ever started: that shows up as a
/// failed assertion rather than as the tap. A test that put content on disk can
/// have the button below the fold, so the view is scrolled to it first, and the
/// scroll only takes effect on the frame after it, so that frame is drawn
/// before the hit test. This does not settle, because a test that looks at a
/// run while it is going has to tap before the run reaches its end.
Future<void> tapInView(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
}
