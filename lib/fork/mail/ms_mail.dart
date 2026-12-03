import 'package:dio/dio.dart';
import 'package:flutter_appauth/flutter_appauth.dart';

/// Eltern-E-Mail über Microsoft 365 (Wunsch 03.12.26) – Stufe 0:
/// Anmeldetest.
///
/// Ursache: Eine Schule verschickt zusätzliche Informationen an je Kind
/// eingerichtete Eltern-Adressen. Deren Postfächer liegen bei Microsoft 365
/// (Exchange Online; die automatische Konfiguration der Domain zeigt auf
/// autodiscover.outlook.com, geprüft 03.12.26). Microsoft lässt fremde
/// Apps nicht mit Passwort in solche Postfächer (keine Basis-Anmeldung per
/// IMAP); nötig ist eine Anmeldung über die Microsoft-Seite (OAuth mit PKCE)
/// und Zugriff über Microsoft Graph.
///
/// Die App ist bei Microsoft als „Schulkompass“ registriert (Verzeichnis des
/// Entwicklers, mehrinstanzenfähig, öffentlicher Client ohne Geheimnis).
/// Grenze: Ob Eltern selbst zustimmen dürfen oder die Schul-IT die App
/// freigeben muss, legt jede Schule fest – genau das soll der Test zeigen.
/// Die App bewahrt nichts auf: Das Zugriffstoken lebt nur während des Tests
/// (mail_test_page.dart _run), das Erneuerungstoken wird verworfen. Gültig
/// bleiben beide bei Microsoft bis zum Ablauf, und die Microsoft-Anmeldung
/// bleibt als Cookie im Browser (Custom Tabs teilen Chromes Cookies).
/// Datenschutz: PRIVACY.md nennt Microsoft noch nicht – nötig, bevor die
/// Funktion außerhalb der Entwickler-Freischaltung sichtbar wird (Prüfbefund
/// 03.12.26; gemeinsam mit der Überarbeitung für den Play Store).
class MsMail {
  /// Anwendungs-ID (Client) der Registrierung vom 03.12.26. Nicht geheim:
  /// Sie steht bei jeder Anmeldung in der Adresse.
  static const clientId = '182620c5-1ba6-4b80-9b61-a83984702303';

  /// Muss exakt so als „Öffentlicher Client/nativ“ in der Registrierung
  /// stehen; das Schema kommt aus android/app/build.gradle
  /// (manifestPlaceholders appAuthRedirectScheme).
  static const redirectUri = 'io.github.rwapps.sph://oauth';

  /// „organizations“: nur Schul- und Arbeitskonten (mehrere Mandanten), keine
  /// privaten Microsoft-Konten. Endpunkte fest statt Discovery – dessen
  /// „issuer“ enthält bei „organizations“ einen Platzhalter, und ohne
  /// openid-Bereich liefert Microsoft kein id_token, und AppAuth prüft nur ein
  /// vorhandenes (Prüfbefund 03.12.26).
  static const _base =
      'https://login.microsoftonline.com/organizations/oauth2/v2.0';

  /// Alle später gebrauchten Rechte auf einmal (Rückfrage 03.12.26): Jede
  /// neue Berechtigung bräuchte sonst eine neue Freigabe der Schule.
  /// Mail.ReadWrite statt Mail.Read, weil „als gelesen markieren“ sonst
  /// nicht geht; Mail.Send für Stufe 2 (Antworten).
  static const scopes = [
    'offline_access',
    'User.Read',
    'Mail.ReadWrite',
    'Mail.Send',
  ];

  /// Nur lesen – zum Vergleich im Test. Grenze von [scopes]: Microsoft stuft
  /// Mail.ReadWrite/Mail.Send als riskanter ein; bei nicht verifizierten
  /// Herausgebern kann Entra dafür eine Administratorfreigabe verlangen
  /// („risk-based step-up consent“), auch wo Eltern sonst selbst zustimmen
  /// dürften. Der zweite Knopf zeigt, ob es am Umfang liegt (Prüfbefund
  /// 03.12.26).
  static const readScopes = ['offline_access', 'User.Read', 'Mail.Read'];

