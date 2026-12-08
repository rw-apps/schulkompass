import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart' show AccountType;
import 'package:share_plus/share_plus.dart';

import '../../l10n/l10n.dart';
import '../../mail/mail_access.dart';
import '../../mail/ms_mail.dart' show MsConnected;
import '../../onboarding/onboarding_kit.dart';
import '../kit.dart';
import '../live/family.dart' show FamilyMember;
import '../today/today_from_lanis.dart' show shortSchoolName;

/// Ein Konto, wie es der Ablauf braucht (Kindblatt, Auswahl unter
/// Nachrichten und Erstanmeldung liefern es aus ihren eigenen Daten).
class MailKid {
  const MailKid({
    required this.id,
    required this.name,
    required this.schoolId,
    this.schoolName = '',
    this.colorIndex = 0,
    this.type,
  });

  final int id;
  final String name;
  final String schoolId;
  final String schoolName;
  final int colorIndex;
  final AccountType? type;

  bool get student => isStudentAccount(type);
}

/// [MailKid] aus einem Konto der Familie.
MailKid mailKidOf(FamilyMember m, ForkL10n t) => MailKid(
  id: m.accountId,
  name: m.snapshot.firstName.isEmpty ? t.yourChild : m.snapshot.firstName,
  schoolId: m.snapshot.schoolId,
  schoolName: shortSchoolName(m.snapshot.schoolName),
  colorIndex: m.colorIndex,
  type: m.snapshot.session.accountTypeOrNull,
);

/// Verbinden ohne Statusdienst (Entwurf „ohne Statusdienst“, abgenommen
/// 08.12.26): Microsoft-Anmeldung, danach EIN Ergebnisblatt – möglich,
/// Freigabe fehlt (mit Link für die Schule), Adresse nicht nutzbar. Liefert
/// true, wenn sich an den Zuordnungen etwas geändert hat.
///
/// Geschwister (Entwurf „weitere Elternadresse“, 08.12.26): Eine
/// Elternadresse gilt gleich für alle Elternkonten derselben Schule ohne
/// Adresse ([family]); dann fragt das Blatt, ob es noch eine weitere gibt.
/// Ursache: Die meisten Schulen geben einer Familie EINE Elternadresse;
/// wer je Kind eine hat, verbindet die zweite und wählt das Kind. Grenze:
/// Bis dahin hängt die erste Adresse auch am anderen Kind – die Mails sehen
/// ohnehin nur die Eltern. Schülerkonten teilen nie (ihre Schuladresse
/// gehört dem Kind).
Future<bool> runMailConnect(
  BuildContext context,
  WidgetRef ref, {
  required MailKid target,
  List<MailKid> family = const [],
  @visibleForTesting Future<MailAttempt> Function()? attempt,
}) async {
  final login = attempt ?? attemptMailLogin;
  final r = await login();
  if (!context.mounted) return false;
  final MsConnected c;
  switch (r) {
    case MailAttemptCancelled():
      return false;
    case MailAttemptOk(:final connection):
      c = connection;
    case MailAttemptRelease() || MailAttemptUnusable() || MailAttemptFailed():
      await _show(context, target, _resultOf(r), detail: _detailOf(r));
      return false;
  }
  final store = mailGraphOf(ref).store;
  final List<MailKid> siblings;
  // Speichern kann scheitern (Schlüsselbund, Einstellungen): dann das
  // Ergebnisblatt mit dem Fehler statt einer stummen Ausnahme beim Aufrufer
  // (Nachprüfung 08.12.26).
  try {
    await linkConnection(ref, target.id, c, student: target.student);
    siblings = target.student
        ? const <MailKid>[]
        : [
            for (final k in family)
              if (k.id != target.id &&
                  !k.student &&
                  k.type != AccountType.teacher &&
                  k.schoolId == target.schoolId &&
                  store.of(k.id).isEmpty)
                k,
          ];
    for (final k in siblings) {
      store.share(k.id, c.address);
    }
  } catch (e) {
    if (context.mounted) {
      await _show(context, target, _Result.failed, detail: '$e');
    }
    return true;
  }
  if (!context.mounted) return true;
  final more = await _show(
    context,
    target,
    _Result.ok,
    address: c.address,
    siblings: siblings,
  );
  if (more == true && context.mounted) {
    await _connectMore(
      context,
      ref,
      target: target,
      group: [target, ...siblings],
      first: c.address,
      login: login,
    );
  }
  return true;
}

