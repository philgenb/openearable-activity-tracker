# Laufen

Stand: 19.11.2026. Code: [`run_tracker.dart`](../../open_wearable/lib/apps/activity_tracker/models/run_tracker.dart) (Erkennung, Zeitachse), `RunRecord` und `RunStats` in [`activity_models.dart`](../../open_wearable/lib/apps/activity_tracker/models/activity_models.dart), Ablauf im `ActivityTrackerController`, Anzeige in [`activity_run_pages.dart`](../../open_wearable/lib/apps/activity_tracker/widgets/activity_run_pages.dart).

## Anforderungen

- Ein Lauf wird nur manuell gestartet und gestoppt. Der automatische Start und Stopp wurde am 19.11.2026 entfernt, siehe [Änderung](#änderung-19112026-nur-noch-manueller-start-und-stopp).
- Gehen am Anfang und am Ende gehört nicht zum Lauf, Gehen zwischendurch schon.
- Erfasst werden Kadenz, Laufzeit, Pace und Distanz, am Ende als Mittelwerte und Verläufe. Alle Daten lassen sich exportieren. Die Herzfrequenz war anfangs ebenfalls vorgesehen und wurde am 19.11.2026 entfernt, siehe [Änderung](#änderung-19112026-herzfrequenz-entfernt).
- Die Distanz lässt sich korrigieren, weil sie nur geschätzt ist.
- Jeder Schritt, ob gegangen oder gelaufen, zählt weiter im Schrittzähler.

## Ansatz

Laufen ist kein eigener Modus der Engine. Der Schrittzähler läuft unverändert weiter, `RunTracker` bewertet seine Schritte zusätzlich. Deshalb zählen alle Schritte im Schrittzähler, auch während eines Laufs.

1. **Laufschritt erkennen:** Beim Laufen sind kurz beide Füße in der Luft, der Kopf ist dann fast im freien Fall. Die gesamte Beschleunigung fällt einmal pro Schritt weit unter 1 g. Beim Gehen steht immer ein Fuß am Boden. Ein Schritt gilt als Laufschritt, wenn seit dem vorigen Schritt |a| < 3 m/s² vorkam.
2. **Läuft die Person?** Ja, wenn in den letzten 6 s mindestens 4 Schritte lagen, davon mindestens 60 % Laufschritte, und der letzte Schritt höchstens 1,5 s zurückliegt.
3. **Start und Stopp:** nur durch die Person. Die Zeitachse beginnt beim Start, Zeit davor gehört nicht zum Lauf.
4. **Aufzeichnen:** Ab dem Start wird alles aufgezeichnet. Ob gerade gelaufen oder gegangen wird, ändert während der Aufnahme nichts; die Live-Ansicht zeigt nur „Recording“ und Werte seit dem Start.
5. **Zuschneiden beim Stopp:** Behalten wird die Zeitachse vom ersten bis zum letzten Abschnitt mit Laufen. Gehen, Stehen sowie Starten und Beenden der Aufnahme davor und danach fallen weg, Gehen dazwischen bleibt. Die abgeschnittene Zeit wird gespeichert und angezeigt. Ein Abschnitt zählt als Laufen, wenn er Laufzeit **und** mindestens einen Laufschritt enthält. Eine Aufnahme ganz ohne Laufen wird ungekürzt gespeichert.
6. **Zeitachse:** Abschnitte von 5 s mit Sensorzeit, Schritten, Laufschritten und Laufzeit. Gezählt wird nur Zeit mit Sensordaten, Pausen und Verbindungsabbrüche verlängern einen Lauf also nicht. Als Lücke gilt ein Sprung der Sensorzeit über 0,12 s oder mehr als 0,5 s zurück (Neustart der Uhr). Doppelte oder leicht vertauschte Samples werden übersprungen, siehe [Änderung vom 19.11.2026](#änderung-19112026-doppelte-zeitstempel).

## Distanz, Pace, Kadenz

- **Distanz:** Laufschritte × 1,0 m + Gehschritte × 0,7 m. Das Earable misst keine Position. 1,0 m entspricht etwa 10 km/h bei 165 Schritten/min, 0,7 m einem normalen Gehschritt.
- **Korrektur:** Die Distanz lässt sich in der Zusammenfassung ändern. Das Verhältnis zur Schätzung wird als persönlicher Faktor für die Schrittlänge gespeichert (begrenzt auf 0,5–2,0) und gilt für spätere Läufe. Jeder Lauf speichert die Schrittlängen, mit denen er geschätzt wurde.
- **Aufteilung Laufen/Gehen:** Laufzeit = Zeit, in der der Klassifikator Laufen meldet. Gehzeit = restliche Zeit des gekürzten Laufs, enthält also auch Stehen zwischen Laufabschnitten. Laufschritte = Schritte, die in Laufzeit fallen (`stepsWhileRunning`), Gehschritte = übrige. Ob ein einzelner Schritt eine Flugphase hatte (`flightSteps`, bis 22.11. `runningSteps`), entscheidet nur noch über das Zuschneiden, siehe [Änderung vom 20.11.](#änderung-20112026-weitere-auswertungen-des-laufs). Laufdistanz = Laufschritte × Laufschrittlänge, Gehdistanz = Gehschritte × Gehschrittlänge, beide mit demselben Faktor skaliert, wenn die Distanz korrigiert wurde.
- **Pace:** Gesamtpace = Dauer / Distanz (inklusive Gehen dazwischen). Laufpace = Laufzeit / Laufdistanz, Gehpace entsprechend. Im Verlauf je Abschnitt, mit der korrigierten Distanz skaliert.
- **Kadenz:** Laufkadenz = Laufschritte pro Minute Laufzeit, Gehkadenz = Gehschritte pro Minute Gehzeit. Live: alle Schritte pro Minute seit dem Start. Im Verlauf: alle Schritte pro Minute je Abschnitt.
- **Zusammenfassung:** Distanz (korrigierbar, aufgeteilt), Gesamt- und Laufpace, Tabelle Laufen/Gehen mit Zeitanteil, Zeit, Schritten, Schrittanteil, Distanz, Kadenz, Pace und Schrittlänge, abgeschnittene Zeit vorne und hinten, Kilometer-Splits, Gehpausen, erste gegen zweite Hälfte, Gleichmäßigkeit der Kadenz, Bodenkontakt- und Flugzeit, Vergleich mit früheren Läufen, Verläufe von Pace und Kadenz.
- **Splits:** Zeit je Kilometer der (korrigierten) Distanz, innerhalb eines 5-s-Abschnitts linear interpoliert; Rest ab 50 m als letzter Split. Gehen dazwischen zählt mit.
- **Gehpausen:** zusammenhängende Abschnitte ohne Laufen zwischen zwei Laufabschnitten, Auflösung 5 s. Dazu der längste zusammenhängende Laufabschnitt.
- **Hälften:** Abschnitte nach abgedeckter Zeit in zwei Hälften geteilt; je Hälfte Laufpace und Laufkadenz. **Gleichmäßigkeit:** Standardabweichung / Mittelwert der Kadenz aller Abschnitte, die zu mindestens 80 % Laufen waren.
- **Bodenkontakt- und Flugzeit:** je einzelnem Laufschritt mit Abstand 0,25–0,6 s die Zeit mit |a| < 8 m/s² als Flugzeit, Rest des Schrittabstands als Bodenkontakt. Mittelwert über alle solchen Schritte.
- **Vergleich:** Durchschnitt aus Distanz, Laufpace und Laufkadenz aller früher gestarteten Läufe mit Laufen auf diesem Handy, dazu „längster Lauf“ und „schnellste Laufpace“.

## Parameter

| Parameter | Wert | Bedeutung |
| --- | --- | --- |
| Flugphase | \|a\| < 3,0 m/s² | seit dem vorigen Schritt |
| Fenster | 6 s | letzte Schritte für die Entscheidung |
| Mindestschritte | 4 | im Fenster |
| Laufanteil | ≥ 60 % | Laufschritte im Fenster |
| Schrittpause | ≤ 1,5 s | sonst kein Laufen mehr |
| Abschnitt | 5 s | Zeitachse und Zuschnitt |
| Lücke | > 0,12 s vor oder > 0,5 s zurück | sonst Sample überspringen, wenn Zeit nicht vorrückt |
| Schrittlänge | 1,0 m Laufen, 0,7 m Gehen | × persönlicher Faktor |

## Grundlage

Aufnahme vom 18.11.2026, eine Person, OpenEarable 2.0 links, 100 Hz, Gehen, Laufen (etwa 34 s), Gehen. Keine Referenzmessung, Phasen aus dem Signal abgelesen ([Abbildung](../figures/step_replay_run.png)). Rohdaten bleiben lokal.

| | Schritte | Minimum von \|a\| je Schritt | unter 3 m/s² |
| --- | --- | --- | --- |
| Laufen | 89 | 0,4–3,8 m/s², Median 1,8 | 96 % |
| Gehen (alle 3 Aufnahmen) | 46 | 4,6–8,8 m/s² | 0 % |

**Replay:** Laufen erkannt ab 16,5 s (Laufbeginn etwa 15,5 s), Ende bei 51,7 s (letzter Laufschritt 50,2 s). Gehen wurde in keiner der drei Aufnahmen als Laufen erkannt.

## Änderung 19.11.2026: doppelte Zeitstempel

**Problem:** Beim ersten Test in der App (eine Person, drinnen auf Socken, Lauf manuell gestartet) zählte der Schrittzähler die Schritte, die Laufzeit blieb aber durchgehend bei 0:00, und der Lauf wurde nicht gespeichert.

**Analyse:** Eine Aufnahme eines Indoor-Laufs über den Sensor-Recorder (50 Hz, 20 s, Rohdaten lokal) zeigt deutliche Flugphasen: 31 von 36 Schritten unter 3 m/s², meist 1,4–2,4 m/s², ähnlich wie draußen (0,4–3,8 m/s²). Gehschritte aller Aufnahmen blieben über 4,5 m/s². Im Replay erkennt der Tracker 69 % der Zeit als Laufen. Die Schwelle war also nicht die Ursache. Unterschied zwischen Schrittzähler und `RunTracker`: Ein Sample mit gleicher oder kleinerer Sensorzeit (`dt ≤ 0`) überspringt der Schrittzähler, der `RunTracker` behandelte es als Lücke und verwarf alle Schritte im Fenster. Kommt im Live-Stream öfter als etwa alle 1,5 s ein doppelter Zeitstempel, erreicht er nie die 4 Schritte für eine Entscheidung. Die Recorder-Dateien enthalten keine doppelten Zeitstempel, deshalb fiel das in den Replays nicht auf. **Noch nicht am Live-Export bestätigt**, die Vermutung folgt aus Symptom und Code.

**Änderung:** Samples mit `dt ≤ 0` werden übersprungen, wie im Schrittzähler. Nur ein Sprung über 0,5 s zurück gilt weiter als Lücke (Neustart der Uhr). Neuer Test mit doppelten und vertauschten Samples alle 0,3 s: ohne Änderung keine Laufzeit, mit Änderung dieselbe Laufzeit wie ohne Duplikate.

**Verworfen:** Schwelle anheben (die Daten zeigen keinen Bedarf und der Abstand zum Gehen ist klein), zusätzliche Formmerkmale wie Dauer der Flugphase (erst nötig, wenn Aufnahmen die Schwelle verfehlen).

**Offen:** Der Indoor-Lauf zeigt alle etwa 3,5 s eine Lücke von 1,5–2 s ohne erkannte Schritte, vermutlich das Wenden im Raum. Laufen ist dann jeweils etwa 0,8 s aus, für die Laufzeit fehlen diese Stücke.

## Änderung 19.11.2026: nur noch manueller Start und Stopp

**Problem:** Erster Lauf draußen: 6 km, etwa 39 min, eine Person, OpenEarable 2.0 links, 100 Hz, Lauf in der App manuell gestartet. Referenz: Garmin-Uhr mit GPS (6012 m, 2333 s Laufzeit, 3252 Doppelschritte = 6504 Schritte, Kadenz im Mittel 168 Schritte/min). In der App wirkte der Lauf auf den ersten etwa 1,5 km komplett pausiert und pausierte danach mehrmals von selbst. Dreimal verlangte die App, zum Kalibrieren stehen zu bleiben; dafür wurde jeweils auch die Garmin-Uhr pausiert (insgesamt 21 s). Gespeichert wurden 1357 s Laufzeit statt etwa 2330 s.

**Analyse:** Die Sensordaten kamen fast lückenlos an (pro Minute fast immer 5900–6000 Samples). Die Laufzeit fehlte, weil der Schrittzähler keine oder zu wenige Schritte lieferte, siehe [Schrittzähler, Änderung vom 19.11.2026](schrittzaehler.md#änderung-19112026-kein-stillstand-nach-datenlücken-übersteuerung-beim-laufen). Ohne Schritte erkennt `RunTracker` kein Laufen, und die Live-Anzeige zeigt „Stand still to calibrate“ bzw. eine stehende Laufzeit. Der automatische Start und Stopp war nicht die Ursache.

**Änderung trotzdem:** Auf Wunsch des Teams wird ein Lauf nur noch manuell gestartet und beendet. Begründung: Der automatische Ablauf war nach diesem Test schwer nachvollziehbar (Lauf startet und endet scheinbar zufällig), und ein Fehlstart oder vorzeitiger Stopp schadet einer Evaluation mit Referenzuhr mehr als ein vergessener Startknopf. Entfernt: Auto-Start nach 120 s, Auto-Stopp nach 240 s, Toleranz 10 s, Rückdatierung samt vorgehaltener Zeitachse, `RunEvent`. Ältere gespeicherte Läufe mit `endReason: auto` werden weiter gelesen und angezeigt; das Feld `automatic` wird seit 22.11. ignoriert (siehe [Aufräumen](#änderung-22112026-aufräumen-des-lauf-codes)). Das Replay-Tool wertet eine ganze Aufnahme jetzt als einen manuellen Lauf (`runs` statt `automaticRuns`).

**Verworfen:** Auto-Start und -Stopp nur verlängern (löst das Vertrauensproblem nicht, und die eigentliche Ursache lag im Schrittzähler).

**Ergebnis:** Replay der Aufnahme mit den Änderungen am Schrittzähler, ganze Aufnahme als ein Lauf: 2345 s Dauer (Garmin 2354 s inklusive der drei Stopps zum Kalibrieren), davon 2256 s (96 %) als Laufen erkannt, 6486 Schritte (Garmin 6504, −0,3 %), Kadenz 161 Schritte/min, Distanz 6361 m mit fester Schrittlänge 1,0 m (Garmin 6012 m, +5,8 %). Abbildung: [Schritte pro Minute](../figures/outside6k_step_rate.png), Skript [`outside6k_step_rate.py`](../figures/outside6k_step_rate.py). Live noch nicht bestätigt.

## Auswertung 19.11.2026: Herzfrequenz gegen Brustgurt

**Aufbau:** derselbe 6-km-Lauf (eine Person, OpenEarable 2.0 links, PPG 50 Hz, Schätzung etwa 1× pro Sekunde). Referenz: Brustgurt an der Garmin-Uhr, im Lauf 99–183 bpm, nach den ersten 6 min meist 165–180 bpm. Kadenz dabei 164–172 Schritte/min.

**Live-Schätzung der App:** Von 2306 Schätzungen im Lauf hat der `PpgFilter` 2296 (99,6 %) als „bad“ verworfen. Die 10 akzeptierten Werte („good“ oder „fair“) liegen bei 51–56 bpm, während der Brustgurt etwa 170 bpm zeigte (mittlerer Fehler −121 bpm). Sie fallen genau in die drei Stopps zum Kalibrieren, also die einzigen Momente mit ruhigem Kopf. Herkunft der etwa 54/min unklar, möglicherweise die Atmung nach der Belastung (ungeprüft).

**Rohsignal:** Spektrum des Roh-PPG (grün, IR, rot) in 10-s-Fenstern alle 5 s. Die stärkste Frequenz zwischen 40 und 220/min lag in 65–77 % der Fenster bei der halben Kadenz (Doppelschritt, etwa 84/min) und in 20–31 % bei der Kadenz, nur in 2–5 % innerhalb von 5 bpm der Herzfrequenz. Die Herzfrequenz lag nur etwa 5–10 bpm über der Kadenz.

**Versuch Bewegungskompensation:** Je 20-s-Fenster das grüne PPG per Regression auf Beschleunigung und Gyroskop (6 Achsen, ±5 Samples Versatz) bereinigt, danach die stärkste Frequenz gesucht, auch mit ausgeblendeten Harmonischen des Doppelschritts. Trefferquote innerhalb 5 bpm: 0–1 %. Mit diesem einfachen Ansatz lässt sich der Puls beim Laufen nicht zurückgewinnen. Skripte nur lokal (Rohdaten).

**Heart-Tracker-App zum Vergleich:** Der Activity Tracker nutzt unverändert den `PpgFilter` der Heart-Tracker-App, nur die Beschleunigung kommt mit 100 statt 50 Hz. Replay der aufgezeichneten PPG- und IMU-Daten durch den Filter (Heart-Tracker-App selbst unverändert): Mit 100 Hz entsteht exakt das Live-Ergebnis, mit 50 Hz wie in der Heart-Tracker-App praktisch dasselbe (2296 von 2306 „bad“, 10 Werte um 54 bpm). Der Filter erklärt bei starker Bewegung (`averageMotion ≥ 1,45`) jedes Fenster für „bad“, das ist beim Laufen immer der Fall. Ohne Bewegungsdaten markiert er alle Fenster als „good“, schätzt aber im Median 85 bpm, also den Doppelschritt (Fehler im Mittel 75 bpm, kein Wert innerhalb 10 bpm). Die Heart-Tracker-App hätte die Herzfrequenz also ebenfalls nicht erfasst.

**Beide Ohrstöpsel:** Nicht getestet, aufgenommen wurde nur links. Die Laufbewegung erreicht beide Ohren fast gleich, ein Mittelwert beider Seiten entfernt sie deshalb nicht. Helfen könnte die zweite Seite höchstens, wenn sie besser sitzt. Die Heart-Tracker-App wertet ohnehin nur ein Gerät aus.

**Folgerung:** Beim Laufen liefert das Earable in dieser Aufnahme keine brauchbare Herzfrequenz. Gefährlicher als die Lücken sind die wenigen als „good“ markierten Werte, die um über 100 bpm daneben liegen.

**Offen:** Vergleich in Ruhe und beim Gehen mit Brustgurt, um zu sehen, ob Sitz oder Sensor das Problem ist. Andere Ohrstöpselgröße bzw. fester Sitz. Aufwendigere Verfahren (z. B. adaptive Filter mit Kadenz-Harmonischen, Spektrum-Tracking wie TROIKA) erst, wenn in Ruhe ein sauberer Puls zu sehen ist.

## Änderung 19.11.2026: Herzfrequenz entfernt

**Was:** Die Herzfrequenz ist komplett aus dem Activity Tracker entfernt: kein PPG-Stream mehr, kein `PpgFilter`, keine Anzeige im Lauf und in der Zusammenfassung, keine Herzfrequenz in der Zeitachse, kein `_heart_rate.csv` und `_ppg.csv` im Export, keine Spalten `heart_rate_bpm`/`max_heart_rate_bpm` in `_runs.csv`. Die Heart-Tracker-App ist unverändert.

**Warum:** Siehe [Auswertung](#auswertung-19112026-herzfrequenz-gegen-brustgurt): Beim Laufen kam kein brauchbarer Wert, und die wenigen als „good“ markierten lagen über 100 bpm daneben. Ein falscher Wert ist schlimmer als keiner. Nebenbei streamt das Earable jetzt nur noch die IMU, das spart Bluetooth-Bandbreite und Akku. Ob das die Datenlücken verringert, ist ungeprüft.

**Verworfen:** Herzfrequenz nur beim Laufen ausblenden, aber weiter aufzeichnen (bringt ohne funktionierende Auswertung nichts und belastet die Verbindung). Roh-PPG weiter exportieren (für Untersuchungen in Ruhe reicht der Sensor-Recorder der App).

**Kompatibilität:** Ältere Sessions mit `hr`/`hx` in der Zeitachse werden weiter gelesen, die Werte ignoriert.

**Alternativen für später:** Brustgurt per Bluetooth (das Paket `open_earable_flutter` unterstützt bereits Polar H9/H10), Garmin-Daten nachträglich zusammenführen, Herzton über das innere Mikrofon. Erst sinnvoll nach einer Messung in Ruhe und beim Gehen mit Brustgurt.

## Änderung 20.11.2026: Aufnahme ohne Live-Entscheidung, Aufteilung Laufen/Gehen

**Was:** „Waiting for running steps“ und „Running/Not running“ in der Live-Ansicht entfernt. Nach dem Start wird sofort aufgezeichnet, live zählen Zeit, Distanz, Pace, Kadenz und Schritte seit dem Start. Erst beim Stopp wird gekürzt. Die Zusammenfassung teilt Zeit, Schritte, Distanz, Kadenz und Pace in Laufen und Gehen auf und zeigt Gesamt- und Laufpace getrennt. `RunTracker.stop()` liefert die ganze Aufnahme, `RunTracker.trimRecording()` kürzt und meldet die abgeschnittene Zeit (`trimmedStartSeconds`, `trimmedEndSeconds` im `RunRecord`).

**Warum:** Wunsch des Teams nach dem Lauf vom 19.11.: Die Live-Anzeige wirkte wie eine Pause, obwohl gelaufen wurde, und lenkt vom eigentlichen Ziel ab, einer vollständigen Aufnahme. Die Aufteilung macht sichtbar, wie viel eines Laufs tatsächlich gelaufen wurde.

**Dabei gefunden:** Nach dem Wechsel zu Gehen meldet der Klassifikator noch bis etwa 1 s Laufen (6-s-Fenster). Dadurch blieb im synthetischen Test ein reiner Gehabschnitt (0 Laufschritte, 0,46 s „Laufen“) am Ende stehen. Deshalb zählt ein Abschnitt jetzt nur mit Laufzeit **und** Laufschritt als Laufen.

**Verworfen:** Aufnahme ohne Laufen verwerfen (die Person hat bewusst aufgezeichnet, ein Spaziergang ist auch ein Ergebnis). Zuschneiden schon live (wäre wieder eine Entscheidung während der Aufnahme).

**Grenzen:** Start- und Endzeit des gekürzten Laufs werden aus der abgedeckten Sensorzeit zurückgerechnet; Pausen dazwischen verschieben sie leicht. Gehzeit enthält Stehen, die Gehpace ist deshalb eher zu langsam.

## Änderung 20.11.2026: weitere Auswertungen des Laufs

**Was:** Schrittlänge je Laufen/Gehen, Kilometer-Splits, Gehpausen und längster Laufabschnitt, erste gegen zweite Hälfte (Laufpace, Laufkadenz), Gleichmäßigkeit der Kadenz, Bodenkontakt- und Flugzeit, Vergleich mit früheren Läufen. Neue Felder je Abschnitt: `stepsWhileRunning`, `flightSeconds`, `contactSeconds`, `gaitSteps` (JSON `sr`, `fl`, `ct`, `gs`; ältere Sessions werden weiter gelesen). Neue Spalten in `_runs.csv`: `flight_steps`, `flight_ms`, `contact_ms`, `gait_steps`; `running_steps` sind jetzt die Schritte in Laufzeit.

**Bodenkontakt- und Flugzeit, Schwelle:** Gegen den Garmin-Laufsensor des 6-km-Laufs vom 19.11. (Bodenkontakt Median 206 ms, Schrittabstand 360 ms, also etwa 154 ms Flug). Mediane über alle Laufschritte je nach Schwelle für „in der Luft“:

| Schwelle \|a\| | Flugzeit | Bodenkontakt | Abweichung je Minute zum Garmin |
| --- | --- | --- | --- |
| 3 m/s² | 70 ms | 280 ms | |
| 6 m/s² | 130 ms | 230 ms | MAE 24 ms, Bias +22 ms |
| 7 m/s² | 140 ms | 220 ms | MAE 15 ms, Bias +11 ms |
| **8 m/s²** | **150 ms** | **206 ms** | **MAE 10 ms, Bias 0 ms** |
| 9 m/s² | | | MAE 11 ms, Bias −9 ms |

Gewählt 8 m/s². **Einschränkung:** Die Schwelle ist an genau dieser Aufnahme angepasst, also keine Validierung. Die Minutenwerte korrelieren nicht mit dem Garmin (r ≈ 0); dessen Werte schwanken in diesem Lauf aber auch kaum (Standardabweichung 21 ms) und die Auflösung bei 100 Hz ist 10 ms. Die App kennzeichnet den Wert als grobe Schätzung.

**Dabei gefunden, Laufkadenz:** Laufschritte waren bisher Schritte mit eigener Flugphase. Im Replay fiel die Laufkadenz von 167 (erste Hälfte) auf 156/min (zweite Hälfte), der Garmin zeigt 169 → 168. Ursache: Später im Lauf hatten weniger Schritte eine erkennbare Flugphase (92 % → 87 % mit \|a\| < 3 m/s²), die Laufzeit blieb aber gleich. Jetzt zählen alle Schritte in Laufzeit als Laufschritte. Ergebnis im Replay: Laufkadenz 168,6/min (Garmin 168), Hälften 169,7 → 167,7 (Garmin 169,3 → 167,9). Die Flugphase je Schritt bleibt für das Zuschneiden: Ein Abschnitt gilt als Laufen, wenn er Laufzeit und einen Schritt mit Flugphase hat.

**Replay des 6-km-Laufs (ganze Aufnahme ab Sessionstart, 5-s-Abschnitte):** 6366 Laufschritte, 154 Gehschritte, Bodenkontakt 206 ms, Flugzeit 150 ms, Kadenz-Gleichmäßigkeit ±3,4 %, 8 Gehpausen (u. a. die drei Kalibrier-Stopps und der Teil vor dem eigentlichen Lauf). Die Splits sind nicht direkt mit dem Garmin vergleichbar, weil die Aufnahme vor dessen Start beginnt und die Distanz ohne Korrektur 6–8 % zu lang ist.

**Nicht umgesetzt:** vertikale Kopfbewegung und Höhenmeter über das Barometer, vom Team diesmal nicht gewählt.

## Änderung 22.11.2026: Aufräumen des Lauf-Codes

**Was:** Reste des automatischen Starts und Stopps entfernt und den Code vereinfacht, ohne das Verhalten der Erkennung zu ändern:

- `RunRecord.automatic` entfernt (war seit 19.11. immer `false`). Ältere Sessions mit `automatic: true` werden weiter gelesen, das Feld wird ignoriert. In der Zusammenfassung erscheint nur noch das Abzeichen „Run recovered“ für wiederhergestellte Läufe, nicht mehr „Started manually“. Alte Läufe mit `endReason: auto` zeigen „Ended automatically“.
- `RunTracker.secondsSinceRunning` entfernt, war nur für den Auto-Stopp da.
- `RunTracker.trim` mit `keepEnd`/`keepAll` in `trimRecording` aufgegangen.
- Die Zeitachse eines Laufs beginnt schon während der Aufnahme bei 0, `stop()` muss nicht mehr verschieben.
- `RunBin.runningSteps` heißt jetzt `flightSteps`, weil „Laufschritte“ in der Auswertung die Schritte in Laufzeit sind (`stepsWhileRunning`). JSON-Schlüssel `rs` unverändert.
- `stopRun()` gibt den gespeicherten Lauf zurück, die Live-Ansicht muss nicht mehr Listenlängen vergleichen.
- `_runs.csv`: Spalte `automatic` entfernt. `distance_m` kommt jetzt aus `RunStats.points` statt aus einer zweiten Kopie der Formel, die Werte sind gleich.

**Warum:** Toter Code nach dem Entfernen des Auto-Starts, und der doppelte Name `runningSteps` (Flugphase im Abschnitt, Laufzeit in der Auswertung) war verwirrend.

**Ergebnis:** `flutter analyze` ohne Befund, alle 246 Tests bestehen.

## Tests

- `run_tracker_test.dart` (14 Tests, synthetisch): Flug- und Bodenkontaktzeit, Schritte in Laufzeit samt Rückfall für alte Sessions, Splits, Gehpausen, Hälften, Gleichmäßigkeit, Vergleich nur mit früheren Läufen, Erkennung, kein automatischer Start oder Stopp, Zeitachse ab 0, doppelte und vertauschte Zeitstempel, Rücksprung der Uhr, Zuschnitt mit Gehen am Anfang, in der Mitte und am Ende samt abgeschnittener Zeit, ganze Aufnahme ohne Laufen, Pausen, Aufteilung Laufen/Gehen mit Distanzkorrektur, JSON inklusive älterer automatischer Läufe (Feld `automatic` wird ignoriert).
- `activity_run_controller_test.dart` (7 Tests): langes Laufen oder Gehen startet bzw. beendet keinen Lauf, live ungekürzte Werte, reine Gehaufnahme wird gespeichert, Schritte zählen weiter, Übungen während eines Laufs gesperrt, Kalibrierung der Schrittlänge, Wiederherstellung nach Absturz.
- `activity_run_ui_test.dart`: sofort „Recording“ ohne Laufen/Gehen-Anzeige, Live-Werte, Zusammenfassung mit Gesamt- und Laufpace, Aufteilung und abgeschnittener Zeit, Distanzkorrektur bei 320 und 390 px Breite, keine Herzfrequenz.

## Bekannte Grenzen

- **Zwei Aufnahmen mit Laufen,** eine Person: 34 s ohne Referenz und 6 km mit Garmin-Referenz für Schritte und Distanz. Die Schwelle 3 m/s² kann bei sehr flachem Laufstil (Joggen mit kaum Flugphase) oder bei lockerem Sitz des Earables anders liegen.
- **Distanz und Pace sind grobe Schätzungen.** Die Schrittlänge hängt von Körpergröße und Tempo ab. Erwartet wird ein Fehler von grob ±15–25 %, bis die Distanz einmal korrigiert wurde. Ungeprüft.
- **Keine Herzfrequenz:** entfernt, weil das Ohr-PPG beim Laufen unbrauchbar war (siehe [Auswertung](#auswertung-19112026-herzfrequenz-gegen-brustgurt)).
- **Zuschnitt in 5-s-Abschnitten:** An jedem Ende kann bis zu ein Abschnitt Gehen im Lauf bleiben.
- **Nur im Vordergrund:** Die App hält den Bildschirm während einer Session an, Tracking im Hintergrund gibt es nicht.
- **Vergessener Start:** Wer den Start vergisst, hat keinen Lauf. Die Schritte zählen trotzdem im Schrittzähler.

## Nächste Schritte

- Aufnahmen mit mehreren Personen und Tempi, gelaufene Strecke bekannt (Bahn, vermessene Runde).
- Schrittlänge abhängig von der Kadenz statt fest, z. B. aus mehreren korrigierten Läufen gelernt.
- Herzfrequenz neu bewerten: erst Messung in Ruhe und beim Gehen mit Brustgurt, dann ggf. Brustgurt per Bluetooth oder Mikrofon.
- Treppensteigen abgrenzen (Barometer).
