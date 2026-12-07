import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dart_twitter_api/twitter_api.dart';
import 'package:harpy/demo/demo_gallery.dart';
import 'package:harpy/demo/demo_scenarios.dart';
import 'package:harpy/demo/demo_world.dart';
import 'package:http/http.dart';

class DemoClient extends AbstractTwitterClient {
  DemoClient(this.world, this.origin, this.files, this.scenarios);

  final DemoWorld world;
  final String origin;
  final Directory files;
  final DemoScenarios scenarios;

  @override
  Future<Response> get(
    Uri uri, {
    Map<String, String>? headers,
    Duration? timeout,
  }) =>
      _request(uri, write: false);

  @override
  Future<Response> post(
    Uri uri, {
    Map<String, String>? headers,
    Object? body,
    Encoding? encoding,
    Duration? timeout,
  }) =>
      _request(
        uri,
        write: true,
        body: Map<String, String>.from(body as Map? ?? {}),
      );

  String _user(Map<String, String> params) {
    final id = params['user_id'] ??
        world.userId(params['screen_name'] ?? params['target_screen_name']);
    if (id != null && DemoWorld.people.containsKey(id)) return id;
    throw DemoHttpError(404, 50, 'User not found');
  }

  Future<Response> _request(
    Uri uri, {
    required bool write,
    Map<String, String> body = const {},
  }) async {
    final path = uri.path
        .replaceFirst(RegExp(r'^/1\.1/'), '')
        .replaceFirst(RegExp(r'\.json$'), '');
    final params = {...uri.queryParameters, ...body};
    final sessionLookup =
        path == 'users/show' && params['user_id'] == demoUserId;
    await scenarios.before(
      sessionLookup ? 'session/user' : path,
      older: params.containsKey('max_id'),
    );
    final result = write ? await _write(path, params) : _read(path, params);
    return Response(
      jsonEncode(result),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }

  Iterable<Json> _page(Iterable<Json> source, Map<String, String> params) {
    final since = int.tryParse(params['since_id'] ?? '') ?? 0;
    final maxId = int.tryParse(params['max_id'] ?? '') ?? (1 << 52);
    final count = int.tryParse(params['count'] ?? '') ?? 20;
    return source.where((p) {
      final id = p['id'] as int;
      return id > since &&
          id <= maxId &&
          (params['exclude_replies'] != 'true' || p['parent'] == null);
    }).take(min(20, count));
  }

  bool _matches(Json post, String query) {
    final text = (post['text'] as String).toLowerCase();
    bool matchesTerm(String term) {
      if (term.startsWith('from:')) {
        return post['author'] == world.userId(term.substring(5));
      }
      if (term.startsWith('to:')) {
        final handle = term.substring(3);
        final target = world.userId(handle);
        final parent = world.findPost(post['parent'] as int?);
        return (target != null && parent?['author'] == target) ||
            text.contains('@$handle');
      }
      if (term.startsWith('url:')) {
        return post['link'] == true &&
            '$origin/field-notes'.contains(term.substring(4));
      }
      switch (term) {
        case 'filter:media':
          return post['photos'] != null || post['clip'] != null;
        case 'filter:images':
          return post['photos'] != null;
        case 'filter:native_video':
          return post['clip'] != null;
        case 'filter:retweets':
          return post['repost'] != null;
        default:
          return text.contains(term);
      }
    }

    final terms =
        RegExp(r'(-?)"([^"]+)"|(-?)([^\s]+)').allMatches(query.toLowerCase());
    return terms.every((match) {
      final exclude = (match[1] ?? match[3]) == '-';
      return matchesTerm(match[2] ?? match[4]!) != exclude;
    });
  }

  Object _read(String path, Map<String, String> p) {
    final blocked = world.field('blocking');
    final posts =
        world.posts.reversed.where((post) => !blocked.contains(post['author']));
    List<Json> tweets(Iterable<Json> values) =>
        _page(values, p).map((post) => world.tweet(post, origin)).toList();
    switch (path) {
      case 'statuses/home_timeline':
        return tweets(
          posts.where(
            (post) =>
                (post['author'] == demoUserId ||
                    world.field('following').contains(post['author'])) &&
                !world.field('muting').contains(post['author']),
          ),
        );
      case 'statuses/user_timeline':
        return tweets(posts.where((post) => post['author'] == _user(p)));
      case 'statuses/mentions_timeline':
        return tweets(posts.where((post) => _matches(post, 'to:harper')));
      case 'favorites/list':
        final user = _user(p);
        return tweets(
          posts.where((post) => world.likes(user, post['id'] as int)),
        );
      case 'statuses/show':
        return world.tweet(_post(p['id']), origin);
      case 'search/tweets':
        return {
          'statuses':
              tweets(posts.where((post) => _matches(post, p['q'] ?? ''))),
        };
      case 'users/show':
        return world.user(_user(p), origin);
      case 'users/profile_banner':
        _user(p);
        final size = demoPhotoSizes[demoBanner]!;
        return {
          'sizes': {
            '1500x500': {
              'w': size.first,
              'h': size.last,
              'url': '$origin/$demoBanner'
            },
          },
        };
      case 'users/search':
        final query = (p['q'] ?? '').toLowerCase();
        return [
          if ((p['page'] ?? '1') == '1')
            for (final entry in DemoWorld.people.entries)
              if (entry.value.join(' ').toLowerCase().contains(query))
                world.user(entry.key, origin),
        ];
      case 'friendships/lookup':
        return [
          for (final id in (p['screen_name'] ?? '')
              .split(',')
              .map(world.userId)
              .whereType<String>())
            {
              ...world.user(id, origin),
              'connections': [
                for (final field in ['following', 'blocking', 'muting'])
                  if (world.field(field).contains(id)) field,
                if (world.field('requested').contains(id))
                  'following_requested',
                if (world.followers(demoUserId).contains(id)) 'followed_by',
              ],
            },
        ];
      case 'friendships/show':
        final id = _user(p);
        return {
          'relationship': {
            'source': {
              'followed_by': world.followers(demoUserId).contains(id),
              for (final key in ['following', 'muting', 'blocking'])
                key: world.field(key).contains(id),
              'following_requested': world.field('requested').contains(id),
            },
            'target': {'id_str': id},
          },
        };
      case 'friends/list':
      case 'followers/list':
      case 'lists/members':
        final ids = path == 'lists/members'
            ? ['2', '3']
            : path == 'friends/list'
                ? world.following(_user(p))
                : world.followers(_user(p));
        return {
          'users': [for (final id in ids) world.user(id, origin)],
          'next_cursor_str': '0',
        };
      case 'lists/ownerships':
      case 'lists/subscriptions':
        return {
          'lists': [
            if (path == 'lists/ownerships' && _user(p) == demoUserId)
              {
                'id_str': '1',
                'name': 'Field journal',
                'full_name': '@harper/field-journal',
                'description': 'Walks, sketches and quiet places',
                'member_count': 2,
                'mode': 'public',
                'user': world.user(demoUserId, origin),
              },
          ],
          'next_cursor_str': '0',
        };
      case 'lists/statuses':
        return tweets(
          posts.where((post) => ['2', '3'].contains(post['author'])),
        );
      case 'trends/available':
      case 'trends/closest':
        return [
          {
            'name': 'Worldwide',
            'country': '',
            'woeid': 1,
            'placeType': {'name': 'Supername', 'code': 19},
          }
        ];
      case 'trends/place':
        return [
          {
            'trends': [
              {
                'name': '#fieldnotes',
                'query': '#fieldnotes',
                'tweet_volume': 120,
              }
            ],
          }
        ];
      case 'media/upload':
        return _uploadResult(p['media_id'], 'succeeded');
      default:
        if (path.startsWith('statuses/retweets/')) {
          final original = _post(path.split('/').last);
          return [
            for (final post in posts)
              if (post['repost'] == original['id']) world.tweet(post, origin),
          ];
        }
        throw DemoHttpError(404, 34, 'Unknown demo endpoint: $path');
    }
  }

  Json _post(String? id) =>
      world.findPost(int.tryParse(id ?? '')) ??
      (throw DemoHttpError(404, 144, 'Post not found'));

  Future<Object> _write(String path, Map<String, String> p) async {
    if (path == 'oauth/invalidate_token') return {};
    if (path == 'media/upload') return _upload(p);
    if (path.startsWith('friendships/')) {
      final id = _user(p);
      await relationship(id, 'following', path == 'friendships/create');
      return world.user(id, origin);
    }

    late Json post;
    if (path == 'statuses/update') {
      final parent = p['in_reply_to_status_id'];
      final quote = Uri.tryParse(p['attachment_url'] ?? '')?.pathSegments;
      final media = (p['media_ids'] ?? '')
          .split(',')
          .where((id) => id.isNotEmpty)
          .map(
            (id) =>
                world.uploads[id] as Json? ??
                (throw DemoHttpError(400, 324, 'Unknown media')),
          )
          .toList();
      if (media.any((m) => m['ready'] != true)) {
        throw DemoHttpError(400, 324, 'Media is not ready');
      }
      post = {
        'id': world.data['next'] as int,
        'author': demoUserId,
        'text': p['status'] ?? '',
        'date': DateTime.now().toUtc().toIso8601String(),
        if (parent != null) 'parent': _post(parent)['id'],
        if (quote != null && quote.isNotEmpty) 'quote': _post(quote.last)['id'],
        if (media.isNotEmpty && media.first['video'] != true)
          'photos': media.map((m) => m['name']).toList(),
        if (media.isNotEmpty && media.first['video'] == true)
          'clip': media.first['name'],
      };
      world.data['next'] = (post['id'] as int) + 1;
      world.field('posts').add(post);
    } else {
      post = _post(p['id'] ?? path.split('/').last);
      final id = post['id'] as int;
      if (path == 'favorites/create' || path == 'favorites/destroy') {
        world.setMember('likes', id, path == 'favorites/create');
      } else if (path.startsWith('statuses/retweet/') ||
          path.startsWith('statuses/unretweet/')) {
        final enabled = path.startsWith('statuses/retweet/');
        final wasRetweeted = world.posts.any(
          (other) => other['author'] == demoUserId && other['repost'] == id,
        );
        if (enabled && !wasRetweeted) {
          final newId = world.data['next'] as int;
          world.data['next'] = newId + 1;
          world.field('posts').add({
            'id': newId,
            'author': demoUserId,
            'text': '',
            'repost': id,
            'date': DateTime.now().toUtc().toIso8601String(),
          });
        } else if (!enabled) {
          world.posts.removeWhere(
            (p) => p['author'] == demoUserId && p['repost'] == id,
          );
        }
      } else if (path.startsWith('statuses/destroy/')) {
        if (post['author'] != demoUserId) {
          throw DemoHttpError(403, 179, 'This post belongs to another user');
        }
        world.posts.removeWhere((p) => p['id'] == id || p['repost'] == id);
        world.setMember('likes', id, false);
      } else {
        throw DemoHttpError(404, 34, 'Unknown demo endpoint: $path');
      }
    }
    await world.save();
    return world.tweet(post, origin);
  }

  Future<void> relationship(String id, String field, bool value) async {
    await scenarios.before('relationship/$field');
    if (field == 'following' && id == '5') {
      world.setMember('requested', id, value);
    } else {
      world.setMember(field, id, value);
    }
    if (field == 'blocking' && value) {
      world.setMember('following', id, false);
      world.setMember('requested', id, false);
    }
    await world.save();
  }

  Json _uploadResult(String? id, String state) {
    if (!world.uploads.containsKey(id)) {
      throw DemoHttpError(404, 324, 'Unknown upload');
    }
    return {
      'media_id_string': id,
      'processing_info': {'state': state, 'check_after_secs': 1},
    };
  }

  Future<Json> _upload(Map<String, String> p) async {
    if (p['command'] == 'INIT') {
      final type = p['media_type'] ?? '';
      final ext = const {
        'image/jpeg': 'jpg',
        'image/png': 'png',
        'image/gif': 'gif',
        'image/webp': 'webp',
        'video/mp4': 'mp4',
      }[type];
      if (ext == null) throw DemoHttpError(400, 324, 'Unsupported media type');
      final id = '${world.uploads.length + 1}';
      world.uploads[id] = {
        'name': 'upload-$id.$ext',
        'video': ext == 'mp4',
        'length': int.parse(p['total_bytes']!),
        'segment': 0,
      };
      await world.save();
      return {'media_id_string': id};
    }
    final id = p['media_id'];
    final upload = world.uploads[id] as Json?;
    if (p['command'] != 'FINALIZE' || upload == null) {
      throw DemoHttpError(400, 324, 'Unknown upload');
    }
    final file = File('${files.path}/${upload['name']}');
    if (!await file.exists() || await file.length() != upload['length']) {
      throw DemoHttpError(400, 324, 'Incomplete upload');
    }
    upload['ready'] = true;
    await world.save();
    return _uploadResult(id, upload['video'] == true ? 'pending' : 'succeeded');
  }

  @override
  Future<Response> multipartRequest(
    Uri uri, {
    List<MultipartFile>? files,
    Map<String, String>? headers,
    Duration? timeout,
  }) async {
    await scenarios.before('media/append');
    final p = uri.queryParameters;
    final upload = world.uploads[p['media_id']] as Json?;
    final segment = int.tryParse(p['segment_index'] ?? '');
    if (p['command'] != 'APPEND' ||
        upload == null ||
        upload['ready'] == true ||
        segment != upload['segment'] ||
        files?.length != 1) {
      throw DemoHttpError(400, 324, 'Invalid upload segment');
    }
    final file = File('${this.files.path}/${upload['name']}');
    final bytes = await files!.single.finalize().toBytes();
    await file.writeAsBytes(
      bytes,
      mode: segment == 0 ? FileMode.write : FileMode.append,
    );
    upload['segment'] = segment! + 1;
    await world.save();
    return Response('', 204);
  }
}
