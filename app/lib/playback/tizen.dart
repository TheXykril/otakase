/// What only Samsung TVs use. Behind [Host.tizen] everywhere; the web demo
/// has no native code and gets empty stand-ins.
library;

export 'tizen_native.dart' if (dart.library.js_interop) 'tizen_web.dart';
