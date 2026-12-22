import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_tcm/polling.dart';

void main() {
  testWidgets('5 second foreground checks, single flight, pause and backoff', (
    tester,
  ) async {
    var count = 0;
    final hold = Completer<bool>();
    final poll = SyncPolling(() async {
      count++;
      if (count == 2) return hold.future;
      return count != 3;
    });
    poll.resume();
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(count, 1);
    await tester.pump(const Duration(seconds: 1));
    await poll.run();
    await tester.pump(const Duration(seconds: 15));
    expect(count, 2);
    hold.complete(true);
    await tester.pump();
    poll.pause();
    await tester.pump(const Duration(minutes: 1));
    expect(count, 2);
    poll.resume();
    await tester.pump();
    expect(count, 3);
    await tester.pump(const Duration(seconds: 9));
    expect(count, 3);
    await tester.pump(const Duration(seconds: 1));
    expect(count, 4);
    await tester.pump(const Duration(seconds: 5));
    expect(count, 5);
    poll.pause();
  });
}
