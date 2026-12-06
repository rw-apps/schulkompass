import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../mail/mail_access.dart'
    show
        MailCheckConnected,
        MailCheckNone,
        MailCheckOutcome,
        MailCheckPending,
        MailCheckRetry;
import '../../onboarding/onboarding_kit.dart';
import '../kit.dart';
import '../nav.dart' show KeepOnLaunch;

/// Elternadresse prüfen (Entwürfe status-2 bis status-4, abgenommen
/// 06.12.26): Eltern tippen die Adresse ein, die App prüft bei Microsoft
/// den Teil hinter dem @ und meldet sich bei einer Microsoft-Schule gleich
/// an ([onCheck], mail_access.dart checkAndConnect). Ergebnis:
/// [MailCheckConnected], [MailCheckPending] oder [MailCheckNone]; null =
/// ohne Ergebnis geschlossen.
///
/// Ursache für Adresse zuerst statt sofort Microsoft (Konzept 06.12.26):
/// Bei den meisten Schulen gibt es keine Microsoft-Elternadresse; das
/// Anmeldefenster führte dort ins Leere.
Future<MailCheckOutcome?> showMailCheckSheet(
  BuildContext context, {
  required String kidName,
  required String school,
  required int colorIndex,
  required Future<MailCheckOutcome> Function(String address) onCheck,
}) => showModalBottomSheet<MailCheckOutcome>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  // Nicht wegwischbar: Während der Prüfung läuft die Microsoft-Anmeldung
  // weiter, und ein vorzeitig geschlossenes Blatt verlöre ihr Ergebnis
  // (Prüfbefund 06.12.26). Schließen per Zurück, gesperrt solange es
  // prüft (PopScope im Blatt).
  isDismissible: false,
  enableDrag: false,
  backgroundColor: Kit.of(context).p.card,
  builder: (_) => MailCheckSheet(
    kidName: kidName,
    school: school,
    colorIndex: colorIndex,
    onCheck: onCheck,
  ),
);

class MailCheckSheet extends StatefulWidget {
  const MailCheckSheet({
    super.key,
    required this.kidName,
    required this.school,
    required this.colorIndex,
    required this.onCheck,
  });

  final String kidName;
  final String school;
  final int colorIndex;
  final Future<MailCheckOutcome> Function(String address) onCheck;

  @override
  State<MailCheckSheet> createState() => _MailCheckSheetState();
}

class _MailCheckSheetState extends State<MailCheckSheet> with KeepOnLaunch {
  /// Prüfung läuft oder Adresse eingetippt: nicht durch einen Tipp im
  /// Widget schließen. Grenze: Mit isDismissible: false (oben) hält das
  /// Blatt ohnehin jeden Sprung auf (nav.dart, _keeps) – dies greift nur,
  /// falls das Blatt einmal wegwischbar wird.
  @override
  bool get keepOnLaunch => _busy || _address.text.trim().isNotEmpty;

  final _address = TextEditingController();
  bool _busy = false;
  String? _message;
  MailCheckOutcome? _result;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    final r = await widget.onCheck(_address.text);
    if (!mounted) return;
    // Verbunden: nichts mehr zu zeigen – zurück mit der Adresse.
    if (r is MailCheckConnected) {
      Navigator.of(context).pop(r);
      return;
    }
    setState(() {
      _busy = false;
      switch (r) {
        case MailCheckRetry(:final message):
          _message = message;
        case MailCheckPending() || MailCheckNone() || MailCheckConnected():
          _result = r;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final kid = k.kid(widget.colorIndex);
    Widget panel(IconData icon, String text, {bool tinted = false}) =>
        Container(
          padding: const EdgeInsets.all(Sp.l),
          decoration: BoxDecoration(
            color: tinted ? kid.tint : k.p.inset,
            borderRadius: BorderRadius.circular(Rad.panel),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: tinted ? kid.label : k.p.ink, size: Sz.navIcon),
              const SizedBox(width: Sp.m),
              Expanded(
                child: Text(
                  text,
                  style: tinted ? k.body.copyWith(color: kid.label) : k.body,
                ),
              ),
            ],
          ),
        );
    final result = _result;
    return PopScope(
      canPop: !_busy,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            Sp.xl,
            Sp.xl,
            Sp.xl,
            Sp.l + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: Sz.avatar / 2,
                    backgroundColor: kid.accent,
                    child: Text(
                      widget.kidName.isEmpty ? '?' : widget.kidName[0],
                      style: k.avatarLetter,
                    ),
                  ),
                  const SizedBox(width: Sp.m),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t.mailCheckTitle(widget.kidName),
                          style: k.sheetTitle,
                        ),
                        if (widget.school.isNotEmpty)
                          Text(widget.school, style: k.cardMeta),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Sp.l),
              if (result == null) ...[
                Text(t.mailCheckIntro, style: k.body),
                const SizedBox(height: Sp.l),
                TextField(
                  controller: _address,
                  enabled: !_busy,
                  autofocus: true,
                  autocorrect: false,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.done,
                  style: k.body,
                  decoration: onbInput(
                    k,
                    label: t.mailCheckLabel,
                    icon: Icons.alternate_email,
                  ),
                  onChanged: (_) => setState(() => _message = null),
                  onSubmitted: (_) => _busy ? null : _check(),
                ),
                if (_message case final m?) ...[
                  const SizedBox(height: Sp.s),
                  Text(m, style: k.planMeta(k.p.change.ink)),
                ],
                const SizedBox(height: Sp.l),
                panel(Icons.shield_outlined, t.mailCheckPrivacy),
                const SizedBox(height: Sp.xl),
                OnbButton(
                  label: _busy ? t.loading : t.mailOnbCheckAction,
                  onPressed: _busy || _address.text.trim().isEmpty
                      ? null
                      : _check,
                ),
              ] else ...[
                Text(_address.text.trim(), style: k.cardMeta),
                const SizedBox(height: Sp.m),
                if (result is MailCheckPending)
                  panel(Icons.schedule, t.mailNeedsAdmin, tinted: true)
                else
                  panel(Icons.info_outline, t.mailCheckNone),
                const SizedBox(height: Sp.xl),
                OnbButton(
                  label: result is MailCheckPending ? t.understood : t.close,
                  onPressed: () => Navigator.of(context).pop(result),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
