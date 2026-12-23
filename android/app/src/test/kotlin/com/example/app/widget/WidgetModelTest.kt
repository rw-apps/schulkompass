package com.example.app.widget

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate
import java.time.LocalDateTime

/**
 * Regeln des Startbildschirm-Widgets, Entwurf 10 (Abnahme 30.10.26), ohne
 * Android: Datei Version 3, gezeigter Tag, Zeitraum-Text, Symbole, Größen,
 * Auswahl je Widget, „veraltet“, Wecker. Erfundene Kinder (Jonas, Lena, Mia,
 * Tom) und erfundene Zeiten.
 */
class WidgetModelTest {
    // Montag, 2.11.2026.
    private val mon = LocalDate.of(2026, 11, 2)
    private fun at(h: Int, m: Int = 0, d: LocalDate = mon) = d.atTime(h, m)

    private val labels = """
        "labels": {"today": "HEUTE",
          "weekdaysLong": ["MONTAG","DIENSTAG","MITTWOCH","DONNERSTAG","FREITAG","SAMSTAG","SONNTAG"],
          "weekdays": ["Mo","Di","Mi","Do","Fr","Sa","So"],
          "from": "ab %s", "until": "bis %s", "range": "%1${'$'}s–%2${'$'}s", "slot": "%s Std.",
          "off": "frei", "sick": "krank", "lateShort": "verspätet", "stale": "Stand %s", "staleText": "App öffnen",
          "exam": "Arbeit", "homework": "Aufgaben", "homeworkN": ["1 Aufgabe", "%d Aufgaben"],
          "meal": "Essen", "mealOrder": "Essen bestellen", "balance": "Guthaben aufladen",
          "sub": "Vertretung", "subAt": "Vertretung %s", "room": "Raum", "roomAt": "Raum %s",
          "more": "+%d nach Plan",
          "cdCancel": "Ausfall", "cdExam": "Arbeit", "cdHomework": "Hausaufgaben", "cdMeal": "Essen",
          "cdSub": "Vertretung", "cdRoom": "Raumwechsel",
          "configTitle": "Kinder im Widget", "configAll": "Alle Kinder", "configOk": "Fertig"}
    """

    /** Schultag mit Uhrzeiten; Abweichungen über die Parameter. */
    private fun day(
        date: LocalDate,
        start: String = "08:00",
        end: String = "13:45",
        planStart: String = "08:00",
        planEnd: String = "13:45",
        mid: String = "",
        subs: String = "",
        rooms: String = "",
        allOff: Boolean = false,
    ): String {
        val times = if (allOff) "" else """"start": "$start", "end": "$end", """
        return """{"date": "$date", "timed": true, $times "planStart": "$planStart", "planEnd": "$planEnd",
            "startSlot": "1.", "endSlot": "6.", "planStartSlot": "1.", "planEndSlot": "6.",
            "allOff": $allOff, "mid": [$mid], "subs": [$subs], "rooms": [$rooms], "free": null}"""
    }

    /** Schultag ohne Uhrzeiten (nur Stunden). */
    private fun untimed(date: LocalDate, startSlot: String = "1.", endSlot: String = "6.") =
        """{"date": "$date", "timed": false, "startSlot": "$startSlot", "endSlot": "$endSlot",
            "planStartSlot": "1.", "planEndSlot": "6.", "allOff": false, "mid": [], "subs": [], "rooms": [], "free": null}"""

    private fun free(date: LocalDate, text: String) =
        """{"date": "$date", "timed": true, "allOff": false, "mid": [], "subs": [], "rooms": [], "free": "$text"}"""

    private fun kid(
        account: Int,
        name: String,
        days: String,
        own: Boolean = false,
        shown: Boolean = true,
        stand: String = "2026-11-02T06:30:00.000",
        hwDue: String = "",
        exams: String = "",
        mealOpen: String = "",
        lowBalance: Boolean = false,
    ) = """{"account": $account, "name": "$name", "color": ${account % 4}, "stand": "$stand", "own": $own,
        "shown": $shown, "days": [$days], "hwDue": [$hwDue], "exams": [$exams], "mealOpen": [$mealOpen],
        "lowBalance": $lowBalance}"""

    private fun file(vararg kids: String) =
        """{"v": 3, "generatedAt": "2026-11-02T06:30:00.000", "kids": [${kids.joinToString(",")}], $labels}"""

    private fun one(k: String): Pair<Kid, Labels> {
        val p = WidgetModel.parse(file(k))!!
        return p.kids[0] to p.labels
    }

    private fun view(k: String, now: LocalDateTime): KidView {
        val (kid, l) = one(k)
        return WidgetModel.view(kid, now, l)
    }

    private val tue = mon.plusDays(1)

    // ---- Datei ------------------------------------------------------------------

    @Test
    fun liestVersion3UndVerwirftAndere() {
        val p = WidgetModel.parse(file(kid(12, "Jonas", day(mon), own = true, hwDue = "\"$mon\"")))
        assertNotNull(p)
        val k = p!!.kids[0]
        assertEquals(12, k.account)
        assertTrue(k.own)
        assertEquals(1, k.days.size)
        assertNull(k.days[0].free)
        assertEquals(listOf(mon), k.hwDue)
        assertEquals("HEUTE", p.labels.today)
        // Version 2 (Entwurf 5) und Kaputtes → null (no_data).
        assertNull(WidgetModel.parse("""{"v": 2, "kids": [], "labels": {}}"""))
        assertNull(WidgetModel.parse("""{"kids": []}"""))
        assertNull(WidgetModel.parse("kein json"))
        assertNull(WidgetModel.parse(null))
    }

