import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../lyrics.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'tv_widgets.dart';

/// The app's font has no Greek but a mathematical π, which stands out inside a word: Greek is set in the system's font.
const _greekFont = 'Roboto';

/// A song's words running line by line, the Greek above its Hebrew translation, or only a few words on what it is about.
/// The trial runs on its own clock; the radio keeps playing behind it.
class TvLyricsScreen extends StatefulWidget {
  const TvLyricsScreen({super.key, required this.song});
  final SongLyrics song;

  @override
  State<TvLyricsScreen> createState() => _TvLyricsScreenState();
}

class _TvLyricsScreenState extends State<TvLyricsScreen> {
  static const _tick = Duration(milliseconds: 100);
  late final Timer _timer;
  Duration _position = Duration.zero;
  bool _running = true;
  bool _full = true;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_tick, (_) {
      if (!_running) return;
      setState(() {
        _position += _tick;
        if (_position >= widget.song.duration) _running = false;
      });
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  void _playPause() => setState(() {
        if (_position >= widget.song.duration) _position = Duration.zero;
        _running = !_running;
      });

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [Ly.panel, Ly.deep], begin: Alignment.topRight, end: Alignment.bottomLeft),
        ),
        padding: const EdgeInsets.fromLTRB(48, 28, 48, 24),
        child: Column(children: [
          Expanded(
            child: Row(children: [
              SizedBox(width: 220, child: _SongPanel(song: song, position: _position)),
              const SizedBox(width: 36),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: _full ? _Lines(song: song, position: _position) : _About(song: song),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          Row(children: [
            _button(
              autofocus: true,
              icon: _running ? Icons.pause_rounded : Icons.play_arrow_rounded,
              label: _running ? 'עצירה' : 'הפעלה',
              onPressed: _playPause,
            ),
            _button(label: 'מילים ותרגום', selected: _full, onPressed: () => setState(() => _full = true)),
            _button(label: 'על מה השיר', selected: !_full, onPressed: () => setState(() => _full = false)),
            const SizedBox(width: 16),
            const Expanded(child: _OnAir()),
          ]),
        ]),
      ),
    );
  }

  Widget _button({IconData? icon, required String label, required VoidCallback onPressed, bool selected = false, bool autofocus = false}) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: TvFocusable(
          radius: 24,
          autofocus: autofocus,
          onPressed: onPressed,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            color: selected ? Ly.sky : Ly.card,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: 24), const SizedBox(width: 6)],
              Text(label, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: selected ? Ly.night : Colors.white)),
            ]),
          ),
        ),
      );
}

class _SongPanel extends StatelessWidget {
  const _SongPanel({required this.song, required this.position});
  final SongLyrics song;
  final Duration position;

  @override
  Widget build(BuildContext context) {
    final time = const TextStyle(color: Ly.muted, fontSize: 14, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]);
    return Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: const RepaintBoundary(child: CustomPaint(size: Size.square(220), painter: _HarbourPainter())),
      ),
      const SizedBox(height: 16),
      Text(song.hebrewTitle, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, height: 1.1)),
      Text(song.title, textDirection: TextDirection.ltr, style: const TextStyle(fontFamily: _greekFont, fontSize: 18, color: Color(0xFFC9D2E8))),
      const SizedBox(height: 6),
      Pill(song.artist, size: 13),
      const SizedBox(height: 12),
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(children: [
          Text(fmtDuration(position), style: time),
          const SizedBox(width: 10),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: position.inMilliseconds / math.max(1, song.duration.inMilliseconds),
                minHeight: 5,
                backgroundColor: Ly.line,
                color: Ly.sky,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(fmtDuration(song.duration), style: time),
        ]),
      ),
    ]);
  }
}

/// The lines roll up through the middle of the screen: the one being sung is large, its neighbours dimmed.
class _Lines extends StatelessWidget {
  const _Lines({required this.song, required this.position});
  final SongLyrics song;
  final Duration position;

  static const _height = 104.0;
  static const _move = Duration(milliseconds: 450);

