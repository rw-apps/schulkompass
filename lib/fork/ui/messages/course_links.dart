import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../courses/course_detail_model.dart' show subjectIconFor;
import '../kit.dart';

/// „Zum Kurs Englisch“ fest unter der Kopfzeile einer Unterhaltung
/// (Wunsch 09.12.26): Lehrkräfte schreiben oft „im Eintrag zur gestrigen
/// Stunde“ – ohne Weg dorthin suchte man den Kurs selbst. Je Kurs der
/// absendenden Lehrkraft eine Zeile (coursesOfTeacher in
/// live_courses_page.dart). Leer = nichts.
class CourseLinks extends StatelessWidget {
  const CourseLinks({super.key, required this.courses});

  final List<(String title, VoidCallback open)> courses;

  @override
  Widget build(BuildContext context) {
    if (courses.isEmpty) return const SizedBox.shrink();
    final k = Kit.of(context);
    final t = context.t;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Sp.m, Sp.s, Sp.m, 0),
      child: Column(
        children: [
          for (final (title, open) in courses)
            Padding(
              padding: const EdgeInsets.only(bottom: Sp.xs),
              child: Material(
                color: k.p.card,
                borderRadius: BorderRadius.circular(Rad.row),
                child: InkWell(
                  borderRadius: BorderRadius.circular(Rad.row),
                  onTap: open,
                  // Mindestens 48 dp Tippfläche (Nachprüfung 09.12.26).
                  child: Container(
                    constraints: const BoxConstraints(
                      minHeight: kMinInteractiveDimension,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: Sp.m),
                    child: Row(
                      children: [
                        Icon(
                          subjectIconFor(title),
                          size: Sz.navIcon,
                          color: k.p.muted,
                        ),
                        const SizedBox(width: Sp.s),
                        Expanded(
                          child: Text(
                            t.toCourse(title),
                            style: k.link,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Icon(Icons.chevron_right, color: k.p.muted),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
