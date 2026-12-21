import 'package:flutter/material.dart';

import '../api.dart';
import '../downloads.dart';
import '../theme.dart';
import 'common.dart';

void openDownloads(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DownloadsScreen()));

/// The download button of an episode or a playlist: an arrow, the progress while it downloads (press to stop),
/// a tick once it is on the phone (press to play it or delete it).
class DownloadButton extends StatelessWidget {
  const DownloadButton({super.key, required this.episode, this.size = 36, this.onDark = false});
  final Episode episode;
  final double size;

  /// Over a picture: a dark round backing so the icon shows.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    if (!episode.playable) return const SizedBox.shrink();
    final dl = Downloads.instance;
    return ListenableBuilder(
      listenable: dl,
      builder: (context, _) {
        final d = dl.of(episode);
        final icon = switch (d?.state) {
          null => Icon(Icons.download_rounded, size: size * 0.6, color: Colors.white),
          DownloadState.done => Icon(Icons.download_done_rounded, size: size * 0.6, color: Ly.fresh),
          DownloadState.failed => Icon(Icons.refresh_rounded, size: size * 0.6, color: Ly.live),
          _ => Stack(alignment: Alignment.center, children: [
              SizedBox(
                width: size * 0.78,
                height: size * 0.78,
                child: CircularProgressIndicator(
                  value: d!.state == DownloadState.downloading && d.total > 0 ? d.progress : null,
                  strokeWidth: 2.5,
                  color: Ly.sky,
                  backgroundColor: Colors.white24,
                ),
              ),
              Icon(Icons.stop_rounded, size: size * 0.36, color: Colors.white),
            ]),
        };
        return Semantics(
          button: true,
          label: d?.done == true ? 'הורד לנייד' : 'הורדה להאזנה בלי אינטרנט',
          child: InkResponse(
            radius: size * 0.6,
            onTap: () => _tap(context, d),
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: onDark ? BoxDecoration(color: Colors.black.withValues(alpha: 0.55), shape: BoxShape.circle) : null,
              child: icon,
            ),
          ),
        );
      },
    );
  }

  Future<void> _tap(BuildContext context, Download? d) async {
    final dl = Downloads.instance;
    if (!dl.supported) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ההורדות עובדות באפליקציה בנייד.')));
      return;
    }
    if (d == null || d.state == DownloadState.failed) {
      if (d != null) await dl.remove(episode);
      await dl.add(episode);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: const Text('מוריד… אפשר להאזין גם בלי אינטרנט ובמצב טיסה.'),
          action: SnackBarAction(label: 'ההורדות שלי', onPressed: () => openDownloads(context)),
        ));
      }
      return;
    }
    if (d.busy) return dl.remove(episode);
    // On the phone: play it, or delete it.
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(episode.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('שמור בנייד · ${fmtBytes(d.bytes)}'),
          ),
          ListTile(
            leading: const Icon(Icons.play_arrow_rounded, color: Ly.sky),
            title: const Text('האזנה'),
            onTap: () {
              Navigator.pop(sheet);
              Scope.of(context).audio.playEpisode(episode);
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: Ly.live),
            title: const Text('מחיקה מהנייד'),
            onTap: () {
              Navigator.pop(sheet);
              dl.remove(episode);
            },
          ),
          ListTile(
            leading: const Icon(Icons.download_done_rounded),
            title: const Text('כל ההורדות שלי'),
            onTap: () {
              Navigator.pop(sheet);
              openDownloads(context);
            },
          ),
        ]),
      ),
    );
  }
}

/// On the archive: tells that episodes and playlists can be downloaded and heard with no internet.
class OfflineHint extends StatelessWidget {
  const OfflineHint({super.key});

