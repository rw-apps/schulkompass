import 'dart:convert';
import 'dart:io' show HandshakeException, HttpException;
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'mail_store.dart';
import 'ms_mail.dart';
import 'payment_request.dart';

/// Ob die Mail angekommen ist, ist unklar (MailGraph._sendMail).
class MailSendUnclear implements Exception {
  const MailSendUnclear(this.cause);
  final Object cause;
  @override
  String toString() => 'MailSendUnclear($cause)';
}

/// Zugriff auf die Postfächer der Elternadressen über Microsoft Graph
/// (Stufe 1, Abnahme 03.12.26: lesen, Ordner, ältere Mails, Anhänge, als
/// gelesen markieren).
///
/// Token: Je Adresse hält die App ein Zugriffstoken im Speicher
/// ([_cache], etwa eine Stunde gültig) und erneuert es mit dem
/// Erneuerungstoken aus [MailStore] (MsMail.refresh). Lehnt Microsoft das
/// Erneuern ab, markiert [_token] die Adresse ([MailStore.markNeedsLogin])
/// und wirft [MailNeedsLogin]; die Liste lässt die Adresse dann weg.
/// Grenze: Ein 401 trotz frischem Token (Freigabe gerade entzogen) wird
/// einmal mit neuem Token wiederholt ([_send]), danach als Fehler gemeldet.
class MailGraph {
  MailGraph(this.store, {Dio? dio, DateTime Function()? clock})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
            ),
          ),
      _now = clock ?? DateTime.now;

  final MailStore store;
  final Dio _dio;
  final DateTime Function() _now;

  final _cache = <String, ({String token, DateTime until})>{};

  /// Laufende Erneuerung je Adresse: mehrere Abfragen gleichzeitig (Liste
  /// aus mehreren Ordnern) sollen nur einmal erneuern, sonst verbraucht die
  /// erste das Erneuerungstoken, das die zweite noch hat.
  final _pending = <String, Future<String>>{};

  /// Zugriffstoken direkt nach der Anmeldung übernehmen (spart ein
  /// Erneuern).
  void prime(String address, String token, DateTime until) =>
      _cache[address] = (token: token, until: until);

  Future<String> _token(String address, {bool fresh = false}) {
    final c = _cache[address];
    if (!fresh && c != null && _now().isBefore(c.until)) {
      return Future.value(c.token);
    }
    // Block statt Pfeil: whenComplete wartet auf einen zurückgegebenen
    // Future – remove() gäbe diesen Future selbst zurück (Verklemmung).
    return _pending[address] ??= _refresh(address).whenComplete(() {
      _pending.remove(address);
    });
  }

  Future<String> _refresh(String address) async {
    final rt = await store.readToken(address);
    if (rt == null) {
      store.markNeedsLogin(address, true);
      throw MailNeedsLogin(address);
    }
    final MsTokens t;
    try {
      t = await MsMail.refresh(rt, dio: _dio);
    } on MsLoginRejected {
      store.markNeedsLogin(address, true);
      throw MailNeedsLogin(address);
    }
    // Nur zurückschreiben, wenn die Adresse noch verbunden ist und niemand
    // inzwischen ein anderes Token gespeichert hat. Ursache (Prüfbefund
    // 03.12.26): Lief ein Erneuern während „Trennen“ oder einer neuen
    // Anmeldung, blieb sonst ein verwaistes Token im geschützten Speicher
    // bzw. überschrieb das frische.
    final linked = store.accounts().any((a) => a.address == address);
    if (!linked) throw MailNeedsLogin(address);
    if (t.refreshToken case final n? when n != rt) {
      if (await store.readToken(address) == rt) {
        await store.writeToken(address, n);
      }
    }
    store.markNeedsLogin(address, false);
    // Eine Minute Puffer, damit ein Token nicht mitten in der Abfrage
    // abläuft.
    _cache[address] = (
      token: t.accessToken,
      until: _now().add(t.expiresIn - const Duration(minutes: 1)),
    );
    return t.accessToken;
  }

  Future<Response<T>> _send<T>(
    String address,
    String method,
    String url, {
    Map<String, dynamic>? query,
    Object? data,
    Map<String, String> headers = const {},
    ResponseType? responseType,
    Duration? timeout,
  }) async {
    // Das Token geht nur an Graph: Verweise (nextLink) kommen zwar von
    // Graph, eine fremde absolute Adresse bekäme sonst aber das Token mit.
    if (url.startsWith('http') && !url.startsWith('${MsMail.graph}/')) {
      throw ArgumentError.value(url, 'url', 'not a Graph address');
    }
    // Dauerhafte Mail-Kennungen (Graph „ImmutableId“): Ohne sie ändert
    // sich die Kennung, wenn die Mail in Outlook in einen anderen Ordner
    // wandert – „Als bezahlt markiert“ (PaymentMarks) und die Liste der
    // Zahlungen (PaymentRegister) hängen daran. Grenze: Ordner-Kennungen
    // betrifft das nicht (Graph kennt ImmutableId nur für Mails, Anhänge,
    // Termine), die gespeicherte Ordnerwahl bleibt gültig. Grenzen der
    // Umstellung (Nachprüfung 04.12.26), bewusst ohne Umschlüsseln: Marken
    // „Als bezahlt markiert“ aus 4.1.0+9525 passen nicht mehr, und die
    // Sammel-Benachrichtigung meldet ungelesene Mails der letzten 7 Tage
    // einmal neu. Beides traf nur die Entwickler-Freischaltung vor der
    // Zustimmung der Schule – es war noch kein Elternpostfach verbunden.
    final prefer = headers['Prefer'];
    final all = {
      ...headers,
      'Prefer': prefer == null
          ? 'IdType="ImmutableId"'
          : '$prefer, IdType="ImmutableId"',
    };
    for (var attempt = 0; ; attempt++) {
      final token = await _token(address, fresh: attempt > 0);
      try {
        return await _dio.request<T>(
          url.startsWith('http') ? url : '${MsMail.graph}$url',
          queryParameters: query,
          data: data,
          options: Options(
            method: method,
            responseType: responseType,
            headers: {'Authorization': 'Bearer $token', ...all},
            sendTimeout: timeout,
            receiveTimeout: timeout,
          ),
        );
      } on DioException catch (e) {
        if (e.response?.statusCode == 401 && attempt == 0) {
          _cache.remove(address);
          continue;
        }
        rethrow;
      }
    }
  }

  Future<Map<String, dynamic>> _json(
    String address,
    String url, {
    Map<String, dynamic>? query,
    Map<String, String> headers = const {},
  }) async {
    final r = await _send<Map<String, dynamic>>(
      address,
      'GET',
      url,
      query: query,
      headers: headers,
    );
    return r.data ?? const {};
  }

  final _folderCache = <String, ({List<MailFolder> tree, DateTime at})>{};

  /// [folders] mit Zwischenspeicher: Auswahlblatt und Liste brauchen die
  /// Namen beide; fünf Minuten alt ist für Namen und Ungelesen-Zahlen im
  /// Blatt genau genug. Ziehen zum Aktualisieren leert ihn
  /// ([forgetFolders]).
  void forgetFolders() => _folderCache.clear();

  /// Adresse getrennt (mail_access.dart forgetMailbox): Zugriffstoken und
  /// Zwischenspeicher sofort vergessen – sonst blieb das Token bis zu einer
  /// Stunde im Speicher nutzbar (Gesamtprüfung 04.12.26).
  void forgetAddress(String address) {
    _cache.remove(address);
    _folderCache.remove(address);
    _skipFolders.remove(address);
  }

  Future<List<MailFolder>> cachedFolders(String address) async {
    final c = _folderCache[address];
    if (c != null && _now().difference(c.at).inMinutes < 5) {
      return c.tree;
    }
    final tree = await folders(address);
    _folderCache[address] = (tree: tree, at: _now());
    return tree;
  }

  /// Ordnerbaum der Adresse: Posteingang mit Unterordnern zuerst, danach
  /// die übrigen nach Namen, Unterordner jeweils unter ihrem Ordner.
  /// Grenze: höchstens [maxFolders] Ordner und [maxDepth] Ebenen – mehr hat
  /// ein Elternpostfach nicht, und jede Ebene kostet eine Abfrage je Ordner.
  Future<List<MailFolder>> folders(String address) async {
    const select =
        'id,displayName,parentFolderId,unreadItemCount,totalItemCount,'
        'childFolderCount';
    final inbox = await _json(
      address,
      '/me/mailFolders/inbox',
      query: {r'$select': 'id'},
    );
    final raw = <Map<String, dynamic>>[];
    Future<void> page(String url, Map<String, dynamic>? q) async {
      String? next = url;
      var query = q;
      while (next != null && raw.length < maxFolders) {
        final j = await _json(address, next, query: query);
        raw.addAll(
          (j['value'] as List? ?? const []).whereType<Map<String, dynamic>>(),
        );
        next = j['@odata.nextLink'] as String?;
        query = null; // nextLink trägt die Abfrage schon
      }
    }

    await page('/me/mailFolders', {r'$top': '100', r'$select': select});
    var level = [...raw];
    for (var d = 1; d < maxDepth && raw.length < maxFolders; d++) {
      final next = <Map<String, dynamic>>[];
      for (final f in level) {
        if ((f['childFolderCount'] as int? ?? 0) == 0) continue;
        final before = raw.length;
        await page('/me/mailFolders/${f['id']}/childFolders', {
          r'$top': '100',
          r'$select': select,
        });
        next.addAll(raw.sublist(before));
      }
      level = next;
      if (level.isEmpty) break;
    }
    return buildFolderTree(raw, inboxId: inbox['id'] as String?);
  }

  static const maxFolders = 200;
  static const maxDepth = 5;

  /// Eine Seite Mails des Ordners, neueste zuerst; [next] ist der Verweis
  /// der vorigen Seite. Mit [search]: Graph-Suche ($search) im Ordner.
  /// Grenze: Graph erlaubt dazu kein $orderby und sortiert die Treffer nach
  /// Sendezeit (sentDateTime), nicht nach Eingang; die gemischte Liste
  /// sortiert nach Eingang neu (MergedFeed.visible), Abweichungen gibt es
  /// nur bei spät zugestellten Mails.
  Future<MailPage> messages(
    String address,
    String folderId, {
    String? next,
    int top = 25,
    String? search,
  }) async {
    // Anführungszeichen begrenzen den Suchausdruck bei Graph; im Text
    // entfernt, ein leerer Rest wäre eine ungültige Abfrage (400).
    final q = search?.replaceAll('"', '').trim();
    final term = (q == null || q.isEmpty) ? null : q;
    final j = next != null
        ? await _json(address, next)
        : await _json(
            address,
            '/me/mailFolders/$folderId/messages',
            query: {
              r'$top': '$top',
              // bodyPreview: Zahlungsaufforderungen zeigen Betrag und Frist
              // schon in der Liste (payment_request.dart PaymentPreview).
              r'$select':
                  'id,subject,from,receivedDateTime,isRead,hasAttachments,'
                  'bodyPreview,internetMessageId',
              if (term == null) r'$orderby': 'receivedDateTime desc',
              if (term != null) r'$search': '"$term"',
            },
          );
    return parseMailPage(j);
  }

  /// Ungelesene Mails des Posteingangs seit [since], neueste zuerst, höchstens
  /// [top] (Hintergrund, mail_notify.dart). Filter bei Microsoft statt der
  /// neuesten Seite: Sonst fehlte eine ältere ungelesene Mail, wenn darüber
  /// viele gelesene liegen (Prüfbefund 03.12.26). Graph-Regel: Felder in
  /// $orderby müssen zuerst und in derselben Reihenfolge im $filter stehen.
  Future<List<MailSummary>> unreadSince(
    String address,
    DateTime since, {
    int top = 25,
  }) async {
    final j = await _json(
      address,
      '/me/mailFolders/inbox/messages',
      query: {
        r'$top': '$top',
        // bodyPreview: Zahlungsaufforderungen nennen in der Benachrichtigung
        // Betrag und Frist (summary.dart messageSummaryItems).
        r'$select':
            'id,subject,from,receivedDateTime,isRead,hasAttachments,'
            'bodyPreview,internetMessageId',
        r'$filter':
            'receivedDateTime ge ${since.toUtc().toIso8601String()} '
            'and isRead eq false',
        r'$orderby': 'receivedDateTime desc',
      },
    );
    return parseMailPage(j).items;
  }

  /// Absender einer Zahlungsmail prüfen (paymentSenderAuthentic): nur
  /// Absender und Kopfzeilen, ohne Text. Wirft bei Fehlern (der Aufrufer
  /// lässt die Mail dann ungeprüft und versucht es später).
  Future<bool> paymentSenderVerified(String address, String id) async {
    final m = await _json(
      address,
      '/me/messages/$id',
      query: {r'$select': 'from,internetMessageHeaders'},
    );
    return paymentSenderAuthentic(
      MailRecipient.fromJson(m['from'])?.address,
      parseMessageHeaders(m['internetMessageHeaders']),
    );
  }

  /// Eine Mail mit Text (als reiner Text angefordert: kein HTML, keine
  /// nachgeladenen Bilder, also auch keine Zählpixel) und Anhangsliste.
  Future<MailDetail> message(String address, String id) async {
    final m = await _json(
      address,
      '/me/messages/$id',
      query: {
        r'$select':
            'id,subject,from,replyTo,toRecipients,ccRecipients,'
            'receivedDateTime,body,isRead,hasAttachments,webLink,'
            'parentFolderId,internetMessageId,internetMessageHeaders',
      },
      headers: const {'Prefer': 'outlook.body-content-type="text"'},
    );
    var atts = const <MailAttachment>[];
    var inline = const <MailAttachment>[];
    // hasAttachments zählt eingebettete Bilder nicht mit (Graph); der
    // GiroCode einer Zahlungsaufforderung ist eins (cid:qrCode). Deshalb
    // bei erkannter Zahlung die Anhänge auch ohne hasAttachments holen.
    final d0 = parseMailDetail(m, const []);
    // Auch bei der Rückfall-Karte (nur Betrag/Frist erkannt) – das Bild
    // der Schule ist dann der einzige sichere Weg (Gesamtprüfung 04.12.26).
    final payment = parsePaymentPreview(d0.subject, d0.body) != null;
    final files = m['hasAttachments'] == true;
    if (files || payment) {
      try {
        final a = await _json(
          address,
          '/me/messages/$id/attachments',
          // Ohne contentId: Das Feld hat nur der Untertyp fileAttachment;
          // $select darauf kann Graph mit 400 ablehnen (Nachprüfung
          // 04.12.26), dann öffnete keine Mail mit Anhang mehr. Der
          // GiroCode wird am Namen erkannt (mail_detail_page.dart).
          query: {r'$select': 'id,name,size,contentType,isInline'},
        );
        atts = parseAttachments(a);
        inline = parseInlineImages(a);
      } catch (_) {
        // Nur wegen der Zahlung abgefragt: Ohne Bild öffnet die Mail
        // trotzdem, nur der GiroCode-Knopf fehlt (Nachprüfung 04.12.26).
        // Mit echten Anhängen wie bisher ein Fehler.
        if (files) rethrow;
      }
    }
    return parseMailDetail(m, atts, inlineImages: inline);
  }

  Future<Uint8List> attachment(
    String address,
    String messageId,
    String id,
  ) async {
    final r = await _send<List<int>>(
      address,
      'GET',
      '/me/messages/$messageId/attachments/$id/\$value',
      responseType: ResponseType.bytes,
    );
    return Uint8List.fromList(r.data ?? const []);
  }

  /// Senden mit Anhängen bis 2,8 MB braucht im Mobilnetz länger als die
  /// 20 s fürs Lesen.
  static const sendTimeout = Duration(seconds: 90);

  /// Abbruch NACH dem Abschicken (Zeitlimit beim Warten auf die Antwort,
  /// Verbindung mittendrin weg, 502/504): Graph kann die Mail trotzdem
  /// angenommen haben. Als [MailSendUnclear] melden statt als Fehlschlag –
  /// sonst tippte man erneut und die Lehrkraft bekäme die Mail doppelt
  /// (Gesamtprüfung 04.12.26). Dio meldet „Verbindung vor den Kopfzeilen
  /// geschlossen“ als connectionError mit HttpException (dio io_adapter) –
  /// dann war die Anfrage schon unterwegs, also auch unklar. Grenze: Ein
  /// Abbruch beim Verbinden (connectionError mit SocketException,
  /// connectionTimeout, HandshakeException – TLS-Aufbau gescheitert, etwa
  /// WLAN mit Anmeldeseite) gilt als nicht gesendet. Eine andere
  /// TlsException kann auch nach dem Abschicken kommen (dart:io
  /// secure_socket: HandshakeException nur beim Aufbau) und gilt als
  /// unklar. Ein Abriss mitten im Hochladen
  /// ohne Zeitlimit (dio: unknown) gilt dagegen als unklar – die sichere
  /// Richtung, die Mail ist dann meist nicht angekommen.
  ///
  /// Das Token wird vorher geholt und nur Fehler der Graph-Anfrage selbst
  /// geprüft (Nachprüfung 04.12.26): Sonst meldete ein abgelaufenes Token
  /// mit wackeligem Netz (Zeitlimit bei login.microsoftonline.com) „unklar“,
  /// obwohl nie etwas abgeschickt wurde.
  Future<void> _sendMail(String address, String url, Object data) async {
    await _token(address);
    try {
      await _send<void>(address, 'POST', url, data: data, timeout: sendTimeout);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      final toGraph = e.requestOptions.uri.toString().startsWith(MsMail.graph);
      if (!toGraph || e.error is HandshakeException) rethrow;
      if (e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.unknown ||
          (e.type == DioExceptionType.connectionError &&
              e.error is HttpException) ||
          status == 502 ||
          status == 504) {
        throw MailSendUnclear(e);
      }
      rethrow;
    }
  }

  /// Antworten auf Mail [messageId] an genau [to]/[cc] (Antworten und
  /// Allen antworten gleich: die Auswahl der Antwortseite gilt, nicht die
  /// Voreinstellung von Microsoft). Graph hängt die ursprüngliche Nachricht
  /// an, setzt den Betreff („AW:“ bzw. „RE:“ je Sprache des Postfachs) und
  /// legt die Antwort unter „Gesendete Elemente“ ab.
  Future<void> reply(
    String address,
    String messageId, {
    required List<MailRecipient> to,
    List<MailRecipient> cc = const [],
    required String text,
    List<OutgoingAttachment> attachments = const [],
  }) => _sendMail(address, '/me/messages/$messageId/reply', {
    'message': {
      'toRecipients': [for (final r in to) r.toJson()],
      'ccRecipients': [for (final r in cc) r.toJson()],
      if (attachments.isNotEmpty)
        'attachments': [for (final a in attachments) a.toJson()],
    },
    'comment': replyCommentHtml(text),
  });

  /// Neue Mail als reiner Text; landet unter „Gesendete Elemente“.
  Future<void> sendNew(
    String address, {
    required List<MailRecipient> to,
    List<MailRecipient> cc = const [],
    required String subject,
    required String text,
    List<OutgoingAttachment> attachments = const [],
  }) => _sendMail(address, '/me/sendMail', {
    'message': {
      'subject': subject,
      'body': {'contentType': 'Text', 'content': text},
      'toRecipients': [for (final r in to) r.toJson()],
      'ccRecipients': [for (final r in cc) r.toJson()],
      if (attachments.isNotEmpty)
        'attachments': [for (final a in attachments) a.toJson()],
    },
    'saveToSentItems': true,
  });

  /// Kennungen der Ordner Gelöscht, Gesendet, Entwürfe einer Adresse,
  /// gleichzeitig geholt; wirft nie (fehlende Ordner fehlen in der Menge).
  /// Gemerkt nur, wenn alle drei kamen – nach einem Fehler fragt der
  /// nächste Aufruf neu. Im Vordergrund (mail_access.dart, eine MailGraph
  /// für die Laufzeit der App) gilt der Speicher bis zum Beenden oder
  /// Trennen (forgetAddress), im Hintergrund je Lauf.
  final _skipFolders = <String, Set<String>>{};

  Future<Set<String>> skipFolderIds(String address) async {
    if (_skipFolders[address] case final known?) return known;
    final found = await Future.wait([
      for (final name in ['deleteditems', 'sentitems', 'drafts'])
        _json(
          address,
          '/me/mailFolders/$name',
          query: {r'$select': 'id'},
        ).then((j) => j['id'] as String?, onError: (Object _) => null),
    ]);
    // Ohne einen Ordner zählen seine Mails mit (Doppel fasst
    // payments_route.dart distinctPayments ohnehin zusammen).
    final ids = {...found.nonNulls};
    if (ids.length == 3) _skipFolders[address] = ids;
    return ids;
  }

  /// Zahlungsaufforderungen im ganzen Postfach (Graph-Suche, alle Ordner,
  /// höchstens [top]) mit Vorschau – für die Übersicht „Zahlungen“ auch
  /// ohne geöffnete „Nachrichten“ (mail_notify.dart syncPayments).
  ///
  /// [gone]: Treffer im Papierkorb, in „Gesendet“ (weitergeleitete Kopie)
  /// oder in „Entwürfe“ – die Liste nimmt sie heraus statt sie als weitere
  /// Zahlung zu zählen (Nachprüfung 04.12.26: Doppel verleiteten zum
  /// Doppelzahlen; wer die Mail nach dem Überweisen löscht, hat sie erledigt).
  /// Grenze: $search findet nur, was Graph schon indiziert hat; ganz frische
  /// Mails kommen beim nächsten Lauf (die ungelesenen trägt der Hintergrund
  /// direkt ein, mail_notify.dart).
  ///
  /// [term]: „Überweisung eingegangen“ für die Eingangsbestätigungen
  /// (payment_request.dart parsePaymentReceipt) – eine eigene Abfrage statt
  /// OR in $search, dessen Verknüpfung Graph je Postfach verschieden
  /// auslegt (unbelegt; so bleibt die bewährte Zahlungs-Suche unverändert).
  ///
  /// [complete]: alle drei Ordner bekannt. Ohne „Gesendet“ zählte eine
  /// weitergeleitete Bestätigung doppelt (Nachprüfung 05.12.26).
  Future<({List<MailSummary> found, Set<String> gone, bool complete})>
  paymentCandidates(
    String address, {
    int top = 25,
    String term = 'Zahlungsaufforderung',
  }) async {
    final skip = await skipFolderIds(address);
    final j = await _json(
      address,
      '/me/messages',
      query: {
        r'$search': '"$term"',
        r'$top': '$top',
        r'$select':
            'id,subject,from,receivedDateTime,isRead,bodyPreview,'
            'parentFolderId,internetMessageId',
      },
    );
    final gone = <String>{
      for (final m in (j['value'] as List? ?? const []).whereType<Map>())
        if (m['id'] is String && skip.contains(m['parentFolderId']))
          m['id'] as String,
    };
    return (
      found: [
        for (final m in parseMailPage(j).items)
          if (!gone.contains(m.id)) m,
      ],
      gone: gone,
      complete: skip.length == 3,
    );
  }

  /// Adressvorschläge beim Eintippen: Absender und Empfänger früherer Mails,
  /// die zu [query] passen (Graph-Suche über das ganze Postfach). Ursache:
  /// Die App fragt nur Mail-Rechte an, kein Adressbuch (People.Read) – jede
  /// weitere Berechtigung bräuchte eine neue Freigabe der Schule.
  Future<List<MailRecipient>> suggest(String address, String query) async {
    final q = query.replaceAll('"', '').trim();
    if (q.length < 2) return const [];
    final j = await _json(
      address,
      '/me/messages',
      query: {
        r'$search': '"$q"',
        r'$top': '25',
        r'$select': 'from,toRecipients,ccRecipients',
      },
    );
    final lower = q.toLowerCase();
    final seen = <String>{address.toLowerCase()};
    final out = <MailRecipient>[];
    for (final m in (j['value'] as List? ?? const []).whereType<Map>()) {
      for (final r in [
        ?MailRecipient.fromJson(m['from']),
        ...MailRecipient.listFromJson(m['toRecipients']),
        ...MailRecipient.listFromJson(m['ccRecipients']),
      ]) {
        if (!seen.add(r.key)) continue;
        if (r.key.contains(lower) || r.name.toLowerCase().contains(lower)) {
          out.add(r);
        }
      }
    }
    return out;
  }

  /// Als gelesen markieren – wirkt im Postfach, also auch in Outlook.
  Future<void> markRead(String address, String id) =>
      _send<void>(address, 'PATCH', '/me/messages/$id', data: {'isRead': true});
}

