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
  /// Seiten haben; null = alles geladen. Vor dem ersten Laden einer Quelle
  /// gilt „unendlich neu“ – dann zeigt [visible] noch nichts.
  DateTime? get frontier {
    DateTime? f;
    for (final s in _slots) {
      if (s.done) continue;
      final t = s.oldest;
      if (t == null) return _future;
      if (f == null || t.isAfter(f)) f = t;
    }
    return f;
  }

  static final _future = DateTime(9999);

  bool get hasMore => _slots.any((s) => !s.done);

  bool get loading => _busy;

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
  Future<bool> loadMore() async {
    if (_busy || !hasMore) return false;
    _busy = true;
    try {
      final f = frontier;
      final due = [
        for (final s in _slots)
          if (!s.done && (s.oldest == null || s.oldest == f)) s,
      ];
      await Future.wait([for (final s in due) s.next()]);
      return true;
    } finally {
      _busy = false;
    }
  }

  /// Alle Einträge der Quelle [loader] ersetzen und sie als vollständig
  /// führen – für das Portal, das seine Liste immer ganz liefert. Die
  /// Mail-Seiten bleiben, die Liste springt nicht.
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
    }
  }
}
