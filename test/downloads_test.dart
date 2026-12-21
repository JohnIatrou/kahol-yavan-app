import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kahol_yavan_radio_app/api.dart';
import 'package:kahol_yavan_radio_app/downloads.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Paths extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  _Paths(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

void main() {
  test('an episode downloads, is kept scrambled, and reads back as the original audio', () async {
    final tmp = await Directory.systemTemp.createTemp('dl');
    PathProviderPlatform.instance = _Paths(tmp.path);
    SharedPreferences.setMockInitialValues({});
    Downloads.testing = true;

    final audio = Uint8List.fromList(List.generate(300000, (i) => (i * 7) % 256));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    String? agent;
    server.listen((r) {
      agent = r.headers.value('user-agent');
      r.response.headers.contentType = ContentType('audio', 'mpeg');
      r.response.contentLength = audio.length;
      r.response.add(audio);
      r.response.close();
    });
    final e = Episode(
      id: 1, title: 't', label: 'l', audio: 'http://127.0.0.1:${server.port}/e.mp3',
      duration: 0, mixcloud: const [], image: '', host: '', show: 0, link: '',
    );
    final dl = Downloads.instance;
    await dl.init();
    await dl.add(e);
    for (var i = 0; i < 100 && !(dl.of(e)?.done ?? false) && dl.of(e)?.state != DownloadState.failed; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(dl.of(e)?.state, DownloadState.done);
    expect(dl.of(e)?.bytes, audio.length);
    expect(agent, kDownloadAgent, reason: 'asks as the app\'s player does, not as "Dart"');

    final kept = tmp.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.kya')).single;
    expect(kept.readAsBytesSync(), isNot(audio), reason: 'not a plain mp3 on the phone');

    await dl.remove(e);
    expect(dl.of(e), isNull);
    expect(kept.existsSync(), isFalse);
    await server.close(force: true);
  });
}
