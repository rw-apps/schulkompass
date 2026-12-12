import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:html/parser.dart';

import '../../exceptions.dart';
import '../../globals.dart';
import '../../models/conversations.dart';
import '../applet_context.dart';
import '../applet_parser.dart';
import '../definition.dart';

class ConversationsParser extends AppletParser<List<OverviewEntry>> {
  late final OverviewFiltering filter;

  bool? cachedCanChooseType;

  ConversationsParser(AppletContext ctx, {Future<bool> Function()? isConnected})
    : super(
        ctx,
        Applets.conversations,
        isConnected:
            isConnected ?? () => ctx.session.connectionChecker.connected,
      ) {
    filter = OverviewFiltering(this);
  }

  bool _suspend = false;

  void toggleSuspend() {
    _suspend = !_suspend;
  }

  @override
  void timerCallback(Timer timer) {
    if (!_suspend) {
      super.timerCallback(timer);
    }
  }

  /// Gets the entries which you can see in the overview.
  @override
  Future<List<OverviewEntry>> getHome() async {
    final response = await ctx.session.dio.post(
      'https://start.schulportal.hessen.de/nachrichten.php',
      data: {
        'a': 'headers',
        'getType': 'All', // "unvisibleOnly", "visibleOnly" also possible
        'last': '0',
      },
      options: Options(
        headers: {
          'Accept': '*/*',
          'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
          'Sec-Fetch-Dest': 'empty',
          'Sec-Fetch-Mode': 'cors',
          'Sec-Fetch-Site': 'same-origin',
          'X-Requested-With': 'XMLHttpRequest',
        },
      ),
    );

    final Map<String, dynamic> encryptedJSON = jsonDecode(response.toString());
    final String? decryptedConversations = await ctx.session.cryptor
        .decryptStringInIsolate(encryptedJSON['rows']);

    if (decryptedConversations == null) {
      throw UnsaltedOrUnknownException();
    }

    final dynamic json = jsonDecode(decryptedConversations);

    // Fork (Prüfbefund 12.12.26): zeilenweise – eine unlesbare Zeile
    // fehlt, statt die ganze Übersicht scheitern zu lassen (wie der
    // Kalender, calendar/parser.dart). Kein Listen-JSON bleibt ein Fehler.
    if (json is! List) {
      throw const FormatException('nachrichten.php: keine Liste');
    }
    List<OverviewEntry> entries = [];
    for (final entry in json) {
      try {
        entries.add(OverviewEntry.fromJson(entry as Map<String, dynamic>));
      } catch (_) {
        continue;
      }
    }

    filter.entries = entries;

    return filter.filteredAndSearched(entries);
  }

  /// Hides the conversation
  /// [id] is the **"Uniquid"** of the conversation.
  Future<bool> hideConversation(String id) async {
    if (!(await isConnected())) {
      throw NoConnectionException();
    }

    try {
      final response = await ctx.session.dio.post(
        'https://start.schulportal.hessen.de/nachrichten.php',
        data: {'a': 'deleteAll', 'uniqid': id},
        options: Options(
          headers: {
            'Accept': '*/*',
            'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
            'Sec-Fetch-Dest': 'empty',
            'Sec-Fetch-Mode': 'cors',
            'Sec-Fetch-Site': 'same-origin',
            'X-Requested-With': 'XMLHttpRequest',
          },
        ),
      );

      return bool.parse(response.data);
    } on SocketException {
      throw NetworkException();
    } on DioException {
      throw NetworkException();
    } catch (e) {
      throw UnknownException();
    }
  }

  /// Shows a hidden conversation.
  /// [id] is the **"Uniquid"** of the conversation.
  Future<bool> showConversation(String id) async {
    if (!(await isConnected())) {
      throw NoConnectionException();
    }

    try {
      final response = await ctx.session.dio.post(
        'https://start.schulportal.hessen.de/nachrichten.php',
        data: {'a': 'recycleMsg', 'uniqid': id},
        options: Options(
          headers: {
            'Accept': '*/*',
            'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
            'Sec-Fetch-Dest': 'empty',
            'Sec-Fetch-Mode': 'cors',
            'Sec-Fetch-Site': 'same-origin',
            'X-Requested-With': 'XMLHttpRequest',
          },
        ),
      );

      return bool.parse(response.data);
    } on SocketException {
      throw NetworkException();
    } on DioException {
      throw NetworkException();
    } catch (e) {
      throw UnknownException();
    }
  }