class MailNeedsLogin implements Exception {
  const MailNeedsLogin(this.address);
  final String address;
  @override
  String toString() => 'MailNeedsLogin($address)';
}

class MailFolder {
  const MailFolder({
    required this.id,
    required this.name,
    required this.depth,
    this.parentId,
    this.unread = 0,
    this.total = 0,
  });

  /// Graph-ID; der Posteingang heißt [inboxAlias].
  final String id;
  final String name;
  final String? parentId;
  final int depth;
  final int unread;
  final int total;

  bool get isInbox => id == inboxAlias;
}

/// Ordnet die flache Graph-Liste zum Baum (siehe [MailGraph.folders]).
/// Ordner, deren Elternordner fehlt (Wurzel des Postfachs oder über
/// [MailGraph.maxFolders] abgeschnitten), stehen auf oberster Ebene.
List<MailFolder> buildFolderTree(
  List<Map<String, dynamic>> raw, {
  String? inboxId,
}) {
  String idOf(Map<String, dynamic> f) {
    final id = f['id'] as String? ?? '';
    return id == inboxId ? inboxAlias : id;
  }

  final byId = {for (final f in raw) idOf(f): f};
  final children = <String?, List<Map<String, dynamic>>>{};
  for (final f in raw) {
    var p = f['parentFolderId'] as String?;
    if (p == inboxId) p = inboxAlias;
    children.putIfAbsent(byId.containsKey(p) ? p : null, () => []).add(f);
  }
  int byName(Map<String, dynamic> a, Map<String, dynamic> b) =>
      '${a['displayName']}'.toLowerCase().compareTo(
        '${b['displayName']}'.toLowerCase(),
      );
  final out = <MailFolder>[];
  final seen = <String>{};
  void walk(Map<String, dynamic> f, int depth, String? parent) {
    final id = idOf(f);
    if (id.isEmpty || !seen.add(id)) return;
    out.add(
      MailFolder(
        id: id,
        name: f['displayName'] as String? ?? '',
        parentId: parent,
        depth: depth,
        unread: f['unreadItemCount'] as int? ?? 0,
        total: f['totalItemCount'] as int? ?? 0,
      ),
    );
    for (final c in [...?children[id]]..sort(byName)) {
      walk(c, depth + 1, id);
    }
  }

  final roots = [...(children[null] ?? const <Map<String, dynamic>>[])]
    ..sort((a, b) {
      final ai = idOf(a) == inboxAlias, bi = idOf(b) == inboxAlias;
      if (ai != bi) return ai ? -1 : 1;
      return byName(a, b);
    });
  for (final r in roots) {
    walk(r, 0, null);
  }
  return out;
}