    // ---- Punkt 1: Tagwahl ----------------------------------------------------------

    @Test
    fun heuteSolangeDerUnterrichtLaeuft() {
        val (k, _) = one(kid(1, "Jonas", day(mon) + "," + day(tue)))
        assertEquals(mon, WidgetModel.shownDay(k, at(9))?.date)
        assertEquals(mon, WidgetModel.shownDay(k, at(13, 44))?.date)
        // Ab dem tatsächlichen Ende: nächster Schultag.
        assertEquals(tue, WidgetModel.shownDay(k, at(13, 45))?.date)
    }

    @Test
    fun tatsaechlichesEndeZaehltNichtDasGeplante() {
        val (k, _) = one(kid(1, "Jonas", day(mon, end = "11:20") + "," + day(tue)))
        assertEquals(tue, WidgetModel.shownDay(k, at(12))?.date)
    }

    @Test
    fun ganzFreiZaehltBis17Uhr() {
        val (k, _) = one(kid(1, "Lena", day(mon, allOff = true) + "," + day(tue)))
        assertEquals(mon, WidgetModel.shownDay(k, at(16, 59))?.date)
        assertEquals(tue, WidgetModel.shownDay(k, at(17))?.date)
    }

    @Test
    fun ohneUhrzeitenBis17Uhr() {
        val (k, _) = one(kid(1, "Tom", untimed(mon) + "," + untimed(tue)))
        assertEquals(mon, WidgetModel.shownDay(k, at(16))?.date)
        assertEquals(tue, WidgetModel.shownDay(k, at(17, 30))?.date)
    }

    @Test
    fun wochenendeZeigtMontag() {
        val sat = LocalDate.of(2026, 10, 31)
        val (k, l) = one(kid(1, "Mia", day(mon), stand = "2026-10-31T10:00:00.000"))
        val now = sat.atTime(10, 0)
        assertEquals(mon, WidgetModel.shownDay(k, now)?.date)
        val v = WidgetModel.view(k, now, l)
        assertEquals("MONTAG", WidgetModel.dayTag(listOf(v), sat, l))
    }

    @Test
    fun ferienTextStattZeitraum() {
        val fri = LocalDate.of(2026, 10, 30)
        // Wie die App schreibt: jeder Werktag der Ferien steht als frei darin.
        val days = (listOf(fri) + (0L..4L).map { mon.plusDays(it) })
            .joinToString(",") { free(it, "Herbstferien bis Fr 6.11.") } + "," + day(LocalDate.of(2026, 11, 9))
        val v = view(kid(1, "Jonas", days, stand = "2026-10-30T10:00:00.000"), fri.atTime(10, 0))
        // Der Schultag liegt zehn Tage entfernt: Die Marke nennt heute.
        assertEquals(fri, v.day)
        assertEquals(When("Herbstferien bis Fr 6.11.", red = false, busy = false, mid = "", free = true), v.time)
        assertFalse(v.stale)
    }

    /** 22.12.26: abends vor drei Wochen Ferien, mittendrin und kurz vor Schluss. */
    @Test
    fun langeFerien() {
        val text = "Ferien bis Di 12.1."
        val back = LocalDate.of(2027, 1, 13)
        fun file(from: LocalDate) = (0L..7L).map { from.plusDays(it) }
            .filter { it.dayOfWeek.value <= 5 && it.isBefore(back) }
            .map { if (it == LocalDate.of(2026, 12, 22)) day(it) else free(it, text) }
            .plus(day(back)).joinToString(",")
        fun at(d: LocalDate, h: Int) = kid(1, "Jonas", file(d), stand = "${d}T08:00:00.000") to d.atTime(h, 0)
        val l = one(kid(1, "Jonas", day(mon))).second

        // Vormittags am letzten Schultag: ganz normal heute.
        val (k0, n0) = at(LocalDate.of(2026, 12, 22), 10)
        assertEquals("HEUTE", WidgetModel.dayTag(listOf(view(k0, n0)), n0.toLocalDate(), l))
        // Abends: morgen (Mittwoch, 23.12.) beginnen die Ferien – nicht der
        // Plan vom Mittwoch in drei Wochen.
        val (k1, n1) = at(LocalDate.of(2026, 12, 22), 21)
        val v1 = view(k1, n1)
        assertEquals(LocalDate.of(2026, 12, 23), v1.day)
        assertEquals(text, v1.time.text)
        // Mittendrin: heute, nicht veraltet; Vorschau drei freie Tage.
        val (k2, n2) = at(LocalDate.of(2026, 12, 28), 10)
        val v2 = view(k2, n2)
        assertFalse(v2.stale)
        assertEquals("HEUTE", WidgetModel.dayTag(listOf(v2), n2.toLocalDate(), l))
        assertEquals(text, v2.time.text)
        val one = one(k2).first
        assertEquals(listOf("Mo", "Di", "Mi"), WidgetModel.daysFor(one, n2, l).map { it.label })
        assertTrue(WidgetModel.daysFor(one, n2, l).all { it.free == "frei" })
        // Letzter Ferientag abends: wieder der Schultag in der Vorschau.
        val (k3, n3) = at(LocalDate.of(2027, 1, 12), 20)
        assertEquals(back, view(k3, n3).day)
    }

