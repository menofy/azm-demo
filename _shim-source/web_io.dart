// ===== WEB-ONLY SHIM (demo build). Not part of the real app. =====
// Replaces dart:io with an in-memory virtual file system so the desktop
// code compiles and runs in a browser. Nothing persists across reloads.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:sqflite_common/sqflite.dart' show databaseFactory;
import 'package:flutter/widgets.dart' show Image, ImageProvider, MemoryImage, Widget, BoxFit, BuildContext, Key, Color;

class FileSystemException implements Exception {
  final String message;
  final String? path;
  const FileSystemException([this.message = '', this.path]);
  @override
  String toString() => 'FileSystemException: $message, path = $path';
}

class SocketException implements Exception {
  final String message;
  const SocketException(this.message);
  @override
  String toString() => 'SocketException: $message';
}

class FileMode {
  final int _m;
  const FileMode._(this._m);
  static const read = FileMode._(0);
  static const write = FileMode._(1);
  static const append = FileMode._(2);
  static const writeOnly = FileMode._(3);
}

class Platform {
  static bool get isWindows => false;
  static bool get isLinux => false;
  static bool get isMacOS => false;
  static bool get isAndroid => false;
  static bool get isIOS => false;
  static String get operatingSystem => 'web';
  static String get operatingSystemVersion => 'web-demo';
  static Map<String, String> get environment => const {};
}

class ProcessResult {
  final int exitCode;
  final dynamic stdout;
  final dynamic stderr;
  ProcessResult(this.exitCode, this.stdout, this.stderr);
}

class Process {
  static Future<ProcessResult> run(String exe, List<String> args,
          {bool runInShell = false}) async =>
      ProcessResult(1, '', 'unsupported on web');
}

final Map<String, Uint8List> _files = {};
final Set<String> _dirs = {'/'};

String _norm(String p) {
  final parts = <String>[];
  for (final s in p.replaceAll('\\', '/').split('/')) {
    if (s.isEmpty || s == '.') continue;
    if (s == '..') {
      if (parts.isNotEmpty) parts.removeLast();
      continue;
    }
    parts.add(s);
  }
  return '/${parts.join('/')}';
}

String _dirOf(String p) {
  final i = p.lastIndexOf('/');
  return i <= 0 ? '/' : p.substring(0, i);
}

abstract class FileSystemEntity {
  final String path;
  FileSystemEntity(String p) : path = _norm(p);
  Directory get parent => Directory(_dirOf(path));
  FileSystemEntity get absolute => this;
  Future<FileSystemEntity> delete({bool recursive = false}) async => this;
}

class Directory extends FileSystemEntity {
  Directory(super.p);
  static Directory get current => Directory('/');
  Future<bool> exists() async => existsSync();
  bool existsSync() => _dirs.contains(path);
  Future<Directory> create({bool recursive = false}) async {
    createSync(recursive: recursive);
    return this;
  }

  void createSync({bool recursive = false}) {
    var cur = '';
    for (final s in path.split('/').where((e) => e.isNotEmpty)) {
      cur = '$cur/$s';
      _dirs.add(cur);
    }
  }

  List<FileSystemEntity> listSync({bool recursive = false}) {
    final pre = path == '/' ? '/' : '$path/';
    final out = <FileSystemEntity>[];
    for (final f in _files.keys) {
      if (f.startsWith(pre) && (recursive || !f.substring(pre.length).contains('/'))) {
        out.add(File(f));
      }
    }
    for (final d in _dirs) {
      if (d != path && d.startsWith(pre) && (recursive || !d.substring(pre.length).contains('/'))) {
        out.add(Directory(d));
      }
    }
    return out;
  }

  Stream<FileSystemEntity> list({bool recursive = false}) =>
      Stream.fromIterable(listSync(recursive: recursive));

  Future<FileSystemEntity> delete({bool recursive = false}) async {
    final pre = '$path/';
    _files.removeWhere((k, _) => k.startsWith(pre));
    _dirs.removeWhere((k) => k == path || k.startsWith(pre));
    return this;
  }

  void deleteSync({bool recursive = false}) {
    final pre = '$path/';
    _files.removeWhere((k, _) => k.startsWith(pre));
    _dirs.removeWhere((k) => k == path || k.startsWith(pre));
  }

  Future<Directory> rename(String to) async => Directory(to);
}

class _Raf {
  final Uint8List _b;
  int _pos = 0;
  _Raf(this._b);
  Future<Uint8List> read(int n) async {
    final end = (_pos + n) > _b.length ? _b.length : _pos + n;
    final r = Uint8List.sublistView(_b, _pos, end);
    _pos = end;
    return r;
  }

