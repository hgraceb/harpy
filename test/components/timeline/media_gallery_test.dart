import 'package:built_collection/built_collection.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harpy/api/api.dart';
import 'package:harpy/components/components.dart';

import '../../test_setup/data/user_data.dart';
import '../../test_setup/setup.dart';

void main() {
  testWidgets('reopen a media grid image and swipe to the next post',
      (tester) async {
    final entries = BuiltList<MediaTimelineEntry>([
      for (var i = 0; i < 4; i++) _entry(i),
    ]);
    await tester.pumpWidget(
      await buildAppBase(
        CustomScrollView(slivers: [MediaTimelineMediaList(entries: entries)]),
      ),
    );
    await tester.pump();
    await primeAssetsAndSettle(tester);

    for (var attempt = 0; attempt < 3; attempt++) {
      await tester.tap(find.byType(MediaTimelineMedia).first);
      await tester.pump();
      await primeAssetsAndSettle(tester);
      expect(find.byType(MediaGallery), findsOneWidget);
      expect(find.text('Image 0'), findsOneWidget);
      await tester.drag(find.byType(HarpyPhotoGallery), const Offset(-600, 0));
      await tester.pump();
      await primeAssetsAndSettle(tester);
      expect(find.text('Image 1'), findsOneWidget);
      await tester.tap(find.byIcon(CupertinoIcons.xmark));
      await tester.pump();
      await primeAssetsAndSettle(tester);
      expect(find.byType(MediaGallery), findsNothing);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await primeAssetsAndSettle(tester);
  });
}

MediaTimelineEntry _entry(int index) {
  final image = ImageMediaData(
    baseUrl: 'http://example.test/$index.jpg',
    aspectRatioDouble: 1.5,
  );
  return MediaTimelineEntry(
    tweet: LegacyTweetData(
      id: '$index',
      originalId: '$index',
      text: 'Image $index',
      visibleText: 'Image $index',
      createdAt: DateTime.utc(2023),
      user: userDataHarpy,
      media: [image],
    ),
    media: image,
  );
}