    /** Nachprüfung 22.12.26: Abstand allein macht keine Ferien; Grenze sechs/sieben Tage. */
    @Test
    fun ferientagNurOhneSchultagDazwischen() {
        // Unterricht nur donnerstags: Pfingstmontag dazwischen ist keine Ferienwoche.
        val thu = LocalDate.of(2027, 5, 13)
        val days = day(thu) + "," + free(thu.plusDays(4), "Pfingstmontag bis Mo. 17.5.") + "," + day(thu.plusDays(7))
        val v = view(kid(1, "Jonas", days, stand = "2027-05-13T15:00:00.000"), thu.atTime(18, 0))
        assertEquals(thu.plusDays(7), v.day)
        assertEquals("08:00–13:45", v.time.text)
        // Ferien: an jedem Ferientag heute, sieben wie sechs Tage vor Schulbeginn (Entscheidung 22.12.26).
        val text = "Ferien bis Di. 12.1."
        val back = LocalDate.of(2027, 1, 13)
        fun file(from: LocalDate) = generateSequence(from) { it.plusDays(1) }.takeWhile { it.isBefore(back) }
            .filter { it.dayOfWeek.value <= 5 }.map { free(it, text) }.plus(day(back)).joinToString(",")
        val wed = back.minusDays(7)
        val seven = view(kid(1, "Jonas", file(wed), stand = "${wed}T08:00:00.000"), wed.atTime(10, 0))
        assertEquals(wed, seven.day)
        val six = view(kid(1, "Jonas", file(wed.plusDays(1)), stand = "${wed.plusDays(1)}T08:00:00.000"), wed.plusDays(1).atTime(10, 0))
        assertEquals(wed.plusDays(1), six.day)
        assertEquals(text, six.time.text)
    }

    /** Entscheidung 22.12.26: freie Tage zeigen „HEUTE“, am letzten ab 17 Uhr den Schultag mit Uhrzeiten. */
    @Test
    fun heuteAnFreienTagen() {
        val l = one(kid(1, "Jonas", day(mon))).second
        // Einzelner Studientag am Mittwoch, Donnerstag Schule.
        val wed = mon.plusDays(2)
        val study = free(wed, "Studientag bis Mi. 4.11.") + "," + day(wed.plusDays(1))
        fun at(h: Int) =
            view(kid(1, "Jonas", study, stand = "${wed}T07:00:00.000", exams = "\"${wed.plusDays(1)}\""), wed.atTime(h, 0))
        val noon = at(12)
        assertEquals("HEUTE", WidgetModel.dayTag(listOf(noon), wed, l))
        assertEquals("Studientag bis Mi. 4.11.", noon.time.text)
        // Die Arbeit vom Donnerstag leuchtet nicht unter „HEUTE“.
        assertFalse(noon.slots.first { it.signal == Signal.EXAM }.on)
        val eve = at(17)
        assertEquals("DONNERSTAG", WidgetModel.dayTag(listOf(eve), wed, l))
        assertEquals("08:00–13:45", eve.time.text)
        assertTrue(eve.slots.first { it.signal == Signal.EXAM }.on)
        // Sonntagabend, Montag ist (als letzter Tag) frei: weiter der freie Tag.
        val sun = mon.minusDays(1)
        val file = free(mon, "Pfingstmontag bis Mo. 2.11.") + "," + day(tue)
        val v = view(kid(1, "Jonas", file, stand = "${sun}T18:00:00.000"), sun.atTime(19, 0))
        assertEquals(sun, v.day)
        assertEquals("Pfingstmontag bis Mo. 2.11.", v.time.text)
        // Vorschau beginnt beim freien Tag.
        val (k, _) = one(kid(1, "Jonas", file, stand = "${sun}T18:00:00.000"))
        assertEquals(listOf("frei", null), WidgetModel.daysFor(k, sun.atTime(19, 0), l).map { it.free })
    }

