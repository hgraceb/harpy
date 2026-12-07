import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harpy/components/widgets/load_more_handler.dart';

void main() {
  testWidgets('a short list waits for progress and permits a drag to retry',
      (tester) async {
    final page = ValueNotifier<String?>('first');
    addTearDown(page.dispose);
    final requests = <String?>[];
    final pending = Completer<void>();

    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<String?>(
          valueListenable: page,
          builder: (_, cursor, __) => LoadMoreHandler(
            nextPage: cursor,
            onLoadMore: () async {
              requests.add(cursor);
              if (requests.length == 2) await pending.future;
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [SizedBox(height: 20)],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(requests, ['first']);

    await tester.drag(find.byType(ListView), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(requests, ['first', 'first']);
    page.value = 'second';
    await tester.pump();
    pending.complete();
    await tester.pumpAndSettle();
    expect(requests, ['first', 'first', 'second']);

    page.value = null;
    await tester.pump();
    await tester.drag(find.byType(ListView), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(requests, hasLength(3));
  });
}
