import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../mail/mail_access.dart';
import '../../mail/ms_mail.dart';
import '../live/family.dart';
import '../kit.dart';

/// Testseite „E-Mail-Anmeldung testen“ (Wunsch 03.12.26, ms_mail.dart).
///
/// Ursache: Bevor die Eltern-E-Mail in „Nachrichten“ eingebaut wird, muss
/// feststehen, ob sich ein Eltern-Postfach der Schule (Microsoft 365) mit
/// der registrierten App öffnen lässt und ob Eltern selbst zustimmen dürfen
/// oder die Schul-IT freigeben muss. Grenze: nur hinter der Entwickler-
/// Freischaltung (7× Version antippen, about_page.dart). „Anmeldung
/// testen“ speichert nichts; „Elternadresse verbinden“ verbindet wie in
/// Stufe 1 (mail_access.dart) und speichert, was der Hinweis davor nennt.
class MailTestPage extends ConsumerStatefulWidget {
  const MailTestPage({super.key, this.initialResult});

  /// Nur für Tests und Bildschirmfotos: Ergebnis ohne Microsoft.
  @visibleForTesting
  final MsMailProbe? initialResult;

  @override
  ConsumerState<MailTestPage> createState() => _MailTestPageState();
}

class _MailTestPageState extends ConsumerState<MailTestPage> {
  late MsMailProbe? _result = widget.initialResult;
  String? _error;
  bool _cancelled = false;
  bool _busy = false;
  String? _connected;

  /// Elternadresse mit einem Kind verbinden (Entwickler-Weg; seit
  /// mailPublic geht es auch im Kindblatt und bei der Erstanmeldung,
  /// mail_access.dart). Danach zeigt „Nachrichten“ die Mails dieses Kindes.
  Future<void> _connect() async {
    // Dieselbe Regel wie überall in der Oberfläche (mail_access.dart
    // mailShown): keine Lehrkräfte (Gesamtprüfung 04.12.26), nicht im
    // Vorführmodus.
    final members = [
      for (final m in FamilyData.of(context))
        if (mailShown(m.snapshot.session.accountTypeOrNull)) m,
    ];
    final m = members.length == 1
        ? members.single
        : members.isEmpty
        ? null
        : await pickFamilyMember(
            context,
            members,
            title: context.t.mailConnectForWhom,
          );
    if (m == null || !mounted) return;
    // Hinweis vor dem Verbinden (Datenschutzprüfung 04.12.26): Die Seite
    // ist in der veröffentlichten App über 7× Antippen der Version
    // erreichbar. Seit der Freischaltung (9544) beschreibt der
    // Datenschutzhinweis Microsoft; der Dialog verweist darauf und nennt
    // die Seite als Testseite. Abbrechen verbindet nichts.
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(c.t.mailDevConsentTitle, style: Kit.of(c).sheetTitle),
        content: Text(c.t.mailDevConsentText, style: Kit.of(c).body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(c.t.cancel, style: Kit.of(c).link),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(c.t.mailConnect, style: Kit.of(c).link),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _cancelled = false;
      _connected = null;
    });
    try {
      // Eine Adresse je Konto (MailStore.takesPayments): Mit Adresse nur
      // dieselbe neu anmelden, keine zweite anhängen (Prüfbefund 9563).
      final own = mailStoreOf(ref).of(m.accountId);
      final a = await connectMailbox(
        ref,
        m.accountId,
        expect: own.isEmpty ? null : own.first.address,
      );
      if (!mounted) return;
      setState(() {
        _cancelled = a == null;
        _connected = a;
      });
    } catch (e) {
      if (mounted) setState(() => _error = describeMsError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _run(List<String> scopes) async {
    setState(() {
      _busy = true;
      _error = null;
      _cancelled = false;
    });
    try {
      final token = await MsMail.signIn(scopes: scopes);
      if (token == null) {
        if (mounted) setState(() => _cancelled = true);
        return;
      }
      final r = await MsMail.probe(token);
      if (mounted) setState(() => _result = r);
    } catch (e) {
      // Bewusst nicht ins Fehlerprotokoll: faultTag (portal_fault.dart)
      // würde einen Graph-5xx als „Portal 5xx“ beschriften, und der Test
      // zeigt den Fehler ohnehin selbst an (Prüfbefund 03.12.26).
      if (mounted) setState(() => _error = describeMsError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final r = _result;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: k.p.bg,
      appBar: AppBar(
        backgroundColor: k.p.bg,
        surfaceTintColor: k.p.bg,
        title: Text(t.mailTestTitle, style: k.section),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(Sp.page, Sp.s, Sp.page, bottom + Sp.xl),
        children: [
          Text(t.mailTestIntro, style: k.body),
          const SizedBox(height: Sp.s),
          Text(t.mailTestAdminHint, style: k.meta),
          const SizedBox(height: Sp.l),
          FilledButton.icon(
            onPressed: _busy ? null : () => _run(MsMail.scopes),
            icon: _busy
                ? const SizedBox.square(
                    dimension: Sz.navIcon,
                    child: CircularProgressIndicator(
                      strokeWidth: Sz.spinnerStroke,
                    ),
                  )
                : const Icon(Icons.login),
            label: Text(t.mailTestRun),
          ),
          const SizedBox(height: Sp.s),
          OutlinedButton(
            onPressed: _busy ? null : () => _run(MsMail.readScopes),
            child: Text(t.mailTestRunRead),
          ),
          const SizedBox(height: Sp.s),
          OutlinedButton(
            onPressed: _busy || FamilyData.of(context).isEmpty
                ? null
                : _connect,
            child: Text(t.mailConnect),
          ),
          const SizedBox(height: Sp.l),
          if (_connected case final a?)
            Text(t.mailConnected(a), style: k.section),
          if (_cancelled) Text(t.mailTestCancelled, style: k.meta),
          if (_error != null) ...[
            Text(t.mailTestFailed, style: k.section),
            const SizedBox(height: Sp.xs),
            SelectableText(_error!, style: k.body),
          ],
          if (r != null && _error == null) ...[
            Text(t.mailTestOk(r.account), style: k.section),
            const SizedBox(height: Sp.s),
            if (r.messages.isEmpty) Text(t.mailTestEmpty, style: k.meta),
            for (final m in r.messages)
              Padding(
                padding: const EdgeInsets.only(bottom: Sp.s),
                child: Container(
                  padding: const EdgeInsets.all(Sp.m),
                  decoration: BoxDecoration(
                    color: k.p.card,
                    borderRadius: BorderRadius.circular(Rad.row),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.subject, style: m.read ? k.body : k.tileTitle),
                      if (m.received != null)
                        Text(
                          '${formatDate(t, t.dateShort, m.received!)} '
                          '${formatTime(m.received!)}',
                          style: k.meta,
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
