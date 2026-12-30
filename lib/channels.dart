import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:http/http.dart' as http;

import 'api.dart';
import 'config.dart';

/// One of the Kahol Yavan music channels (קלאסיקות, להיטים, מיקסים, שירי אהבה), as on the site's radio page.
class Channel {
  const Channel({
    required this.id,
    required this.name,
    required this.label,
    required this.stream,
    required this.mount,
    required this.ring,
    this.logo = '',
  });

  final String id;

  /// The Hebrew name ("כחול יוון להיטים"), for the lock screen and the mini player.
  final String name;

  /// The short English name under the logo (HITS), as on the site.
  final String label;
  final String stream;

  /// The mount whose song Icecast reports in status-json ("/hits").
  final String mount;

  /// The color of the ring around the logo.
  final Color ring;

  /// A logo from the site; without one the app's own picture of the channel is shown.
  final String logo;

  String get asset => 'assets/channels/$id.png';

  /// An entry of the site's /lym/v1/channels: {slug, names: {he, en, ar}, logo, stream, mount, limit}.
  factory Channel.fromJson(Map<String, dynamic> j) {
    String s(Object? v) => v == null ? '' : '$v';
    final names = j['names'] is Map ? (j['names'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
    final id = s(j['slug'] ?? j['id']);
    final known = kChannels.where((c) => c.id == id).firstOrNull;
    final stream = s(j['stream']);
    final ring = int.tryParse(s(j['color']).replaceFirst('#', ''), radix: 16);
    return Channel(
      id: id,
      name: s(names['he']).isNotEmpty ? s(names['he']) : known?.name ?? id,
      label: known?.label ?? (s(names['en']).isNotEmpty ? s(names['en']).toUpperCase() : id.toUpperCase()),
      stream: stream.isNotEmpty ? stream : known?.stream ?? '',
      mount: s(j['mount']).isNotEmpty ? s(j['mount']) : known?.mount ?? '/$id',
      ring: ring != null ? Color(0xFF000000 | ring) : known?.ring ?? const Color(0xFF36B6F0),
      logo: s(j['logo']),
    );
  }
}

const kChannelsStatus = 'https://stream.leylotyavan.co.il/status-json.xsl';

/// Used until the site lists the channels (and if it never does).
const kChannels = [
  Channel(
    id: 'classics',
    name: 'כחול יוון קלאסיקות',
    label: 'CLASSICS',
    stream: 'https://stream.leylotyavan.co.il/classics',
    mount: '/classics',
    ring: Color(0xFFF5B82E),
  ),
  Channel(
    id: 'hits',
    name: 'כחול יוון להיטים',
    label: 'HITS',
    stream: 'https://stream.leylotyavan.co.il/hits',
    mount: '/hits',
    ring: Color(0xFFF0453A),
  ),
  Channel(
    id: 'mixes',
    name: 'כחול יוון מיקסים',
    label: 'MIX',
    stream: 'https://stream.leylotyavan.co.il/mixes',
    mount: '/mixes',
    ring: Color(0xFF8B5CF6),
  ),
  Channel(
    id: 'love',
    name: 'כחול יוון שירי אהבה',
    label: 'LOVE',
    stream: 'https://stream.leylotyavan.co.il/love',
    mount: '/love',
    ring: Color(0xFFF0479A),
  ),
];

/// The song on each channel, from the stream server's status page, refreshed every 15 seconds while a screen with
/// the channels is open.
class ChannelsState extends ChangeNotifier {
  ChannelsState({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;
  List<Channel> channels = kChannels;
  String status = kChannelsStatus;
  final now = <String, Song>{};

  /// The channel plays the main broadcast now.
  final onMain = <String, bool>{};
  Timer? _timer;
  int _watchers = 0;

  /// The site's list of channels (read once at start); the built-in list stays when it doesn't answer.
  Future<void> load() async {
    try {
      final r = await _http.get(apiUri('/lym/v1/channels')).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return;
      final j = (jsonDecode(utf8.decode(r.bodyBytes)) as Map).cast<String, dynamic>();
      final list = (j['channels'] is List ? j['channels'] as List : const [])
          .whereType<Map>()
          .map((e) => Channel.fromJson(e.cast<String, dynamic>()))
          .where((c) => c.id.isNotEmpty && c.stream.isNotEmpty)
          .toList();
      if (list.isNotEmpty) channels = list;
      if ('${j['status'] ?? ''}'.isNotEmpty) status = '${j['status']}';
      notifyListeners();
    } catch (_) {}
  }

  /// A screen showing the channels opened ([on] true) or closed.
  void watch(bool on) {
    _watchers += on ? 1 : -1;
    if (_watchers > 0 && _timer == null) {
      unawaited(refresh());
      _timer = Timer.periodic(const Duration(seconds: 15), (_) => refresh());
    } else if (_watchers <= 0) {
      _watchers = 0;
      _timer?.cancel();
      _timer = null;
    }
  }

  Future<void> refresh() async {
    try {
      final r = await _http.get(Uri.parse(status)).timeout(const Duration(seconds: 10));
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      var sources = (j['icestats'] as Map?)?['source'];
      if (sources is Map) sources = [sources];
      if (sources is! List) return;
      for (final c in channels) {
        final src = sources.whereType<Map>().where((s) => '${s['listenurl'] ?? ''}'.endsWith(c.mount)).firstOrNull;
        // During the main broadcast (Friday and Saturday noon) every channel plays it, titled "LIVE …".
        var title = '${src?['title'] ?? ''}'.trim();
        final main = RegExp(r'^LIVE\b[\s:|\-–]*', caseSensitive: false).hasMatch(title);
        if (main) title = title.replaceFirst(RegExp(r'^LIVE\b[\s:|\-–]*', caseSensitive: false), '');
        onMain[c.id] = main;
        if (title.isEmpty) {
          now.remove(c.id);
          continue;
        }
        final parts = title.split(' - ');
        now[c.id] = parts.length >= 2
            ? Song(artist: parts.first.trim(), title: parts.sublist(1).join(' - ').trim())
            : Song(artist: '', title: title);
      }
      notifyListeners();
    } catch (_) {}
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
