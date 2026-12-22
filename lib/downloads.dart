// just_audio's StreamAudioSource is marked experimental; it is the way to feed the player from a scrambled file.
// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

enum DownloadState { waiting, downloading, done, failed }

/// The same kind of name the app's player (ExoPlayer) sends with the stream.
const kDownloadAgent = 'just_audio/1 (Linux;Android) ExoPlayerLib/2.19.1';

/// One episode or playlist kept on the phone.
class Download {
  Download({required this.key, required this.episode, required this.added, this.state = DownloadState.waiting, this.bytes = 0, this.total = 0});

  final String key;
  final Episode episode;
  final DateTime added;
  DownloadState state;

  /// Why it failed, shown under it: "403", "no connection"…
  String error = '';
  int bytes;
  int total;

  double get progress => total > 0 ? (bytes / total).clamp(0, 1) : 0;
  bool get done => state == DownloadState.done;
  bool get busy => state == DownloadState.waiting || state == DownloadState.downloading;

  Map<String, dynamic> toJson() => {
        'key': key,
        'episode': episode.toJson(),
        'added': added.toIso8601String(),
        'bytes': bytes,
        'total': total,
      };

  static Download? fromJson(Map<String, dynamic> j) {
    try {
      return Download(
        key: j['key'] as String,
        episode: Episode.fromJson((j['episode'] as Map).cast<String, dynamic>()),
        added: DateTime.tryParse('${j['added']}') ?? DateTime.now(),
        state: DownloadState.done,
        bytes: (j['bytes'] as num?)?.toInt() ?? 0,
        total: (j['total'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Episodes and playlists downloaded to listen to without a connection, in flight mode too.
///
/// Like Netflix: the audio is kept inside the app's own storage, which other apps, the gallery and the file
/// manager can't see, and it is scrambled with a key of this install, so the file is no mp3 even if copied off the
/// phone. It plays only in the app, and goes away with the app. The listener sees the list, the space it takes,
/// and deletes what they choose.
class Downloads extends ChangeNotifier {
  Downloads._();
  static final instance = Downloads._();

  final _items = <String, Download>{};
  final _cancel = <String, bool>{};
  final _clients = <String, http.Client>{};
  Directory? _dir;
  Uint8List? _key;
  bool _ready = false;
  String? _initError;
  int _running = 0;
  final _queue = <String>[];

  /// Newest first.
  List<Download> get items => _items.values.toList()..sort((a, b) => b.added.compareTo(a.added));
  List<Download> get done => items.where((d) => d.done).toList();
  int get usedBytes => done.fold(0, (n, d) => n + d.bytes);
  bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS || testing);

  @visibleForTesting
  static bool testing = false;

  static String keyOf(Episode e) => e.version.isEmpty ? e.audio : '${e.audio}#${e.version}';

  Download? of(Episode e) => _items[keyOf(e)];
  bool isDone(Episode e) => of(e)?.done ?? false;

  Future<void> init() async {
    if (_ready || !supported) return;
    _ready = true;
    try {
      final dir = Directory('${await _basePath()}/downloads');
      await dir.create(recursive: true);
      _key = await _loadKey(dir);
      _dir = dir;
      _initError = null;
      final index = File('${_dir!.path}/index.json');
      if (await index.exists()) {
        final list = jsonDecode(await index.readAsString()) as List;
        for (final j in list) {
          final d = Download.fromJson((j as Map).cast<String, dynamic>());
          if (d != null && await _file(d.key).exists()) _items[d.key] = d;
        }
      }
      // Leftovers of downloads cut off when the app was closed.
      await for (final f in _dir!.list()) {
        if (f.path.endsWith('.part')) await f.delete();
      }
      notifyListeners();
    } catch (e) {
      debugPrint('Downloads: no storage: $e');
      _initError = e.toString().split('\n').first;
      _ready = false; // Try again on the next download.
    }
  }

  static const _storage = MethodChannel('kahol/storage');

  /// The app's private folder. On Android it comes straight from the app itself, so it works in the release build too.
  static Future<String> _basePath() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final p = await _storage.invokeMethod<String>('filesDir');
        if (p != null && p.isNotEmpty) return p;
      } catch (e) {
        debugPrint('Downloads: native folder: $e');
      }
    }
    return (await getApplicationSupportDirectory()).path;
  }

  /// The scrambling key lives beside the files (the folder is left out of backups), with the old saved copy as a fallback.
  static Future<Uint8List> _loadKey(Directory dir) async {
    final f = File('${dir.path}/.key');
    if (await f.exists()) {
      final k = await f.readAsBytes();
      if (k.length == 4096) return k;
    }
    Uint8List? k;
    try {
      final saved = (await SharedPreferences.getInstance()).getString('downloads_key');
      if (saved != null) k = base64Decode(saved);
    } catch (_) {}
    if (k == null || k.length != 4096) {
      final r = Random.secure();
      k = Uint8List.fromList(List.generate(4096, (_) => r.nextInt(256)));
    }
    await f.writeAsBytes(k, flush: true);
    return k;
  }

  File _file(String key) => File('${_dir!.path}/${sha1.convert(utf8.encode(key))}.kya');

  Future<void> _save() async {
    if (_dir == null) return;
    final list = _items.values.where((d) => d.done).map((d) => d.toJson()).toList();
    await File('${_dir!.path}/index.json').writeAsString(jsonEncode(list));
  }

  /// Starts downloading [e]; two at a time, the rest wait their turn.
  Future<void> add(Episode e) async {
    await init();
    if (!e.playable) return;
    final key = keyOf(e);
    final had = _items[key];
    if (had != null && (had.done || had.busy)) return;
    if (_dir == null || _key == null) {
      _items[key] = Download(key: key, episode: e, added: DateTime.now(), state: DownloadState.failed)..error = 'אין גישה לאחסון בנייד${_initError == null ? '' : ': $_initError'}';
      notifyListeners();
      return;
    }
    _items[key] = Download(key: key, episode: e, added: DateTime.now());
    _queue.add(key);
    notifyListeners();
    _next();
  }

  void _next() {
    while (_running < 2 && _queue.isNotEmpty) {
      final key = _queue.removeAt(0);
      final d = _items[key];
      if (d == null) continue;
      _running++;
      unawaited(_fetch(d).whenComplete(() {
        _running--;
        _next();
      }));
    }
  }

  Future<void> _fetch(Download d) async {
    final client = _clients[d.key] = http.Client();
    final part = File('${_file(d.key).path}.part');
    IOSink? out;
    try {
      d.state = DownloadState.downloading;
      notifyListeners();
      // The site sits behind Cloudflare, which can turn away a client that names itself "Dart"; ask as the app's
      // own player does, which the site serves.
      final req = http.Request('GET', Uri.parse(d.episode.audio))
        ..headers.addAll({'User-Agent': kDownloadAgent, 'Accept': '*/*'});
      final res = await client.send(req);
      if (res.statusCode != 200) throw HttpException('קוד ${res.statusCode}');
      d.total = res.contentLength ?? 0;
      out = part.openWrite();
      var at = 0;
      var shown = DateTime.now();
      final key = _key!;
      await for (final chunk in res.stream) {
        if (_cancel.remove(d.key) == true) throw const _Cancelled();
        final b = Uint8List.fromList(chunk);
        for (var i = 0; i < b.length; i++) {
          b[i] ^= key[(at + i) % key.length];
        }
        out.add(b);
        at += b.length;
        d.bytes = at;
        if (DateTime.now().difference(shown).inMilliseconds > 400) {
          shown = DateTime.now();
          notifyListeners();
        }
      }
      await out.close();
      out = null;
      if (d.total > 0 && at < d.total) throw const HttpException('cut off');
      d.total = at;
      await part.rename(_file(d.key).path);
      d.state = DownloadState.done;
      await _save();
    } on _Cancelled {
      await out?.close();
      if (await part.exists()) await part.delete();
      _items.remove(d.key);
    } catch (e) {
      await out?.close();
      if (await part.exists()) await part.delete();
      if (_cancel.remove(d.key) == true) {
        _items.remove(d.key);
      } else {
        d.state = DownloadState.failed;
        d.error = switch (e) {
          HttpException(:final message) => message,
          SocketException() => 'אין חיבור',
          FileSystemException(:final message) => 'שמירה: $message',
          _ => '$e'.split('\n').first,
        };
        debugPrint('Download failed: ${d.episode.audio}: $e');
      }
    } finally {
      _clients.remove(d.key);
      client.close();
      notifyListeners();
    }
  }

  /// Stops a download on its way, or deletes one already made.
  Future<void> remove(Episode e) => removeKey(keyOf(e));

  Future<void> removeKey(String key) async {
    final d = _items[key];
    if (d == null) return;
    if (d.state == DownloadState.downloading) {
      _cancel[key] = true;
      _clients[key]?.close(); // Stops at once, also when the connection hangs.
      return;
    }
    _queue.remove(key);
    _items.remove(key);
    try {
      final f = _file(key);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    await _save();
    notifyListeners();
  }

  Future<void> removeAll() async {
    for (final k in _items.keys.toList()) {
      await removeKey(k);
    }
  }

  /// The downloaded audio, unscrambled while it plays.
  AudioSource? sourceFor(Episode e) {
    final d = of(e);
    if (d == null || !d.done || _dir == null) return null;
    return _LocalSource(_file(d.key), _key!);
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}

/// Plays a scrambled file from the app's storage, reading only the part the player asks for.
class _LocalSource extends StreamAudioSource {
  _LocalSource(this.file, this.key);
  final File file;
  final Uint8List key;

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final length = await file.length();
    final from = start ?? 0;
    final to = end ?? length;
    final key = this.key;
    var at = from;
    final stream = file.openRead(from, to).map((chunk) {
      final b = Uint8List.fromList(chunk);
      for (var i = 0; i < b.length; i++) {
        b[i] ^= key[(at + i) % key.length];
      }
      at += b.length;
      return b.toList();
    });
    return StreamAudioResponse(
      sourceLength: length,
      contentLength: to - from,
      offset: from,
      stream: stream,
      contentType: 'audio/mpeg',
    );
  }
}

/// "120 MB", "1.4 GB".
String fmtBytes(int b) {
  if (b >= 1024 * 1024 * 1024) return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  return '${(b / (1024 * 1024)).round()} MB';
}
