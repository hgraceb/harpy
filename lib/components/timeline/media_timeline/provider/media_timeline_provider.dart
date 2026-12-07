import 'package:built_collection/built_collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:harpy/api/api.dart';
import 'package:harpy/components/components.dart';
import 'package:harpy/core/core.dart';

final mediaTimelineProvider = Provider.autoDispose
    .family<BuiltList<MediaTimelineEntry>, BuiltList<LegacyTweetData>>(
  (ref, tweets) {
    ref.cacheFor(const Duration(minutes: 15));

    final mediaPreferences = ref.watch(mediaPreferencesProvider);
    final connectivity = ref.watch(connectivityProvider);

    final entries = <MediaTimelineEntry>[];
    final urls = <String>{};

    for (final tweet in tweets) {
      for (final media in tweet.media) {
        final url = media.appropriateUrl(mediaPreferences, connectivity);

        if (urls.add(url)) {
          entries.add(MediaTimelineEntry(tweet: tweet, media: media));
        }
      }
    }

    return entries.toBuiltList();
  },
  name: 'MediaTimelineProvider',
);
