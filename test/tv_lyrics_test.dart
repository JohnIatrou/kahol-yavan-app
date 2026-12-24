import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kahol_yavan_radio_app/lyrics.dart';
import 'package:kahol_yavan_radio_app/tv/tv_home.dart';
import 'package:kahol_yavan_radio_app/tv/tv_lyrics_screen.dart';

import 'tv_navigation_test.dart' show pumpApp;

void main() {
  test('the line follows the song', () {
    final s = kDemoSong;
    expect(s.lineAt(Duration.zero), -1);
    expect(s.lineAt(const Duration(seconds: 4)), 0);
    expect(s.lineAt(const Duration(milliseconds: 7999)), 0);
    expect(s.lineAt(s.duration), s.lines.length - 1);
    expect(s.progressIn(0, const Duration(seconds: 6)), 0.5);
    expect(s.progressIn(s.lines.length - 1, s.duration), 1);
  });

  testWidgets('TV: the remote switches between the translation and the summary, and Back closes', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final state = await pumpApp(tester, tv: true);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(builder: (_) => TvLyricsScreen(song: kDemoSong)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(kDemoSong.lines[0].hebrew), findsOneWidget);

    // Starts on pause; the next two buttons to the left (RTL) are the full translation and the summary.
    Future<void> press(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 500));
    }

    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.select);
    expect(find.text(kDemoSong.about), findsOneWidget);
    expect(find.text(kDemoSong.lines[0].hebrew), findsNothing);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.select);
    expect(find.text(kDemoSong.about), findsNothing);
    expect(find.text(kDemoSong.lines[0].hebrew), findsOneWidget);

    // Runs to the end, stops there, and starts over.
    await tester.pump(kDemoSong.duration);
    expect(find.text('הפעלה'), findsOneWidget);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.select);
    expect(find.text('עצירה'), findsOneWidget);

    await press(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TvLyricsScreen), findsNothing);
    expect(find.byType(TvHome), findsOneWidget);
    state.dispose();
  });
}