  @override
  Widget build(BuildContext context) {
    final current = song.lineAt(position);
    return LayoutBuilder(
      builder: (context, box) => ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black, Colors.black, Colors.transparent],
          stops: [0, 0.22, 0.78, 1],
        ).createShader(r),
        child: ClipRect(
          child: Stack(children: [
            for (final (i, line) in song.lines.indexed)
              AnimatedPositioned(
                key: ValueKey(i),
                duration: _move,
                curve: Curves.easeOutCubic,
                top: (box.maxHeight - _height) / 2 + (i - current) * _height,
                left: 0,
                right: 0,
                height: _height,
                child: AnimatedOpacity(
                  duration: _move,
                  opacity: i == current ? 1 : (i < current ? 0.35 : 0.6),
                  child: AnimatedScale(
                    duration: _move,
                    curve: Curves.easeOutCubic,
                    alignment: AlignmentDirectional.centerStart.resolve(Directionality.of(context)),
                    scale: i == current ? 1 : 0.68,
                    child: _line(line, i == current ? song.progressIn(i, position) : 0),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _line(LyricLine line, double sung) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          // The Greek fills with colour from left to right as it is sung.
          ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (r) => LinearGradient(
              colors: const [Ly.fresh, Ly.fresh, Color(0xFFC9D2E8), Color(0xFFC9D2E8)],
              stops: [0, sung, sung, 1],
            ).createShader(r),
            child: Text(line.greek, textDirection: TextDirection.ltr, style: const TextStyle(fontFamily: _greekFont, fontSize: 24, fontWeight: FontWeight.w600, height: 1.25)),
          ),
          Text(line.hebrew, style: const TextStyle(fontSize: 42, fontWeight: FontWeight.w900, height: 1.2)),
        ]),
      );
}

class _About extends StatelessWidget {
  const _About({required this.song});
  final SongLyrics song;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('על מה השיר', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Ly.fresh)),
          const SizedBox(height: 12),
          Text(song.about, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w700, height: 1.4)),
        ],
      );
}

/// The song really on the radio now, with the meaning of its name when the site has it.
class _OnAir extends StatelessWidget {
  const _OnAir();

  @override
  Widget build(BuildContext context) {
    final st = Scope.of(context).state;
    return ListenableBuilder(
      listenable: st,
      builder: (context, _) {
        final now = st.studio.now;
        if (now == null) return const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
          Text('עכשיו ברדיו: ${now.title}${now.artist.isEmpty ? '' : ' · ${now.artist}'}',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, color: Ly.muted)),
          if (now.hebrew.isNotEmpty)
            Text('"${now.hebrew}"', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, color: Ly.sky, fontWeight: FontWeight.w700)),
        ]);
      },
    );
  }
}

/// The demo song's cover: the sun going down behind the sea, and a boat.
class _HarbourPainter extends CustomPainter {
  const _HarbourPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, sea = h * 0.62;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2B2F77), Color(0xFFB8527A), Color(0xFFFFB547)],
          stops: [0, 0.4, 0.64],
        ).createShader(Offset.zero & size),
    );
    canvas.drawCircle(Offset(w * 0.5, sea - h * 0.06), w * 0.17, Paint()..color = Ly.cream);
    canvas.drawRect(Rect.fromLTRB(0, sea, w, h), Paint()..color = const Color(0xFF123A7A));
    // The sun's path on the water.
    final glow = Paint()..color = Ly.fresh.withValues(alpha: 0.75);
    for (var i = 0; i < 6; i++) {
      final half = w * (0.15 - i * 0.018);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(w * 0.5 - half, sea + 7 + i * 12, w * 0.5 + half, sea + 11 + i * 12), const Radius.circular(2)),
        glow,
      );
    }
    final boat = Paint()..color = Ly.deep;
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.66, sea + 4)
        ..lineTo(w * 0.92, sea + 4)
        ..lineTo(w * 0.87, sea + 18)
        ..lineTo(w * 0.71, sea + 18)
        ..close(),
      boat,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.79, sea)
        ..lineTo(w * 0.79, sea - h * 0.24)
        ..lineTo(w * 0.9, sea)
        ..close(),
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_HarbourPainter old) => false;
}
