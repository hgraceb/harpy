// The bundled photograph and clip sources are listed in media/demo-credits.md.
const demoAvatar = 'aurora.jpg';
const demoBanner = 'earthrise.jpg';

const demoPhotoSizes = <String, List<int>>{
  'bahamas.jpg': [840, 560],
  'dunes.jpg': [538, 718],
  'aurora.jpg': [840, 840],
  'rhine.jpg': [840, 560],
  'himalayas.jpg': [840, 473],
  'tokyo.jpg': [672, 840],
  'islands.jpg': [840, 572],
  'patagonia.jpg': [630, 840],
  'silver-clouds.jpg': [840, 840],
  'lunar-module.jpg': [799, 840],
  'earthrise.jpg': [840, 473],
  'storm-eye.jpg': [574, 718],
  'dune-sea.jpg': [840, 572],
  'green-horizon.jpg': [630, 840],
  'mississippi.jpg': [840, 840],
  'pamir.jpg': [840, 560],
  'night-bay.jpg': [840, 473],
  'ischia.jpg': [672, 840],
  'glacier.jpg': [840, 558],
  'landing-pad.jpg': [630, 840],
  'snow-delta.jpg': [840, 840],
  'twin-lakes.jpg': [840, 560],
  'red-aurora.jpg': [840, 473],
  'kurils.jpg': [672, 840],
};

const demoClipSeconds = <String, int>{
  'solar-flare.mp4': 6,
  'lunar-transit.mp4': 5,
  'earth-orbit.mp4': 8,
  'hurricane-beryl.mp4': 8,
  'sun-in-motion.mp4': 6,
  'hurricane-dorian.mp4': 8,
};

String demoPoster(String clip) => clip.replaceFirst('.mp4', '.jpg');

// A zero denotes a video and a negative value denotes an animated loop.
const _albumSizes = [1, 0, 2, 3, -1, 4, 1, 0, 2, 3, -1, 4, 1, 0, 2, -1, 1];
final demoGalleryPostCount = 4 * _albumSizes.length + 2;

List<Map<String, dynamic>> demoGalleryPosts(
  int firstId,
  int seed,
  DateTime now,
) {
  final photos = demoPhotoSizes.keys.toList();
  final clips = demoClipSeconds.keys.toList();
  final posts = <Map<String, dynamic>>[];
  var photoIndex = 0;
  var clipIndex = 0;

  for (final size in _albumSizes) {
    for (var person = 0; person < 4; person++) {
      final offset = seed + person * 7;
      final album = [
        for (var i = 0; i < size; i++)
          photos[(photoIndex + offset + i) % photos.length],
      ];
      final clip = clips[(clipIndex + offset) % clips.length];
      final subject = (album.isEmpty ? clip : album.first)
          .split('.')
          .first
          .replaceAll('-', ' ');
      final id = firstId + posts.length;
      posts.add({
        'id': id,
        'author': '${person + 1}',
        'date': now
            .subtract(Duration(seconds: demoGalleryPostCount - posts.length))
            .toIso8601String(),
        'text': 'Orbit notebook · $subject #fieldnotes',
        if (album.isNotEmpty) 'photos': album else 'clip': clip,
        if (size < 0) 'loop': true,
        if (size == 2 && person == 0) 'sensitive': true,
        if (size == 2 && person == 1) 'quote': id - 1,
        if (size == 3 && person == 2) 'parent': id - 1,
      });
    }
    if (size > 0) {
      photoIndex += size;
    } else {
      clipIndex++;
    }
  }
  final lastAlbumId = firstId + posts.length - 4;
  posts.add({
    'id': firstId + posts.length,
    'author': '3',
    'date': now.subtract(const Duration(seconds: 1)).toIso8601String(),
    'text': 'The field journal behind this collection. #fieldnotes',
    'link': true,
  });
  posts.add({
    'id': firstId + posts.length,
    'author': '2',
    'date': now.toIso8601String(),
    'text': '',
    'repost': lastAlbumId,
  });
  return posts;
}