    /**
     * 23.12.26 (Bildschirmfoto: „Ferien bis Di. …“ abgeschnitten neben fünf
     * blassen Symbolen): an freien Tagen nur leuchtende Symbole, Kurzform
     * für das Raster, und eine gemeinsame Zeile, wenn alle gleich frei sind.
     */
    @Test
    fun ferienOhneBlasseSymbole() {
        val text = "Ferien bis Di. 12.1."
        val d = LocalDate.of(2026, 12, 28)
        val back = LocalDate.of(2027, 1, 13)
        fun freeDay(x: LocalDate, t: String = text) =
            """{"date": "$x", "free": "$t", "freeShort": "bis 12.1."}"""
        fun days(t: String = text) = (0L..3L).joinToString(",") { freeDay(d.plusDays(it), t) } + "," + day(back)
        val now = d.atTime(10, 0)
        val stand = "${d}T08:00:00.000"
        val p = WidgetModel.parse(
            file(
                kid(1, "Mareike", days(), stand = stand),
                kid(2, "Manuel", days(), stand = stand),
                kid(3, "Lena", days(), stand = stand, lowBalance = true),
                kid(4, "Tom", days("Ferien bis Mi. 13.1."), stand = stand),
            ),
        )!!
        val l = p.labels
        val (mareike, manuel, lena, tom) = p.kids.map { WidgetModel.view(it, now, l) }
        // Frei: Kurzform, keine blassen Symbole.
        assertTrue(mareike.time.free)
        assertEquals("bis 12.1.", mareike.time.short)
        assertEquals(5, mareike.slots.size)
        assertTrue(WidgetModel.shownSlots(mareike).isEmpty())
        // Knappes Guthaben leuchtet weiter – nur dieses Symbol bleibt.
        assertEquals(listOf(Signal.MEAL), WidgetModel.shownSlots(lena).map { it.signal })
        // Alle gleich frei, nichts leuchtet: eine gemeinsame Zeile.
        assertEquals(text, WidgetModel.breakText(listOf(mareike, manuel)))
        assertEquals(text, WidgetModel.breakText(listOf(mareike)))
        // Ein Symbol leuchtet oder ein Kind hat andere Ferien: Zeilen je Kind.
        assertNull(WidgetModel.breakText(listOf(mareike, lena)))
        assertNull(WidgetModel.breakText(listOf(mareike, tom)))
        assertNull(WidgetModel.breakText(emptyList()))
        // Schultag: feste Reihe mit allen fünf, keine Ferienzeile.
        val school = view(kid(1, "Mareike", day(mon)), at(7))
        assertFalse(school.time.free)
        assertEquals(5, WidgetModel.shownSlots(school).size)
        assertNull(WidgetModel.breakText(listOf(school)))
        // Veraltet (Abruf älter als 36 h): „Stand …“ statt der Ferienzeile.
        val old = WidgetModel.view(p.kids[0], d.plusDays(2).atTime(10, 0), l)
        assertTrue(old.stale)
        assertNull(WidgetModel.breakText(listOf(old)))
        // Datei ohne Kurzform (vor 5.8): leer, das Raster zeigt den ganzen Text.
        val before = view(kid(1, "Mareike", free(d, text) + "," + day(back), stand = stand), now)
        assertTrue(before.time.free)
        assertEquals("", before.time.short)
    }

    /** 22.12.26: Schultag ohne bekannten Plan (neues Schuljahr) – Text statt Zeiten, nicht veraltet. */
    @Test
    fun stundenplanFolgt() {
        val text = "Ferien bis Fr. 6.8."
        val fri = LocalDate.of(2027, 8, 6)
        val back = LocalDate.of(2027, 8, 9)
        fun note(d: LocalDate) = """{"date": "$d", "note": "Stundenplan folgt"}"""
        val file = free(fri, text) + "," + note(back) + "," + note(back.plusDays(1))
        fun at(d: LocalDate, h: Int) = view(kid(1, "Jonas", file, stand = "${d}T08:00:00.000"), d.atTime(h, 0))
        assertEquals(text, at(fri, 10).time.text)
        for (v in listOf(at(fri, 18), at(fri.plusDays(1), 10), at(back, 7))) {
            assertEquals(back, v.day)
            assertEquals("Stundenplan folgt", v.time.text)
            assertFalse(v.stale)
            assertFalse(v.time.red)
        }
        // Tage ohne „note“ lesen wie bisher.
        assertNull(one(kid(1, "Jonas", day(mon))).first.days[0].note)
    }

    /** Durchlauf 22.12.26: Wochenende in den Ferien nennt die Ferien, ein normales nicht. */
    @Test
    fun ferienAmWochenende() {
        val text = "Ferien bis Di. 12.1."
        val sat = LocalDate.of(2027, 1, 9)
        val wed = LocalDate.of(2027, 1, 13)
        val days = free(sat.plusDays(2), text) + "," + free(sat.plusDays(3), text) + "," + day(wed)
        val v = view(kid(1, "Jonas", days, stand = "2027-01-09T08:00:00.000"), sat.atTime(10, 0))
        // Marke „HEUTE“ (Datum heute), auch ohne Eintrag für den Samstag.
        assertEquals(sat, v.day)
        assertEquals(text, v.time.text)
        // Samstag vor einer normalen Woche: Zeitraum des Montags.
        val normal = view(kid(1, "Jonas", day(mon), stand = "2026-10-31T08:00:00.000"), mon.minusDays(2).atTime(10, 0))
        assertEquals("08:00–13:45", normal.time.text)
        // Donnerstagabend vor einem Studientag: wie bisher der Montag ohne Hinweis.
        val thu = mon.plusDays(3)
        val study = day(thu) + "," + free(thu.plusDays(1), "Studientag bis Fr. 6.11.") + "," + day(mon.plusDays(7))
        val late = view(kid(1, "Jonas", study, stand = "2026-11-05T15:00:00.000"), thu.atTime(18, 0))
        assertEquals(mon.plusDays(7), late.day)
        assertEquals("08:00–13:45", late.time.text)
    }

    // ---- Punkt 2: Zeitraum ------------------------------------------------------------

