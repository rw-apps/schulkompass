import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liblanis/liblanis.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../generated/l10n.dart';
import '../../../utils/logger.dart';
import '../../../utils/mono_text_viewer.dart';
import 'debug_export_presets.dart';

class DebugExport extends ConsumerStatefulWidget {
  const DebugExport({super.key});

  @override
  ConsumerState<DebugExport> createState() => _DebugExportState();
}

class _DebugExportState extends ConsumerState<DebugExport> {
  final Set<DebugExportPresetId> _selected = {};
  bool _exporting = false;

  void _toggle(DebugExportPresetId id, bool? checked) {
    setState(() {
      if (checked ?? false) {
        _selected.add(id);
      } else {
        _selected.remove(id);
      }
    });
  }

  Future<void> _runExport() async {
    final l10n = AppLocalizations.of(context);
    if (_selected.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.debugExportSelectAtLeastOne)));
      return;
    }

    final session = ref.read(sessionProvider).asData?.value;
    if (session == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.debugExportNoSession)));
      return;
    }

    setState(() => _exporting = true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(child: CircularProgressIndicator()),
      ),
    );

    try {
      final report = await runDebugExportPresets(
        ref: ref,
        selected: _selected,
        dio: session.dio,
        session: session,
      );
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => MonoTextViewer(
            report: report,
            title: 'Debug Export Preview',
            fileNameStart: 'lanis_mobile_debug_export',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.debugExport)),
      body: ListView(
        children: [
          ListTile(
            leading: Icon(Icons.warning, color: Colors.red),
            title: Text('UFFGEPASST!'),
            subtitle: Text(
              'Über diese Sektion kannst du Debug-Daten exportieren. Versende diese Daten nur an vertrauenswürdige Entwickler. Lösche die Daten, sobald du sie nicht mehr benötigst. Sie können sensible Informationen enthalten, die die Schule und dich betreffen.',
            ),
          ),
          ListTile(
            leading: Icon(Icons.contact_mail),
            title: Text('Mit wem hast du Kontakt?'),
            subtitle: Text(
              'Debug-Daten können persönliche Inhalte aus dem Schulportal enthalten. Gib sie nur direkt an den Betreuer dieser App weiter – nicht öffentlich (also nicht als GitHub-Issue) und auf keinen Fall an Dritte.',
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text(
              l10n.debugExportSelectPresets,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          for (final preset in debugExportPresets)
            CheckboxListTile(
              value: _selected.contains(preset.id),
              onChanged: _exporting
                  ? null
                  : (value) => _toggle(preset.id, value),
              title: Text(preset.label(l10n)),
              controlAffinity: ListTileControlAffinity.leading,
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: FilledButton.icon(
              onPressed: _exporting ? null : _runExport,
              icon: const Icon(Icons.download),
              label: Text(l10n.debugExportRun),
            ),
          ),
          // Fork (Sicherheitsprüfung 17.10.26): Eigene Anfragen mit der
          // Portal-Sitzung nur in Entwickler-Builds. Ursache: Im Release
          // wären sie ein Hebel für „füg das mal ein“-Betrug.
          if (kDebugMode) const Divider(),
          if (kDebugMode)
            ListTile(
              leading: const Icon(Icons.edit_note),
              title: Text(l10n.debugExportCustomRequest),
              subtitle: Text(l10n.debugExportCustomRequestSubtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: _exporting
                  ? null
                  : () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const DebugExportCustomRequest(),
                        ),
                      );
                    },
            ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

const _maxRedirectDepth = 2;

Future<void> writeDebugExportHeader({
  required MemoryLogger report,
  required WidgetRef ref,
}) async {
  final packageInfo = await PackageInfo.fromPlatform();
  final account = ref.read(activeAccountProvider);
  report.log('START: Debug Export');
  report.log('SCHOOL: ${account?.schoolID} (${account?.schoolName})');
  report.log(
    'PLATFORM: ${Platform.operatingSystem} ${Platform.version} ${Platform.operatingSystemVersion}',
  );
  report.log(
    'APP VERSION: ${packageInfo.appName} ${packageInfo.buildNumber} ${packageInfo.version}',
  );
  report.log('INSTALL STORE: ${packageInfo.installerStore}');
}

/// Fork: Sitzungsprüfung vor den Presets.
///
/// Ursache: Der erste Export (Schule A, Elternkonto, 16.10.26)
/// lieferte in allen elf Presets „Login nötig“ (302 → forward.php, Cookie
/// i=0) — die Sitzung war zum Exportzeitpunkt ungültig, der Export damit
/// wertlos und die Ursache unsichtbar. Diese Prüfung hält fest, OB die
/// Sitzung lebte (Cookie-NAMEN, Keep-Alive-Timer, Probe auf die App-Liste),
/// und meldet sich bei toter Sitzung einmal neu an, damit die Presets danach
/// echte Daten liefern.
///
/// Grenze: Es werden nur Cookie-Namen protokolliert, keine Werte — der Wert
/// von `sid` ist ein Sitzungsschlüssel und gehört nicht in eine Datei, die
/// weitergegeben wird. Ausnahme `i` (Schulnummer, nicht geheim).
Future<void> writeSessionCheck({
  required MemoryLogger report,
  required LanisSession session,
  String phase = 'vor den Presets',
  bool reauthenticate = true,
}) async {
  report.write('============= BEGIN SESSION CHECK ($phase) =============');
  Future<bool> probe(String label) async {
    try {
      final uri = Uri.parse('$sphBase/');
      final cookies = await session.jar.loadForRequest(uri);
      final names = cookies.map((c) => c.name == 'i' ? 'i=${c.value}' : c.name);
      report.log('[$label] Cookies (nur Namen): ${names.join(', ')}');
      report.log(
        '[$label] Keep-Alive-Timer aktiv: ${session.preventLogoutTimer?.isActive ?? false}',
      );
      report.log('[$label] Kontoart: ${session.accountTypeOrNull?.name}');
      final r = await session.dio.get(
        '$sphBase/startseite.php?a=ajax&f=apps',
        options: Options(followRedirects: false, validateStatus: (_) => true),
      );
      var ok = false;
      if (r.statusCode == 200) {
        try {
          final data = r.data is String ? jsonDecode(r.data as String) : r.data;
          ok = data is Map && data['entrys'] is List;
        } catch (_) {}
      }
      report.log(
        '[$label] Probe App-Liste: HTTP ${r.statusCode}'
        '${r.headers.value('location') != null ? ' → ${redactSessionCookies('location: ${r.headers.value('location')}').substring(10)}' : ''}'
        ' → ${ok ? 'ANGEMELDET' : 'NICHT ANGEMELDET'}',
      );
      return ok;
    } catch (e) {
      report.log('[$label] Probe fehlgeschlagen: ${e.runtimeType}');
      return false;
    }
  }

  final alive = await probe('vorher');
  if (!alive && reauthenticate) {
    report.log('Sitzung ungültig → einmalige Neuanmeldung');
    try {
      await session.authenticate(withoutData: true);
      report.log('Neuanmeldung: erfolgreich');
    } catch (e) {
      // Nur der Typ: Meldungstexte könnten Portal-Inhalte enthalten.
      report.log('Neuanmeldung: FEHLER ${e.runtimeType}');
    }
    await probe('nachher');
  }
  report.write('============= END SESSION CHECK ($phase) =============');
  report.write('');
}

void _writeRequestDescription(
  MemoryLogger report,
  DebugExportHttpRequest request,
) {
  report.write('------------- BEGIN REQUEST DESCRIPTION -------------');
  report.log('URL: ${request.url}');
  report.log('Method: ${request.method}');
  report.log('Query Params:\n${request.queryParameters}');
  report.log('Headers:\n${request.headers}');
  report.log('Content-Type: ${request.contentType}');
  report.log('Body:\n${request.data}');
  report.write('------------- END REQUEST DESCRIPTION -------------');
}

/// Schwärzt Sitzungsdaten in einer Kopfzeile des Berichts.
///
/// - Jede Zeile: Wert jedes `sid`-Cookies.
/// - `set-cookie:`/`cookie:`: ALLE Cookie-Werte außer [_cookieKeep] und den
///   Attributen (path, domain …). Ursache (Sicherheitsprüfung 17.10.26):
///   Nur `sid` zu schwärzen ließ SPH-Session-, Moodle- und SSO-Cookies im
///   Klartext.
/// - `location:`: alle Werte der Abfrage (Weiterleitungen tragen Tokens).
///
/// replaceAllMapped statt replaceAll: Dart setzt in replaceAll keine
/// Rückverweise wie `$1` ein (es stünde wörtlich im Text).
String redactSessionCookies(String line) {
  var out = line.replaceAllMapped(
    RegExp(r'(\bsid=)[^;,\s]+', caseSensitive: false),
    (m) => '${m[1]}<geschwaerzt>',
  );
  final lower = out.toLowerCase();
  if (lower.startsWith('set-cookie:') || lower.startsWith('cookie:')) {
    final i = out.indexOf(':');
    final body = out.substring(i + 1).replaceAllMapped(
      RegExp(r'(^\s*|[;,]\s*)([^=;,\s]+)=([^;,]*)'),
      (m) {
        final name = m[2]!;
        final keep =
            _cookieKeep.contains(name.toLowerCase()) ||
            _cookieAttributes.contains(name.toLowerCase());
        return keep ? m[0]! : '${m[1]}$name=<geschwaerzt>';
      },
    );
    out = '${out.substring(0, i + 1)}$body';
  } else if (lower.startsWith('location:')) {
    out = out.replaceAllMapped(
      RegExp(r'([?&][^=&\s]+=)[^&\s]*'),
      (m) => '${m[1]}<geschwaerzt>',
    );
  }
  return out;
}

/// Cookies ohne Geheimnis: `i` ist die Schulnummer.
const _cookieKeep = {'i'};
const _cookieAttributes = {'path', 'domain', 'expires', 'max-age', 'samesite'};

void _writeResponse(MemoryLogger report, Response<dynamic> response) {
  report.write('------------- BEGIN RESPONSE -------------');
  report.log('Status Code: ${response.statusCode} (${response.statusMessage})');
  report.write('-------- BEGIN HEADER --------');
  for (final key in response.headers.map.keys) {
    // Fork: Sitzungsschlüssel schwärzen. Ursache: Export vom 16.10.26 09:54
    // enthielt den vom Dateispeicher neu gesetzten sid im Klartext
    // (Set-Cookie-Kopf). Grenze: nur der Wert; dass ein sid gesetzt wurde,
    // bleibt sichtbar — genau das brauchte die Fehlersuche.
    report.write(redactSessionCookies('$key: ${response.headers.value(key)}'));
  }
  report.write('-------- END HEADER --------');
  report.write('-------- BEGIN BODY --------');
  final data = response.data;
  if (data is String) {
    report.write(data);
  } else if (data is Map || data is List) {
    report.write(jsonEncode(data));
  } else {
    report.write(data?.toString() ?? '');
  }
  report.write('-------- END BODY --------');
  report.write('------------- END RESPONSE -------------');
}

String? _responseBodyAsString(Response<dynamic> response) {
  final data = response.data;
  if (data is String) return data;
  if (data is Map || data is List) return jsonEncode(data);
  return data?.toString();
}

String? _resolveRedirectLocation(String currentUrl, String location) {
  final trimmed = location.trim();
  if (trimmed.isEmpty) return null;
  final absolute = Uri.tryParse(trimmed);
  if (absolute != null && absolute.hasScheme) {
    return absolute.toString();
  }
  final base = Uri.parse(currentUrl);
  return base.resolve(trimmed).toString();
}

Future<Response<dynamic>> _executeRequest(
  Dio dio,
  DebugExportHttpRequest request,
) {
  return dio.request(
    request.url,
    options: Options(
      method: request.method,
      headers: request.headers,
      contentType: request.contentType,
      followRedirects: false,
      validateStatus: (_) => true,
    ),
    data: request.data,
    queryParameters: request.queryParameters,
  );
}

/// Runs [request], logging each hop. Follows HTTP 302 `Location` up to
/// [_maxRedirectDepth] times (follow-up requests are GET without body).
/// Returns the final response body as a string when available.
Future<String?> appendRequestSection({
  required MemoryLogger report,
  required String sectionName,
  required Dio dio,
  required DebugExportHttpRequest request,
  String? note,
}) async {
  report.write('============= BEGIN PRESET: $sectionName =============');
  if (note != null) {
    report.log(note);
  }

  String? finalBody;
  try {
    var current = request;
    var hop = 0;

    while (true) {
      if (hop > 0) {
        report.write('------------- REDIRECT HOP $hop -------------');
      }
      _writeRequestDescription(report, current);
      final response = await _executeRequest(dio, current);
      _writeResponse(report, response);
      finalBody = _responseBodyAsString(response);

      if (response.statusCode != 302 || hop >= _maxRedirectDepth) {
        if (response.statusCode == 302 && hop >= _maxRedirectDepth) {
          report.log(
            'Stopped following redirects (max depth $_maxRedirectDepth).',
          );
        }
        break;
      }

      final location = response.headers.value('location');
      if (location == null || location.trim().isEmpty) {
        report.log('HTTP 302 without Location header; not following.');
        break;
      }

      final nextUrl = _resolveRedirectLocation(current.url, location);
      if (nextUrl == null) {
        report.log(
          'Could not resolve ${redactSessionCookies('location: $location')}',
        );
        break;
      }

      hop += 1;
      report.log(
        'Following 302 Location -> $nextUrl (hop $hop/$_maxRedirectDepth)',
      );
      current = DebugExportHttpRequest(
        method: 'GET',
        url: nextUrl,
        headers: current.headers,
      );
    }
  } catch (e, stackTrace) {
    report.log('----- AN ERROR OCCURRED WHILE CREATING THIS SECTION -----');
    report.write(e.toString());
    report.write(stackTrace.toString());
  }
  report.write('============= END PRESET: $sectionName =============');
  report.write('');
  return finalBody;
}

/// Teilt die gewählten Presets in abfragbare und übersprungene.
///
/// Ursache und Beleg bei [DebugExportPreset.modulePhp]: Ein Modul, das die
/// Schule nicht führt, beendet die Anmeldung. Grenze: Ist die App-Liste leer
/// (keine Sitzung), wird nichts gefiltert — dann gibt es nichts zu verlieren.
({List<DebugExportPreset> kept, List<DebugExportPreset> skipped})
filterPresetsForSchool({
  required Set<DebugExportPresetId> selected,
  required List<dynamic> travelMenu,
}) {
  final modules = <String>{
    for (final e in travelMenu)
      if (e is Map && e['link'] is String)
        (e['link'] as String).split('?').first,
  };
  final kept = <DebugExportPreset>[];
  final skipped = <DebugExportPreset>[];
  for (final p in debugExportPresets) {
    if (!selected.contains(p.id)) continue;
    final ok =
        p.modulePhp == null || modules.isEmpty || modules.contains(p.modulePhp);
    (ok ? kept : skipped).add(p);
  }
  return (kept: kept, skipped: skipped);
}

Future<String> runDebugExportPresets({
  required WidgetRef ref,
  required Set<DebugExportPresetId> selected,
  required Dio dio,
  LanisSession? session,
}) async {
  final report = MemoryLogger();
  await writeDebugExportHeader(report: report, ref: ref);
  report.log('SELECTED PRESETS: ${selected.map((e) => e.name).join(', ')}');
  report.write('');
  if (session != null) {
    await writeSessionCheck(report: report, session: session);
  }

  // Fork: nur freigeschaltete Module (s. filterPresetsForSchool).
  final filtered = filterPresetsForSchool(
    selected: selected,
    travelMenu: session?.travelMenu ?? const [],
  );
  for (final p in filtered.skipped) {
    report.log(
      'ÜBERSPRUNGEN: ${p.id.name} (${p.modulePhp} ist an dieser Schule nicht '
      'freigeschaltet; der Aufruf würde abmelden)',
    );
  }
  final selectedPresets = filtered.kept;

  final ctx = DebugExportPresetContext();
  final needsSubstitutionHtml = selectedPresets.any(
    (p) => p.needsSubstitutionHtml,
  );
  final wantsSubstMain = selectedPresets.any(
    (p) => p.id == DebugExportPresetId.substitutionsMain,
  );

  // Fetch substitutions main once when any selected preset needs its HTML.
  if (needsSubstitutionHtml) {
    final sectionName = wantsSubstMain
        ? DebugExportPresetId.substitutionsMain.name
        : '${DebugExportPresetId.substitutionsMain.name} (for AJAX dates)';
    final note = wantsSubstMain
        ? null
        : 'Fetched substitutions main page to discover plan dates '
              '(main-page preset was not selected).';
    ctx.substitutionsHtml = await appendRequestSection(
      report: report,
      sectionName: sectionName,
      dio: dio,
      request: substitutionsMainRequest(),
      note: note,
    );
  }

  for (final preset in selectedPresets) {
    // Already executed above when needsSubstitutionHtml is true.
    if (preset.id == DebugExportPresetId.substitutionsMain) continue;

    final sections = preset.buildSections(ctx);
    // Fork: Presets, die auf eine frühere Antwort bauen (Kursseiten, Stundenplan
    // je Kind), ergeben ohne sie nichts – sonst stand im Export nur der Name
    // ohne Grund (Prüfung 05.11.26).
    if (sections.isEmpty &&
        (preset.id == DebugExportPresetId.lessonsCourseDetail ||
            preset.id == DebugExportPresetId.timetableKids)) {
      report.log(
        'SKIPPED ${preset.id.name}: no input from lessonsStudent '
        '(not selected, page unreadable or no data-pupil)',
      );
    }
    if (sections.isEmpty && preset.id == DebugExportPresetId.timetableTeacher) {
      report.log(
        'SKIPPED ${preset.id.name}: no links from timetable '
        '(not selected, page unreadable or no teacher overview)',
      );
    }
    for (final section in sections) {
      final body = await appendRequestSection(
        report: report,
        sectionName: section.name,
        dio: dio,
        request: section.request,
        note: section.note,
      );
      // Fork: Übersichten merken für lessonsCourseDetail, timetableKids,
      // timetableTeacher und substitutionsTeacher (laufen danach, da
      // debugExportPresets die Reihenfolge vorgibt).
      if (preset.id == DebugExportPresetId.lessonsStudent) {
        ctx.lessonsHtml = body;
      }
      if (preset.id == DebugExportPresetId.dataStorage) {
        ctx.dataStorageHtml = body;
      }
      if (preset.id == DebugExportPresetId.timetable) {
        ctx.timetableHtml = body;
      }
      if (preset.id == DebugExportPresetId.lessonsTeacher) {
        ctx.lessonsTeacherHtml = body;
      }
    }
  }

  // Fork: zweite Probe ohne Neuanmeldung. Ursache: Im Export vom 16.10.26
  // starb die Sitzung MITTEN in den Presets (nach dateispeicher.php); erst
  // eine Probe am Ende zeigt, ob sie die ganze Runde überlebt hat.
  if (session != null) {
    await writeSessionCheck(
      report: report,
      session: session,
      phase: 'nach den Presets',
      reauthenticate: false,
    );
  }

  report.log('END: Debug Export');
  return report.logs.toString();
}

class DebugExportCustomRequest extends ConsumerStatefulWidget {
  const DebugExportCustomRequest({super.key});

  @override
  ConsumerState<DebugExportCustomRequest> createState() =>
      _DebugExportCustomRequestState();
}

class _DebugExportCustomRequestState
    extends ConsumerState<DebugExportCustomRequest> {
  final GlobalKey<FormState> formKey = GlobalKey<FormState>();

  final TextEditingController urlController = TextEditingController();
  final TextEditingController methodController = TextEditingController();
  final TextEditingController bodyController = TextEditingController();
  final TextEditingController headersController = TextEditingController();
  final TextEditingController queryParamsController = TextEditingController();
  bool authenticated = true;

  @override
  void initState() {
    super.initState();
    methodController.text = 'GET';
  }

  @override
  void dispose() {
    urlController.dispose();
    methodController.dispose();
    bodyController.dispose();
    headersController.dispose();
    queryParamsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.debugExportCustomRequest)),
      body: ListView(
        children: [
          Form(
            key: formKey,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8.0),
              child: Column(
                spacing: 8.0,
                children: [
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    decoration: const InputDecoration(
                      labelText: 'HTTP Method',
                      border: OutlineInputBorder(),
                    ),
                    initialValue: 'GET',
                    items: ['GET', 'POST', 'PUT', 'DELETE', 'PATCH']
                        .map(
                          (method) => DropdownMenuItem(
                            value: method,
                            child: Text(method),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      methodController.text = value ?? 'GET';
                    },
                  ),
                  TextFormField(
                    controller: urlController,
                    decoration: const InputDecoration(
                      labelText: 'URL',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Please enter a URL';
                      }
                      return null;
                    },
                  ),
                  TextFormField(
                    controller: headersController,
                    decoration: const InputDecoration(
                      labelText: 'Headers (JSON: { "key": "value" })',
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 2,
                  ),
                  TextFormField(
                    controller: queryParamsController,
                    decoration: const InputDecoration(
                      labelText: 'Query Params (JSON: { "key": "value" })',
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 2,
                  ),
                  TextFormField(
                    controller: bodyController,
                    decoration: const InputDecoration(
                      labelText: 'Body (for POST/PUT/PATCH)',
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 4,
                  ),
                  CheckboxListTile(
                    value: authenticated,
                    onChanged: (bool? value) {
                      setState(() {
                        authenticated = value ?? true;
                      });
                    },
                    title: const Text('Authenticated Request'),
                  ),
                  ElevatedButton(
                    onPressed: () async {
                      if (formKey.currentState?.validate() ?? false) {
                        final report = await createCustomDebugExport(
                          ref: ref,
                          url: urlController.text,
                          httpMethod: methodController.text,
                          body: bodyController.text,
                          headersJson: headersController.text,
                          queryJson: queryParamsController.text,
                          authenticated: authenticated,
                        );
                        if (context.mounted) {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) => MonoTextViewer(
                                report: report,
                                title: 'Debug Export Preview',
                                fileNameStart: 'lanis_mobile_debug_export',
                              ),
                            ),
                          );
                        }
                      }
                    },
                    child: Text(l10n.debugExportRun),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<String> createCustomDebugExport({
  required WidgetRef ref,
  required String url,
  required String httpMethod,
  required String body,
  required String headersJson,
  required String queryJson,
  required bool authenticated,
}) async {
  final report = MemoryLogger();
  await writeDebugExportHeader(report: report, ref: ref);

  final session = ref.read(sessionProvider).asData?.value;
  final headers = headersJson.isNotEmpty
      ? Map<String, dynamic>.from(
          jsonDecode(headersJson),
        ).map((k, v) => MapEntry(k, v.toString()))
      : <String, String>{};
  final query = queryJson.isNotEmpty
      ? Map<String, dynamic>.from(jsonDecode(queryJson))
      : null;
  Object? data;
  if (body.isNotEmpty) {
    data = jsonDecode(body);
  }

  await appendRequestSection(
    report: report,
    sectionName: 'customRequest',
    dio: authenticated && session != null ? session.dio : Dio(),
    request: DebugExportHttpRequest(
      method: httpMethod,
      url: url,
      queryParameters: query,
      data: data,
      headers: headers,
      contentType: 'application/json',
    ),
  );

  report.log('END: Debug Export');
  return report.logs.toString();
}
