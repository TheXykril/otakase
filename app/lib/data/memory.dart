import 'package:flutter/painting.dart';

/// Decoded pictures kept for scrolling back, in bytes. Flutter keeps up to
/// 100 MB, much for a TV and for a phone that also decodes video.
const phoneImageBytes = 64 << 20, tvImageBytes = 40 << 20;

void limitImageMemory({required bool tv}) =>
    PaintingBinding.instance.imageCache.maximumSizeBytes = tv
    ? tvImageBytes
    : phoneImageBytes;

/// Adds to a cache that keeps only its newest [max] answers, so browsing
/// for a long time does not keep every page ever opened.
void remember<V>(Map<String, V> cache, String key, V value, {int max = 80}) {
  cache.remove(key);
  cache[key] = value;
  while (cache.length > max) {
    cache.remove(cache.keys.first);
  }
}
