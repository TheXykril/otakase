import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;

import 'steady_client.dart';

/// Pictures from the web, kept on the device as they came. A Home with a few
/// lists shows more than the 200 that are kept unless told otherwise, and
/// each one missing is fetched again. The key is the one the app always had,
/// so what is there stays in use.
final pictures = CacheManager(
  Config(
    'libCachedImageData',
    maxNrOfCacheObjects: 600,
    fileService: HttpFileService(
      httpClient: SteadyClient(http.Client(), retries: 1),
    ),
  ),
);

/// How many bytes of pictures the device keeps.
Future<int> picturesSize() => pictures.store.getCacheSize();

/// Deletes the kept pictures. What is on screen stays until it is drawn anew.
Future<void> clearPictures() => pictures.emptyCache();
