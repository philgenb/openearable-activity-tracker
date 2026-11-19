# Laufen

Stand: 19.11.2026. Code: [`run_tracker.dart`](../../open_wearable/lib/apps/activity_tracker/models/run_tracker.dart) (Erkennung, automatischer Start und Stopp, Zeitachse), `RunRecord` und `RunStats` in [`activity_models.dart`](../../open_wearable/lib/apps/activity_tracker/models/activity_models.dart), Ablauf im `ActivityTrackerController`, Anzeige in [`activity_run_pages.dart`](../../open_wearable/lib/apps/activity_tracker/widgets/activity_run_pages.dart).

## Anforderungen

- Laufen lässt sich manuell starten und stoppen.
- Nach mehr als 2 Minuten durchgehendem Laufen startet ein Lauf automatisch, nach mehr als 4 Minuten ohne Laufen endet er automatisch.
- Gehen am Anfang und am Ende gehört nicht zum Lauf, Gehen zwischendurch schon.
- Erfasst werden Herzfrequenz, Kadenz, Laufzeit, Pace und Distanz, am Ende als Mittelwerte und Verläufe. Alle Daten lassen sich exportieren.
- Die Distanz lässt sich korrigieren, weil sie nur geschätzt ist.
- Jeder Schritt, ob gegangen oder gelaufen, zählt weiter im Schrittzähler.

## Ansatz

Laufen ist kein eigener Modus der Engine. Der Schrittzähler läuft unverändert weiter, `RunTracker` bewertet seine Schritte zusätzlich. Deshalb zählen alle Schritte im Schrittzähler, auch während eines Laufs.

1. **Laufschritt erkennen:** Beim Laufen sind kurz beide Füße in der Luft, der Kopf ist dann fast im freien Fall. Die gesamte Beschleunigung fällt einmal pro Schritt weit unter 1 g. Beim Gehen steht immer ein Fuß am Boden. Ein Schritt gilt als Laufschritt, wenn seit dem vorigen Schritt |a| < 3 m/s² vorkam.
2. **Läuft die Person?** Ja, wenn in den letzten 6 s mindestens 4 Schritte lagen, davon mindestens 60 % Laufschritte, und der letzte Schritt höchstens 1,5 s zurückliegt.
3. **Automatischer Start:** Läuft die Person 120 s am Stück, startet ein Lauf. Pausen bis 10 s unterbrechen die Serie nicht (z. B. ein falsch erkanntes Fenster). Der Lauf wird auf den Beginn der Serie zurückdatiert, die ersten 2 Minuten gehören also dazu. Dafür hält der Tracker die letzten gut 2 Minuten Zeitachse vor. Ursprünglich waren 240 s geplant, verkürzt auf 120 s, damit auch kürzere Läufe automatisch erfasst werden; Fehlstarts verhindert die Erkennung selbst, nicht die Wartezeit (Gehen wurde nie als Laufen erkannt).
4. **Automatischer Stopp:** 240 s ohne Laufen beenden den Lauf.
5. **Zuschneiden:** Am Ende wird die Zeitachse vom ersten bis zum letzten Abschnitt mit Laufen behalten. Gehen davor und danach fällt weg, Gehen dazwischen bleibt. Das gilt auch für manuell gestartete und gestoppte Läufe. Ein Lauf ohne jedes Laufen wird nicht gespeichert.
6. **Zeitachse:** Abschnitte von 5 s mit Sensorzeit, Schritten, Laufschritten, Laufzeit und Herzfrequenz (Mittel und Maximum). Gezählt wird nur Zeit mit Sensordaten, Pausen und Verbindungsabbrüche verlängern einen Lauf also nicht und lösen auch keinen automatischen Stopp aus.

## Distanz, Pace, Kadenz, Herzfrequenz

- **Distanz:** Laufschritte × 1,0 m + Gehschritte × 0,7 m. Das Earable misst keine Position. 1,0 m entspricht etwa 10 km/h bei 165 Schritten/min, 0,7 m einem normalen Gehschritt.
- **Korrektur:** Die Distanz lässt sich in der Zusammenfassung ändern. Das Verhältnis zur Schätzung wird als persönlicher Faktor für die Schrittlänge gespeichert (begrenzt auf 0,5–2,0) und gilt für spätere Läufe. Jeder Lauf speichert die Schrittlängen, mit denen er geschätzt wurde.
- **Pace:** Dauer / Distanz über den ganzen Lauf (inklusive Gehen dazwischen). Im Verlauf je Abschnitt, mit der korrigierten Distanz skaliert.
- **Kadenz:** Laufschritte pro Minute Laufzeit. Im Verlauf: alle Schritte pro Minute je Abschnitt.
- **Herzfrequenz:** Der PPG-Sensor streamt mit 50 Hz, ausgewertet mit dem vorhandenen `PpgFilter` der Heart-Tracker-App. Als Bewegungsreferenz bekommt er die 100-Hz-Beschleunigung des Activity Trackers. Die Heart-Tracker-App stellt den Beschleunigungssensor sonst auf 50 Hz, das würde Sprunghöhen unbrauchbar machen. In die Statistik gehen nur Werte mit Signalqualität „fair“ oder „good“.