    @Test
    fun zeitraumTexte() {
        val l = one(kid(1, "Jonas", day(mon))).second
        fun t(d: String, now: LocalDateTime) = view(kid(1, "Jonas", d), now).time
        // Vor dem Unterricht.
        assertEquals(When("08:00–13:45", false, false, ""), t(day(mon), at(7)))
        assertEquals(When("ab 09:50", true, true, ""), t(day(mon, start = "09:50"), at(7)))
        assertEquals(When("bis 11:20", true, true, ""), t(day(mon, end = "11:20"), at(7)))
        assertEquals(When("09:50–11:20", true, true, ""), t(day(mon, start = "09:50", end = "11:20"), at(7)))
        assertEquals(When("frei", true, true, ""), t(day(mon, allOff = true), at(7)))
        // Während des Unterrichts nur noch „bis“, rot nur bei geändertem Ende.
        assertEquals(When("bis 13:45", false, false, ""), t(day(mon), at(9)))
        assertEquals(When("bis 13:45", false, false, ""), t(day(mon, start = "09:50"), at(10)))
        assertEquals(When("bis 11:20", true, true, ""), t(day(mon, end = "11:20"), at(9)))
        // Morgen läuft noch nichts: voller Zeitraum.
        assertEquals(When("08:00–13:45", false, false, ""), t(day(tue), at(15)))
        assertEquals("HEUTE", l.today)
    }

    @Test
    fun zeitraumOhneUhrzeitenMitStunden() {
        fun t(d: String) = view(kid(1, "Tom", d), at(7)).time
        assertEquals(When("1.–6. Std.", false, false, ""), t(untimed(mon)))
        assertEquals(When("ab 3. Std.", true, true, ""), t(untimed(mon, startSlot = "3.")))
        assertEquals(When("bis 4. Std.", true, true, ""), t(untimed(mon, endSlot = "4.")))
        // Auch um 10 Uhr kein „bis“: ohne Uhrzeit kein laufender Unterricht.
        assertEquals("1.–6. Std.", view(kid(1, "Tom", untimed(mon)), at(10)).time.text)
    }

    @Test
    fun ausfallMittenOhneVergangene() {
        val mid = """{"slot": "4.", "end": "11:20"}, {"slot": "6.", "end": "13:00"}"""
        val k = kid(1, "Lena", day(mon, mid = mid) + "," + day(tue, mid = mid))
        assertEquals("4. +1", view(k, at(9)).time.mid)
        assertEquals("6.", view(k, at(12)).time.mid)
        // Der Zeitraum selbst bleibt grau (ungeändert).
        assertFalse(view(k, at(12)).time.red)
        // Morgen: nichts ist vorbei.
        val (kid, _) = one(k)
        assertEquals("4. +1", WidgetModel.midText(kid.days[1], mon, at(14).toLocalTime()))
    }

    // ---- Punkt 3: Symbole ------------------------------------------------------------------

    @Test
    fun hausaufgabenZaehlenOhneUeberfaellige() {
        val hw = listOf(mon.minusDays(1), mon, mon, tue, tue.plusDays(1)).joinToString(",") { "\"$it\"" }
        // 14 Uhr: heute vorbei → gezeigter Tag Dienstag; zählt heute bis Dienstag.
        val v = view(kid(1, "Jonas", day(mon) + "," + day(tue), hwDue = hw), at(14))
        val s = v.slots.first { it.signal == Signal.HOMEWORK }
        assertTrue(s.on)
        assertEquals("3", s.mark)
        assertEquals("3 Aufgaben", s.text)
        assertEquals("Hausaufgaben 3", s.cd)
        assertEquals(Target.HOMEWORK, s.target)
        // Eine Aufgabe: Einzahl.
        val one = view(kid(1, "Jonas", day(mon), hwDue = "\"$mon\""), at(9)).slots.first { it.signal == Signal.HOMEWORK }
        assertEquals("1 Aufgabe", one.text)
        // Nur überfällige → blass, ohne Vorlesetext.
        val old = view(kid(1, "Jonas", day(mon), hwDue = "\"${mon.minusDays(2)}\""), at(9)).slots.first { it.signal == Signal.HOMEWORK }
        assertFalse(old.on)
        assertEquals("", old.cd)
        assertEquals("Aufgaben", old.text)
    }

    @Test
    fun arbeitUndEssen() {
        val v = view(kid(1, "Lena", day(mon), exams = "\"$mon\"", mealOpen = "\"$mon\""), at(9))
        assertEquals(listOf(Signal.EXAM, Signal.HOMEWORK, Signal.SUB, Signal.ROOM, Signal.MEAL), v.slots.map { it.signal })
        val exam = v.slots[0]
        assertTrue(exam.on)
        assertEquals(Target.EXAMS, exam.target)
        val meal = v.slots[4]
        assertTrue(meal.on)
        assertEquals("", meal.mark)
        assertEquals("Essen bestellen", meal.text)
        assertEquals(Target.MEAL, meal.target)
        // Guthaben niedrig: Marke „!“.
        val low = view(kid(1, "Lena", day(mon), lowBalance = true), at(9)).slots[4]
        assertTrue(low.on)
        assertEquals("!", low.mark)
        assertEquals("Guthaben aufladen", low.text)
        // Essen für einen anderen Tag: blass.
        val other = view(kid(1, "Lena", day(mon), mealOpen = "\"$tue\""), at(9)).slots[4]
        assertFalse(other.on)
        assertTrue(v.relevant)
    }