  Future<int> length() async => _b.length;
  Future<void> setPosition(int p) async => _pos = p;
  Future<void> close() async {}
}

typedef RandomAccessFile = _Raf;

class File extends FileSystemEntity {
  File(super.p);
  Future<bool> exists() async => existsSync();
  bool existsSync() => _files.containsKey(path);
  Future<int> length() async => lengthSync();
  int lengthSync() {
    final b = _files[path];
    if (b == null) throw FileSystemException('Cannot retrieve length', path);
    return b.length;
  }

  Stream<List<int>> openRead([int? start, int? end]) async* {
    final b = await readAsBytes();
    yield b.sublist(start ?? 0, end ?? b.length);
  }

  List<String> readAsLinesSync() {
    final b = _files[path];
    if (b == null) throw FileSystemException('Cannot open file', path);
    return const LineSplitter().convert(utf8.decode(b));
  }

  Future<DateTime> lastModified() async => DateTime.now();
  Future<Uint8List> readAsBytes() async {
    final b = _files[path];
    if (b == null) throw FileSystemException('Cannot open file', path);
    return Uint8List.fromList(b);
  }

  Future<String> readAsString({Encoding encoding = utf8}) async =>
      encoding.decode(await readAsBytes());
  Future<File> writeAsBytes(List<int> bytes,
      {FileMode mode = FileMode.write, bool flush = false}) async {
    writeAsBytesSync(bytes, mode: mode);
    return this;
  }

  void writeAsBytesSync(List<int> bytes,
      {FileMode mode = FileMode.write, bool flush = false}) {
    _dirs.add(_dirOf(path));
    if (mode == FileMode.append && _files.containsKey(path)) {
      _files[path] = Uint8List.fromList([..._files[path]!, ...bytes]);
    } else {
      _files[path] = Uint8List.fromList(bytes);
    }
  }

  Future<File> writeAsString(String s,
      {FileMode mode = FileMode.write, Encoding encoding = utf8, bool flush = false}) async {
    writeAsBytesSync(encoding.encode(s), mode: mode);
    return this;
  }

  void writeAsStringSync(String s,
      {FileMode mode = FileMode.write, Encoding encoding = utf8, bool flush = false}) {
    writeAsBytesSync(encoding.encode(s), mode: mode);
  }

  Future<File> create({bool recursive = false}) async {
    createSync(recursive: recursive);
    return this;
  }

  void createSync({bool recursive = false}) {
    _dirs.add(_dirOf(path));
    _files.putIfAbsent(path, () => Uint8List(0));
  }

  Future<File> copy(String to) async {
    final b = _files[path];
    // Database files live in the browser sqlite store, not this virtual FS: no-op.
    if (b == null) return File(to);
    _files[_norm(to)] = Uint8List.fromList(b);
    return File(to);
  }

  Future<File> rename(String to) async {
    final b = _files.remove(path);
    // Database files live in the browser sqlite store, not this virtual FS: no-op.
    if (b == null) return File(to);
    _files[_norm(to)] = b;
    return File(to);
  }

  Future<FileSystemEntity> delete({bool recursive = false}) async {
    final virtual = _files.containsKey(path);
    deleteSync();
    if (!virtual) {
      // Might be a database file in the browser sqlite store.
      try {
        await databaseFactory.deleteDatabase(path);
      } catch (_) {}
    }
    return this;
  }

  void deleteSync({bool recursive = false}) => _files.remove(path);
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async {
    final b = _files[path];
    if (b == null) throw FileSystemException('Cannot open file', path);
    return _Raf(b);
  }
}

/// Stand-in for path_provider's getApplicationDocumentsDirectory.
Future<Directory> getApplicationDocumentsDirectory() async => Directory('/docs');

final Uint8List _png1 = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

/// Stand-in for Flutter's WebFileImage (reads from the virtual FS).
class WebFileImage extends MemoryImage {
  WebFileImage(File f) : super(_files[f.path] ?? _png1);
}

/// Stand-in for Image.file.
class WebImage {
  static Widget file(File f,
          {Key? key,
          double? width,
          double? height,
          BoxFit? fit,
          Color? color,
          Widget Function(BuildContext, Object, StackTrace?)? errorBuilder}) =>
      Image(
          key: key,
          image: WebFileImage(f),
          width: width,
          height: height,
          fit: fit,
          color: color,
          errorBuilder: errorBuilder);
}

/// WEB-SHIM: every page load starts from a clean browser sqlite store.
Future<void> webResetDbs(String path) async {
  for (final p in [path, '$path.recovery', '$path.recovery.tmp']) {
    try {
      await databaseFactory.deleteDatabase(p);
    } catch (_) {}
  }
}
