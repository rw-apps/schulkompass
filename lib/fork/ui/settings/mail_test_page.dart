import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../mail/ms_mail.dart';
import '../kit.dart';

/// Testseite „E-Mail-Anmeldung testen“ (Wunsch 03.12.26, ms_mail.dart).
///
/// Ursache: Bevor die Eltern-E-Mail in „Nachrichten“ eingebaut wird, muss
/// feststehen, ob sich ein Eltern-Postfach der Schule (Microsoft 365) mit
/// der registrierten App öffnen lässt und ob Eltern selbst zustimmen dürfen
/// oder die Schul-IT freigeben muss. Grenze: nur hinter der Entwickler-
/// Freischaltung (7× Version antippen, about_page.dart), nichts wird
/// gespeichert, kein Hintergrundabruf.
class MailTestPage extends StatefulWidget {
  const MailTestPage({super.key, this.initialResult});

  /// Nur für Tests und Bildschirmfotos: Ergebnis ohne Microsoft.
  @visibleForTesting
  final MsMailProbe? initialResult;

  @override
  State<MailTestPage> createState() => _MailTestPageState();
}

class _MailTestPageState extends State<MailTestPage> {
  late MsMailProbe? _result = widget.initialResult;
  String? _error;
  bool _cancelled = false;
  bool _busy = false;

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
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.login),
            label: Text(t.mailTestRun),
          ),
          const SizedBox(height: Sp.s),
          OutlinedButton(
            onPressed: _busy ? null : () => _run(MsMail.readScopes),
            child: Text(t.mailTestRunRead),
          ),
          const SizedBox(height: Sp.l),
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