  @override
  Widget build(BuildContext context) {
    final dl = Downloads.instance;
    return ListenableBuilder(
      listenable: dl,
      builder: (context, _) {
        final n = dl.done.length;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => openDownloads(context),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Ly.aegean, Ly.panel], begin: AlignmentDirectional.centerStart, end: AlignmentDirectional.centerEnd),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Ly.line),
              ),
              child: Row(children: [
                const Icon(Icons.airplanemode_active_rounded, color: Ly.fresh, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('האזנה גם בלי אינטרנט', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                    const SizedBox(height: 2),
                    Text(
                      n == 0
                          ? 'לחצו על ⬇ ליד פרק או פלייליסט, והוא יישמר באפליקציה להאזנה במצב טיסה.'
                          : '$n שמורים באפליקציה · ${fmtBytes(dl.usedBytes)}',
                      style: const TextStyle(fontSize: 13, color: Color(0xFFC9D2E8), height: 1.3),
                    ),
                  ]),
                ),
                const SizedBox(width: 8),
                const Text('ההורדות שלי', style: TextStyle(color: Ly.sky, fontWeight: FontWeight.w800)),
                const Icon(Icons.chevron_left_rounded, color: Ly.sky),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// "ההורדות שלי": what is on the phone, the space it takes, and deleting by choice.
class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final dl = Downloads.instance;
    return ListenableBuilder(
      listenable: dl,
      builder: (context, _) {
        final items = dl.items;
        return Scaffold(
          appBar: AppBar(
            title: const Text('ההורדות שלי'),
            actions: [
              if (dl.done.isNotEmpty)
                TextButton(onPressed: () => _deleteAll(context), child: const Text('מחיקת הכל', style: TextStyle(color: Ly.live))),
            ],
          ),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Ly.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: Ly.line)),
              child: Row(children: [
                const Icon(Icons.airplanemode_active_rounded, color: Ly.fresh, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    items.isEmpty
                        ? 'כאן יופיעו פרקים ופלייליסטים שהורדתם. הם נשמרים בתוך האפליקציה בלבד, ואפשר לשמוע אותם גם בלי אינטרנט ובמצב טיסה.'
                        : 'נשמרים בתוך האפליקציה ומתנגנים גם בלי אינטרנט ובמצב טיסה. תופסים ${fmtBytes(dl.usedBytes)} בנייד.',
                    style: const TextStyle(height: 1.35),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 16),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 24),
                child: Text('לחצו על ⬇ ליד פרק בארכיון או על פלייליסט כדי להוריד.', textAlign: TextAlign.center, style: TextStyle(color: Ly.muted)),
              ),
            for (final d in items) _DownloadTile(d: d),
          ]),
        );
      },
    );
  }

  Future<void> _deleteAll(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('למחוק את כל ההורדות?'),
        content: const Text('הפרקים והפלייליסטים יימחקו מהנייד. אפשר להוריד אותם שוב כשיש אינטרנט.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('ביטול')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('מחיקה', style: TextStyle(color: Ly.live))),
        ],
      ),
    );
    if (ok == true) await Downloads.instance.removeAll();
  }
}

class _DownloadTile extends StatelessWidget {
  const _DownloadTile({required this.d});
  final Download d;

  @override
  Widget build(BuildContext context) {
    final e = d.episode;
    final status = switch (d.state) {
      DownloadState.done => [fmtBytes(d.bytes), if (e.duration > 0) fmtDuration(Duration(seconds: e.duration.round()))].join(' · '),
      DownloadState.downloading => d.total > 0 ? 'מוריד… ${(d.progress * 100).round()}% מתוך ${fmtBytes(d.total)}' : 'מוריד…',
      DownloadState.waiting => 'ממתין להורדה',
      DownloadState.failed => 'ההורדה נכשלה${d.error.isNotEmpty ? ' (${d.error})' : ''}. לחצו לנסות שוב.',
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: d.done
            ? () => Scope.of(context).audio.playEpisode(e)
            : d.state == DownloadState.failed
                ? () async {
                    await Downloads.instance.remove(e);
                    await Downloads.instance.add(e);
                  }
                : null,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            Stack(alignment: Alignment.center, children: [
              Artwork(url: e.picture, size: 56, radius: 12, seed: e.title),
              if (d.done)
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), shape: BoxShape.circle),
                  child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 22),
                ),
            ]),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, height: 1.25)),
                const SizedBox(height: 3),
                Text(e.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Ly.muted, fontSize: 12)),
                const SizedBox(height: 3),
                Text(status, style: TextStyle(color: d.state == DownloadState.failed ? Ly.live : Ly.sky, fontSize: 12)),
                if (d.state == DownloadState.downloading && d.total > 0) ...[
                  const SizedBox(height: 6),
                  LinearProgressIndicator(value: d.progress, color: Ly.sky, backgroundColor: Colors.white12, minHeight: 3),
                ],
              ]),
            ),
            IconButton(
              tooltip: d.busy ? 'עצירת ההורדה' : 'מחיקה מהנייד',
              icon: Icon(d.busy ? Icons.close_rounded : Icons.delete_outline, color: Ly.muted),
              onPressed: () => Downloads.instance.removeKey(d.key),
            ),
          ]),
        ),
      ),
    );
  }
}
