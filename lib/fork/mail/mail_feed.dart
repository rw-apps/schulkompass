/// Eine Liste aus mehreren Quellen, die jede für sich seitenweise und
/// neueste zuerst liefern (Schulportal, Ordner der Elternadressen;
/// Abnahme 03.12.26 „alle Nachrichten in einer Liste“).
///
/// Ursache für das Verfahren: Jede Quelle lädt nur ihre neuesten 25 Mails.
/// Hätte Ordner A Mails bis März geladen und Ordner B nur bis November,
/// darf die Liste unter November noch nichts aus A zeigen – sonst fehlten
/// dort B-Mails, die erst beim Nachladen kämen, und die Liste spränge.
/// Deshalb zeigt [visible] nur Einträge bis zur [frontier] (der jüngste der
/// ältesten geladenen Zeitpunkte über alle Quellen mit weiteren Seiten),
/// und [loadMore] lädt genau die Quellen nach, die die Grenze halten.
///
/// Fehler einer Quelle: Sie zählt danach als erschöpft ([failed]), damit
/// sie die Liste nicht blockiert; die Oberfläche nennt sie.
///
/// Quellen ohne erste Seite ([waiting]) zählen für die Grenze nicht mit
/// (Reinhard 03.12.26): Ein langsames Postfach hielt sonst die ganze Liste
/// – auch das fertige Schulportal – bis zu 12 s leer. Grenze: Kommt die
/// erste Seite der langsamen Quelle, kann die Grenze nach vorn rücken;
/// schon gezeigte Einträge älter als ihre älteste Mail (Portal und andere
/// Ordner) fallen bis zum Nachladen heraus. Sichtbar ist das nur weit
/// unten in der Liste; die Scroll-Lage lädt dort sofort nach
/// (combined_messages.dart, _nearEnd). Belegt im Test „langsamer Ordner
/// schiebt die Grenze nach vorn“ (mail_data_test.dart).
///
/// Jede Quelle gehört genau einem Feed (eigener Seitenstand). Ursache
/// (Prüfbefund 03.12.26): Mit über Feeds geteilten Ladern lasen ein alter
/// und ein neuer Feed denselben Seitenzeiger – Mails erschienen doppelt,
/// eine Seite fehlte. Ändert sich nur eine Quelle ohne Seiten (Portal),
/// ersetzt [setItems] deren Einträge im bestehenden Feed.
class MergedFeed<T> {
  MergedFeed(List<FeedLoader<T>> loaders)
    : _slots = [for (final l in loaders) _Slot(l)];

  final List<_Slot<T>> _slots;
  bool _busy = false;

  /// Jüngster der ältesten geladenen Zeitpunkte aller Quellen, die noch
  /// Seiten haben; null = keine Grenze. Quellen ohne erste Seite zählen
  /// nicht (siehe oben).
  DateTime? get frontier {
    DateTime? f;
    for (final s in _slots) {
      if (s.done) continue;
      final t = s.oldest;
      if (t == null) continue;
      if (f == null || t.isAfter(f)) f = t;
    }
    return f;
  }

  bool get hasMore => _slots.any((s) => !s.done);

  bool get loading => _busy;

  /// Eine Quelle lädt gerade ihre erste Seite – die Liste ist noch nicht
  /// vollständig (Hinweis „wird noch geladen“).
  bool get waiting => _slots.any((s) => s.inFlight && s.items.isEmpty);

  /// Einträge bis zur [frontier], neueste zuerst; bei gleichem Zeitpunkt
  /// in der Reihenfolge der Quellen (stabil).
  List<FeedEntry<T>> get visible {
    final f = frontier;
    final out = <FeedEntry<T>>[
      for (final s in _slots)
        for (final e in s.items)
          if (f == null || !e.time.isBefore(f)) e,
    ];
    final order = {for (final (i, s) in _slots.indexed) s.loader: i};
    out.sort((a, b) {
      final c = b.time.compareTo(a.time);
      return c != 0 ? c : order[a.loader]!.compareTo(order[b.loader]!);
    });
    return out;
  }

  /// Quellen, deren letzte Seite fehlschlug, mit dem Fehler.
  List<(FeedLoader<T>, Object)> get failed => [
    for (final s in _slots)
      if (s.error case final e?) (s.loader, e),
  ];

  /// Nächste Seite der Quellen, die die Grenze halten (beim ersten Aufruf:
  /// alle). Läuft schon ein Laden oder ist alles geladen, kehrt der Aufruf
  /// sofort mit `false` zurück – der Aufrufer baut dann nicht neu auf
  /// (sonst Neuaufbau ohne neue Daten bei jedem Scroll-Ereignis).
  /// [onSlot] meldet jede fertige Quelle einzeln, damit die Oberfläche das
  /// Portal zeigt, während ein Postfach noch lädt.
  Future<bool> loadMore({void Function()? onSlot}) async {
    if (_busy || !hasMore) return false;
    _busy = true;
    try {
      final f = frontier;
      final due = [
        for (final s in _slots)
          if (!s.done && (s.oldest == null || s.oldest == f)) s,
      ];
      await Future.wait([
        for (final s in due) s.next().whenComplete(() => onSlot?.call()),
      ]);
      return true;
    } finally {
      _busy = false;
    }
  }

  /// Alle Einträge der Quelle [loader] ersetzen und sie als vollständig
  /// führen – für das Portal, das seine Liste immer ganz liefert. Die
  /// Mail-Seiten bleiben, die Liste springt nicht. Grenze: Liefe [next]
  /// dieser Quelle noch, hängte es danach die alten Zeilen an; beim Portal
  /// ausgeschlossen, weil _PortalLoader.next im selben Microtask-Durchlauf
  /// antwortet und setItems erst mit einem neuen Bild kommt.
  void setItems(FeedLoader<T> loader, List<(DateTime, T)> items) {
    for (final s in _slots) {
      if (!identical(s.loader, loader)) continue;
      s.items
        ..clear()
        ..addAll([for (final (t, d) in items) FeedEntry(loader, t, d)]);
      s._end = true;
      s.error = null;
      return;
    }
  }
}

/// Eine Quelle: [next] liefert die nächste Seite (neueste zuerst) und ob
/// weitere folgen.
abstract class FeedLoader<T> {
  Future<({List<(DateTime, T)> items, bool more})> next();
}

class FeedEntry<T> {
  FeedEntry(this.loader, this.time, this.data);
  final FeedLoader<T> loader;
  final DateTime time;
  final T data;
}

class _Slot<T> {
  _Slot(this.loader);
  final FeedLoader<T> loader;
  final items = <FeedEntry<T>>[];
  bool _end = false;
  bool inFlight = false;
  Object? error;

  bool get done => _end || error != null;

  DateTime? get oldest {
    if (items.isEmpty) return null;
    var o = items.first.time;
    for (final e in items) {
      if (e.time.isBefore(o)) o = e.time;
    }
    return o;
  }

  Future<void> next() async {
    inFlight = true;
    try {
      final p = await loader.next();
      for (final (t, d) in p.items) {
        items.add(FeedEntry(loader, t, d));
      }
      _end = !p.more;
      // Eine leere Seite mit „weitere folgen“ würde die Grenze nie
      // verschieben; als Ende werten.
      if (p.items.isEmpty) _end = true;
    } catch (e) {
      error = e;
    } finally {
      inFlight = false;
    }
  }
}