    @Test
    fun schuelerkontoVertretungUndRaum() {
        val subs = """{"slot": "1.", "end": "08:45"}, {"slot": "2.", "end": "09:35"}"""
        val rooms = """{"slot": "5.", "end": "12:10", "room": "R020"}"""
        val v = view(kid(7, "Mia", day(mon, subs = subs, rooms = rooms), own = true), at(9))
        assertEquals(listOf(Signal.EXAM, Signal.HOMEWORK, Signal.SUB, Signal.ROOM, Signal.MEAL), v.slots.map { it.signal })
        val sub = v.slots[2]
        // 1. Stunde ist um 9:00 vorbei.
        assertEquals("2", sub.mark)
        assertEquals("Vertretung 2. Std.", sub.text)
        assertEquals("Vertretung 2", sub.cd)
        assertEquals(Target.TODAY, sub.target)
        val room = v.slots[3]
        assertEquals("5", room.mark)
        assertEquals("Raum 5. Std.", room.text)
        assertEquals("Raumwechsel 5", room.cd)
        // Nach 12:10 kein Raumwechsel mehr.
        assertFalse(view(kid(7, "Mia", day(mon, rooms = rooms), own = true), at(12, 30)).slots[3].on)
        // Eltern (31.10.26): dieselben fünf Symbole, Vertretung leuchtet auch dort.
        val parent = view(kid(7, "Mia", day(mon, subs = subs)), at(9)).slots
        assertEquals(5, parent.size)
        assertTrue(parent[2].on)
    }

    // ---- Punkt 4: Größen -------------------------------------------------------------------

    @Test
    fun groessenNachFlaeche() {
        assertEquals(Mode.STRIP, WidgetModel.mode(392f, 92f, Mode.MEDIUM))
        assertEquals(Mode.STRIP, WidgetModel.mode(200f, 80f, Mode.SMALL))
        assertEquals(Mode.MEDIUM, WidgetModel.mode(392f, 200f, Mode.STRIP))
        // 4 × 4 (Abnahme 30.10.26): ab 260 dp Höhe Tagesvorschau.
        assertEquals(Mode.LARGE, WidgetModel.mode(392f, 392f, Mode.MEDIUM))
        assertEquals(Layout.DAYS, WidgetModel.layout(Mode.LARGE, 4))
        assertEquals(Mode.MEDIUM, WidgetModel.mode(250f, 100f, Mode.SMALL))
        assertEquals(Mode.SMALL, WidgetModel.mode(184f, 204f, Mode.MEDIUM))
        assertEquals(Mode.SMALL, WidgetModel.mode(249f, 300f, Mode.MEDIUM))
        // Nicht gemeldet: Vorgabe der Anbieter-Klasse.
        assertEquals(Mode.STRIP, WidgetModel.mode(null, null, Mode.STRIP))
        assertEquals(Mode.SMALL, WidgetModel.mode(null, 150f, Mode.SMALL))

        assertEquals(Layout.ONE_WIDE, WidgetModel.layout(Mode.STRIP, 1))
        assertEquals(Layout.ROWS, WidgetModel.layout(Mode.STRIP, 3))
        assertEquals(Layout.ONE_WIDE, WidgetModel.layout(Mode.MEDIUM, 1))
        assertEquals(Layout.ROWS, WidgetModel.layout(Mode.MEDIUM, 4))
        assertEquals(Layout.ONE_LIST, WidgetModel.layout(Mode.SMALL, 1))
        assertEquals(Layout.TWO_SMALL, WidgetModel.layout(Mode.SMALL, 2))
        assertEquals(Layout.GRID, WidgetModel.layout(Mode.SMALL, 4))
        assertEquals(2, WidgetModel.rowsFor(Mode.STRIP, Layout.ROWS))
        assertEquals(4, WidgetModel.rowsFor(Mode.MEDIUM, Layout.ROWS))
    }

    @Test
    fun leisteMitDreiKindern() {
        val p = WidgetModel.parse(
            file(
                kid(1, "Jonas", day(mon)),
                kid(2, "Lena", day(mon, start = "09:50")),
                kid(3, "Tom", day(mon)),
            ),
        )!!
        val views = p.kids.map { WidgetModel.view(it, at(7), p.labels) }
        // Nur Lena weicht ab: Lena, dann „+2 nach Plan“.
        val a = WidgetModel.plan(views, 2)
        assertEquals(listOf("Lena"), a.rows.map { it.kid.name })
        assertEquals(2, a.more)
        assertTrue(a.moreCalm)
        // Zwei weichen ab: beide in Datei-Reihenfolge, „+1“ hinten.
        val p2 = WidgetModel.parse(
            file(
                kid(1, "Jonas", day(mon)),
                kid(2, "Lena", day(mon, start = "09:50")),
                kid(3, "Tom", day(mon), exams = "\"$mon\""),
            ),
        )!!
        val b = WidgetModel.plan(p2.kids.map { WidgetModel.view(it, at(7), p2.labels) }, 2)
        assertEquals(listOf("Lena", "Tom"), b.rows.map { it.kid.name })
        assertEquals(1, b.more)
        assertFalse(b.moreCalm)
        // Genug Platz: alle, nichts „mehr“.
        val c = WidgetModel.plan(views, 4)
        assertEquals(3, c.rows.size)
        assertEquals(0, c.more)
        // Niemand weicht ab: erstes Kind, Rest „nach Plan“.
        val calm = WidgetModel.parse(file(kid(1, "Jonas", day(mon)), kid(2, "Lena", day(mon)), kid(3, "Tom", day(mon))))!!
        val d = WidgetModel.plan(calm.kids.map { WidgetModel.view(it, at(7), calm.labels) }, 2)
        assertEquals(listOf("Jonas"), d.rows.map { it.kid.name })
        assertEquals(2, d.more)
        assertTrue(d.moreCalm)
    }

