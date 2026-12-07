import 'dart:async';

import 'package:built_collection/built_collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harpy/components/components.dart';
import 'package:harpy/core/core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart'; // ignore: depend_on_referenced_packages

class _Decoders extends VideoPlayerPlatform {
  final sessions = <StreamController<VideoEvent>>[];
  final disposed = <int>[];

  @override
  Future<void> init() async {}

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Future<int?> create(DataSource dataSource) async {
    sessions.add(StreamController<VideoEvent>());
    return sessions.length - 1;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int textureId) =>
      sessions[textureId].stream;

  @override
  Future<void> dispose(int textureId) async {
    disposed.add(textureId);
    await sessions[textureId].close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('two taps allocate one decoder and a failed player can be retried',
      () async {
    final previous = VideoPlayerPlatform.instance;
    final platform = _Decoders();
    VideoPlayerPlatform.instance = platform;
    addTearDown(() => VideoPlayerPlatform.instance = previous);
    const channel = 'dev.flutter.pigeon.WakelockApi.toggle';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMessageHandler(
        channel, (_) async => const StandardMessageCodec().encodeMessage({}));
    addTearDown(() => messenger.setMockMessageHandler(channel, null));

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)]);
    addTearDown(container.dispose);
    final provider = videoPlayerProvider(VideoPlayerArguments(
      urls: BuiltMap({'best': 'http://example.test/clip.mp4'}),
      loop: false,
    ));
    container.listen(provider, (_, __) {});
    final player = container.read(provider.notifier);

    final first = player.initialize();
    final second = player.initialize();
    await Future<void>.delayed(Duration.zero);
    expect(platform.sessions, hasLength(1));
    final offline =
        PlatformException(code: 'decoder', message: 'Decoder unavailable');
    platform.sessions.first.addError(offline);
    await Future.wait([first, second]);
    expect(container.read(provider), isA<VideoPlayerStateError>());

    final retry = player.initialize();
    await Future<void>.delayed(Duration.zero);
    expect(platform.disposed, [0]);
    expect(platform.sessions, hasLength(2));
    platform.sessions.last.addError(offline);
    await retry;
  });
}