class MailSummary {
  const MailSummary({
    required this.id,
    required this.subject,
    required this.sender,
    required this.received,
    required this.read,
    required this.attachments,
    this.preview = '',
    this.messageId = '',
    this.fromAddress = '',
  });

  /// Adresse des Absenders (nicht der frei wählbare Name [sender]) – für
  /// die Absenderprüfung der Zahlungsmails (paymentSenderAllowed).
  final String fromAddress;

  /// Kennung der Mail selbst (Graph internetMessageId, Kopfzeile
  /// Message-ID): bleibt bei einer Kopie in einen anderen Ordner gleich,
  /// während [id] neu vergeben wird – darüber zählt eine kopierte
  /// Eingangsbestätigung nur einmal (PaymentReceipts). Leer, wenn Graph sie
  /// nicht liefert.
  final String messageId;

  final String id;
  final String subject;
  final String sender;
  final DateTime? received;
  final bool read;
  final bool attachments;

  /// Textanfang (Graph bodyPreview, höchstens 255 Zeichen); nur in der
  /// Liste gefüllt.
  final String preview;

  MailSummary asRead() => MailSummary(
    id: id,
    subject: subject,
    sender: sender,
    received: received,
    read: true,
    attachments: attachments,
    preview: preview,
    messageId: messageId,
  );
}