  static const graph = 'https://graph.microsoft.com/v1.0';

  /// Anmelden im Browser-Tab (Custom Tab); liefert das Zugriffstoken oder
  /// null bei Abbruch durch den Nutzer.
  static Future<String?> signIn({
    FlutterAppAuth? appAuth,
    List<String> scopes = MsMail.scopes,
  }) async {
    final auth = appAuth ?? const FlutterAppAuth();
    try {
      final r = await auth.authorizeAndExchangeCode(
        AuthorizationTokenRequest(
          clientId,
          redirectUri,
          serviceConfiguration: const AuthorizationServiceConfiguration(
            authorizationEndpoint: '$_base/authorize',
            tokenEndpoint: '$_base/token',
          ),
          scopes: scopes,
          promptValues: const ['select_account'],
        ),
      );
      return r.accessToken;
    } on FlutterAppAuthUserCancelledException {
      return null;
    }
  }

  /// Konto und die letzten [top] Mails des Posteingangs (nur lesen).
  static Future<MsMailProbe> probe(
    String token, {
    Dio? dio,
    int top = 5,
  }) async {
    final d =
        dio ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 15),
          ),
        );
    final h = Options(headers: {'Authorization': 'Bearer $token'});
    try {
      final me = await d.get<Map<String, dynamic>>(
        '$graph/me',
        queryParameters: {r'$select': 'mail,userPrincipalName'},
        options: h,
      );
      final inbox = await d.get<Map<String, dynamic>>(
        '$graph/me/mailFolders/inbox/messages',
        queryParameters: {
          r'$top': '$top',
          r'$select': 'subject,receivedDateTime,isRead',
          r'$orderby': 'receivedDateTime desc',
        },
        options: h,
      );
      return parseProbe(me.data ?? const {}, inbox.data ?? const {});
    } finally {
      if (dio == null) d.close();
    }
  }
}

/// Ergebnis des Tests.
class MsMailProbe {
  const MsMailProbe({required this.account, required this.messages});

  /// Adresse des angemeldeten Kontos.
  final String account;

  final List<({String subject, DateTime? received, bool read})> messages;
}

/// Liest die Graph-Antworten (/me und /messages); unbekannte Felder werden
/// ignoriert, fehlende Betreffs als leerer Text geführt.
MsMailProbe parseProbe(Map<String, dynamic> me, Map<String, dynamic> inbox) {
  final account =
      (me['mail'] as String?) ?? (me['userPrincipalName'] as String?) ?? '';
  final list = inbox['value'];
  return MsMailProbe(
    account: account,
    messages: [
      if (list is List)
        for (final m in list.whereType<Map<String, dynamic>>())
          (
            subject: (m['subject'] as String?) ?? '',
            received: DateTime.tryParse(
              (m['receivedDateTime'] as String?) ?? '',
            )?.toLocal(),
            read: m['isRead'] == true,
          ),
    ],
  );
}

/// Kurze Fehlerbeschreibung für die Testseite: Microsoft-Fehlercode (z. B.
/// AADSTS65001 – Zustimmung fehlt, ErrorAccessDenied) statt Stapelspur,
/// damit man sie weitergeben kann.
String describeMsError(Object e) {
  if (e is DioException) {
    final data = e.response?.data;
    if (data is Map && data['error'] is Map) {
      final err = data['error'] as Map;
      return '${e.response?.statusCode} · ${err['code']}: ${err['message']}';
    }
    return [
      '${e.response?.statusCode ?? e.type.name}',
      if (e.message != null) e.message!,
    ].join(' · ');
  }
  if (e is FlutterAppAuthPlatformException) {
    final d = e.platformErrorDetails;
    return [
      d.error,
      d.errorDescription,
    ].whereType<String>().where((s) => s.isNotEmpty).join(': ');
  }
  return e.toString();
}
