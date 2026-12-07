import 'dart:io';

import 'package:dart_twitter_api/twitter_api.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:harpy/api/api.dart';
import 'package:harpy/api/twitter/relationship_action.dart';
import 'package:harpy/demo/demo_client.dart';
import 'package:harpy/demo/demo_media.dart';
import 'package:harpy/demo/demo_scenarios.dart';
import 'package:harpy/demo/demo_world.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final demoScenariosProvider = Provider<DemoScenarios>(
    (ref) => throw StateError('Demo scenarios have not been initialized'));

Future<List<Override>> demoOverrides(SharedPreferences preferences) async {
  final directory = await getApplicationSupportDirectory();
  final files = Directory('${directory.path}/harpy-demo/$demoSeed');
  if (const bool.fromEnvironment('demo_reset')) {
    await preferences.remove('world.$demoSeed');
    if (await files.exists()) await files.delete(recursive: true);
  }
  final world = await DemoWorld.open(preferences, demoSeed);
  final media = await DemoMedia.start(files);
  final scenario = DemoScenario.values.byName(
    const String.fromEnvironment('demo_scenario', defaultValue: 'normal'),
  );
  final scenarios = DemoScenarios(demoSeed, scenario);
  final client = DemoClient(world, media.origin, media.directory, scenarios);
  return [
    demoScenariosProvider.overrideWithValue(scenarios),
    twitterApiV1Provider.overrideWith((ref) {
      return TwitterApi(client: client);
    }),
    translateServiceProvider
        .overrideWithValue(_DemoTranslateService(scenarios)),
    changeRelationshipProvider.overrideWithValue((action, _, targetId) {
      switch (action) {
        case RelationshipAction.follow:
        case RelationshipAction.unfollow:
          return client.relationship(
            targetId,
            'following',
            action == RelationshipAction.follow,
          );
        case RelationshipAction.block:
        case RelationshipAction.unblock:
          return client.relationship(
            targetId,
            'blocking',
            action == RelationshipAction.block,
          );
        case RelationshipAction.mute:
        case RelationshipAction.unmute:
          return client.relationship(
            targetId,
            'muting',
            action == RelationshipAction.mute,
          );
      }
    }),
  ];
}

class _DemoTranslateService extends TranslateService {
  _DemoTranslateService(this.scenarios);

  final DemoScenarios scenarios;

  @override
  Future<Translation> translate({
    required String text,
    required String to,
    String from = 'auto',
  }) async {
    await scenarios.before('translate');
    const phrases = [
      {
        'en': 'A quiet morning. I’m taking the long way home again today.',
        'ja': '静かな朝。今日も少し遠回りして帰ります。',
        'zh': '宁静的早晨。今天也想绕远路回家。',
      },
      {
        'en':
            'Streets after the rain 🌧️ Which photo is your favorite? #fieldnotes',
        'ja': '雨上がりの街 🌧️ どの写真がお気に入り？ #fieldnotes',
        'zh': '下过雨的街道 🌧️ 你最喜欢哪一张？ #fieldnotes',
      },
      {
        'en': 'A quiet evening by the river',
        'zh': '河边的宁静傍晚',
        'ar': 'مساء هادئ على ضفاف النهر',
      },
    ];
    for (final phrase in phrases) {
      if (phrase.containsValue(text)) {
        final language =
            phrase.entries.firstWhere((entry) => entry.value == text).key;
        return Translation(
          original: text,
          text: phrase[to.split('-').first] ?? text,
          languageCode: language,
          language: const {
            'en': 'English',
            'ja': 'Japanese',
            'zh': 'Chinese',
            'ar': 'Arabic',
          }[language],
        );
      }
    }
    return Translation(
      original: text,
      text: text,
      languageCode: null,
      language: null,
    );
  }
}