class MailPage {
  const MailPage(this.items, this.next);
  final List<MailSummary> items;

  /// Verweis auf die nächste (ältere) Seite; null = Ende.
  final String? next;
}

String _sender(Object? from) {
  if (from is! Map) return '';
  final e = from['emailAddress'];
  if (e is! Map) return '';
  final n = (e['name'] as String?)?.trim() ?? '';
  return n.isNotEmpty ? n : (e['address'] as String? ?? '');
}

MailPage parseMailPage(Map<String, dynamic> j) => MailPage([
  for (final m
      in (j['value'] as List? ?? const []).whereType<Map<String, dynamic>>())
    if (m['id'] is String)
      MailSummary(
        id: m['id'] as String,
        subject: (m['subject'] as String?) ?? '',
        sender: _sender(m['from']),
        received: DateTime.tryParse(
          (m['receivedDateTime'] as String?) ?? '',
        )?.toLocal(),
        read: m['isRead'] == true,
        attachments: m['hasAttachments'] == true,
        preview: (m['bodyPreview'] as String?) ?? '',
        messageId: (m['internetMessageId'] as String?) ?? '',
        fromAddress: MailRecipient.fromJson(m['from'])?.address ?? '',
      ),
], j['@odata.nextLink'] as String?);

/// Kopfzeilen aus Graph internetMessageHeaders, in der Reihenfolge der Mail.
List<({String name, String value})> parseMessageHeaders(Object? l) => [
  if (l is List)
    for (final h in l.whereType<Map>())
      if (h['name'] is String)
        (name: h['name'] as String, value: (h['value'] as String?) ?? ''),
];

