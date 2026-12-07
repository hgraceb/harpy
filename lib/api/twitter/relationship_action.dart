import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:harpy/api/twitter/twitter_api_provider.dart';

enum RelationshipAction { follow, unfollow, block, unblock, mute, unmute }

typedef ChangeRelationship = Future<void> Function(
  RelationshipAction action,
  String userId,
  String targetId,
);

final changeRelationshipProvider = Provider<ChangeRelationship>((ref) {
  final users = ref.watch(twitterApiV2Provider).users;
  return (action, userId, targetId) async {
    switch (action) {
      case RelationshipAction.follow:
        await users.createFollow(userId: userId, targetUserId: targetId);
        break;
      case RelationshipAction.unfollow:
        await users.destroyFollow(userId: userId, targetUserId: targetId);
        break;
      case RelationshipAction.block:
        await users.createBlock(userId: userId, targetUserId: targetId);
        break;
      case RelationshipAction.unblock:
        await users.destroyBlock(userId: userId, targetUserId: targetId);
        break;
      case RelationshipAction.mute:
        await users.createMute(userId: userId, targetUserId: targetId);
        break;
      case RelationshipAction.unmute:
        await users.destroyMute(userId: userId, targetUserId: targetId);
        break;
    }
  };
});
