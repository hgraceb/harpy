import 'dart:convert';
import 'dart:math';

import 'package:harpy/demo/demo_gallery.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef Json = Map<String, dynamic>;

const demoUserId = '1';

class DemoWorld {
  DemoWorld._(this.preferences, this.seed, this.data) {
    // Resolve the starter posts against the current bundled media on every open.
    for (final post in posts) {
      final index = (post['id'] as int) - _firstPostId;
      if (index < 0 || index >= _initialPostCount) continue;
      final kind = index % 12;
      if (kind == 1 || kind == 7) post['photos'] = [demoBanner];
      if (kind == 2) post['photos'] = [demoBanner, demoAvatar];
      if (kind == 3 || kind == 4) post['clip'] = 'earth-orbit.mp4';
    }
  }

  static Future<DemoWorld> open(SharedPreferences preferences, int seed) async {
    final stored = preferences.getString('world.$seed');
    final now = DateTime.now().toUtc();
    final world = stored == null
        ? DemoWorld._seed(preferences, seed, now)
        : DemoWorld._(preferences, seed, jsonDecode(stored) as Json);
    if (world.data['orbitNotebook'] != true) {
      final firstId = world.data['next'] as int;
      final gallery = demoGalleryPosts(firstId, seed, now);
      world.posts.addAll(gallery);
      world.data['next'] = firstId + gallery.length;
      world.data['orbitNotebook'] = true;
      await world.save();
    }
    return world;
  }

  factory DemoWorld._seed(
    SharedPreferences preferences,
    int seed,
    DateTime now,
  ) {
    final random = Random(seed);
    final posts = <Json>[];
    for (var i = 0; i < _initialPostCount; i++) {
      final id = _firstPostId + i;
      final kind = i % 12;
      // Fern has an empty protected profile. The other accounts publish publicly.
      final author = 1 + random.nextInt(4);
      posts.add({
        'id': id,
        'author': '$author',
        'date': now
            .subtract(Duration(minutes: (_initialPostCount - i) * 13))
            .toIso8601String(),
        'text': _captions[(i ~/ 12 + author + kind) % _captions.length],
        if (kind == 4) 'loop': true,
        if (kind == 5 && i > 0) 'parent': id - 1,
        if (kind == 6 && i > 0) 'quote': id - 2,
        if (kind == 7) 'sensitive': true,
        if (kind == 8) 'link': true,
        if (kind == 9 && i > 0) 'repost': id - 1,
      });
    }
    return DemoWorld._(preferences, seed, {
      'posts': posts,
      'next': _firstPostId + _initialPostCount,
      'likes': [1085, 1087],
      'following': ['2', '3', '4'],
      'requested': <String>[],
      'muting': <String>[],
      'blocking': <String>[],
      'uploads': <String, dynamic>{},
    });
  }

  static const _firstPostId = 1000;
  static const _initialPostCount = 90;
  static final seedPostCount = _initialPostCount + demoGalleryPostCount;
  static const _captions = [
    'First light on the ridge. #fieldnotes',
    '下过雨的街道 🌧️ 你最喜欢哪一张？ #fieldnotes',
    '静かな朝。今日も少し遠回りして帰ります。',
    'مساء هادئ على ضفاف النهر',
    'A small detail from the afternoon walk.',
    '@harper Did you catch the last light?',
    'Wind picked up halfway along the trail. We stopped under the trees, '
        'waited for the clouds to move on, and took the long way home.',
    '🎞️  🦋  🌿',
    'I thought the bridge was empty until the heron lifted its head.',
    'Today’s colors, in order:\nindigo\ncopper\napricot. #fieldnotes',
    '@mira The second frame is my favorite. The tiny reflection under the bridge!',
    'A voice memo would have been better than a photo. The whole marsh was singing.',
    'One last train home. I counted seven lit windows along the water.',
    'Pocket checklist for tomorrow 🥾\n• pencil\n• flask\n• dry socks',
    'Two takes of the same clearing, five minutes apart. #fieldnotes',
    'We left the path where we found it and carried the sketchbooks home dry.',
  ];
  static const people = {
    '1': ['harper', 'Harper'],
    '2': ['mira', 'Mira Lin'],
    '3': ['sora', 'そら'],
    '4': ['noor', 'نور'],
    '5': ['fern', 'Fern'],
  };

  final SharedPreferences preferences;
  final int seed;
  final Json data;
  List<Json> get posts => (data['posts'] as List).cast<Json>();
  List<dynamic> field(String name) => data[name] as List;
  Json get uploads => data['uploads'] as Json;
  Json? findPost(int? id) {
    for (final post in posts) {
      if (post['id'] == id) return post;
    }
    return null;
  }

