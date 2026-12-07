import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_twitter_api/twitter_api.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harpy/api/api.dart';
import 'package:harpy/components/components.dart';
import 'package:harpy/core/core.dart';
import 'package:harpy/demo/demo_client.dart';
import 'package:harpy/demo/demo_gallery.dart';
import 'package:harpy/demo/demo_media.dart';
import 'package:harpy/demo/demo_scenarios.dart';
import 'package:harpy/demo/demo_world.dart';
import 'package:http/http.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_setup/mocks.dart';

class _Messages extends Mock implements MessageService {}

class _LoopbackHttp extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SharedPreferences prefs;
  late Directory directory;
  late DemoScenarios faults;
  late DemoClient client;
  late TwitterApi api;

  Future<void> open() async {
    final world = await DemoWorld.open(prefs, 42);
    client = DemoClient(world, 'http://127.0.0.1:8123', directory, faults);
    api = TwitterApi(client: client);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    directory = await Directory.systemTemp.createTemp('harpy-test');
    faults = DemoScenarios(42, DemoScenario.normal, simulateLatency: false);
    await open();
  });
  tearDown(() => directory.delete(recursive: true));

  test('home keeps its older page cursor after a transient failure', () async {
    final messages = _Messages();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        twitterApiV1Provider.overrideWithValue(api),
        messageServiceProvider.overrideWithValue(messages),
      ],
    );
    addTearDown(container.dispose);
    container.listen(homeTimelineProvider, (_, __) {});
    final home = container.read(homeTimelineProvider.notifier);
    await home.load();
    final initial = container.read(homeTimelineProvider);
    expect(initial.canLoadMore, isTrue);
    faults.select(DemoScenario.pageLimit);
    await home.loadOlder();
    expect(container.read(homeTimelineProvider), initial);
    verify(() => messages.showText(any(that: startsWith('rate limit reached'))))
        .called(1);
    await home.loadOlder();
    expect(
      container.read(homeTimelineProvider).tweets.length,
      greaterThan(initial.tweets.length),
    );
  });

  test('default login opens setup once and then the home timeline', () async {
    final router = MockRouter();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        twitterApiV1Provider.overrideWithValue(api),
        routerProvider.overrideWithValue(router),
      ],
    );
    addTearDown(container.dispose);

    await container.read(loginProvider).login();
    expect(container.read(authenticationStateProvider).user?.id, demoUserId);
    verify(() => router.goNamed(SetupPage.name)).called(1);

    container.read(setupPreferencesProvider).performedSetup = true;
    await container.read(authenticationProvider).onLogout();
    await container.read(loginProvider).login();
    verify(
      () => router.goNamed(HomePage.name, queryParams: {'transition': 'fade'}),
    ).called(1);
  });

  test('the login fault only affects the next session lookup', () async {
    faults.select(DemoScenario.loginOffline);
    expect((await api.userService.usersShow(screenName: 'mira')).idStr, '2');
    await expectLater(
      api.userService.usersShow(userId: demoUserId),
      throwsA(isA<SocketException>()),
    );
    expect(
      (await api.userService.usersShow(userId: demoUserId)).screenName,
      'harper',
    );
  });

  test('random faults replay independently of requests to other endpoints',
      () async {
    Future<List<Type>> sample({required bool interleave}) async {
      final scenarios =
          DemoScenarios(7, DemoScenario.random, simulateLatency: false);
      final failures = <Type>[];
      for (var i = 0; i < 100; i++) {
        if (interleave) {
          try {
            await scenarios.before('users/show');
          } on Exception {
            // Only compare outcomes on the home timeline.
          }
        }
        try {
          await scenarios.before('statuses/home_timeline');
          failures.add(bool);
        } on Exception catch (error) {
          failures.add(error.runtimeType);
        }
      }
      return failures;
    }

    final outcomes = await sample(interleave: false);
    expect(outcomes.toSet().length, greaterThan(1));
    expect(await sample(interleave: true), outcomes);
  });

  test('bundled video supports ranges and local links provide an image preview',
      () async {
    final media = await DemoMedia.start(directory);
    addTearDown(media.close);
    final transport = _LoopbackHttp().createHttpClient(null);
    addTearDown(() => transport.close(force: true));
    Future<HttpClientResponse> fetch(String name, {String? range}) async {
      final request =
          await transport.getUrl(Uri.parse('${media.origin}/$name'));
      if (range != null) request.headers.set('Range', range);
      return request.close();
    }

    final video = await fetch('earth-orbit.mp4', range: 'bytes=4-7');
    expect(video.statusCode, HttpStatus.partialContent);
    expect(video.headers.contentType?.mimeType, 'video/mp4');
    expect(await video.expand((chunk) => chunk).toList(), 'ftyp'.codeUnits);
    final page = await fetch('field-notes');
    final html =
        String.fromCharCodes(await page.expand((chunk) => chunk).toList());
    expect(html, contains('${media.origin}/$demoBanner'));
    final image = await fetch('$demoBanner?name=small');
    expect(image.statusCode, HttpStatus.ok);
    expect(image.headers.contentType?.mimeType, 'image/jpeg');
    await image.drain<void>();
    final unknown = await fetch('unlisted.txt');
    expect(unknown.statusCode, HttpStatus.notFound);
    await unknown.drain<void>();
  });

  test('home, profile, replies, likes and restart use the same posts',
      () async {
    final user = await api.userService.usersShow(userId: demoUserId);
    expect(user.screenName, 'harper');
    final timeline = await api.timelineService.homeTimeline();
    final original = timeline.firstWhere((t) => t.retweetedStatus == null);
    final id = original.idStr!;
    await api.tweetService.createFavorite(id: id);
    final reply =
        await api.tweetService.update(status: '回复 🦋', inReplyToStatusId: id);
    await open();
    expect(
      (await api.tweetService.listFavorites(userId: demoUserId))
          .map((t) => t.idStr),
      contains(id),
    );
    final fromProfile =
        await api.timelineService.userTimeline(userId: demoUserId);
    expect(fromProfile.first.idStr, reply.idStr);
    expect(fromProfile.first.fullText, '回复 🦋');
    final replies = await api.tweetSearchService
        .findReplies(LegacyTweetData.fromTweet(original));
    expect(replies.replies.map((r) => r.id), contains(reply.idStr));
    await api.tweetService.destroy(id: reply.idStr!);
    expect(api.tweetService.show(id: reply.idStr!), throwsA(isA<Response>()));
  });

  test('search, quoted posts and reposts reflect writes across views',
      () async {
    final original = await api.tweetService
        .update(status: 'Sketch from the ferry #fieldnotes');
    final id = original.idStr!;
    final result = await api.tweetSearchService
        .searchTweets(q: 'from:harper "from the ferry" -filter:media');
    expect(result.statuses!.map((post) => post.idStr), contains(id));
    final quote = await api.tweetService.update(
      status: 'A second look',
      attachmentUrl: 'https://twitter.com/harper/status/$id',
    );
    expect(quote.quotedStatus!.idStr, id);
    await api.tweetService.retweet(id: id);
    expect(
      (await api.timelineService.userTimeline(userId: demoUserId))
          .first
          .retweetedStatus!
          .idStr,
      id,
    );
    await open();
    expect((await api.tweetService.show(id: id)).retweetCount, 1);
    await api.tweetService.unretweet(id: id);
    expect((await api.tweetService.show(id: id)).retweetCount, 0);
    final otherSeed = await DemoWorld.open(prefs, 7);
    expect(otherSeed.findPost(int.parse(id)), isNull);
  });

  test('older pages can rate limit once, resume, and reach a real end',
      () async {
    faults.select(DemoScenario.pageLimit);
    var page = await api.timelineService.homeTimeline();
    final ids = page.map((t) => t.idStr).toSet();
    final maxId = (int.parse(page.last.idStr!) - 1).toString();
    await expectLater(
      api.timelineService.homeTimeline(maxId: maxId),
      throwsA(
        isA<Response>().having((r) => r.statusCode, 'status', 429).having(
              (r) => r.headers['x-rate-limit-reset'],
              'reset time',
              isNotNull,
            ),
      ),
    );
    while (page.isNotEmpty) {
      page = await api.timelineService
          .homeTimeline(maxId: (int.parse(page.last.idStr!) - 1).toString());
      for (final tweet in page) {
        expect(ids.add(tweet.idStr), isTrue);
      }
    }
    expect(ids.length, DemoWorld.seedPostCount);
  });

  test('a failed write is retriable and protected follows are requests',
      () async {
    faults.select(DemoScenario.likeTimeout);
    await expectLater(
      api.tweetService.createFavorite(id: '1089'),
      throwsA(isA<TimeoutException>()),
    );
    expect((await api.tweetService.show(id: '1089')).favorited, isFalse);
    await api.tweetService.createFavorite(id: '1089');
    expect((await api.tweetService.show(id: '1089')).favorited, isTrue);
    await client.relationship('5', 'following', true);
    await open();
    final relationship = await api.userService
        .friendshipsShow(sourceId: '1', targetScreenName: 'fern');
    expect(relationship.relationship!.source!.followingRequested, isTrue);
    expect(relationship.relationship!.source!.following, isFalse);
  });

  test('upload bytes survive a restart and media is attached to the post',
      () async {
    final upload = await api.mediaService
        .uploadInit(totalBytes: 4, mediaType: 'image/png');
    final id = upload.mediaIdString!;
    await api.mediaService
        .uploadAppend(mediaId: id, media: [1, 2], segmentIndex: 0);
    await expectLater(
      api.mediaService.uploadFinalize(mediaId: id),
      throwsA(isA<Response>()),
    );
    await open();
    await api.mediaService
        .uploadAppend(mediaId: id, media: [3, 4], segmentIndex: 1);
    await api.mediaService.uploadFinalize(mediaId: id);
    final tweet =
        await api.tweetService.update(status: 'new image', mediaIds: [id]);
    await open();
    final saved = await api.tweetService.show(id: tweet.idStr!);
    final image = saved.extendedEntities!.media!.single;
    expect(image.type, 'photo');
    final file = File(
      '${directory.path}/${Uri.parse(image.mediaUrlHttps!).pathSegments.last}',
    );
    expect(await file.readAsBytes(), [1, 2, 3, 4]);
  });

  test('seeded specials survive the real Harpy model conversion', () async {
    final items = (await api.timelineService.homeTimeline())
        .map(LegacyTweetData.fromTweet)
        .toList();
    expect(items.any((t) => t.hasVideo), isTrue);
    expect(items.any((t) => t.hasGif), isTrue);
    expect(items.any((t) => t.media.length == 2), isTrue);
    expect(items.any((t) => t.quote != null), isTrue);
    expect(items.any((t) => t.isRetweet), isTrue);
    expect(items.any((t) => t.possiblySensitive), isTrue);
    expect(items.any((t) => t.previewUrl?.host == '127.0.0.1'), isTrue);
    expect(
      (await api.trendsService.available()).single.placeType?.name,
      'Supername',
    );
    expect(
      (await api.listsService.ownerships(screenName: 'harper'))
          .lists!
          .single
          .idStr,
      '1',
    );
  });

  test('every public profile has 24 distinct photos and six playable clips',
      () async {
    for (final id in ['1', '2', '3', '4']) {
      final photos = <String>{};
      final videos = <String>{};
      final loops = <String>{};
      final albumSizes = <int>{};
      final ratios = <double>{};
      String? cursor;
      do {
        final page =
            await api.timelineService.userTimeline(userId: id, maxId: cursor);
        if (page.isEmpty) break;
        for (final tweet in page.map(LegacyTweetData.fromTweet)) {
          albumSizes.add(tweet.media.length);
          for (final media in tweet.media) {
            if (media is ImageMediaData) {
              photos.add(Uri.parse(media.bestUrl).pathSegments.last);
              ratios.add(media.aspectRatioDouble);
            } else if (media is VideoMediaData) {
              (media.type == MediaType.gif ? loops : videos)
                  .add(Uri.parse(media.bestUrl).pathSegments.last);
            }
          }
        }
        cursor = '${int.parse(page.last.idStr!) - 1}';
      } while (true);
      expect(photos, demoPhotoSizes.keys.toSet());
      expect({...videos, ...loops}, demoClipSeconds.keys.toSet());
      expect(videos.length, greaterThanOrEqualTo(3));
      expect(loops.length, greaterThanOrEqualTo(3));
      expect(albumSizes, containsAll([1, 2, 3, 4]));
      expect(ratios.any((ratio) => ratio < 1), isTrue);
      expect(ratios, contains(1.0));
    }
  });

  test('existing accounts receive the collection once and keep their edits',
      () async {
    final data = jsonDecode(prefs.getString('world.42')!) as Json;
    data.remove('orbitNotebook');
    final posts = (data['posts'] as List).cast<Json>();
    posts.firstWhere((p) => p['id'] == 1002)['photos'] = [
      'banner.png',
      'avatar.png'
    ];
    posts.firstWhere((p) => p['id'] == 1003)['clip'] = 'field.mp4';
    posts
      ..removeWhere((post) => (post['id'] as int) >= 1090)
      ..add({'id': 1090, 'author': '1', 'text': 'my post'});
    data['next'] = 1091;
    await prefs.setString('world.42', jsonEncode(data));
    final restored = await DemoWorld.open(prefs, 42);
    expect(restored.findPost(1002)?['photos'], [demoBanner, demoAvatar]);
    expect(restored.findPost(1003)?['clip'], 'earth-orbit.mp4');
    expect(restored.findPost(1090)?['text'], 'my post');
    expect(restored.field('likes'), contains(1085));
    final size = restored.posts.length;
    restored.posts.removeWhere((post) => post['id'] == 1091);
    await restored.save();
    final reopened = await DemoWorld.open(prefs, 42);
    expect(reopened.posts.length, size - 1);
    expect(reopened.findPost(1091), isNull);
  });
}
