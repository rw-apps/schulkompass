import '../globals.dart';

class ReceiverEntry {
  final String id;
  final String name;
  final bool isTeacher;

  const ReceiverEntry(this.id, this.name, this.isTeacher);

  ReceiverEntry.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      name = json['text'] as String,
      isTeacher = json['type'] == 'lul';
}

class ChatCreationData {
  final ChatType? type;
  final String subject;
  final List<String> receivers;

  ChatCreationData({
    required this.type,
    required this.subject,
    required this.receivers,
  });
}

class CreationResponse {
  final bool success;
  String? id;

  CreationResponse({required this.success, this.id});
}

enum ChatType { noAnswerAllowed, privateAnswerOnly, groupOnly, openChat }

enum PersonType {
  teacher,
  parent,
  group,
  other; // Unknown or student

  static PersonType fromJson(String type) {
    if (type == 'Betreuer') {
      return PersonType.teacher;
    } else if (type == 'Eltern') {
      return PersonType.parent;
    }

    return PersonType.other;
  }
}

class Conversation {
  final bool groupChat;
  final bool onlyPrivateAnswers;

  final bool noReply;

  /// "Sender" of the head message. Replies in a [ChatType.privateAnswerOnly]
  /// conversation have to be addressed to it, otherwise they reach everyone.
  final String? sender;

  final int countStudents;
  final int countTeachers;
  final int countParents;
  final int msgLastRefresh;

  final List<KnownParticipant> knownParticipants;

  final UnparsedMessage parent;
  final List<UnparsedMessage> replies;

  const Conversation({
    required this.groupChat,
    required this.onlyPrivateAnswers,
    required this.noReply,
    this.sender,
    required this.parent,
    required this.countParents,
    required this.countStudents,
    required this.countTeachers,
    required this.knownParticipants,
    required this.msgLastRefresh,
    this.replies = const [],
  });
}

class ReplyToConversationResult {
  final bool success;
  final String messageId;

  const ReplyToConversationResult({
    required this.success,
    required this.messageId,
  });
}

class ConversationsRefreshResult {
  final List<UnparsedMessage> messages;
  final int lastRefresh;

  const ConversationsRefreshResult({
    required this.messages,
    required this.lastRefresh,
  });
}

class UnparsedMessage {
  final String id;
  final String date;
  final String author;
  final bool own;
  final String content;

  const UnparsedMessage({
    required this.id,
    required this.date,
    required this.author,
    required this.own,
    required this.content,
  });
}

class KnownParticipant {
  final String name;
  final PersonType type;

  const KnownParticipant({required this.name, required this.type});

  // lazy way to make Set<> work.
  @override
  int get hashCode => name.hashCode;

  @override
  bool operator ==(Object other) {
    return other is KnownParticipant && other.hashCode == hashCode;
  }
}

/// Fork: Anzeigename eines Verfassers im Verlauf anpassen.
///
/// Ursache (Rückmeldung 09.11.26): Das Portal schickt manche Namen mit „�“
/// statt Umlaut; die App kennt die Reparatur oft schon (Fork: NameRepairs,
/// lib/fork/name_repair.dart) und setzt diesen Haken beim Start. Ohne App
/// bleibt der Name, wie er ist.
String Function(String name) authorNameHook = _sameName;

String _sameName(String name) => name;

final getUsernameInsideHTML = RegExp(r'</i> (.*)</span>');

class OverviewEntry {
  final String id;
  final String title;
  final String? shortName;
  final String fullName;
  final String date;
  final bool unread;
  final bool hidden;

  const OverviewEntry({
    required this.id,
    required this.title,
    required this.shortName,
    required this.fullName,
    required this.date,
    required this.unread,
    required this.hidden,
  });

  /// Fork (Prüfbefund 12.12.26): tolerant gelesen – Zahlen als Text
  /// („unread“: "1") oder Text als Zahl kippen nicht die ganze Übersicht.
  OverviewEntry.fromJson(Map<String, dynamic> json)
    : id = _str(json['Uniquid']),
      title = unescape.convert(_str(json['Betreff'])),
      shortName = unescape.convert(_str(json['kuerzel'])),
      fullName = unescape.convert(
        getUsernameInsideHTML.firstMatch(_str(json['SenderName']))?.group(1) ??
            '',
      ),
      date = _str(json['Datum']),
      unread = '${json['unread'] ?? ''}' == '1',
      hidden = _str(json['Papierkorb']) == 'ja';

  static String _str(Object? v) => v == null ? '' : '$v';

  OverviewEntry copyWith({
    String? id,
    String? title,
    String? shortName,
    String? fullName,
    String? date,
    bool? unread,
    bool? hidden,
  }) => OverviewEntry(
    id: id ?? this.id,
    title: title ?? this.title,
    shortName: shortName ?? this.shortName,
    fullName: fullName ?? this.fullName,
    date: date ?? this.date,
    unread: unread ?? this.unread,
    hidden: hidden ?? this.hidden,
  );

  @override
  bool operator ==(Object other) {
    if (other is OverviewEntry) {
      return hashCode == other.hashCode;
    }

    return false;
  }

  @override
  int get hashCode {
    return id.hashCode;
  }
}
