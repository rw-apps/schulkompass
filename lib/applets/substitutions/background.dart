import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:liblanis/liblanis.dart';

import '../../background_service.dart';
import 'package:lanis/l10n/account_type_ui.dart';
import 'package:lanis/fork/l10n/l10n.dart';
import 'package:lanis/fork/ui/language.dart' show languageKey;
import 'package:lanis/utils/applet_settings.dart';

Future<void> substitutionsBackgroundTask(
  ProviderContainer container,
  AccountType accountType,
  BackgroundTaskToolkit tools,
) async {
  final vPlan = await container.read(substitutionsParserProvider).getHome();
  List<Substitution> allSubstitutions = vPlan.allSubstitutions;
  String messageBody = "";
  final lang = _language(container);

  for (final entry in allSubstitutions) {
    final time =
        "${weekDayGer(entry.tag, lang)} ${entry.stunde.replaceAll(" - ", "/")}";
    final type = entry.art ?? "";
    final subject = entry.fach ?? "";
    final teacher = entry.lehrer ?? "";
    final classInfo = entry.klasse ?? "";

    final entryText = [
      time,
      type,
      subject,
      teacher,
      classInfo,
    ].where((e) => e.isNotEmpty).join(" - ");

    messageBody += "$entryText\n";
  }

  if (messageBody.isEmpty) {
    return;
  }

  await tools.sendMessage(
    title: forkL10nFor(lang).substitutionEntries(allSubstitutions.length),
    message: messageBody,
    id: 0,
    importance: Importance.defaultImportance,
    avoidDuplicateSending: true,
  );
}

/// Wochentag kurz in [lang] (Fork; vorher fest Deutsch).
String weekDayGer(String dateString, [String lang = 'de']) {
  final inputFormat = DateFormat('dd.MM.yyyy');
  final dateTime = inputFormat.parse(dateString);
  return DateFormat('E', lang).format(dateTime);
}

/// Sprache wie in der App (Einstellungen → Darstellung → Sprache), wie
/// notify_task.dart. Ursache (Prüfung 07.12.26): Titel und Wochentag dieser
/// Lanis-Meldung waren fest deutsch.
String _language(ProviderContainer container) {
  String? chosen;
  try {
    chosen = container
        .read(sharedOverAccountSettingsProvider)
        .getString(languageKey);
  } catch (_) {}
  return resolveLanguage(
    chosen,
    PlatformDispatcher.instance.locale.languageCode,
  );
}
