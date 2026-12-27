import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Pictures from the web, kept on the device as they came. A Home with a few
/// lists shows more than the 200 that are kept unless told otherwise, and
/// each one missing is fetched again. The key is the one the app always had,
/// so what is there stays in use.
final pictures = CacheManager(
  Config('libCachedImageData', maxNrOfCacheObjects: 600),
);