  // Sometimes usernames are the same as "SenderName", a HTML-Element.
  String fixUsername(String username) {
    if (!username.contains('fa-user')) {
      return username;
    }

    return getUsernameInsideHTML.firstMatch(username)!.group(1)!;
  }

  /// Gets a whole single conversation with statistics.
  Future<Conversation> getSingleConversation(String uniqueID) async {
    if (!(await isConnected())) {
      throw NoConnectionException();
    }

    try {
      final encryptedUniqueID = ctx.session.cryptor.encryptString(uniqueID);

      final response = await ctx.session.dio.post(
        'https://start.schulportal.hessen.de/nachrichten.php',
        queryParameters: {'a': 'read', 'msg': uniqueID},
        data: {'a': 'read', 'uniqid': encryptedUniqueID},
        options: Options(
          headers: {
            'Accept': '*/*',
            'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
            'Sec-Fetch-Dest': 'empty',
            'Sec-Fetch-Mode': 'cors',
            'Sec-Fetch-Site': 'same-origin',
            'X-Requested-With': 'XMLHttpRequest',
          },
        ),
      );

      final Map<String, dynamic> encryptedJSON = jsonDecode(
        response.toString(),
      );

      final String? decryptedConversations = ctx.session.cryptor.decryptString(
        encryptedJSON['message'],
      );

      if (decryptedConversations == null) {
        throw UnsaltedOrUnknownException();
      }

      final Map<String, dynamic> conversation = jsonDecode(
        decryptedConversations,
      );

      // Fork (Prüfbefund 12.12.26): tolerant lesen – ein fehlender Inhalt
      // („Inhalt“: null) oder Zahlen als Text kippten die ganze
      // Unterhaltung. Unlesbare Antworten fehlen einzeln.
      String str(Object? v) => v == null ? '' : '$v';
      int count(Object? v) => int.tryParse(str(v)) ?? 0;
      bool own(Object? v) => v == true || str(v) == '1' || str(v) == 'true';
      UnparsedMessage message(Map m) => UnparsedMessage(
        id: str(m['Uniquid']),
        date: unescape.convert(str(m['Datum'])),
        author: authorNameHook(
          unescape.convert(fixUsername(str(m['username']))),
        ),
        own: own(m['own']),
        content: unescape.convert(str(m['Inhalt'])),
      );
      final replyMaps = [
        for (final r
            in (conversation['reply'] is List
                ? conversation['reply'] as List
                : const []))
          if (r is Map) r,
      ];

      final UnparsedMessage parent = message(conversation);

      final List<UnparsedMessage> replies = [];
      for (final reply in replyMaps) {
        try {
          replies.add(message(reply));
        } catch (_) {
          continue;
        }
      }

      final statistik = conversation['statistik'] is Map
          ? conversation['statistik'] as Map
          : const {};
      int countStudents = count(statistik['teilnehmer']);
      int countTeachers = count(statistik['betreuer']);
      int countParents = count(statistik['eltern']);
      if (conversation['SenderArt'] == 'Teilnehmer') {
        countStudents++;
      } else if (conversation['SenderArt'] == 'Betreuer') {
        countTeachers++;
      } else {
        countParents++;
      }

      final Set<KnownParticipant> knownParticipants = {
        KnownParticipant(
          name: unescape.convert(fixUsername(str(conversation['username']))),
          type: PersonType.fromJson(str(conversation['SenderArt'])),
        ),
      };

      for (final reply in replyMaps) {
        knownParticipants.add(
          KnownParticipant(
            name: unescape.convert(fixUsername(str(reply['username']))),
            type: PersonType.fromJson(str(reply['SenderArt'])),
          ),
        );
      }

      if (conversation['empf'] is List) {
        for (final receiver in conversation['empf'] as List) {
          final span = parse(str(receiver)).querySelector('span');
          if (span == null || span.text.isEmpty) continue;
          final String name = span.text.substring(1);
          knownParticipants.add(
            KnownParticipant(
              name: unescape.convert(name),
              type: PersonType.other,
            ),
          );
        }
      }

      if (conversation['WeitereEmpfaenger'] != '' &&
          conversation['WeitereEmpfaenger'] != null) {
        final others = parse(
          conversation['WeitereEmpfaenger'],
        ).querySelectorAll('span');
        for (final other in others) {
          knownParticipants.add(
            KnownParticipant(
              name: unescape.convert(other.text.trim()),
              type: PersonType.group,
            ),
          );
        }
      }

      return Conversation(
        groupChat: conversation['groupOnly'] == 'ja',
        onlyPrivateAnswers: conversation['privateAnswerOnly'] == 'ja',
        noReply: conversation['noAnswerAllowed'] == 'ja',
        sender: conversation['Sender']?.toString(),
        parent: parent,
        countStudents: countStudents,
        countTeachers: countTeachers,
        countParents: countParents,
        knownParticipants: knownParticipants.toList(),
        replies: replies,
        msgLastRefresh: encryptedJSON['time'],
      );
    } on SocketException {
      throw NetworkException();
    } on DioException {
      throw NetworkException();
    } on LanisException {
      rethrow;
    } catch (e, stack) {
      Error.throwWithStackTrace(
        UnknownException(e.runtimeType.toString()),
        stack,
      );
    }
  }

