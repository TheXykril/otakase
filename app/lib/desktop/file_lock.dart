import 'dart:io';

import '../host.dart';

/// Opens and locks [file], or returns null while another process holds it.
/// Closing it, or the process ending, lets it go.
Future<RandomAccessFile?> lockFile(File file) async {
  final lock = await file.open(mode: FileMode.append);
  try {
    await lock.lock();
    return lock;
  } on FileSystemException catch (error) {
    await lock.close();
    final contention = Host.windows ? const {32, 33} : const {11, 13, 35};
    if (!contention.contains(error.osError?.errorCode)) rethrow;
    return null;
  }
}
