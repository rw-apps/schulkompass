import 'mail_graph.dart';

/// Ein Empfänger auf der Antwortseite: gewählt oder nicht, und ob die App
/// ihn für einen Verteiler hält.
class RecipientChoice {
  const RecipientChoice(
    this.recipient, {
    this.selected = true,
    this.likelyList = false,
  });

  final MailRecipient recipient;
  final bool selected;
  final bool likelyList;

  RecipientChoice withSelected(bool v) =>
      RecipientChoice(recipient, selected: v, likelyList: likelyList);
}

/// Empfänger für „Antworten“ ([all] false: nur der Absender) bzw. „Allen
/// antworten“ (Absender, „An“ und „Kopie“ der Mail, ohne die eigene
/// Adresse [own], ohne Doppelte) – Abnahme 03.12.26.
///
/// Grenze: Ging die Mail an einen Alias statt an die gespeicherte Adresse,
/// gilt alles als vermuteter Verteiler – das scheitert in die sichere
/// Richtung (nichts gewählt).
///
/// Verteiler: Microsoft verrät nicht, ob eine Adresse eine Liste ist. Steht
/// die eigene Adresse weder bei „An“ noch bei „Kopie“, kam die Mail über
/// einen Verteiler oder als Blindkopie; dann gelten die übrigen Empfänger
/// als vermutlicher Verteiler und sind zunächst nicht gewählt. Ursache:
/// Eine Antwort an „Eltern der Klasse“ ginge an die ganze Klasse. Grenze:
/// Bei direkt adressierten Mails erkennt die App einen Verteiler nicht –
/// dafür fragt die Antwortseite ab 10 Empfängern nach (manyRecipients).
({List<RecipientChoice> to, List<RecipientChoice> cc}) replyRecipients(
  MailDetail d,
  String own, {
  required bool all,
}) {
  final me = own.trim().toLowerCase();
  final from = d.fromRecipient;
  // Eigene Mail (Ordner „Gesendet“): Antworten gehen wie in Outlook an die
  // ursprünglichen Empfänger, und alles gilt als direkt adressiert
  // (Prüfbefund 03.12.26: sonst leerer Knopf bzw. alles „Verteiler“).
  final mine = from != null && from.key == me;
  // „Antwort an“ vor dem Absender (noreply-Rundmails, Prüfbefund 03.12.26).
  final replyTo = [
    for (final r in d.replyTo)
      if (r.key != me) r,
  ];
  final primary = mine
      ? [
          for (final r in d.toRecipients)
            if (r.key != me) r,
        ]
      // Nur die eigene Adresse als „Antwort an“: dann der Absender
      // (Nachprüfung 03.12.26).
      : replyTo.isNotEmpty
      ? replyTo
      : [?from];
  final seen = <String>{me};
  final to = <RecipientChoice>[
    for (final r in primary)
      if (seen.add(r.key)) RecipientChoice(r),
  ];
  if (!all) return (to: to, cc: const []);
  final direct =
      mine || [...d.toRecipients, ...d.ccRecipients].any((r) => r.key == me);
  RecipientChoice choice(MailRecipient r) =>
      RecipientChoice(r, selected: direct, likelyList: !direct);
  if (!mine && from != null && seen.add(from.key)) {
    // Bei gesetztem „Antwort an“ der Absender zusätzlich, nicht gewählt
    // (meist noreply).
    to.add(RecipientChoice(from, selected: false));
  }
  for (final r in d.toRecipients) {
    if (seen.add(r.key)) to.add(choice(r));
  }
  final cc = <RecipientChoice>[
    for (final r in d.ccRecipients)
      if (seen.add(r.key)) choice(r),
  ];
  return (to: to, cc: cc);
}

/// Ab so vielen gewählten Empfängern fragt „Senden“ einmal nach.
const manyRecipients = 10;

/// „AW: …“ für die Anzeige, ohne doppeltes Präfix. Den echten Betreff setzt
/// Microsoft beim Antworten (MailGraph.reply).
String replySubject(String subject) {
  final s = subject.trim();
  return RegExp(r'^(aw|re)\s*:', caseSensitive: false).hasMatch(s)
      ? s
      : 'AW: $s';
}

/// Einfache Prüfung einer eingetippten Adresse (ein @, Punkt im Domainteil,
/// keine Leerzeichen); die genaue Prüfung macht Microsoft beim Senden.
bool plausibleAddress(String s) =>
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(s.trim());

/// Absender der Mail, wenn eine gewählte Antwortadresse aus „Antwort an“
/// zu einer ANDEREN Domain gehört als der Absender – sonst null.
/// Ursache (Sicherheitsprüfung 09.12.26, Entwurf haertung): Eine gefälschte
/// Mail mit Namen „Sekretariat“ und fremder Antwortadresse leitete die
/// Antwort mit Kinderdaten oder Krankmeldung an Fremde. Grenze: Antwortet
/// die Schule bewusst über eine zweite Domain (Schulträger), erscheint der
/// Hinweis ebenso – er sperrt nichts. Kein Hinweis, wenn die Antwort an
/// die Domain des eigenen Postfachs [own] geht oder an deren übergeordnete
/// (Elternadresse eltern.schule.example, Antwort an schule.example): So
/// antworten die Zahlungsmails des Schulmanagers ans Sekretariat
/// (Kopfzeilen einer echten Mail, 09.12.26) – sonst stünde der Hinweis an
/// jeder echten Zahlungsmail.
String? replyElsewhere(
  MailDetail d,
  Iterable<MailRecipient> chosen, {
  required String own,
}) {
  final from = d.fromRecipient;
  if (from == null) return null;
  String dom(String a) {
    final i = a.lastIndexOf('@');
    return i < 0 ? '' : a.substring(i + 1).trim().toLowerCase();
  }

  final replyKeys = {for (final r in d.replyTo) r.key};
  final home = dom(from.address);
  final mine = dom(own);
  // Eigene Domain, genau eine Ebene darüber (mindestens zwei Ebenen, sonst
  // gälte „co.uk“ oder „de“) oder darunter. Nicht beliebig weit hinauf
  // (Nachprüfung 9556). Grenze: Teilen sich viele Schulen eine Domain (Land,
  // Träger), fehlt der Hinweis für Antworten innerhalb dieser Domain; die
  // App meldet sich nur mit Schul- und Firmenkonten an (organizations),
  // Freemail-Domains kommen als eigenes Postfach nicht vor.
  final parent = mine.contains('.')
      ? mine.substring(mine.indexOf('.') + 1)
      : '';
  bool ownSchool(String x) =>
      x.isNotEmpty &&
      (x == mine ||
          (x == parent && parent.contains('.')) ||
          x.endsWith('.$mine'));
  for (final r in chosen) {
    final x = dom(r.address);
    if (replyKeys.contains(r.key) && x != home && !ownSchool(x)) {
      return from.address;
    }
  }
  return null;
}