  Future<ConversationsRefreshResult> refreshConversation(
    String uniqID,
    int lastRefresh,
  ) async {
    try {
      final response = await ctx.session.dio.post(
        'https://start.schulportal.hessen.de/nachrichten.php',
        data: {
          'a': 'refresh',
          'last': '$lastRefresh',
          'uniqid': ctx.session.cryptor.encryptString(uniqID),
        },
        options: Options(
          headers: {
            'Accept': '*/*',
            'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
            'Sec-Fetch-Dest': 'empty',
            'Sec-Fetch-Mode': 'cors',
            'Sec-Fetch-Site': 'same-origin',
            'X-Requested-With': 'XMLHttpRequest',
          },
        ),
      );

      final decodedResponse = jsonDecode(response.data);
      final messages = jsonDecode(
        ctx.session.cryptor.decryptString(decodedResponse['reply'])!,
      );
      final int newLastRefresh = decodedResponse['time'];

      return ConversationsRefreshResult(
        messages: messages.map<UnparsedMessage>((dynamic message) {
          return UnparsedMessage(
            id: message['Uniquid'],
            date: unescape.convert(message['Datum']),
            author: authorNameHook(
              unescape.convert(fixUsername(message['username'])),
            ),
            own: message['own'],
            content: unescape.convert(message['Inhalt']),
          );
        }).toList(),
        lastRefresh: newLastRefresh,
      );
    } catch (e) {
      if (e is SocketException || e is DioException) {
        throw NetworkException();
      } else if (e is LanisException) {
        rethrow;
      } else {
        throw UnknownException();
      }
    }
  }