    // ---- Punkt 7: Auswahl je Widget -----------------------------------------------------------

    @Test
    fun auswahlJeWidget() {
        val p = WidgetModel.parse(
            file(
                kid(1, "Jonas", day(mon)),
                kid(2, "Lena", day(mon)),
                kid(3, "Tom", day(mon), shown = false),
            ),
        )!!
        fun names(saved: String?) = WidgetModel.selected(p.kids, saved).map { it.name }
        // Gespeicherte Liste, Reihenfolge der Datei.
        assertEquals(listOf("Lena", "Tom"), names("[3, 2]"))
        // Gelöschtes Konto fällt weg.
        assertEquals(listOf("Lena"), names("[2, 99]"))
        // Nur Gelöschte, nichts gespeichert oder Kaputtes: Vorgabe shown: true.
        assertEquals(listOf("Jonas", "Lena"), names("[99]"))
        assertEquals(listOf("Jonas", "Lena"), names(null))
        assertEquals(listOf("Jonas", "Lena"), names("kaputt"))
        // Niemand shown: alle statt leer.
        val none = WidgetModel.parse(file(kid(1, "Jonas", day(mon), shown = false), kid(2, "Lena", day(mon), shown = false)))!!
        assertEquals(2, WidgetModel.selected(none.kids, null).size)
        // Hin und zurück.
        assertEquals(listOf("Jonas", "Tom"), names(WidgetModel.encodeSelection(listOf(1, 3))))
        assertEquals("kids_42", WidgetModel.selectionKey(42))
    }

    // ---- Punkt 6: veraltet -----------------------------------------------------------------------

    @Test
    fun veraltetNach36Stunden() {
        // Abruf Samstag 18:05, jetzt Montag 7:00 → 36 h 55 min.
        val v = view(kid(1, "Jonas", day(mon), exams = "\"$mon\"", stand = "2026-10-31T18:05:00.000"), at(7))
        assertTrue(v.stale)
        assertNull(v.day)
        assertEquals("Stand Sa 18:05", v.time.text)
        assertFalse(v.time.red)
        assertTrue(v.slots.none { it.on })
        assertFalse(v.relevant)
        // 35 h: noch frisch.
        assertFalse(view(kid(1, "Jonas", day(mon), stand = "2026-10-31T20:00:00.000"), at(7)).stale)
    }

    @Test
    fun veraltetWennDieDateiDenTagNichtAbdeckt() {
        val (k, l) = one(kid(1, "Jonas", day(mon), stand = "2026-11-02T06:30:00.000"))
        // Montag 15:00: heute vorbei, kein späterer Tag in der Datei.
        val v = WidgetModel.view(k, at(15), l)
        assertTrue(v.stale)
        assertEquals("Stand 06:30", v.time.text)
        assertEquals("HEUTE", WidgetModel.dayTag(listOf(v), mon, l))
    }

    // ---- Punkt 9: Wecker --------------------------------------------------------------------------

    @Test
    fun weckerAufDenNaechstenWechsel() {
        val mid = """{"slot": "4.", "end": "11:20"}"""
        val (k, _) = one(kid(1, "Jonas", day(mon, mid = mid) + "," + day(tue)))
        assertEquals(at(8), WidgetModel.nextWakeup(listOf(k), at(7)))
        assertEquals(at(11, 20), WidgetModel.nextWakeup(listOf(k), at(9)))
        assertEquals(at(13, 45), WidgetModel.nextWakeup(listOf(k), at(12)))
        // Nach Schulschluss: Mitternacht.
        assertEquals(tue.atStartOfDay(), WidgetModel.nextWakeup(listOf(k), at(14)))
        // Ohne Uhrzeiten: 17 Uhr.
        val (u, _) = one(kid(2, "Tom", untimed(mon)))
        assertEquals(at(17), WidgetModel.nextWakeup(listOf(u), at(10)))
        // Veralten vor Mitternacht: Abruf So 10:00 → Mo 22:00.
        val (s, _) = one(kid(3, "Mia", day(mon), stand = "2026-11-01T10:00:00.000"))
        assertEquals(at(22), WidgetModel.nextWakeup(listOf(s), at(14)))
    }

    // ---- Punkt 5: Klick-Ziele --------------------------------------------------------------------

    @Test
    fun klickZiele() {
        assertEquals("schulportal-widget://open?account=12&target=homework", WidgetModel.uri(12, Target.HOMEWORK))
        assertEquals("schulportal-widget://open?target=today", WidgetModel.uri(null, Target.TODAY))
    }

    // ---- Tagesvorschau 4 × 4 (Abnahme 30.10.26) ------------------------------------

