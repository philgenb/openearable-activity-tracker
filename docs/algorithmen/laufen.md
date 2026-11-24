# Laufen

Stand: 23.11.2026. Code: [`run_tracker.dart`](../../open_wearable/lib/apps/activity_tracker/models/run_tracker.dart) (Erkennung, Zeitachse), `RunRecord` und `RunStats` in [`activity_models.dart`](../../open_wearable/lib/apps/activity_tracker/models/activity_models.dart), Ablauf im `ActivityTrackerController`, Anzeige in [`activity_run_pages.dart`](../../open_wearable/lib/apps/activity_tracker/widgets/activity_run_pages.dart).

## Anforderungen

- Ein Lauf wird nur manuell gestartet und gestoppt. Der automatische Start und Stopp wurde am 19.11.2026 entfernt, siehe [Änderung](#änderung-19112026-nur-noch-manueller-start-und-stopp).
- Gehen am Anfang und am Ende gehört nicht zum Lauf, Gehen zwischendurch schon.
- Erfasst werden Kadenz, Laufzeit, Pace und Distanz, am Ende als Mittelwerte und Verläufe. Alle Daten lassen sich exportieren. Die Herzfrequenz war anfangs ebenfalls vorgesehen und wurde am 19.11.2026 entfernt, siehe [Änderung](#änderung-19112026-herzfrequenz-entfernt).
- Die Distanz lässt sich korrigieren, weil sie nur geschätzt ist.
- Jeder Schritt, ob gegangen oder gelaufen, zählt weiter im Schrittzähler.

## Ansatz

Laufen ist kein eigener Modus der Engine. Der Schrittzähler läuft unverändert weiter, `RunTracker` bewertet seine Schritte zusätzlich. Deshalb zählen alle Schritte im Schrittzähler, auch während eines Laufs.

1. **Laufschritt erkennen:** Beim Laufen sind kurz beide Füße in der Luft, der Kopf ist dann fast im freien Fall. Die gesamte Beschleunigung fällt einmal pro Schritt weit unter 1 g. Beim Gehen steht immer ein Fuß am Boden. Ein Schritt gilt als Laufschritt, wenn seit dem vorigen Schritt eine Flugphase mit |a| < 3,5 m/s² vorkam. Bestätigt der Schrittzähler mehrere Schritte auf einmal, braucht jeder eine eigene Flugphase (bis 23.11. 3,0, siehe [Änderung vom 23.11.2026](#änderung-23112026-laufen-stabiler-erkennen)).
2. **Läuft die Person?** Ja, wenn in den letzten 6 s mindestens 4 Schritte lagen, davon mindestens 60 % Laufschritte, und der letzte Schritt höchstens 1,5 s zurückliegt. Läuft die Person bereits, reichen 40 %. Der Beginn wird dadurch etwas verspätet erkannt und in der Aufzeichnung jedes Mal zurück bis zur ersten Flugphase korrigiert, siehe [Änderung vom 24.11.2026](#änderung-24112026-beginn-des-laufens).
3. **Start und Stopp:** nur durch die Person. Die Karte „Running“ öffnet zuerst eine Bereitschaftsansicht, erst „Start run“ beginnt die Aufnahme. Beendet wird durch 3 s Halten, siehe [Änderung](#änderung-23112026-startknopf-und-halten-zum-beenden). Die Zeitachse beginnt beim Start, Zeit davor gehört nicht zum Lauf.
4. **Aufzeichnen:** Ab dem Start wird alles aufgezeichnet. Ob gerade gelaufen oder gegangen wird, ändert während der Aufnahme nichts; die Live-Ansicht zeigt nur „Recording“ und Werte seit dem Start.
5. **Zuschneiden beim Stopp:** Behalten wird die Zeitachse vom ersten bis zum letzten Abschnitt mit Laufen. Gehen, Stehen sowie Starten und Beenden der Aufnahme davor und danach fallen weg, Gehen dazwischen bleibt. Die abgeschnittene Zeit wird gespeichert und angezeigt. Ein Abschnitt zählt als Laufen, wenn er Laufzeit **und** mindestens einen Laufschritt enthält. Eine Aufnahme ganz ohne Laufen wird ungekürzt gespeichert.
6. **Zeitachse:** Abschnitte von 5 s mit Sensorzeit, Schritten, Laufschritten und Laufzeit. Gezählt wird nur Zeit mit Sensordaten, Pausen und Verbindungsabbrüche verlängern einen Lauf also nicht. Lücken bis 0,6 s werden vorher linear aufgefüllt und zählen mit, längere werden als fehlende Daten angezeigt, siehe [Änderung vom 24.11.2026](#änderung-24112026-datenlücken-auffüllen). Als Lücke gilt ein Sprung der Sensorzeit über 0,12 s oder mehr als 0,5 s zurück (Neustart der Uhr). Lücken bis 1,5 s behalten die Schritte im Fenster und den Zustand, längere und ein Neustart der Uhr setzen beides zurück. Doppelte oder leicht vertauschte Samples werden übersprungen, siehe [Änderung vom 19.11.2026](#änderung-19112026-doppelte-zeitstempel).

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
| Flugphase | \|a\| < 3,5 m/s² | seit dem vorigen Schritt |
| Getrennte Flugphasen | > 0,15 s Abstand | sonst eine |
| Fenster | 6 s | letzte Schritte für die Entscheidung |
| Mindestschritte | 4 | im Fenster |
| Laufanteil | ≥ 60 %, danach ≥ 40 % | Laufschritte im Fenster, um Laufen zu beginnen bzw. beizubehalten |
| Schrittpause | ≤ 1,5 s | sonst kein Laufen mehr |
| Abschnitt | 5 s | Zeitachse und Zuschnitt |
| Lücke | > 0,12 s vor oder > 0,5 s zurück | sonst Sample überspringen, wenn Zeit nicht vorrückt |
| Rücksetzen | Lücke > 1,5 s oder Neustart der Uhr | Fenster und Zustand |
| Auffüllen | Lücke > 0,12 s bis 0,6 s | nur während eines Laufs, 100 Hz, linear |
| Fehlende Daten | Lücke > 0,6 s | angezeigt, zählt nicht zum Lauf |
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

## Auswertung 23.11.2026: Laufen als Gehen erkannt

**Aufbau:** Lauf draußen am 22.11.2026, 10,6 km, etwa 80 min, eine Person, OpenEarable 2.0 links, 100 Hz, Pace etwa 7:35 min/km. In der App zwei Läufe derselben Session (0,6 km und 10 km). Referenz: Garmin-Uhr über die ganze Strecke, 4794 s Timerzeit, 13160 Schritte. Laut Garmin wurde nicht gegangen: Kadenz im Lauf um 165/min, unter 150/min nur in den ersten Sekunden und nach der Pause von 15 s. Die Schritte der ganzen Session im Replay: 13232, identisch mit der App.

**Problem:** Im 10-km-Lauf meldet die App 514 s von 4515 s (11 %) und 1385 von 12383 Schritten als Gehen. Über die ganze Garmin-Zeit ohne Pause sind es 547 s.

| Ursache | Zeit als Gehen | Anteil |
| --- | --- | --- |
| zu wenige Schritte mit \|a\| < 3 m/s² (unter 60 %) | 461 s | 84 % |
| Datenlücke > 0,12 s leert das Schrittfenster | 81 s | 15 % |
| kein Schritt seit 1,5 s oder unter 4 Schritte | 6 s | 1 % |

**Ursache 1, Schwelle:** Das Minimum von \|a\| je Schritt steigt im Lauf von im Median 1,7–1,8 (Minute 5–20) auf 2,6–2,7 m/s² (Minute 65–80). Unter 3 m/s² liegen anfangs 95–99 % der Schritte, später etwa 70 %, dann fällt das 6-s-Fenster regelmäßig unter 60 %. Von den verfehlten Schritten in diesen Abschnitten liegen 82 % zwischen 3 und 4 m/s² (Median 3,45), also knapp daneben und weit vom Gehen (ab 4,6, Median 7,4 m/s²). Abbildung: [Minimum je Schritt und Gehanteil](../figures/outside10k_flight_minimum.png).

**Warum das Minimum steigt:** Die Dauer der Flugphase (\|a\| < 8 m/s²) bleibt bei etwa 0,14 s, die Kadenz auch. Pro Minute hängt das Minimum mit dem Median der Aufprallspitzen zusammen (r = −0,48), kaum mit Pace, Puls oder Bodenkontakt (\|r\| ≤ 0,14). Der Restvektor im Minimum zeigt überwiegend in eine feste Sensorrichtung und wächst von 1,3 auf 2,2 m/s², zugleich dreht sich der mittlere Beschleunigungsvektor um etwa 9°. Das passt zu einem verrutschten Earable oder veränderter Kopfhaltung; trennen lässt sich das mit einer Aufnahme nicht. Eine Drift des Sensors ist weniger wahrscheinlich: In Ruhe 10,0 m/s² vorher, 9,8–9,9 m/s² nachher. Das linke und rechte Bein unterscheiden sich messbar (im Median 0,56 statt zufällig 0,20 m/s²), erklären die Abschnitte aber nur zu einem kleinen Teil.

**Ursache 2, Datenlücken:** 94 Lücken über 0,12 s, größte 0,41 s, zusammen 15 s, davon 55 in Minute 20–30. Jede leert das 6-s-Fenster des `RunTracker` und setzt den Schrittzähler zurück. Bis wieder 4 Schritte bestätigt sind, gilt die Zeit als Gehen. Aus 15 s Datenverlust werden so 81 s Gehen.

**Versuch (Replay; umgesetzt wurde eine vorsichtigere Variante, siehe [Änderung vom 23.11.2026](#änderung-23112026-laufen-stabiler-erkennen)):** Zeit als Gehen in 4790 s, Schrittzähler unverändert.

| Schwelle | Fenster bei Lücke leeren (heute) | Fenster behalten |
| --- | --- | --- |
| **3,0 (heute)** | 547 s | 492 s |
| 3,5 | 154 s | 97 s |
| 4,0 | 97 s | 40 s |
| 4,5 | 90 s | 33 s |

In den drei Gehaufnahmen vom 18.11. (42 Gehschritte) ändert keine der Schwellen etwas, auch nicht in den Gehabschnitten vor und nach diesem Lauf. Der 6-km-Lauf vom 19.11. bleibt fast gleich (2268 → 2285 s Laufen bei 4,0).

**Erste Empfehlung:** Schwelle 4,0 m/s², Fenster bei kurzen Lücken behalten. 4,5 bringt kaum mehr und liegt direkt unter dem kleinsten Gehschritt (4,56 m/s²).

**Einschränkung:** Die Schwelle wäre an diesem Lauf gewählt, dieselbe Person, wenige Gehschritte. Vor dem Umstellen fehlen zügiges Gehen und weitere Personen.

**Werkzeuge:** Replay-Tool mit neuer Option `--samples-csv`, Skript [`run_walking_patches.py`](../figures/run_walking_patches.py). Es prüft, dass seine Kopie des Klassifikators in jedem Sample mit dem Replay übereinstimmt, und zeichnet die ganze Aufnahme im Stil von [`step_replay_run.png`](../figures/step_replay_run.png) mit markierten Gehabschnitten (`--before` für den Stand vor dem 23.11.; 100 px je Sekunde, 21 PNG-Teile, `index.html` fügt sie zu einem Streifen zusammen). Die Teile zeigen die Rohdaten und bleiben lokal.

## Änderung 23.11.2026: Laufen stabiler erkennen

**Was:** Drei Änderungen am `RunTracker`, der Schrittzähler bleibt unverändert.

1. **Kurze Lücken behalten die Schritte:** Eine Lücke von 0,12 bis 1,5 s leert das 6-s-Fenster nicht mehr und beendet Laufen nicht. Die Zeit der Lücke zählt weiter nicht zum Lauf. Längere Lücken und ein Neustart der Uhr setzen wie bisher zurück.
2. **Hysterese:** Laufen beginnt wie bisher ab 60 % Schritten mit Flugphase, endet aber erst unter 40 %.
3. **Schwelle** für die Flugphase von 3,0 auf 3,5 m/s².

**Warum so:** Siehe [Auswertung](#auswertung-23112026-laufen-als-gehen-erkannt). Die Daten stammen von einer Person, deshalb sollten die Änderungen möglichst wenig von Körper und Laufstil abhängen. Die Lückenbehandlung hängt gar nicht davon ab. Die Hysterese macht den Einstieg nicht leichter. In der Flugphase ist jede Person im freien Fall, und 3,5 bleibt 1,06 m/s² unter dem kleinsten Gehschritt (4,56).

**Ergebnis (Replay, 10,6-km-Lauf, 4790 s Garmin-Zeit ohne Pause, durchgehend gelaufen):** Zeit als Gehen 547 → 38 s, Abschnitte als Gehen in der ganzen Aufnahme 197 → 27. Einzeln:

| | Ende unter 60 % | Ende unter 40 % |
| --- | --- | --- |
| 3,0, Fenster leeren (vorher) | **547 s** | 267 s |
| 3,0, Fenster behalten | 491 s | 211 s |
| 3,5, Fenster leeren | 154 s | 95 s |
| 3,5, Fenster behalten | 96 s | **38 s** (jetzt) |
| 4,0, Fenster behalten | 40 s | 33 s |

Von den 38 s gehen 25 s auf Datenlücken zurück (der Schrittzähler braucht danach weiter einige Schritte), 9 s auf den Flugphasenanteil, 4 s auf fehlende Schritte, 1 s auf unter 4 Schritte. Im 6-km-Lauf vom 19.11. steigt die Laufzeit über die ganze Aufnahme von 2252 auf 2296 s.

**Gehen:** In den drei Gehaufnahmen vom 18.11. ist nichts anders, auch das Ende des Laufens wird dort zur selben Zeit erkannt (51,7 s). In den 10,6-km-Daten kommen nach dem Lauf 0,7 s als Laufen dazu, davor sind es wie vorher 2,3 s (Bewegungen ohne Referenz).

**Andere Personen, abgeschätzt:** Das Minimum jedes Schritts verschoben, als hätte die Person flachere Flugphasen (Variante der Simulation ohne Rücksetzen des Minimums an Lücken, daher 40 statt 38 s):

| Minimum verschoben um | 0 | +0,5 | +1,0 m/s² |
| --- | --- | --- | --- |
| vorher | 547 s | 2023 s | 3717 s |
| jetzt | 40 s | 213 s | 1382 s |
| Schwelle 4,0 mit denselben Änderungen | 35 s | 40 s | 213 s |

Umgekehrt entsteht mit um bis zu 1,5 m/s² tieferen Gehschritten kein zusätzliches falsches Laufen, bei 2,0 m/s² 2,3 s. Eine Verschiebung ist nur ein grobes Modell für andere Personen und ersetzt keine Messung.

**Preis:** Geht jemand nach dem Laufen ohne Pause weiter, wird das später erkannt, simuliert nach 2,6–3,9 statt 0,8–2,8 s (165 auf 110 Schritte/min). Sehr kurze Gehpausen können verloren gehen.

**Verworfen:**

- Schwelle 4,0: bringt hier kaum mehr und lässt weniger Abstand zu zügigem Gehen. Wäre bei Personen mit flacherer Flugphase besser, deshalb erst mit weiteren Aufnahmen entscheiden. 4,5 liegt direkt unter dem kleinsten Gehschritt.
- Zwei Maxima je Schritt als zweites Merkmal (Abstand mindestens 1 m/s²): 76 % der Laufschritte, aber nur 63 % der Zweifelsfälle (Minimum 3–4,5) und über den Lauf von 99 auf 50 % fallend, dazu 8 % der Gehschritte. Versagt also gerade dann, wenn auch die Flugphase flacher wird, und hängt vermutlich vom Fußaufsatz ab.
- Spanne (Maximum minus Minimum über 13 m/s²) oder Schrittabstand unter 0,42 s: trennen hier gut (96–98 % der Zweifelsfälle, höchstens 3 % der Gehschritte), hängen aber von Gewicht, Schuhen, Untergrund und Beinlänge ab, und der Sensor schneidet bei ±2 g ab.

**Einschränkung:** Werte an diesem Lauf gewählt, eine Person, 42 Gehschritte. Live auf dem Gerät nicht getestet. Bodenkontakt- und Flugzeit werden nur aus Schritten mit Flugphase berechnet, also jetzt aus etwas mehr Schritten (Replay: 222 ms vorher wie jetzt).

## Änderung 23.11.2026: Startknopf und Halten zum Beenden

**Was:** Die Karte „Running“ startet keinen Lauf mehr, sondern öffnet die Laufansicht im Zustand „Ready“. Der Lauf beginnt mit „Start run“, gesperrt bis die Kalibrierung steht. An derselben Stelle steht danach „Hold to end run“. Beenden braucht 3 s Halten mit Fortschrittsanzeige und Vibration; Loslassen oder mehr als 48 px Bewegung bricht ab. Das Beenden einer Session ist unverändert. Neues Widget `ActivityHoldButton`.

**Warum:** Wunsch des Teams. Ein Tipp auf die Karte startete bisher sofort die Aufnahme, ein versehentlicher Tipp beendete einen Lauf unwiderruflich. Weil Start und Ende an derselben Stelle liegen, würde ein doppelter Tipp den Lauf sonst gleich wieder beenden. Halten statt Schieben: passt neben „Pause“ und geht beim Laufen leichter. Die Gestenerkennung von Flutter bricht schon bei wenigen Pixeln Bewegung ab, deshalb wertet der Knopf die Berührung selbst aus. Für Bedienungshilfen gibt es die Aktion „lange drücken“.

**Verworfen:** Halten auch zum Beenden einer Session (auf Wunsch des Teams nur für Läufe), 1,5 s Haltezeit (auf Wunsch des Teams verlängert), Schieberegler (braucht die volle Breite), Rückfrage-Dialog für den Lauf (zwei versehentliche Tipps reichen, beim Laufen schlecht zu lesen).

**Ergebnis:** Knöpfe bei 320 und 390 px geprüft, Start und Ende liegen deckungsgleich. Auf dem Gerät noch nicht getestet.

## Änderung 24.11.2026: Datenlücken auffüllen

**Was:** Nur während eines Laufs füllt `RunGapFiller` Lücken von 0,12 bis 0,6 s linear auf (Beschleunigung und Gyroskop, 100 Hz), bevor Schrittzähler und `RunTracker` sie sehen. Die aufgefüllte Zeit zählt zum Lauf. Längere Lücken zählen nicht zum Lauf; ihre Summe steht als „Data missing due to connection issues“ in der Laufansicht, bei Verbindungsabbruch und in der Zusammenfassung, sofern sie größer als 0 ist (je Abschnitt als `missing_s` im Export). Pausen und Hintergrundzeit sind keine fehlenden Daten. Fehlzeit im weggeschnittenen Anfang oder Ende fällt mit weg.

**Warum:** Jede Lücke über 0,12 s setzt den Schrittzähler zurück, der danach drei Schritte zur Bestätigung braucht. Im 10,6-km-Lauf gab es 94 solche Lücken (zusammen 15,4 s, längste 0,41 s), davon 52 in einer Minute. Gerade dort fehlten Schritte.

**Abgrenzung:** Sprünge und Liegestütze sind unverändert. Im Schrittmodus werden Sprünge mit erkannt; ein aufgefülltes Sample verwirft dort wie bisher die Lücke einen angefangenen Sprung, damit erfundener Stillstand oder Flug keinen Sprung ergibt. Aufgefüllte Samples setzen kein Flug-Minimum (zwischen zwei entgegengesetzten Beschleunigungen läuft die Interpolation nahe 0) und liefern keine Bodenkontaktzeit. Während einer Kalibrierung wird nicht aufgefüllt, weil eine Gerade wie Stillstand aussieht. Im Roh-Export stehen nur gemessene Samples.

**Ergebnis (Replay):**

| | ohne Auffüllen | mit Auffüllen | Garmin |
| --- | --- | --- | --- |
| 10,6 km: Schritte (gekürzter Lauf) | 13 137 | 13 204 | 13 160 |
| 10,6 km: Zeit als Gehen (Garmin-Zeit) | 38 s | 22 s | 0 s |
| 10,6 km: Abschnitte als Gehen | 27 | 17 | 0 |
| 6 km: Schritte (gekürzter Lauf) | 6520 | 6542 | 6504 |

Die Gesamtzahl der Schritte wird gegen die Uhr nicht genauer (−0,2 → +0,3 % und +0,2 → +0,6 %), der Gewinn liegt in den Abschnitten mit Lücken. Keine Lücke über 0,6 s in beiden Läufen.

**Wie lange Lücken lassen sich auffüllen?** In den 10,6-km-Lauf alle 8–12 s eine künstliche Lücke gesetzt (472 Stück), Schritte der ganzen Session gegenüber der Aufnahme ohne künstliche Lücken (13 298). Gemessen mit der zuerst eingebauten Grenze 0,9 s:

| Länge der Lücken | ohne Auffüllen | mit Auffüllen | als Gehen ohne / mit |
| --- | --- | --- | --- |
| 0,2 s | −5,4 % | **−0,5 %** | 183 / 91 s |
| 0,3 s | −6,6 % | **−1,2 %** | 203 / 118 s |
| 0,4 s | −7,8 % | **−2,4 %** | 228 / 147 s |
| 0,5 s | −9,0 % | **−3,9 %** | 287 / 207 s |
| 0,6 s | −10,7 % | −9,6 % | 371 / 408 s |
| 0,75 s | **−13,0 %** | −18,5 % | 471 / 665 s |
| 0,88 s | **−15,4 %** | −21,6 % | 580 / 735 s |

Bis etwa 0,5 s hilft das Auffüllen deutlich, bei 0,6 s ist es etwa neutral (Schrittzahl etwas besser, Erkennung etwas schlechter), darüber schadet es beiden; nur die Laufdauer bliebe vollständig. Eine so lange Gerade enthält keine Schritte, und der Schrittzähler behandelt den Bruch im Rhythmus vermutlich schlechter als einen Neustart (nicht im Einzelnen untersucht).

**Gehen:** Künstliche Lücken von 0,3 bis 0,85 s (noch mit Grenze 0,9 s, alle 3–5 s, je 5 Varianten) in drei kurzen Aufnahmen vom 18.11.: keine falschen Sprünge, in den beiden Aufnahmen ohne Laufen keine falsche Laufzeit, einzelne zusätzliche Schritte (höchstens 12 statt 10 bzw. 11 statt 9).

**Grenze:** zuerst 0,9 s (Wunsch des Teams), nach dieser Tabelle am selben Tag auf 0,6 s gesenkt. 0,6 s statt 0,5 s hält die Laufdauer auch bei etwas längeren Lücken vollständig; für die Schrittzahl macht es kaum einen Unterschied. Lücken darüber zählen nicht zum Lauf und erscheinen als fehlende Daten.

**Verworfen:** Grenze 0,9 s (siehe Tabelle), Grenze 0,12 s einfach anheben (die Filter sähen einen Sprung), kürzere Lücken unter 0,12 s ebenfalls auffüllen (13 294 statt 13 298 Schritte, kein Gewinn), geschätzte Schritte aus der Kadenz für lange Lücken (erfundene Werte, bisher keine so lange Lücke).

**Einschränkung:** Eine Person, zwei Läufe. Live nicht getestet. Bei mehr als 2 s ohne Daten verlangt die App weiterhin Stillstand zum Kalibrieren; Laufen bis dahin zählt nicht zum Lauf und erscheint auch nicht als fehlende Daten.

**Offen:** Live-Test, Ursache der Lücken.

## Änderung 24.11.2026: Beginn des Laufens

**Problem:** Im Diagramm des 10,6-km-Laufs war bei −0:37 (Gehen und Stehen vor dem Lauf) 2,3 s Laufen erkannt, und die ersten 3,6 s des echten Laufs waren Gehen.

**Analyse:**

1. Der Schrittzähler bestätigt die ersten drei Schritte zusammen. `RunTracker` nahm für alle dasselbe Minimum. Ein einziges Tief (2,76 m/s² bei −0:39, eine andere Bewegung kurz nach dem Start) machte so drei Laufschritte, mit dem nächsten Schritt 75 %. Der Zuschnitt beginnt beim ersten Laufen, deshalb blieben etwa 40 s Gehen und Stehen im Lauf.
2. Beim Übergang liegen noch Gehschritte im 6-s-Fenster, die 60 % werden erst nach einigen Laufschritten erreicht.
3. Der Schrittzähler zählte von 0:00 bis 0:10 nur jeden zweiten Schritt. Nach dem Gehen (0,58 s je Schritt) wirkt ein Laufschritt (0,36 s) zu kurz und wird als Ausreißer übersprungen, zwei zusammen (0,72 s) passen. Mindestens 10 Schritte fehlen. Ein solcher Abschnitt kommt im Lauf nur hier vor. Danach im Schrittzähler behoben, siehe [Änderung dort](schrittzaehler.md#änderung-24112026-kein-halber-takt-beim-loslaufen) (13 188 statt 13 172 Schritte, Laufdauer und Laufzeit unverändert).

**Änderung:**

1. **Flugphasen zählen:** Von n zusammen bestätigten Schritten sind höchstens so viele Laufschritte, wie es seit dem vorigen Schritt (höchstens n × 1,5 s) getrennte Flugphasen gab. Tiefs mit höchstens 0,15 s Abstand sind eine Flugphase.
2. **Beginn korrigieren:** Bei jedem Wechsel auf Laufen, auch nach jeder Gehpause, werden Zeit und Schritte ab der ersten Flugphase davor von Gehen auf Laufen umgebucht. Grenzen: der letzte Schritt ohne Flugphase, eine Pause über 1,5 s zwischen zwei Flugphasen und das 6-s-Fenster. Live ändert sich nichts, weil Laufen und Gehen erst in der Zusammenfassung zählen.

**Warum Flugphasen statt Schritte für die Korrektur:** Schritte können fehlen (siehe 3.), die Tiefs nicht. Eine Korrektur nur über die Schritte im Fenster hätte eine Pause im Stehen von bis zu 6 s als Laufen gebucht.

**Ergebnis (Replay, mit Auffüllen der Lücken):**

| 10,6-km-Lauf | vorher | jetzt | Garmin |
| --- | --- | --- | --- |
| Beginn des Laufens | −0:37, dann 0:03,6 | −0:00,2 | 0:00 |
| Dauer des gekürzten Laufs | 4850 s | 4810 s | 4809 s (mit 15 s Pause) |
| Schritte im gekürzten Lauf | 13 204 | 13 172 | 13 160 |
| als Gehen erkannt (Garmin-Zeit ohne Pause) | 22 s | 6 s | 0 s |
| Laufen außerhalb der Garmin-Zeit | 4,4 s | 2,3 s | 0 s |

Die Garmin-Pause (15 s Stehen ab 2:49) bleibt Gehen, Laufen beginnt danach bei 3:04,5. Flugphasen zu zählen kostet an einer Stelle 0,3 s (4:27). Nach dem Lauf bleiben 2,1 s zu viel Laufen, weil das Ende weiterhin verspätet erkannt wird. 6-km-Lauf: Laufzeit 2318 → 2323 s, Schritte unverändert. Aufnahmen vom 18.11.: Gehen–Laufen–Gehen 33,6 → 34,2 s Laufen (etwa 34 s gelaufen), die beiden ohne Laufen weiter 0 s.

**Verworfen:** Rückblick je Schritt auf 1,0 s begrenzen (entfernte den Fehler nur zufällig, das Tief lag 1,01 s zurück). Intervall gleichmäßig auf die Schritte aufteilen (4,7 s mehr Gehen im Lauf). Kürzeres Fenster (mehr falsche Wechsel).

**Offen:** Live-Test.

## Tests

- `run_gap_filler_test.dart` (4 Tests): lineares Auffüllen, Grenzen, Duplikate, Pausen und Uhrwechsel, keine Sprünge aus aufgefüllten Samples.
- `run_tracker_test.dart` (25 Tests, synthetisch): eigene Flugphase je Schritt, Korrektur des Beginns auch nach Gehpausen, kein Stehen als Laufen, aufgefüllte Samples ohne Flugphase, Fehlzeit samt Zuschnitt und JSON, flache Flugphasen gegen tiefste Gehschritte, Hysterese, Wechsel von Laufen zu Gehen unter 5 s, kurze Lücke behält Laufen ohne Zeit zu zählen, kurze Lücken beim Gehen, Rücksetzen nach langer Lücke, Flug- und Bodenkontaktzeit, Schritte in Laufzeit samt Rückfall für alte Sessions, Splits, Gehpausen, Hälften, Gleichmäßigkeit, Vergleich nur mit früheren Läufen, Erkennung, kein automatischer Start oder Stopp, Zeitachse ab 0, doppelte und vertauschte Zeitstempel, Rücksprung der Uhr, Zuschnitt mit Gehen am Anfang, in der Mitte und am Ende samt abgeschnittener Zeit, ganze Aufnahme ohne Laufen, Pausen, Aufteilung Laufen/Gehen mit Distanzkorrektur, JSON inklusive älterer automatischer Läufe (Feld `automatic` wird ignoriert).
- `activity_run_controller_test.dart` (9 Tests): kurze Lücken aufgefüllt, lange als Fehlzeit, nichts davon ohne Lauf oder in Pausen, langes Laufen oder Gehen startet bzw. beendet keinen Lauf, live ungekürzte Werte, reine Gehaufnahme wird gespeichert, Schritte zählen weiter, Übungen während eines Laufs gesperrt, Kalibrierung der Schrittlänge, Wiederherstellung nach Absturz.
- `activity_run_ui_test.dart`: Öffnen startet keinen Lauf, Startknopf, Tippen, kurzes Halten und Abrutschen beenden nicht, Halten beendet den Lauf, Bedienungshilfen, „Recording“ ohne Laufen/Gehen-Anzeige, Live-Werte, Zusammenfassung mit Gesamt- und Laufpace, Aufteilung und abgeschnittener Zeit, Distanzkorrektur bei 320 und 390 px Breite, keine Herzfrequenz.

## Bekannte Grenzen

- **Drei auswertbare Läufe draußen,** eine Person: 34 s ohne Referenz, 6 km und 10,6 km mit Garmin-Referenz. Im 10,6-km-Lauf wurden 11 % als Gehen erkannt, nach der [Änderung vom 23.11.2026](#änderung-23112026-laufen-stabiler-erkennen) im Replay unter 1 %. Die Schwelle 3,5 m/s² kann bei sehr flachem Laufstil (Joggen mit kaum Flugphase) oder bei lockerem Sitz des Earables anders liegen.
- **Distanz und Pace sind grobe Schätzungen.** Die Schrittlänge hängt von Körpergröße und Tempo ab. Erwartet wird ein Fehler von grob ±15–25 %, bis die Distanz einmal korrigiert wurde. Ungeprüft.
- **Keine Herzfrequenz:** entfernt, weil das Ohr-PPG beim Laufen unbrauchbar war (siehe [Auswertung](#auswertung-19112026-herzfrequenz-gegen-brustgurt)).
- **Zuschnitt in 5-s-Abschnitten:** An jedem Ende kann bis zu ein Abschnitt Gehen im Lauf bleiben.
- **Nur im Vordergrund:** Die App hält den Bildschirm während einer Session an, Tracking im Hintergrund gibt es nicht.
- **Vergessener Start:** Wer den Start vergisst, hat keinen Lauf. Die Schritte zählen trotzdem im Schrittzähler.

## Nächste Schritte

- Zügiges Gehen und sehr langsames Joggen mit mehreren Personen, danach über die Schwelle 4,0 entscheiden.
- Aufnahmen mit mehreren Personen und Tempi, gelaufene Strecke bekannt (Bahn, vermessene Runde).
- Schrittlänge abhängig von der Kadenz statt fest, z. B. aus mehreren korrigierten Läufen gelernt.
- Herzfrequenz neu bewerten: erst Messung in Ruhe und beim Gehen mit Brustgurt, dann ggf. Brustgurt per Bluetooth oder Mikrofon.
- Treppensteigen abgrenzen (Barometer).