  /// Replies to an already existing conversation.
  ///
  /// [headId] is the **"Uniquid"** of the head message.
  ///
  /// [groupOnly] and [privateAnswerOnly] are only checked for existence and then ignored.
  ///
  /// [sender] is the **"Sender"** of the head message ([Conversation.sender]),
  /// or **"all"**. The server routes the reply by this value only, so a reply
  /// in a `privateAnswerOnly` conversation sent with **"all"** is visible to
  /// every participant.
  ///
  /// [message] supports Lanis-styled text.
  ///
  /// If successful, it returns `true`.
  Future<ReplyToConversationResult> replyToConversation(
    String headId,
    String sender,
    String groupOnly,
    String privateAnswerOnly,
    String message,
  ) async {
    try {
      final Map replyData = {
        'to': sender,
        'groupOnly': groupOnly,
        'privateAnswerOnly': privateAnswerOnly,
        'message': message,
        'replyToMsg': headId,
      };

      String encrypted = ctx.session.cryptor.encryptString(
        json.encode(replyData),
      );

      final response = await ctx.session.dio.post(
        'https://start.schulportal.hessen.de/nachrichten.php',
        data: {'a': 'reply', 'c': encrypted},
        options: Options(
          headers: {
            'Accept': '*/*',
            'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
            'Sec-Fetch-Dest': 'empty',
            'Sec-Fetch-Mode': 'cors',
            'Sec-Fetch-Site': 'same-origin',
            'X-Requested-With': 'XMLHttpRequest',
          },
        ),
      );

      final jsonDecode = json.decode(response.data);

      return ReplyToConversationResult(
        success: jsonDecode['back'],
        messageId: jsonDecode['id'],
      );
    } on SocketException {
      throw NetworkException();
    } on DioException catch (e) {
      // Nach dem Absenden ohne Antwort: unklar statt „nicht gesendet“.
      if (sendResultUnclear(e)) throw SendUnclearException();
      throw NetworkException();
    } on LanisException {
      rethrow;
    } catch (e) {
      throw UnknownException();
    }
  }

  /// Creates a new conversation.
  ///
  /// [receivers] are Strings of Ids which you can get with `Unimplemented`.
  /// Possible receivers are _(from the point of a student)_:
  ///   - Students from the same _Lerngruppe_.
  ///   - All teachers
  ///
  /// [type] is one of the following types:
  ///   - `noAnswerAllowed`
  ///     - **Hinweis**: No answers.
  ///   - `privateAnswerOnly`
  ///     - **Mitteilung**: Answers only to sender.
  ///   - `groupOnly`
  ///     - **Gruppenchat**: Answers to everyone.
  ///   - `openChat`
  ///     - **Offener Chat**: Private messages among themselves possible.
  ///
  ///  [text] also supports Lanis-styled text.
  ///
  ///  If successful, it returns true.
  Future<CreationResponse> createConversation(
    List<String> receivers,
    String? type,
    String subject,
    String text,
  ) async {
    try {
      final List<Map<String, String>> createData = [
        {'name': 'subject', 'value': subject},
        {'name': 'text', 'value': text},
      ];

      if (type != null) {
        createData.add({'name': 'Art', 'value': type});
      }

      for (final String receiver in receivers) {
        createData.add({'name': 'to[]', 'value': receiver});
      }

      String encrypted = ctx.session.cryptor.encryptString(
        json.encode(createData),
      );

      final response = await ctx.session.dio.post(
        'https://start.schulportal.hessen.de/nachrichten.php',
        data: {'a': 'newmessage', 'c': encrypted},
        options: Options(
          headers: {
            'Accept': '*/*',
            'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
            'Sec-Fetch-Dest': 'empty',
            'Sec-Fetch-Mode': 'cors',
            'Sec-Fetch-Site': 'same-origin',
            'X-Requested-With': 'XMLHttpRequest',
          },
        ),
      );

      final Map decoded = json.decode(response.data);

      return CreationResponse(
        success: decoded['back'],
        id: decoded['id'],
      ); // "back" should be bool, id is Uniquid
    } on SocketException {
      throw NetworkException();
    } on DioException catch (e) {
      // Nach dem Absenden ohne Antwort: unklar statt „nicht gesendet“.
      if (sendResultUnclear(e)) throw SendUnclearException();
      throw NetworkException();
    } on LanisException {
      rethrow;
    } catch (e) {
      throw UnknownException();
    }
  }

  Future<bool> canChooseType() async {
    if (cachedCanChooseType != null) {
      return cachedCanChooseType!;
    }

    if (!(await isConnected())) {
      throw NoConnectionException();
    }

    try {
      final html = await ctx.session.dio.get(
        'https://start.schulportal.hessen.de/nachrichten.php',
        options: Options(
          headers: {
            'Accept': '*/*',
            'Sec-Fetch-Dest': 'document',
            'Sec-Fetch-Mode': 'navigate',
            'Sec-Fetch-Site': 'none',
          },
        ),
      );

      final document = parse(html.data);

      cachedCanChooseType = document.querySelector('#MsgOptions') != null;

      return cachedCanChooseType!;
    } on SocketException {
      throw NetworkException();
    } on DioException {
      throw NetworkException();
    } catch (e) {
      throw UnknownException();
    }
  }