    @Test
    fun vorschauDreiTageMitAllenZeichen() {
        val wed = mon.plusDays(2)
        val (k, l) = one(
            kid(
                1, "Jonas",
                listOf(
                    day(mon, start = "09:50"),
                    day(tue, mid = """{"slot": "4.", "end": "11:30"}"""),
                    free(wed, "Herbstferien bis Mi 4.11."),
                    day(mon.plusDays(3)),
                ).joinToString(","),
                hwDue = "\"$mon\", \"$tue\", \"$tue\", \"${mon.minusDays(3)}\"",
                exams = "\"$tue\"",
                mealOpen = "\"$mon\"",
                lowBalance = true,
            ),
        )
        val c = WidgetModel.daysFor(k, at(7), l)
        assertEquals(listOf("Mo", "Di", "Mi"), c.map { it.label })
        // Montag: Beginn verschoben → Ausfall; Aufgaben heute bis Montag (die
        // überfällige vom Freitag zählt nicht); Essen + knappes Guthaben.
        assertTrue(c[0].first && c[0].cancel && !c[0].exam)
        assertEquals(1, c[0].hw)
        assertTrue(c[0].meal && c[0].bang)
        // Dienstag: Ausfall mitten, Arbeit, genau zwei an diesem Tag fällig.
        assertTrue(c[1].cancel && c[1].exam && !c[1].meal && !c[1].bang)
        assertEquals(2, c[1].hw)
        // Mittwoch frei.
        assertEquals("frei", c[2].free)
        // Nach Schulschluss beginnt die Vorschau beim nächsten Tag.
        assertEquals("Di", WidgetModel.daysFor(k, at(15), l).first().label)
    }

    @Test
    fun vorschauLeerWennVeraltet() {
        val (k, l) = one(kid(1, "Lena", day(mon), stand = "2026-10-29T06:30:00.000"))
        assertTrue(WidgetModel.daysFor(k, at(7), l).isEmpty())
    }

    // ---- Gemeldete Abwesenheit (Abnahme 05.11.26) ------------------------------------

    /** Tag [json] (day/untimed) mit gemeldeter Abwesenheit, wie widget_absence.dart sie schreibt. */
    private fun reported(json: String, text: String, sick: Boolean) =
        json.replace("\"free\": null}", "\"free\": null, \"absent\": \"$text\", \"sick\": $sick}")

    @Test
    fun krankGemeldetStattZeitraumUndAllesBlass() {
        val k = kid(
            1, "Lena",
            reported(day(mon, start = "09:50", mid = """{"slot": "4.", "end": "11:30"}"""), "krank bis 3.11.", true) +
                "," + reported(day(tue), "krank gemeldet", true),
            hwDue = "\"$mon\"", exams = "\"$mon\"", mealOpen = "\"$mon\"",
        )
        val v = view(k, at(7))
        // Text statt des (verschobenen) Zeitraums, nicht rot, kein Ausfall mitten.
        assertEquals(When("krank bis 3.11.", red = false, busy = false, mid = "", reported = true, short = "krank"), v.time)
        // Arbeit, Aufgaben und Essen blass (Abnahme: auch die Arbeit).
        assertTrue(v.slots.none { it.on })
        // Eine Meldung ist eine relevante Zeile (Platzmangel, WidgetModel.plan).
        assertTrue(v.relevant)
        // Tag läuft weiter bis zum Ende des Unterrichts, dann der nächste.
        assertEquals(tue, WidgetModel.shownDay(one(k).first, at(14))?.date)
    }

    @Test
    fun krankGemeldetBehaeltKnappesGuthaben() {
        val v = view(kid(1, "Lena", reported(day(mon), "krank gemeldet", true), mealOpen = "\"$mon\"", lowBalance = true), at(7))
        val meal = v.slots.first { it.signal == Signal.MEAL }
        assertTrue(meal.on)
        // Nur das Guthaben, nicht „Essen bestellen“ für den Krankheitstag.
        assertEquals("Guthaben aufladen", meal.text)
        assertEquals("!", meal.mark)
    }

    @Test
    fun verspaetungZeigtTextUndBehaeltSymbole() {
        val v = view(kid(1, "Jonas", reported(day(mon), "verspätet gemeldet", false), hwDue = "\"$mon\""), at(7))
        assertEquals("verspätet gemeldet", v.time.text)
        assertEquals("verspätet", v.time.short)
        assertTrue(v.time.reported)
        assertTrue(v.slots.first { it.signal == Signal.HOMEWORK }.on)
    }

    @Test
    fun vorschauZeigtKrankStattZeichen() {
        val wed = mon.plusDays(2)
        val (k, l) = one(
            kid(
                1, "Lena",
                listOf(
                    reported(day(mon), "krank bis 3.11.", true),
                    reported(day(tue), "krank gemeldet", true),
                    day(wed),
                ).joinToString(","),
                exams = "\"$tue\"",
            ),
        )
        val c = WidgetModel.daysFor(k, at(7), l)
        assertTrue(c[0].sick && c[1].sick && !c[2].sick)
        assertEquals("krank", c[0].free)
        // Arbeit am Krankheitstag nicht markiert.
        assertFalse(c[1].exam)
    }

    @Test
    fun ohneMeldungUnveraendert() {
        val (k, _) = one(kid(1, "Jonas", day(mon)))
        assertNull(k.days[0].absent)
        assertFalse(k.days[0].sick)
        assertFalse(view(kid(1, "Jonas", day(mon)), at(7)).time.reported)
    }

    @Test
    fun verspaetungZeigtGeaendertenBeginnVorDerMeldung() {
        // Prüfung 06.11.26: 1. Stunde fällt aus – „ab 09:45“ geht vor.
        val v = view(
            kid(1, "Jonas", reported(day(mon, start = "09:45"), "verspätet gemeldet", false)),
            at(7),
        )
        assertFalse(v.time.reported)
        assertTrue(v.time.red)
    }
}