class MailAttachment {
  const MailAttachment({
    required this.id,
    required this.name,
    required this.size,
    required this.contentType,
    this.contentId = '',
  });
  final String id;
  final String name;
  final int size;
  final String contentType;

  /// Kennung eines eingebetteten Bilds im HTML (cid:…), sonst leer.
  final String contentId;
}

/// Anhänge ohne eingebettete Bilder (isInline, z. B. Logo in der
/// Signatur) – die zeigt der reine Text ohnehin nicht, und als Anhang
/// verwirren sie. Nur Dateien (fileAttachment): Eine angehängte Mail
/// (itemAttachment) liefert über $value MIME-Text ohne Dateityp, ein
/// Verweis (referenceAttachment) gar keinen Inhalt – beide ließen sich
/// nicht öffnen (Prüfbefund 03.12.26); sie bleiben über „In Outlook
/// öffnen“ erreichbar.
List<MailAttachment> parseAttachments(Map<String, dynamic> j) => [
  for (final a
      in (j['value'] as List? ?? const []).whereType<Map<String, dynamic>>())
    if (a['id'] is String &&
        a['isInline'] != true &&
        (a['@odata.type'] == null ||
            a['@odata.type'] == '#microsoft.graph.fileAttachment'))
      MailAttachment(
        id: a['id'] as String,
        name: (a['name'] as String?) ?? '',
        size: (a['size'] as int?) ?? 0,
        contentType: (a['contentType'] as String?) ?? '',
      ),
];

