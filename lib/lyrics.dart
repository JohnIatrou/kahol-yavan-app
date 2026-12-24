/// The words of a song with their Hebrew translation, line by line with the second each line starts at.
/// JSON: {title, title_he, artist, about, duration, lines: [{t, gr, he}]}.
class SongLyrics {
  final String title;
  final String hebrewTitle;
  final String artist;

  /// A line or two in our own words on what the song is about: shown instead of the full translation.
  final String about;
  final Duration duration;
  final List<LyricLine> lines;

  const SongLyrics({
    required this.title,
    required this.hebrewTitle,
    required this.artist,
    required this.about,
    required this.duration,
    required this.lines,
  });

  factory SongLyrics.fromJson(Map<String, dynamic> j) => SongLyrics(
        title: '${j['title'] ?? ''}',
        hebrewTitle: '${j['title_he'] ?? ''}',
        artist: '${j['artist'] ?? ''}',
        about: '${j['about'] ?? ''}',
        duration: _seconds(j['duration']),
        lines: [
          for (final l in (j['lines'] as List? ?? const []).whereType<Map>())
            LyricLine(_seconds(l['t']), '${l['gr'] ?? ''}', '${l['he'] ?? ''}'),
        ]..sort((a, b) => a.at.compareTo(b.at)),
      );

  /// The line sung at [position], or -1 before the first one.
  int lineAt(Duration position) => lines.lastIndexWhere((l) => l.at <= position);

  /// How much of line [i] has passed at [position], 0 to 1.
  double progressIn(int i, Duration position) {
    final end = i + 1 < lines.length ? lines[i + 1].at : duration;
    final length = (end - lines[i].at).inMilliseconds;
    return length <= 0 ? 1 : ((position - lines[i].at).inMilliseconds / length).clamp(0.0, 1.0);
  }

  static Duration _seconds(dynamic v) => Duration(milliseconds: ((v is num ? v : num.tryParse('$v') ?? 0) * 1000).round());
}

class LyricLine {
  final Duration at;
  final String greek;
  final String hebrew;
  const LyricLine(this.at, this.greek, this.hebrew);
}

/// Written for the trial version, so it needs nobody's permission. Real songs need the rights holders' approval.
final kDemoSong = SongLyrics.fromJson({
  'title': 'Βραδιά στο λιμάνι',
  'title_he': 'ערב בנמל',
  'artist': 'שיר הדגמה',
  'about': 'ערב קיץ בנמל. הזמר יושב מול שתי כוסות ומחכה לאהובתו. האונייה כבר שורקת, והוא מחליט לוותר עליה ולהישאר באי.',
  'duration': 56,
  'lines': [
    {'t': 4, 'gr': 'Στο λιμάνι πέφτει ο ήλιος', 'he': 'בנמל שוקעת השמש'},
    {'t': 8, 'gr': 'κι ένα φως χρυσό με βρίσκει', 'he': 'ואור של זהב מוצא אותי'},
    {'t': 12, 'gr': 'Στο τραπέζι δυο ποτήρια', 'he': 'על השולחן שתי כוסות'},
    {'t': 16, 'gr': 'και το ένα σε προσμένει', 'he': 'ואחת מהן מחכה לך'},
    {'t': 21, 'gr': 'Έλα απόψε, μην αργήσεις', 'he': 'בואי הלילה, אל תאחרי'},
    {'t': 25, 'gr': 'η βραδιά μάς περιμένει', 'he': 'הערב מחכה לנו'},
    {'t': 29, 'gr': 'Μ\' ένα τραγούδι θα σου πω', 'he': 'בשיר אחד אומר לך'},
    {'t': 33, 'gr': 'ό,τι η καρδιά μου ξέρει', 'he': 'כל מה שהלב שלי יודע'},
    {'t': 38, 'gr': 'Το καράβι σφυρίζει πάλι', 'he': 'האונייה שורקת שוב'},
    {'t': 42, 'gr': 'μα εγώ δεν φεύγω τώρα', 'he': 'אבל אני לא עוזב עכשיו'},
    {'t': 46, 'gr': 'Στο νησί σου θα ξυπνήσω', 'he': 'באי שלך אתעורר'},
    {'t': 50, 'gr': 'με τη θάλασσα στην πόρτα', 'he': 'עם הים בפתח הדלת'},
  ],
});