  /// Searches for teachers using at least 2 chars.
  ///
  /// Returns an empty list or a list of [ReceiverEntry].
  Future<List<ReceiverEntry>> searchTeacher(String name) async {
    if (name.length < 2 || !(await isConnected())) {
      return [];
    }

    try {
      final response = await ctx.session.dio.get(
        'https://start.schulportal.hessen.de/nachrichten.php',
        queryParameters: {'a': 'searchRecipt', 'q': name},
        options: Options(
          headers: {
            'Accept': '*/*',
            'Sec-Fetch-Dest': 'document',
            'Sec-Fetch-Mode': 'navigate',
            'Sec-Fetch-Site': 'none',
          },
        ),
      );

      /// total_count (don't need), incomplete_results (?, don't need),
      /// items => type: (lul, sus for students?, parents?, groups?),
      ///          id: (l-xxxx..., s-xxx.... for students?, parents?, groups?),
      ///          logo: (font awesome icons like: fa fa-user),
      ///          text: (name)
      ///       or empty
      final data = json.decode(response.data);

      if (data['items'] != null && data['items'].isNotEmpty) {
        final List<ReceiverEntry> teacherEntries = [];

        for (final teacher in data['items']) {
          teacherEntries.add(ReceiverEntry.fromJson(teacher));
        }

        return teacherEntries;
      }

      return [];
    } on SocketException {
      throw NetworkException();
    } on DioException {
      throw NetworkException();
    } catch (e) {
      throw UnknownException();
    }
  }

  /// Force pushes new data for the stream.
  void addData(final List<OverviewEntry> content) {
    addResponse(
      FetcherResponse<List<OverviewEntry>>(
        status: FetcherStatus.done,
        content: content,
        error: null,
      ),
    );
  }
}

/// Collection of filter functions for the search.
enum SearchFunction {
  subject,
  schedule, // can't use "date" bc of l10n
  name;

  static final functions = {
    SearchFunction.subject: (OverviewEntry entry, String search) =>
        entry.title.toLowerCase().contains(search.toLowerCase()),
    SearchFunction.name: (OverviewEntry entry, String search) =>
        (entry.shortName != null &&
            entry.shortName!.toLowerCase().contains(search.toLowerCase())) ||
        entry.fullName.toLowerCase().contains(search.toLowerCase()),
    SearchFunction.schedule: (OverviewEntry entry, String search) =>
        entry.date.toLowerCase().contains(search.toLowerCase()),
  };

  bool call(OverviewEntry entry, String search) {
    return functions[this]!(entry, search);
  }
}

/// A useful class to directly modify the most recent downloaded overview stream,
/// so it's fast.
class OverviewFiltering {
  late ConversationsParser parser;

  OverviewFiltering(this.parser);

  /// Cached overview entries set by a [getOverview] call.
  List<OverviewEntry> entries = [];

  /// Skip current options when in toggle mode.
  bool toggleMode = false;

  bool showHidden = false;
  String simpleSearch = '';

  final advancedSearch = {
    SearchFunction.subject: '',
    SearchFunction.name: '',
    SearchFunction.schedule: '',
  };

  /// Pushes entries to the fetcher using the current settings.
  void pushEntries() {
    parser.addData(filteredAndSearched(entries));
  }

  void toggleEntry(String id, {bool? hidden, bool? unread}) {
    final index = entries.indexWhere((entry) => entry.id == id);
    entries.replaceRange(index, index + 1, [
      entries[index].copyWith(
        hidden: hidden == null || hidden == false
            ? null
            : !entries[index].hidden,
        unread: unread == null || unread == false
            ? null
            : !entries[index].unread,
      ),
    ]);
  }

  List<OverviewEntry> filteredAndSearched(List<OverviewEntry> entries) {
    return searched(filtered(entries));
  }