/// Eingebettete Bilder (isInline) – nur für den GiroCode einer
/// Zahlungsaufforderung (mail_detail_page.dart), nicht als Anhang gezeigt.
List<MailAttachment> parseInlineImages(Map<String, dynamic> j) => [
  for (final a
      in (j['value'] as List? ?? const []).whereType<Map<String, dynamic>>())
    if (a['id'] is String &&
        a['isInline'] == true &&
        ((a['contentType'] as String?) ?? '').startsWith('image/') &&
        (a['@odata.type'] == null ||
            a['@odata.type'] == '#microsoft.graph.fileAttachment'))
      MailAttachment(
        id: a['id'] as String,
        name: (a['name'] as String?) ?? '',
        size: (a['size'] as int?) ?? 0,
        contentType: a['contentType'] as String,
        contentId: (a['contentId'] as String?) ?? '',
      ),
];

class MailDetail {
  const MailDetail({
    required this.id,
    required this.subject,
    required this.from,
    required this.to,
    required this.cc,
    required this.received,
    required this.body,
    required this.read,
    required this.attachments,
    this.webLink,
    this.fromRecipient,
    this.toRecipients = const [],
    this.ccRecipients = const [],
    this.replyTo = const [],
    this.inlineImages = const [],
    this.folderId,
    this.messageId = '',
    this.headers = const [],
  });

