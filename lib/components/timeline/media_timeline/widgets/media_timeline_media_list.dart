import 'package:built_collection/built_collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:harpy/api/api.dart';
import 'package:harpy/components/components.dart';
import 'package:harpy/core/core.dart';
import 'package:rby/rby.dart';
import 'package:waterfall_flow/waterfall_flow.dart';

/// Builds a [SliverWaterfallFlow] for the media of the [MediaTimeline].
class MediaTimelineMediaList extends ConsumerWidget {
  const MediaTimelineMediaList({
    required this.entries,
  });

  final BuiltList<MediaTimelineEntry> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final layout = ref.watch(layoutPreferencesProvider);

    return SliverWaterfallFlow(
      gridDelegate: SliverWaterfallFlowDelegateWithFixedCrossAxisCount(
        crossAxisCount: layout.mediaTiled ? 2 : 1,
        mainAxisSpacing: theme.spacing.small,
        crossAxisSpacing: theme.spacing.small,
      ),
      delegate: SliverChildBuilderDelegate(
        (context, index) => _MediaEntryItem(
          key: ValueKey(entries[index].media.bestUrl),
          entries: entries,
          index: index,
        ),
        childCount: entries.length,
      ),
    );
  }
}

class _MediaEntryItem extends ConsumerStatefulWidget {
  const _MediaEntryItem({
    super.key,
    required this.entries,
    required this.index,
  });

  final BuiltList<MediaTimelineEntry> entries;
  final int index;

  @override
  _MediaEntryItemState createState() => _MediaEntryItemState();
}

class _MediaEntryItemState extends ConsumerState<_MediaEntryItem> {
  @override
  void initState() {
    super.initState();

    final entry = widget.entries[widget.index];

    final provider = tweetProvider(
      entry.tweet.originalId,
    );

    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(provider.notifier).initialize(entry.tweet);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entries[widget.index];
    final provider = tweetProvider(entry.tweet.originalId);
    final tweet = ref.watch(provider) ?? entry.tweet;
    return MediaTimelineMedia(
      entry: entry,
      delegates: defaultTweetDelegates(tweet, ref.watch(provider.notifier)),
      onTap: _openGallery,
    );
  }

  void _openGallery() {
    final entries = widget.entries;
    final initialIndex = widget.index;
    final radius = Theme.of(context).shape.borderRadius;
    final sourceRoute = ModalRoute.of(context)?.settings;
    Navigator.of(context).push<void>(
      HeroDialogRoute(
        builder: (_) => Consumer(
          builder: (_, galleryRef, __) => MediaGallery(
            initialIndex: initialIndex,
            itemCount: entries.length,
            actions: _mediaTimelineOverlayActions,
            builder: (index) {
              final entry = entries[index];
              final provider = tweetProvider(entry.tweet.originalId);
              final notifier = galleryRef.read(provider.notifier);
              final current = galleryRef.read(provider);
              if (current == null) {
                SchedulerBinding.instance.addPostFrameCallback(
                  (_) => notifier.initialize(entry.tweet),
                );
              }
              final tweet = current ?? entry.tweet;
              final tag =
                  'media${mediaHeroTagForRoute(sourceRoute, tweet: entry.tweet, media: entry.media)}';
              return MediaGalleryEntry(
                tweet: tweet,
                delegates: defaultTweetDelegates(tweet, notifier),
                media: entry.media,
                builder: (_) {
                  switch (entry.media.type) {
                    case MediaType.image:
                      return TweetGalleryImage(
                        media: entry.media,
                        heroTag: tag,
                        borderRadius: radius,
                      );
                    case MediaType.gif:
                      return TweetGif(tweet: tweet, heroTag: tag);
                    case MediaType.video:
                      return TweetGalleryVideo(tweet: tweet, heroTag: tag);
                  }
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

const _mediaTimelineOverlayActions = {
  MediaOverlayActions.retweet,
  MediaOverlayActions.favorite,
  MediaOverlayActions.spacer,
  MediaOverlayActions.show,
  MediaOverlayActions.actionsButton,
};