/// Zweite Elternadresse: anmelden, Kinder wählen, für diese die erste
/// Adresse durch die neue ersetzen.
Future<void> _connectMore(
  BuildContext context,
  WidgetRef ref, {
  required MailKid target,
  required List<MailKid> group,
  required String first,
  required Future<MailAttempt> Function() login,
}) async {
  final t = context.t;
  final r = await login();
  if (!context.mounted) return;
  final MsConnected c;
  switch (r) {
    case MailAttemptCancelled():
      return;
    case MailAttemptOk(:final connection):
      c = connection;
    case MailAttemptRelease() || MailAttemptUnusable() || MailAttemptFailed():
      await _show(context, target, _resultOf(r), detail: _detailOf(r));
      return;
  }
  if (!context.mounted) return;
  if (c.address == first) {
    await _show(context, target, _Result.same, address: c.address);
    return;
  }
  final chosen = await _pickKids(context, group, c.address);
  if (chosen == null || chosen.isEmpty || !context.mounted) return;
  final store = mailGraphOf(ref).store;
  try {
    await linkConnection(ref, chosen.first.id, c, student: false);
    for (final k in chosen.skip(1)) {
      store.share(k.id, c.address);
    }
    // Für die gewählten Kinder gilt nur noch die neue Adresse; die erste
    // bleibt bei den übrigen. Wählt man alle, verschwindet die erste ganz
    // (forgetMailbox räumt Token und Zeilen ab).
    for (final k in chosen) {
      if (store.of(k.id).any((a) => a.address == first)) {
        await forgetMailbox(ref, k.id, first, t);
      }
    }
  } catch (e) {
    if (context.mounted) {
      await _show(context, target, _Result.failed, detail: '$e');
    }
  }
}

enum _Result { ok, release, unusable, failed, offline, same }

_Result _resultOf(MailAttempt r) => switch (r) {
  MailAttemptRelease() => _Result.release,
  MailAttemptUnusable() => _Result.unusable,
  MailAttemptFailed(:final offline) =>
    offline ? _Result.offline : _Result.failed,
  MailAttemptOk() || MailAttemptCancelled() => _Result.failed,
};

/// Fehlercode zum Weitergeben, nur bei „anderer Fehler“ (Netz zeigt
/// seinen eigenen Satz).
String? _detailOf(MailAttempt r) =>
    r is MailAttemptFailed && !r.offline ? r.detail : null;

/// Ergebnisblatt; true = „Weitere Adresse verbinden“ gewählt.
Future<bool?> _show(
  BuildContext context,
  MailKid target,
  _Result result, {
  String? address,
  List<MailKid> siblings = const [],
  String? detail,
}) => showModalBottomSheet<bool>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  backgroundColor: Kit.of(context).p.card,
  builder: (_) => _ResultSheet(
    target: target,
    result: result,
    address: address,
    siblings: siblings,
    detail: detail,
  ),
);

class _ResultSheet extends StatelessWidget {
  const _ResultSheet({
    required this.target,
    required this.result,
    this.address,
    this.siblings = const [],
    this.detail,
  });