  /// Kopfzeilen der Mail (internetMessageHeaders) – für die Absenderprüfung
  /// (paymentSenderAuthentic).
  final List<({String name, String value})> headers;

  /// Wie [MailSummary.messageId].
  final String messageId;

  /// Ordner der Mail (Graph parentFolderId) – Papierkorb/Gesendet zählen
  /// nicht als Zahlung (mail_detail_page.dart, MailGraph.skipFolderIds).
  final String? folderId;

  /// Eingebettete Bilder (parseInlineImages).
  final List<MailAttachment> inlineImages;

  /// „Antwort an“ der Mail (z. B. Rundmail von einer noreply-Adresse mit
  /// Antwortadresse des Sekretariats); leer = an den Absender.
  final List<MailRecipient> replyTo;

  final String id;
  final String subject;
  final String from;
  final List<String> to;
  final List<String> cc;

  /// Dieselben Personen mit Adresse – für Antworten (reply_recipients.dart).
  final MailRecipient? fromRecipient;
  final List<MailRecipient> toRecipients;
  final List<MailRecipient> ccRecipients;
  final DateTime? received;
  final String body;
  final bool read;
  final List<MailAttachment> attachments;

  /// Die Mail in Outlook im Web (für Inhalte, die als Text fehlen).
  final String? webLink;
}