## Parameter

| Parameter | Wert | Bedeutung |
| --- | --- | --- |
| Flugphase | \|a\| < 3,0 m/s² | seit dem vorigen Schritt |
| Fenster | 6 s | letzte Schritte für die Entscheidung |
| Mindestschritte | 4 | im Fenster |
| Laufanteil | ≥ 60 % | Laufschritte im Fenster |
| Schrittpause | ≤ 1,5 s | sonst kein Laufen mehr |
| Auto-Start | 120 s | Laufen am Stück |
| Toleranz | 10 s | Unterbrechung ohne Abbruch der Serie |
| Auto-Stopp | 240 s | ohne Laufen |
| Abschnitt | 5 s | Zeitachse und Zuschnitt |
| Schrittlänge | 1,0 m Laufen, 0,7 m Gehen | × persönlicher Faktor |

## Grundlage

Aufnahme vom 18.11.2026, eine Person, OpenEarable 2.0 links, 100 Hz, Gehen, Laufen (etwa 34 s), Gehen. Keine Referenzmessung, Phasen aus dem Signal abgelesen ([Abbildung](../figures/step_replay_run.png)). Rohdaten bleiben lokal.

| | Schritte | Minimum von \|a\| je Schritt | unter 3 m/s² |
| --- | --- | --- | --- |
| Laufen | 89 | 0,4–3,8 m/s², Median 1,8 | 96 % |
| Gehen (alle 3 Aufnahmen) | 46 | 4,6–8,8 m/s² | 0 % |

**Replay mit verkürzten Zeiten (20 s statt 120 s bzw. 240 s):** Laufen erkannt ab 16,5 s (Laufbeginn etwa 15,5 s), Ende bei 51,7 s (letzter Laufschritt 50,2 s). Automatischer Start genau 20 s nach Beginn. Gehen wurde in keiner der drei Aufnahmen als Laufen erkannt.

## Tests

- `run_tracker_test.dart` (8 Tests, synthetisch): Erkennung, Auto-Start nach 2 Minuten mit Rückdatierung, Zuschnitt mit Gehen am Anfang, in der Mitte und am Ende, kurze und lange Unterbrechungen, manueller Lauf, Pausen, Statistik und Distanzkorrektur, JSON.
- `activity_run_controller_test.dart` (7 Tests): derselbe Ablauf über den Controller, Herzfrequenz, Schritte zählen weiter, Übungen während eines Laufs gesperrt, Kalibrierung der Schrittlänge, Wiederherstellung nach Absturz.
- `activity_run_ui_test.dart`: Start, Live-Werte, Zusammenfassung und Distanzkorrektur bei 320 und 390 px Breite.
- `activity_sensor_source_test.dart`: PPG mit 50 Hz, IMU bleibt bei 100 Hz, beides wird beim Beenden zurückgesetzt.

## Bekannte Grenzen

- **Nur eine Aufnahme mit Laufen,** eine Person, 34 s, ohne Referenz. Die Schwelle 3 m/s² kann bei sehr flachem Laufstil (Joggen mit kaum Flugphase) oder bei lockerem Sitz des Earables anders liegen.
- **Distanz und Pace sind grobe Schätzungen.** Die Schrittlänge hängt von Körpergröße und Tempo ab. Erwartet wird ein Fehler von grob ±15–25 %, bis die Distanz einmal korrigiert wurde. Ungeprüft.
- **Herzfrequenz beim Laufen:** Der `PpgFilter` verwirft Fenster mit starker Bewegung. Beim Laufen ist deshalb mit vielen Lücken zu rechnen. Außerdem liegt die Laufkadenz (150–180 Schritte/min) im Bereich der Herzfrequenz, Bewegungsartefakte können als Puls erscheinen. Ohne Vergleich mit einem Brustgurt sind die Werte nicht belastbar.
- **Zuschnitt in 5-s-Abschnitten:** An jedem Ende kann bis zu ein Abschnitt Gehen im Lauf bleiben.
- **Nur im Vordergrund:** Die App hält den Bildschirm während einer Session an, Tracking im Hintergrund gibt es nicht.
- **Nach einem manuellen Stopp mitten im Laufen** startet nach weiteren 2 Minuten Laufen automatisch ein neuer Lauf.

## Nächste Schritte

- Aufnahmen mit mehreren Personen und Tempi, gelaufene Strecke bekannt (Bahn, vermessene Runde) und Brustgurt als Referenz für die Herzfrequenz.
- Schrittlänge abhängig von der Kadenz statt fest, z. B. aus mehreren korrigierten Läufen gelernt.
- Herzfrequenz: Kadenz als bekannte Störfrequenz aus dem PPG-Spektrum entfernen.
- Treppensteigen abgrenzen (Barometer).