  final MailKid target;
  final _Result result;
  final String? address;
  final List<MailKid> siblings;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    final r = result;
    final ok = r == _Result.ok;
    final text = switch (r) {
      _Result.ok => t.mailResultOk,
      _Result.release => t.mailNeedsRelease,
      _Result.unusable => t.mailResultUnusable,
      _Result.failed => t.mailResultFailed,
      _Result.offline => t.mailCheckOffline,
      _Result.same => t.mailMoreSame,
    };
    final icon = switch (r) {
      _Result.ok => Icons.check_circle_outline,
      _Result.release => Icons.lock_outline,
      _Result.offline => Icons.wifi_off,
      _ => Icons.block,
    };
    final ask = ok && siblings.isNotEmpty;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Sp.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _MailSheetHead(kid: target),
            const SizedBox(height: Sp.l),
            if (address case final a?) ...[
              Text(a, style: k.cardMeta),
              const SizedBox(height: Sp.m),
            ],
            _Panel(
              icon: icon,
              text: text,
              tint: ok ? k.kid(target.colorIndex) : null,
            ),
            if (detail case final d? when d.isNotEmpty) ...[
              const SizedBox(height: Sp.s),
              Text(d, style: k.meta),
            ],
            if (r == _Result.release) ...[
              const SizedBox(height: Sp.m),
              Center(
                child: TextButton.icon(
                  onPressed: () => SharePlus.instance.share(
                    ShareParams(text: t.mailShareSchoolText(schoolInfoUrl)),
                  ),
                  icon: Icon(
                    Icons.share_outlined,
                    size: Sz.icon,
                    color: k.p.onNavSelected,
                  ),
                  label: Text(t.mailShareSchoolInfo, style: k.link),
                ),
              ),
            ],
            if (ask) ...[
              const SizedBox(height: Sp.l),
              Text(
                t.mailSharedWith(siblings.map((s) => s.name).join(', ')),
                style: k.body,
              ),
              const SizedBox(height: Sp.l),
              Text(t.mailMoreQuestion, style: k.cardSection),
              const SizedBox(height: Sp.xs),
              Text(t.mailMoreHint, style: k.meta),
            ],
            const SizedBox(height: Sp.xl),
            OnbButton(
              label: ask
                  ? t.mailMoreNo
                  : ok
                  ? t.done
                  : t.close,
              onPressed: () => Navigator.of(context).pop(false),
            ),
            if (ask) ...[
              const SizedBox(height: Sp.s),
              Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(t.mailMoreYes, style: k.link),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Kopf wie das frühere Prüfen-Blatt: Kreis mit Initiale, „Elternadresse
/// für Lena“ bzw. „Deine Schuladresse“, darunter die Schule.
class _MailSheetHead extends StatelessWidget {
  const _MailSheetHead({required this.kid});

  final MailKid kid;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    return Row(
      children: [
        CircleAvatar(
          radius: Sz.avatar / 2,
          backgroundColor: k.kid(kid.colorIndex).accent,
          child: Text(
            kid.name.isEmpty ? '?' : kid.name[0],
            style: k.avatarLetter,
          ),
        ),
        const SizedBox(width: Sp.m),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                kid.student ? t.mailStudentTitle : t.mailCheckTitle(kid.name),
                style: k.sheetTitle,
              ),
              if (kid.schoolName.isNotEmpty)
                Text(kid.schoolName, style: k.cardMeta),
            ],
          ),
        ),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.icon, required this.text, this.tint});

  final IconData icon;
  final String text;
  final KidTone? tint;

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final ink = tint?.label ?? k.p.ink;
    return Container(
      padding: const EdgeInsets.all(Sp.l),
      decoration: BoxDecoration(
        color: tint?.tint ?? k.p.inset,
        borderRadius: BorderRadius.circular(Rad.panel),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: ink, size: Sz.navIcon),
          const SizedBox(width: Sp.m),
          Expanded(
            child: Text(text, style: k.body.copyWith(color: ink)),
          ),
        ],
      ),
    );
  }
}

/// „Für wen gilt …?“ – Kinder der Gruppe anhaken; null = abgebrochen.
Future<List<MailKid>?> _pickKids(
  BuildContext context,
  List<MailKid> group,
  String address,
) => showModalBottomSheet<List<MailKid>>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  backgroundColor: Kit.of(context).p.card,
  builder: (_) => _PickKids(group: group, address: address),
);

class _PickKids extends StatefulWidget {
  const _PickKids({required this.group, required this.address});

  final List<MailKid> group;
  final String address;

  @override
  State<_PickKids> createState() => _PickKidsState();
}

class _PickKidsState extends State<_PickKids> {
  final _on = <int>{};

  @override
  Widget build(BuildContext context) {
    final k = Kit.of(context);
    final t = context.t;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Sp.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.mailMoreWho(widget.address), style: k.sheetTitle),
            const SizedBox(height: Sp.m),
            for (final kid in widget.group)
              Padding(
                padding: const EdgeInsets.only(bottom: Sp.s),
                child: CheckboxListTile(
                  value: _on.contains(kid.id),
                  onChanged: (v) => setState(
                    () => v == true ? _on.add(kid.id) : _on.remove(kid.id),
                  ),
                  activeColor: k.kid(kid.colorIndex).accent,
                  controlAffinity: ListTileControlAffinity.leading,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Rad.button),
                    side: BorderSide(
                      color: _on.contains(kid.id)
                          ? k.kid(kid.colorIndex).accent
                          : k.p.line,
                    ),
                  ),
                  title: Text(kid.name, style: k.body),
                ),
              ),
            const SizedBox(height: Sp.xs),
            Text(t.mailMoreWhoHint, style: k.meta),
            const SizedBox(height: Sp.l),
            OnbButton(
              label: t.mailMoreApply,
              onPressed: _on.isEmpty
                  ? null
                  : () => Navigator.of(context).pop([
                      for (final kid in widget.group)
                        if (_on.contains(kid.id)) kid,
                    ]),
            ),
          ],
        ),
      ),
    );
  }
}