  /// Show all conversations or just non-hidden ones.
  List<OverviewEntry> filtered(List<OverviewEntry> entries) {
    if (showHidden || toggleMode) {
      return entries;
    }

    return entries.where((entry) => entry.hidden == false).toList();
  }

  List<OverviewEntry> advancedSearched(
    List<OverviewEntry> entries,
    SearchFunction function,
  ) {
    return entries
        .where((entry) => function.call(entry, advancedSearch[function]!))
        .toList();
  }

  List<OverviewEntry> searched(List<OverviewEntry> entries) {
    List<OverviewEntry> newEntries = [];

    // Basic search which often is enough.
    for (int i = 0; i < entries.length; i++) {
      bool add = false;
      for (final function in SearchFunction.values) {
        if (function.call(entries[i], simpleSearch)) {
          add = true;
          break;
        }
      }

      if (add) {
        newEntries.add(entries[i]);
      }
    }

    // Search with the expanded precision search.
    for (final function in advancedSearch.keys) {
      newEntries = advancedSearched(newEntries, function);
    }

    return newEntries;
  }
}

/// Ist die Anfrage womöglich schon beim Portal angekommen? Dann heißt es
/// „unklar“ (SendUnclearException) statt „nicht gesendet“ – ein Neuversuch
/// der Familie schickte die Nachricht sonst doppelt.
///
/// Unklar: Empfangs-Zeitlimit; Status 502/504 (der Vorschaltrechner gab
/// auf, das Portal hat oft schon verarbeitet – wie MailGraph._sendMail);
/// ein Abriss ohne Antwort. Der kommt je Adapter anders an (Nachprüfung
/// 09.12.26, Befund A1): Dart-IO als HttpException („Connection closed
/// before full header was received“), auf Android über Cronet
/// (NativeAdapter, lanis_bootstrap.dart) als ClientException mit
/// „net::ERR_…“, auf iOS als NSErrorClientException.
///
/// Sicher nicht gesendet: Fehler, die vor dem ersten Byte liegen –
/// SocketException/HandshakeException (Dart-IO), Sendezeitlimit, und bei
/// Cronet die Codes in [_beforeSend] (Name, Netz, Verbindungsaufbau,
/// Zertifikat).
///
/// Grenze: Cronet zählt Verbindungsaufbau und Warten in EIN Zeitlimit
/// (native_dio_adapter, ConversionLayerAdapter: connect + receive) – ein
/// hängender Aufbau heißt dann „unklar“, obwohl nichts ankam. Auf iOS
/// stehen die Codes nicht verlässlich im Text; jeder Abriss heißt dort
/// „unklar“. Beides ist die sichere Richtung: lieber nachsehen als doppelt
/// senden.
bool sendResultUnclear(DioException e) {
  switch (e.type) {
    case DioExceptionType.receiveTimeout:
      return true;
    case DioExceptionType.badResponse:
      final s = e.response?.statusCode;
      return s == 502 || s == 504;
    case DioExceptionType.unknown:
    case DioExceptionType.connectionError:
      final err = e.error;
      if (err is HttpException) return true;
      if (err is SocketException || err is HandshakeException) return false;
      if (err == null) return false;
      final text = err.toString();
      if (_beforeSend.hasMatch(text)) return false;
      // http.ClientException (Cronet, Cupertino) ohne Abhängigkeit auf
      // dessen Typ: Name im Text („ClientException: …“).
      return text.contains('ClientException') || text.contains('net::ERR_');
    default:
      return false;
  }
}

/// Cronet-Fehler, die vor dem Absenden liegen (net_error_list.h).
final _beforeSend = RegExp(
  r'net::ERR_(NAME_NOT_RESOLVED|NAME_RESOLUTION_FAILED|INTERNET_DISCONNECTED|'
  r'ADDRESS_UNREACHABLE|ADDRESS_INVALID|CONNECTION_REFUSED|'
  r'CONNECTION_TIMED_OUT|PROXY_CONNECTION_FAILED|CERT_\w+|SSL_\w+)\b',
);