MailDetail parseMailDetail(
  Map<String, dynamic> m,
  List<MailAttachment> attachments, {
  List<MailAttachment> inlineImages = const [],
}) {
  List<String> people(Object? l) => [
    if (l is List)
      for (final r in l)
        if (_sender(r) case final s when s.isNotEmpty) s,
  ];
  final body = m['body'];
  return MailDetail(
    id: (m['id'] as String?) ?? '',
    subject: (m['subject'] as String?) ?? '',
    from: _sender(m['from']),
    to: people(m['toRecipients']),
    cc: people(m['ccRecipients']),
    received: DateTime.tryParse(
      (m['receivedDateTime'] as String?) ?? '',
    )?.toLocal(),
    body: body is Map ? ((body['content'] as String?) ?? '').trim() : '',
    read: m['isRead'] == true,
    attachments: attachments,
    inlineImages: inlineImages,
    webLink: m['webLink'] as String?,
    folderId: m['parentFolderId'] as String?,
    messageId: (m['internetMessageId'] as String?) ?? '',
    headers: parseMessageHeaders(m['internetMessageHeaders']),
    fromRecipient: MailRecipient.fromJson(m['from']),
    replyTo: MailRecipient.listFromJson(m['replyTo']),
    toRecipients: MailRecipient.listFromJson(m['toRecipients']),
    ccRecipients: MailRecipient.listFromJson(m['ccRecipients']),
  );
}

/// Eine Person in einer Mail: Anzeigename (wie vom Absender eingetragen)
/// und Adresse. Gleichheit nur über die Adresse, ohne Groß-/Kleinschreibung.
class MailRecipient {
  const MailRecipient(this.name, this.address);

  final String name;
  final String address;

  String get label => name.trim().isNotEmpty ? name.trim() : address;

  String get key => address.trim().toLowerCase();

  Map<String, dynamic> toJson() => {
    'emailAddress': {
      // Ohne Anzeigenamen (eingetippte Adresse) kein leeres Feld senden.
      if (name.trim().isNotEmpty) 'name': name,
      'address': address,
    },
  };

  static MailRecipient? fromJson(Object? j) {
    if (j is! Map) return null;
    final e = j['emailAddress'];
    if (e is! Map) return null;
    final a = (e['address'] as String?)?.trim() ?? '';
    if (a.isEmpty) return null;
    return MailRecipient((e['name'] as String?)?.trim() ?? '', a);
  }

  static List<MailRecipient> listFromJson(Object? l) => [
    if (l is List)
      for (final r in l) ?MailRecipient.fromJson(r),
  ];

  @override
  bool operator ==(Object other) => other is MailRecipient && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// Ein Anhang zum Senden.
class OutgoingAttachment {
  const OutgoingAttachment(this.name, this.contentType, this.bytes);
  final String name;
  final String contentType;
  final List<int> bytes;

  Map<String, dynamic> toJson() => {
    '@odata.type': '#microsoft.graph.fileAttachment',
    'name': name,
    'contentType': contentType,
    'contentBytes': base64Encode(bytes),
  };
}

/// Obergrenze aller Anhänge einer Mail. Ursache: Graph nimmt Anhänge im
/// Sendeaufruf nur bis zu einer Anfrage von etwa 4 MB an (größere nur über
/// eine Upload-Sitzung). Base64 macht aus n Byte 4·⌈n/3⌉ Zeichen, also aus
/// 2,8 MB rund 3,7 MB; der Rest bleibt für Text, Empfänger und JSON
/// (Prüfbefund 03.12.26: mit 3 MiB blieb kein Puffer). Grenze bewusst
/// klein: Elternpost hat selten größere Anhänge.
const maxOutgoingBytes = 2800 * 1024;

/// Antworttext für Graphs `comment`. Ursache: Graph fügt ihn bei
/// HTML-Mails als HTML ein – Zeilenumbrüche fielen zusammen, „<“ könnte
/// verschwinden (Prüfbefund 03.12.26). Deshalb maskiert und mit <br>.
/// Grenzen: am echten Konto noch zu bestätigen; bei reinen Text-Mails wären
/// die <br> sichtbar (Elternpost der Schulen ist HTML); mehrfache
/// Leerzeichen fallen im HTML zusammen.
String replyCommentHtml(String text) => const HtmlEscape(
  HtmlEscapeMode.element,
).convert(text).replaceAll('\r\n', '\n').replaceAll('\n', '<br>');
