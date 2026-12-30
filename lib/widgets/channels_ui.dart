import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';

import '../channels.dart';
import '../theme.dart';
import 'common.dart';

/// The channel's round logo with its colored ring. The app's own picture for the four known channels (it shows at
/// once, also offline), the site's logo for a channel added later.
class ChannelLogo extends StatelessWidget {
  const ChannelLogo({super.key, required this.channel, this.size = 96});
  final Channel channel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final known = kChannels.any((c) => c.id == channel.id);
    return SizedBox(
      width: size,
      height: size,
      child: known
          ? Image.asset(channel.asset, fit: BoxFit.contain)
          : Container(
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: channel.ring, width: size * 0.04)),
              child: ClipOval(child: Artwork(url: channel.logo, size: size, radius: size / 2, seed: channel.name)),
            ),
    );
  }
}

/// Keeps the channels' songs fresh while the widget is on screen.
mixin _WatchChannels<T extends StatefulWidget> on State<T> {
  ChannelsState? _ch;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ch == null) {
      _ch = Scope.of(context).state.channels;
      _ch!.watch(true);
    }
  }

  @override
  void dispose() {
    _ch?.watch(false);
    super.dispose();
  }
}

/// "ערוצי כחול יוון" under the player on the phone: two cards in a row.
class ChannelsPanel extends StatefulWidget {
  const ChannelsPanel({super.key});

  @override
  State<ChannelsPanel> createState() => _ChannelsPanelState();
}

class _ChannelsPanelState extends State<ChannelsPanel> with _WatchChannels {
  @override
  Widget build(BuildContext context) {
    final scope = Scope.of(context);
    final ch = scope.state.channels;
    final audio = scope.audio;
    return ListenableBuilder(
      listenable: ch,
      builder: (context, _) => StreamBuilder<PlaybackState>(
        stream: audio.playbackState,
        builder: (context, snap) {
          final playing = snap.data?.playing ?? false;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Row(children: [
                Container(width: 5, height: 22, decoration: BoxDecoration(color: Ly.sky, borderRadius: BorderRadius.circular(3))),
                const SizedBox(width: 8),
                const Expanded(child: Text('ערוצי כחול יוון', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
                Text('${ch.channels.length} ערוצים, 24/7', style: const TextStyle(color: Ly.muted, fontSize: 12)),
              ]),
            ),
            const _FullNotice(),
            LayoutBuilder(builder: (context, box) {
              final w = (box.maxWidth - 10) / 2;
              return Wrap(spacing: 10, runSpacing: 10, children: [
                for (final c in ch.channels)
                  SizedBox(
                    width: w,
                    child: _ChannelCard(
                      channel: c,
                      line: channelLine(ch, c),
                      onMain: ch.onMain[c.id] == true,
                      on: audio.channel?.id == c.id && playing,
                      onTap: () => audio.channel?.id == c.id && playing ? audio.pause() : audio.playChannel(c, now: ch.now[c.id]),
                    ),
                  ),
              ]);
            }),
            const SizedBox(height: 16),
          ]);
        },
      ),
    );
  }
}

class _ChannelCard extends StatelessWidget {
  const _ChannelCard({required this.channel, required this.line, required this.onMain, required this.on, required this.onTap});
  final Channel channel;
  final String line;
  final bool onMain;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Ly.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: on ? Ly.sky : Ly.line, width: on ? 2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
          child: Column(children: [
            ChannelLogo(channel: channel, size: 84),
            const SizedBox(height: 4),
            Text(channel.label, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: 0.5)),
            SizedBox(
              height: 18,
              child: Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, textDirection: onMain ? TextDirection.rtl : TextDirection.ltr,
                  style: const TextStyle(color: Ly.muted, fontSize: 12)),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(color: on ? Ly.sky : Ly.card, borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(on ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 18, color: on ? Ly.night : Colors.white),
                const SizedBox(width: 4),
                Text(on ? 'מתנגן עכשיו' : 'האזנה',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: on ? Ly.night : Colors.white)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The channel was full (10 listeners): the main broadcast plays instead.
class _FullNotice extends StatelessWidget {
  const _FullNotice();

  @override
  Widget build(BuildContext context) {
    final audio = Scope.of(context).audio;
    return ValueListenableBuilder<Channel?>(
      valueListenable: audio.fullChannel,
      builder: (context, c, _) => c == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Ly.cream, borderRadius: BorderRadius.circular(12)),
                child: Text('${c.name} מלא כרגע, אז עברנו לשידור הראשי.',
                    style: const TextStyle(color: Ly.night, fontWeight: FontWeight.w700)),
              ),
            ),
    );
  }
}

/// The text under a channel's name: the song on it, or that it plays the main broadcast.
String channelLine(ChannelsState ch, Channel c) {
  if (ch.onMain[c.id] == true) return 'עכשיו: השידור הראשי';
  final s = ch.now[c.id];
  if (s == null) return '';
  return [s.artist, s.title].where((x) => x.isNotEmpty).join(' · ');
}

/// For the TV row: keeps the songs fresh while it is on screen.
class ChannelsWatcher extends StatefulWidget {
  const ChannelsWatcher({super.key, required this.builder});
  final WidgetBuilder builder;

  @override
  State<ChannelsWatcher> createState() => _ChannelsWatcherState();
}

class _ChannelsWatcherState extends State<ChannelsWatcher> with _WatchChannels {
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Scope.of(context).state.channels, builder: (c, _) => widget.builder(c));
}