  Future<void> save() async {
    if (!await preferences.setString('world.$seed', jsonEncode(data))) {
      throw StateError('Unable to save demo data');
    }
  }

  String? userId(String? handle) {
    for (final user in people.entries) {
      if (user.value.first == handle?.toLowerCase()) return user.key;
    }
    return null;
  }

  void setMember(String fieldName, Object value, bool enabled) {
    final entries = field(fieldName);
    if (enabled && !entries.contains(value)) entries.add(value);
    if (!enabled) entries.remove(value);
  }

  List<String> following(String id) {
    if (id == demoUserId) return field('following').cast<String>();
    const friends = {
      '2': ['1', '3'],
      '3': ['2', '4'],
      '4': ['1', '2'],
      '5': ['3'],
    };
    return [
      for (final target in friends[id]!)
        if (target != demoUserId || !field('blocking').contains(id)) target,
    ];
  }

  Iterable<String> followers(String id) =>
      people.keys.where((other) => following(other).contains(id));

  bool likes(String user, int postId) {
    if (user == demoUserId) return field('likes').contains(postId);
    return postId < _firstPostId + _initialPostCount &&
        postId % 4 == int.parse(user) - 2;
  }

  Json user(String id, String origin) {
    final person = people[id]!;
    return {
      'id_str': id,
      'screen_name': person.first,
      'name': person.last,
      'description': id == '4' ? '' : 'Notes from the field • @${person.first}',
      'profile_image_url_https': '$origin/$demoAvatar',
      'protected': id == '5',
      'verified': id == '2',
      'following': field('following').contains(id),
      'friends_count': following(id).length,
      'followers_count': followers(id).length,
      'created_at': '2022-05-13T12:00:00Z',
    };
  }

  Json tweet(Json post, String origin) {
    final id = post['id'] as int;
    final author = post['author'] as String;
    var text = post['text'] as String;
    final media = <Json>[];
    for (final photo in (post['photos'] as List?) ?? []) {
      final size = demoPhotoSizes[photo];
      media.add({
        'type': 'photo',
        'media_url_https': '$origin/$photo',
        if (size != null)
          'sizes': {
            'large': {'w': size.first, 'h': size.last},
          },
      });
    }
    if (post['clip'] != null) {
      final clip = post['clip'] as String;
      final seconds = demoClipSeconds[clip];
      final poster = seconds == null ? demoBanner : demoPoster(clip);
      media.add({
        'type': post['loop'] == true ? 'animated_gif' : 'video',
        'media_url_https': '$origin/$poster',
        'video_info': {
          'aspect_ratio': [16, 9],
          if (seconds != null) 'duration_millis': seconds * 1000,
          'variants': [
            {
              'bitrate': 500000,
              'content_type': 'video/mp4',
              'url': '$origin/${post['clip']}',
            }
          ],
        },
      });
    }
    final urls = <Json>[];
    if (post['link'] == true) {
      final link = '$origin/field-notes';
      text += ' $link';
      urls.add(
        {'url': link, 'expanded_url': link, 'display_url': 'Field notes'},
      );
    }
    final parent = findPost(post['parent'] as int?);
    final quote = findPost(post['quote'] as int?);
    final repost = findPost(post['repost'] as int?);
    final reposts = posts.where((other) => other['repost'] == id);
    final retweeted = reposts.any((other) => other['author'] == demoUserId);
    return {
      'id_str': '$id',
      'created_at': post['date'],
      'user': user(author, origin),
      'full_text': text,
      'lang': text.contains('街道')
          ? 'zh'
          : text.contains('朝')
              ? 'ja'
              : text.contains('مساء')
                  ? 'ar'
                  : 'en',
      'source': '<a href="$origin/field-notes">Field notes</a>',
      'favorite_count': people.keys.where((user) => likes(user, id)).length,
      'retweet_count': reposts.length,
      'favorited': likes(demoUserId, id),
      'retweeted': retweeted,
      'possibly_sensitive': post['sensitive'] == true,
      'entities': {
        'urls': urls,
        'hashtags': [
          for (final m in RegExp(r'#(\w+)').allMatches(text)) {'text': m[1]},
        ],
        'user_mentions': [
          for (final m in RegExp(r'@(\w+)').allMatches(text))
            {'screen_name': m[1]},
        ],
      },
      if (media.isNotEmpty) 'extended_entities': {'media': media},
      if (parent != null) 'in_reply_to_status_id_str': '${parent['id']}',
      if (quote != null) 'quoted_status': tweet(quote, origin),
      if (repost != null) 'retweeted_status': tweet(repost, origin),
    };
  }
}
