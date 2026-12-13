# Sprunghöhe

Stand: 13.12.2026 (`heuristic-6`). Code: [`activity_engine.dart`](../../open_wearable/lib/apps/activity_tracker/models/activity_engine.dart), Klasse `_JumpDetector`. Grundlage ist Phils Prototyp vom 06.11.2026.

## Ansatz: Flugzeit

Während der Flugphase ist der Kopf im freien Fall, der Beschleunigungssensor misst dann fast 0 g. Aus der Flugzeit `t` folgt die Höhe des Körperschwerpunkts:

```text
h = g · t² / 8
```

Das ist dieselbe Methode, die Kontaktmatten und Slow-Motion-Apps nutzen. Sie setzt voraus, dass Absprung- und Landehaltung gleich sind (gestreckte Beine). Seit 01.12.2026 prüft eine zweite Schätzung aus der Absprunggeschwindigkeit genau diese Annahme, siehe [Gegenprobe](#gegenprobe-über-die-absprunggeschwindigkeit-01122026).

**Ablauf im Detektor** (seit 13.12.2026, `heuristic-6`):

1. **Bereit:** Im Sprung-Test immer. Im Schritt-Modus erst nach mindestens 0,5 s ruhig stehen (|a| innerhalb ±0,8 m/s² um die kalibrierte Schwerkraft, Gyro < 0,3 rad/s). Ein Abdruck zählt nur innerhalb von 2 s danach.
2. **Landung:** |a| steigt über 12,3 m/s², nachdem in den 0,3 s davor Freifall (< 3,5 m/s²) war. Die Landung gilt erst, wenn 0,15 s lang kein Freifall mehr kommt. Sonst war es eine Spitze in der Luft (Beine anziehen). Landezeit = letzte Überschreitung von 3,5 m/s² vor dem Aufprall.
3. **Absprung, rückwärts gesucht:** Im Puffer der letzten 1,3 s sucht der Detektor alle Phasen über 12,3 m/s² zwischen 0,95 s und 0,08 s vor der Landung. Der **Haupt-Abdruck** ist die Phase mit dem größten Impuls (Summe von |a| − g). Absprung = erste Unterschreitung von 0,75 g danach. Phasen, die noch zum Aufprall der vorigen Landung gehören, zählen nicht.
4. **Flugzeit** = Landung − Absprung − 58 ms (`jumpFlightOffset`). Gültig bei 0,12–0,85 s Rohzeit.
5. **Warnung „Beine angezogen?“** (`legPull`), wenn nach dem Haupt-Abdruck noch eine Phase über 12,3 m/s² kommt, |a| in der Luft im Mittel über 4,5 m/s² liegt oder zwischen Absprung und erstem Freifall-Sample mehr als 0,1 s liegen. Die Höhe bleibt gültig.

Die bis 12.12. geltende Regel „Spitze innerhalb von 80 ms nach dem Absprung = Fuß drückt noch, Suche beginnt neu“ ist entfallen, siehe [Umbau 13.12.](#umbau-absprung-am-ende-des-haupt-abdrucks-heuristic-6-13122026).

Die Ruhephase im Schritt-Modus verhindert, dass die kurzen Flugphasen beim Joggen als Sprünge zählen. Im Sprung-Test hat der Nutzer Sprünge angekündigt, dort reicht Abdruck plus Freifall.

## Parameter

| Parameter | Wert | Bedeutung |
| --- | --- | --- |
| Freifall-Schwelle | 3,5 m/s² (0,36 g) | Landung und Freifall-Erkennung. Aus dem Prototyp vom 06.11.2026, gegen Video geprüft |
| Absprung-Schwelle | 0,75 g | Kopf entlastet nach dem Haupt-Abdruck. 5–9,8 m/s² liefern fast dasselbe, 3,5 m/s² ist deutlich schlechter (13.12.2026, 45 Sprünge) |
| Abdruck/Aufprall | 12,3 m/s² | Abdruck-Phasen und Aufprall |
| Landebestätigung | 0,15 s | so lange kein Freifall nach dem Aufprall |
| Suchfenster Absprung | 0,08–0,95 s vor der Landung | Puffer 1,3 s |
| Gültige Flugzeit | 0,12–0,85 s Rohzeit | entspricht ca. 1,8–89 cm |
| Mindestrate | 40 Hz | langsamere Samples → keine Höhe |
| Bereitschaftsfenster | 2 s | Zeit zwischen Ruhe und Abdruck (nur Schritt-Modus) |
| `jumpFlightOffset` | 58 ms | Median über 36 saubere Video-Sprünge (13.12.2026), vorher 40 ms mit der 0,36-g-Schwelle |
| Warnung angezogene Beine | Spitze nach Haupt-Abdruck, Mittel in der Luft > 4,5 m/s² oder > 0,1 s bis Freifall | an Session 1, 5, 8 abgelesen |

## Änderungen gegenüber dem Prototyp (07.11.2026)

**1. Abgeschnittene Spitzen machen die Höhe nicht mehr ungültig.** Der Prototyp verwarf jeden Sprung, bei dem eine Achse ±2 g erreichte. Bei der Landung erreicht der Kopf aber typischerweise mehrere g, damit hätte fast jeder echte Sprung keine Höhe bekommen. In die Höhe gehen nur die Zeitpunkte ein, an denen |a| die Schwelle von 0,36 g kreuzt. Ob die Spitze danach bei 2 g abgeschnitten wird, ändert an diesen Zeitpunkten nichts. Für Schritte und Wiederholungen bleibt die Clipping-Erkennung unverändert.

**2. Absprung und Landung werden zwischen zwei Samples interpoliert.** Bei 100 Hz lag der Zeitpunkt bisher bis zu 10 ms daneben, pro Ende. Die Höhe reagiert darauf empfindlich: `dh/dt = g·t/4`, bei 0,5 s Flugzeit sind 10 ms also rund 1,2 cm. Jetzt wird linear zwischen dem letzten Sample über und dem ersten unter der Schwelle interpoliert (und umgekehrt bei der Landung). Ein Test mit synthetischem Signal und vier verschiedenen Abtastphasen zeigt: Mit Interpolation liegt die Flugzeit innerhalb 1 ms, ohne lag sie 7 ms daneben.

**3. Kalibrier-Knopf `flightOffset`.** Am Ohr misst der Detektor die Flugzeit vermutlich etwas zu lang: Die 0,36-g-Schwelle wird kurz vor dem Abheben der Zehen unterschritten, und der Landestoß kommt am Kopf leicht verzögert an. Beides führt zu überschätzten Höhen. Wie groß der Fehler ist, kann nur ein Vergleich mit einer Referenz zeigen. Bis dahin steht der Wert auf 0.

## Erster Hardware-Test (13.11.2026)

**Aufbau:** 1 Person (JP), OpenEarable 2.0, ca. 100 Hz, App-Sprung-Test, keine Referenzmessung. 4 Sprünge in einer Session von 96 s. Die App zeigte für keinen Sprung eine Höhe an, nur „—“.

**Befund aus der Roh-CSV:** Alle vier Flugphasen sind klar sichtbar (|a| 0,6–2,5 m/s² über 0,37–0,42 s). Der Detektor hat sie aus drei Gründen verworfen:

1. **Ausholbewegung zu lang.** Von der letzten ruhigen Phase bis zum Abdruck vergingen ≥ 0,7 s, das Fenster war genau 0,7 s.
2. **Schein-Flug im Abdruck.** Beim Abdruck kommen einzelne Samples unter 3,5 m/s² vor (Vibration, z. B. 2,4 m/s² für 10 ms). Der Detektor wertete das als Absprung, verwarf den 10-ms-„Flug“ und setzte danach 0,8 s Sperrzeit. Der echte Flug fiel genau in diese Sperre.
3. **Keine Ruhephase.** Vor Sprung 3 bewegte sich der Kopf (Gyro 0,3–0,6 rad/s), und die Ruheprüfung nutzte fest 9,81 m/s², während dieses Earable in Ruhe 10,0–10,3 m/s² misst.

**Änderung:** Fenster 2 s, kurze Unterschreitungen ohne Sperrzeit verwerfen, Ruheprüfung gegen die kalibrierte Schwerkraft, im Sprung-Test keine Ruhepflicht.

**Ergebnis (Replay derselben Aufnahme):** 3 von 3 Sprüngen im kalibrierten Sprung-Test erkannt, geschätzt 17,1 / 21,4 / 16,4 cm (Flugzeit 0,373 / 0,418 / 0,366 s). Der 4. Sprung lag nach einer Pause, bevor neu kalibriert war, und wird absichtlich nicht gewertet. Ohne Referenz sagt das nichts über die Genauigkeit, nur über die Erkennung. Die Rohdaten bleiben lokal, ins Repo kommt ein synthetischer Test mit derselben Signalform.

## Erster Vergleich mit Slow-Motion-Video (13.11.2026)

**Aufbau:** 1 Person, 8 Sprünge in einer Session, OpenEarable 2.0 mit ca. 100 Hz, App-Version mit den Fixes vom 13.11. Referenz: Pixel-Slow-Motion von der Seite auf Fußhöhe, aufgenommen mit 240 fps (gespeichert mit 30 fps, `com.android.capture.fps=240`, also 1 Frame = 1/240 s). Abheben = letzter Frame mit Zehenkontakt, Landung = erster Frame mit Kontakt, abgelesen von Hand an vergrößerten Bildstreifen. Ablesefehler etwa ±2 Frames pro Ende (±8 ms). Die Zuordnung ist geprüft: Die Erkennungszeitpunkte der App liegen bei allen 8 Sprüngen höchstens 70 ms nach der Landung im Video. Auch die Abstände zwischen den Sprüngen stimmen auf unter 0,1 s überein. Damit ist bestätigt, dass das Video durchgehend mit 240 fps läuft.

| Nr | Flug Video | Flug App | Diff | Höhe Video | Höhe App | Diff |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 0,456 s | 0,405 s | −52 ms | 25,5 cm | 20,1 cm | −5,4 cm |
| 2 | 0,377 s | (0,201 s, verworfen) | – | 17,4 cm | – | – |
| 3 | 0,427 s | 0,339 s | −88 ms | 22,4 cm | 14,1 cm | −8,3 cm |
| 4 | 0,510 s | 0,368 s | −142 ms | 31,9 cm | 16,6 cm | −15,3 cm |
| 5 | 0,217 s | 0,231 s | +14 ms | 5,8 cm | 6,5 cm | +0,8 cm |
| 6 | 0,283 s | 0,339 s | +56 ms | 9,8 cm | 14,1 cm | +4,2 cm |
| 7 | 0,412 s | 0,370 s | −43 ms | 20,9 cm | 16,8 cm | −4,1 cm |
| 8 | 0,435 s | 0,255 s | −180 ms | 23,2 cm | 8,0 cm | −15,3 cm |

Über die 7 Sprünge mit App-Höhe: Bias der Flugzeit −62 ms, MAE 82 ms. Bias der Höhe −6,2 cm, MAE 7,6 cm.

**Beobachtungen:**

- Die App misst die Flugzeit im Mittel **kürzer**, nicht wie vermutet länger. Die Erwartung beim Anlegen von `flightOffset` war also falsch.
- Die Streuung ist zu groß für eine feste Korrektur. Die größten Fehler (Sprung 4 und 8, je −15 cm) haben die Sprünge, bei denen die Füße in der Luft weit hochgezogen sind (Standbild vom höchsten Punkt). Vermutung: Beim Anziehen der Beine wirkt eine Kraft auf den Rumpf, der Kopf ist dann nicht mehr im freien Fall und |a| steigt in der Luft über 3,5 m/s². Der Detektor sieht dadurch einen späteren Absprung oder eine frühere Landung. Sprung 2 (Flug in der IMU kurz unterbrochen) passt in dasselbe Bild.
- Die Kontaktzeit im Video ist bei hochgezogenen Beinen ebenfalls keine saubere Referenz für die Schwerpunkthöhe. Die Formel setzt gleiche Haltung bei Absprung und Landung voraus.

**Konsequenzen:**

- `flightOffset` bleibt vorerst bei 0. Vor einem Fit braucht es Sprünge mit einheitlicher Technik: Counter-Movement-Jump, Hände an der Hüfte, Beine in der Luft gestreckt.
- Ursache geklärt, siehe nächster Abschnitt.
- 1 Person und 8 Sprünge sind nur ein Plausibilitätscheck, keine Evaluation.

### Session 2 und Ursache der Abweichung (Auswertung 15.11.2026)

Session 2 derselben Person (9 Sprünge, Video `PXL_20261113_172540690`) wurde genauso ausgewertet. Die Zuordnung ist wieder eindeutig: Die Abstände zwischen den Landungen stimmen auf 0,03 s mit der App überein. Über beide Sessions (17 Sprünge, 16 davon mit App-Höhe):

| | App (Stand 13.11.) | Variante: erste Unterschreitung |
| --- | --- | --- |
| Bias Flugzeit | −51 ms | +14 ms |
| MAE Flugzeit | 75 ms | 40 ms |
| Max. Fehler Flugzeit | 180 ms | 80 ms |
| Bias Höhe | −5,2 cm | +1,1 cm |
| MAE Höhe | 6,9 cm | 3,9 cm |
| Max. Fehler Höhe | 15,3 cm | 9,3 cm |

**Ursache (aus den Roh-CSVs):** Die Landung ist in allen Sprüngen sauber: Der Freifall endet direkt mit dem Aufprall. Das Problem liegt beim Absprung. Nach dem letzten Abdruck-Sample pendelt |a| 0,1–0,2 s lang zwischen etwa 2 und 9 m/s², bevor es dauerhaft unter 3,5 m/s² bleibt. Der Fix vom 13.11. verwirft Unterschreitungen unter 80 ms und setzt den Absprung deshalb an den Beginn der langen Freifallphase, also zu spät. Die Vermutung von oben, dass hochgezogene Beine den Flug in der Luft unterbrechen, bestätigt sich so nicht.

**Variante:** Absprung = erste Unterschreitung von 3,5 m/s² nach dem letzten Sample über 12,3 m/s², Landung unverändert. Höhere Absprung-Schwellen (5–8 m/s²) verbessern nichts (MAE 39–47 ms). Seit 15.11. in der App umgesetzt, siehe nächster Abschnitt.

### Umbau des Detektors (15.11.2026)

Absprung und Landung wie oben unter „Ablauf“ beschrieben. Die alte Regel, kurze Unterschreitungen als Vibration zu verwerfen, ist ersetzt: Ob eine Unterschreitung Vibration war, entscheidet jetzt das nächste Abdruck-Sample, nicht ihre Dauer.

**Prüfung:** Replay der drei Roh-CSVs vom 13.11. durch die App-Algorithmen (mit der Kalibrierung aus dem JSON, wie live). Das Replay reproduziert die alten App-Werte exakt. Mit dem neuen Detektor:

| | vorher | nachher |
| --- | --- | --- |
| Sprünge mit Höhe | 16 von 17 | 17 von 17 |
| Bias Flugzeit | −51 ms | +20 ms |
| MAE Flugzeit | 75 ms | 40 ms |
| Max. Fehler Flugzeit | 180 ms | 81 ms |

Die erste Aufnahme (ohne Video) liefert weiterhin genau die 3 Sprünge des Sprung-Tests, ohne zusätzliche Erkennungen in den Schritt-Phasen. Die größten Restfehler (−75 und −81 ms) sind die beiden Sprünge mit stark hochgezogenen Beinen. Die meisten anderen liegen bei +40 bis +55 ms.

**`flightOffset` bleibt bei 0.** Ein Offset von etwa 35 ms würde den MAE auf denselben Daten auf etwa 30 ms senken. Das wäre aber an derselben einen Person gefittet und ausgewertet. Erst fitten, wenn Sprünge mehrerer Personen mit einheitlicher Technik vorliegen (Plan unter Evaluationsplan).

**Verworfen (Stand 15.11.):** Impuls-Methode (`h = v²/2g`) als zweite Schätzung. Die Abdruckphase ist bei ±2 g abgeschnitten (Maximum in den Aufnahmen 19,62 m/s²), die Geschwindigkeit wäre systematisch zu klein. Seit 01.12.2026 umgesetzt, nachdem die IMU auf ±8 g umgestellt wurde.

Werte, abgelesene Frames und Formeln liegen in einer Excel-Datei außerhalb des Repos (enthält Dateinamen der Videos). Die Rohdaten bleiben lokal.

## Gerätetest ohne Referenz (17.11.2026)

**Aufbau:** 1 Person (JP), OpenEarable 2.0, App-Stand `e5cdb78` (Absprung an der ersten Unterschreitung). Eine Sprung-Session von 31 s mit 7 Sprüngen, ca. 100 Hz (Median-Abstand 10 ms, größte Lücke 60 ms). **Keine Referenzmessung.** Subjektiver Eindruck der Testperson: Die Höhen wirken deutlich plausibler als vorher.

**App-Werte:** 4,1 / 11,2 / 25,8 / 26,5 / 2,5 / 6,6 / 11,7 cm (Flugzeit 0,14–0,46 s).

**Befund aus der Roh-CSV:**

- Jede der 7 Erkennungen fällt auf eine Freifallphase (|a| < 3,5 m/s² zusammenhängend 0,11–0,26 s). Es gibt keine Erkennung ohne Freifall und keine Freifallphase ab 0,1 s ohne Erkennung. Die einzige kürzere Phase (60 ms, zwischen Sprung 5 und 6) wird zu Recht nicht gezählt.
- Das Muster vom 15.11. ist wieder da: Nach dem Abdruck pendelt |a| 0,1–0,25 s zwischen 4 und 8 m/s², bevor der dauerhafte Freifall beginnt (Sprung 2, 3, 4, 7). Der Detektor zählt diese Phase zur Flugzeit, wie gegen das Video vom 13.11. festgelegt. Die zusammenhängende Freifallphase allein ist deshalb bei allen Sprüngen deutlich kürzer als die gemeldete Flugzeit.
- Bei den beiden kleinsten Sprüngen (2,5 und 4,1 cm) gibt es dieses Pendeln nicht. Ob das echte kleine Hüpfer waren, lässt sich ohne Referenz nicht sagen.

**Keine Parameteränderung.** Ohne Referenz lässt sich nur prüfen, ob Sprünge erkannt werden, nicht ob die Höhe stimmt. Jede Schwellenänderung auf Basis dieser Session wäre geraten. Die Video-Auswertung vom 15.11. bleibt die Grundlage, `flightOffset` bleibt bei 0. Nächster Schritt ist der Evaluationsplan unten mit Video oder Kontaktmatte.

## Video-Vergleich Session 4 und fester Offset (21.11.2026)

**Aufbau:** 1 Person (JP), OpenEarable 2.0, ca. 100 Hz (Median-Abstand 10 ms, größte Lücke 70 ms). App-Stand mit Absprung an der ersten Unterschreitung. 13 Sprünge in 44 s, von flach (≈ 1 cm) bis ≈ 28 cm. Referenz wie am 13.11.: Pixel-Slow-Motion von der Seite auf Fußhöhe. Gemessen wird vom letzten Frame mit Zehenkontakt bis zum ersten Frame mit Bodenkontakt, von Hand abgelesen (±2 Frames pro Ende, bei Sprung 13 standen die Füße am Bildrand, ±3). Im Video fehlt diesmal der Tag `capture.fps`. Die 240 fps sind trotzdem gesichert: Bei 240 fps stimmen die Abstände zwischen den Landungen auf ±15 ms mit den Erkennungszeitpunkten der App überein. Aus der Roh-CSV neu berechnet, ergeben sich exakt die Flugzeiten, die die App exportiert hat.

| Nr | Flug Video | Höhe Video | Flug App | Diff | Höhe App | Höhe mit 40 ms Offset | Diff |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 0,471 s | 27,2 cm | 0,514 s | +44 ms | 32,4 cm | 27,6 cm | +0,4 cm |
| 2 | 0,463 s | 26,2 cm | 0,514 s | +52 ms | 32,4 cm | 27,6 cm | +1,4 cm |
| 3 | 0,283 s | 9,8 cm | 0,372 s | +88 ms | 16,9 cm | 13,5 cm | +3,6 cm |
| 4 | 0,229 s | 6,4 cm | 0,299 s | +70 ms | 11,0 cm | 8,2 cm | +1,8 cm |
| 5 | 0,096 s | 1,1 cm | 0,171 s | +75 ms | 3,6 cm | 2,1 cm | +1,0 cm |
| 6 | 0,183 s | 4,1 cm | 0,263 s | +79 ms | 8,5 cm | 6,1 cm | +2,0 cm |
| 7 | 0,467 s | 26,7 cm | 0,496 s | +29 ms | 30,1 cm | 25,4 cm | −1,3 cm |
| 8 | 0,442 s | 23,9 cm | 0,465 s | +23 ms | 26,5 cm | 22,1 cm | −1,8 cm |
| 9 | 0,275 s | 9,3 cm | 0,320 s | +45 ms | 12,5 cm | 9,6 cm | +0,3 cm |
| 10 | 0,379 s | 17,6 cm | 0,406 s | +27 ms | 20,2 cm | 16,4 cm | −1,2 cm |
| 11 | 0,433 s | 23,0 cm | 0,468 s | +35 ms | 26,8 cm | 22,5 cm | −0,6 cm |
| 12 | 0,475 s | 27,7 cm | 0,500 s | +25 ms | 30,7 cm | 26,0 cm | −1,7 cm |
| 13 | 0,196 s | 4,7 cm | 0,250 s | +54 ms | 7,7 cm | 5,4 cm | +0,7 cm |

**Befund:** Die App misst **jeden** Sprung zu lang, im Mittel um 50 ms. Die Höhe liegt dadurch im Mittel 4,0 cm zu hoch (MAE 4,0 cm). Sprung 5 sah im Übersichtsbild zuerst wie eine Fehlerkennung aus. Im Zoom auf die Zehen ist aber ein echter, sehr flacher Flug von 23 Frames zu sehen. Die Testperson hat bestätigt, dass sie gesprungen ist.

**Woher der Fehler kommt:** Richtet man die Uhren von IMU und Video pro Session an den Landungen aus, liegt der IMU-Absprung in Session 4 bei allen 13 Sprüngen 37–74 ms vor dem Abheben der Zehen. Die Streuung (SD) beträgt nur 10 ms, die der Landungen 14 ms. Der Kopf ist also schon im Freifall, während die Zehen noch Bodenkontakt haben. Genau das war die Vermutung, mit der `flightOffset` am 07.11. angelegt wurde. Am 13.11. sah es anders aus, weil der damalige Absprung-Fehler (bis zu 0,18 s zu kurz) diesen Effekt überdeckt hat. In Session 1–2 streut der Absprung stärker (SD 36–46 ms). Dort war die Technik uneinheitlich, teils mit hochgezogenen Beinen.

### Entscheidung: fester Offset von 40 ms

Ausgewertet wurden alle 30 Sprünge mit Video (Session 1, 2 und 4, eine Person), die Flugzeit jeweils neu berechnet mit dem aktuellen Absprung. Damit sichtbar wird, ob eine Korrektur auf neue Daten übertragbar ist, wurde jede Variante an zwei Sessions gefittet und an der dritten geprüft (leave-one-session-out). Das Skript dazu liegt in der lokalen Auswertung (`ideas.py`).

| Variante | MAE Flugzeit (Test-Session) | größter Fehler |
| --- | --- | --- |
| ohne Korrektur | 44 ms | 88 ms |
| **fester Offset (Median)** | **26 ms** | 125 ms |
| zwei Offsets, klein/groß getrennt bei 0,35 s | 28 ms | 120 ms |
| Offset linear abhängig von der Flugzeit | 32 ms | 119 ms |

- Der Median-Fehler über alle 30 Sprünge beträgt 41 ms. Jeweils ohne eine Session gefittet, ergeben sich 38, 45 und 39 ms. Gewählt: **40 ms**.
- Mit 40 ms über alle 30 Sprünge: Flugzeit Bias −7 ms, MAE 25 ms. Höhe Bias −1,0 cm, MAE 2,2 cm (vorher +2,7 cm und 3,9 cm). Session 4 allein: MAE 19 ms bzw. 1,4 cm. Diese Werte sind auf denselben Daten gefittet und ausgewertet. Aussagekräftiger ist die Tabelle oben.
- Der größte Fehler steigt auf etwa 120 ms. Das sind die beiden Sprünge vom 13.11. mit stark hochgezogenen Beinen. Sie wurden schon vorher zu kurz gemessen, der Offset macht sie noch kürzer.
- Der Offset korrigiert nur den Wert. Die Grenzen für eine gültige Flugzeit (0,12–0,85 s) gelten weiter für die rohe Messzeit, damit flache Hüpfer wie Sprung 5 ihre Höhe behalten. Ein Replay der Aufnahmen vom 13.11. (Session 2), 17.11. und 21.11. liefert dieselben Sprünge mit Höhe wie vorher, jede Flugzeit ist genau 40 ms kürzer.

**Warum nicht abhängig von der Sprunghöhe:** Kleine Sprünge werden stärker überschätzt, im Median um 59 ms bei unter 0,35 s Flug und um 32 ms darüber. Der Zusammenhang ist aber nicht in allen Sessions da: deutlich in Session 4 (r = −0,67), schwach in Session 2 (−0,42), in Session 1 gar nicht (+0,11). Ein höhenabhängiger Offset lernt deshalb ein Muster, das nur in einer Session auftaucht. In der Tabelle oben schneidet er schlechter ab als der feste Offset, sogar beim Testen auf Session 4 selbst (28 statt 19 ms). Physikalisch wäre er plausibel: Bei schwachem Abdruck setzt der Freifall am Kopf früher ein, und bei kleinen Sprüngen kam die erkannte Landung in Session 4 15–30 ms später. Die Daten reichen nur noch nicht. Mit den drei Höhenstufen aus dem Evaluationsplan neu prüfen.

**Ebenfalls geprüft und verworfen:**

- Landeschwelle 2,0 statt 3,5 m/s²: MAE 44 → 40 ms, der Bias bleibt. Bringt weniger als der Offset.
- Absprungschwelle 2,5 statt 3,5 m/s²: Bias ≈ 0, aber MAE 44 ms und Einzelfehler bis 120 ms. In der Luft fällt |a| nicht bei jedem Sprung so tief.
- Höhere Schwellen (5–9,8 m/s²) machen die Flugzeit noch länger und den Fehler größer.

**Offen:**

- Alles stammt von einer Person. Der Offset ist zwischen Sessions geprüft, nicht zwischen Personen. Neu fitten, sobald der Evaluationsplan mit mehreren Personen läuft.
- Die y-Achse wird weiter bei ±2 g abgeschnitten (Session 4: 211 Samples bei −19,62 m/s²). Die Impuls-Methode bleibt deshalb blockiert. *Erledigt am 01.12.2026: Firmware auf ±8 g.*
- Der Replay von Session 1 (13.11.) liefert mit dem aktuellen Stand keine Sprünge, mit und ohne Offset (Kalibrierung am Ende fehlt). Mit dem Offset hat das nichts zu tun, ist aber noch zu klären.

**Export:** `algorithmVersion` ist jetzt `heuristic-2`. So lassen sich exportierte Flugzeiten mit Offset von älteren ohne Offset unterscheiden.

## Gegenprobe über die Absprunggeschwindigkeit (01.12.2026)

**Warum:** Die Flugzeit-Methode lässt sich austricksen. Wer in der Luft die Beine anzieht oder mit gebeugten Knien landet, ist länger in der Luft, ohne höher zu springen. In den Video-Sessions vom 13.11. waren das die größten Fehler (bis 15 cm). Die Absprunggeschwindigkeit hängt nur vom Abdruck ab, nicht davon, was danach passiert. Liegen beide Höhen weit auseinander, war die Technik nicht sauber.

**Voraussetzung: ±8 g.** Beim Abdruck erreicht der Kopf 2–3 g. Mit ±2 g war fast jeder Abdruck abgeschnitten (Session 2: alle 9 Sprünge, Session 5: 4 von 5 Sprüngen mit Samples an der Grenze in der Sekunde vor dem Absprung). Am 01.12.2026 hat der Lehrstuhl die Firmware auf ±8 g umgestellt. Bestätigt ist das für **OpenEarable-CBE6** (Session 6: Spitzen bis 4,3 g, in Ruhe 10,17 m/s²); ob weitere Geräte der Gruppe umgestellt sind, ist nicht festgehalten (`BMI160_ACCEL_RANGE_8G` plus beide Umrechnungsfaktoren in `BMX160.cpp` und `sensor_transport.c`). Ältere Aufnahmen sind deshalb für diese Methode nicht auswertbar.

**Ablauf im Detektor** (`_JumpDetector._track` und `_takeoffSpeed`):

1. **Nullpunkt:** die letzte ruhige Phase vor dem Sprung. Ruhig heißt: vertikale Beschleunigung unter 0,5 m/s² und Gyro unter 0,5 rad/s für mindestens 0,2 s. Dort ist die Geschwindigkeit null. Der Mittelwert der vertikalen Beschleunigung in dieser Phase ist der Offset und wird danach abgezogen.
2. **Integration:** Vertikale Beschleunigung (Projektion auf die per Gyro nachgeführte Lotrichtung, minus kalibrierte Schwerkraft) wird ab dem Nullpunkt aufintegriert (Trapezregel).
3. **Gleiche Grundlage wie die Flugzeit:** Die Integration endet an der erkannten Freifall-Unterschreitung (Absprung). Ab dort gilt der Kopf als im freien Fall, die Geschwindigkeit `v` sagt also eine rohe Flugzeit von `2v/g` voraus. Davon wird wie bei der Flugzeit-Methode `jumpFlightOffset` (40 ms) abgezogen. Für die Geschwindigkeit heißt das: `v − g · 0,04 / 2`. Ein sauberer Sprung ergibt so mit beiden Methoden dieselbe Höhe.

   *Korrigiert am 11.12.2026:* Vorher lief die Integration bis Absprung + 40 ms weiter. Das zieht im Freifall `g · 0,04` ab, also doppelt so viel. Die Absprung-Höhe lag dadurch für denselben Sprung rund 4 cm unter der Flugzeit-Höhe (synthetischer Sprung mit 0,53 s Flug: 25,0 statt 29,4 cm). Der synthetische Test war auf diesen Fehler abgestimmt und hat ihn deshalb nicht gefunden. Jetzt ist er physikalisch konsistent gebaut und verlangt, dass beide Höhen auf 1,5 cm übereinstimmen. Export seitdem `algorithmVersion: heuristic-4`.
4. **Höhe:** `h = v² / 2g`.
5. **Keine Schätzung**, wenn es keine ruhige Phase gibt, wenn diese mehr als 2,5 s vor dem Absprung liegt (Drift), oder wenn eine Achse vor dem Abheben die Messgrenze erreicht (≥ 98 % von 8 g).

**Abgleich:** Abweichung = Flugzeit-Höhe − Absprung-Höhe. Toleriert werden 5 cm oder 30 % der Absprung-Höhe, je nachdem, was größer ist. Liegt die Flugzeit-Höhe darüber, zeigt die App „Flight … too long · legs tucked?“, darunter „Flight … too short · early landing?“. Die Toleranz ist ein Platzhalter. Sie wird an der ersten Video-Session mit ±8 g festgelegt.

**Welche Höhe angezeigt wird:** weiterhin die Flugzeit-Höhe. Nur sie ist gegen Video geprüft (MAE 2,2 cm, 1 Person). Die Absprung-Höhe hat noch keine Referenz. Wenn sie sich im Video-Vergleich als mindestens gleich gut erweist, kann sie bei auffälligen Sprüngen den Wert ersetzen.

**Export:** `algorithmVersion: heuristic-3`. Jeder Sprung im JSON-Export enthält zusätzlich `takeoffSpeed` (m/s), `takeoffHeightCm` und `consistent`. Der Replay (`tool/replay_activity_trace.dart`) gibt dieselben Felder aus.

**Prüfung:**

- Synthetische Tests (`activity_engine_test.dart`, Gruppe „take-off speed cross-check“): Countermovement-Sprung mit bekannter Absprunggeschwindigkeit wird auf 0,08 m/s getroffen. Längere Flugzeit bei gleichem Abdruck wird markiert. Ein abgeschnittener Abdruck und fehlende Ruhephase liefern keine Geschwindigkeit, die Flugzeit-Höhe bleibt.
- Replay der alten ±2-g-Aufnahmen (1 Person, Session 2, 4, 5): Ruhephase gefunden bei 5 von 9, 5 von 13 bzw. 5 von 6 Sprüngen. Session 4 war eine schnelle Sprungfolge ohne Pausen. Die Absprung-Höhe liegt dort meist deutlich unter der Flugzeit-Höhe, wie es bei abgeschnittenem Abdruck zu erwarten ist. Der einzige fast unbeschnittene Abdruck (Session 5, Sprung 1, ein Sample an der Grenze) liefert 16,3 cm gegenüber 18,1 cm aus der Flugzeit. Das ist ein Plausibilitätscheck, keine Genauigkeitsaussage.
- Die Ruhe-Grenzen stammen aus denselben Aufnahmen (lokales Skript `quiet_check.py`): Mit den strengeren Grenzen 0,35 m/s², 0,3 rad/s und 0,25 s gab es in Session 4 nur vor 2 von 14 Freifallphasen eine Ruhephase.

### Erste Session mit ±8 g (09.12.2026)

**Aufbau:** 1 Person (JP), OpenEarable-CBE6 mit ±8 g, 100 Hz (größte Lücke 50 ms), App-Stand `2103def`, Sprung-Test mit 7 Sprüngen in 36 s. **Keine Referenzmessung**, Technik nicht festgelegt („grobe Session“).

**Befund:**

- Der Messbereich passt: Abdruck-Spitzen 3,3–3,6 g, maximal 4,3 g, kein Sample an der Grenze. Ruhe 10,17 m/s², wie in den älteren Aufnahmen (die IMU misst etwa 3,6 % zu hoch, die Kalibrierung gleicht das aus).
- Flugzeit-Höhen 7–19 cm, alle 7 Sprünge erkannt.
- Eine Ruhephase gab es nur vor 3 von 7 Sprüngen.
- Mit der korrigierten Formel (Replay): Sprung 6 passt (Flugzeit 19,0 cm, Absprung 20,5 cm). Sprung 2 (13,4 gegenüber 1,8 cm) und Sprung 7 (10,9 gegenüber 5,0 cm) werden markiert. Ob dort die Beine angezogen waren, ist nicht bekannt.
- In den Rohdaten von Sprung 2 bleibt |a| nach dem letzten kräftigen Abdruck noch etwa 0,25 s bei 0,3–0,5 g, bevor die Freifall-Schwelle erreicht wird. Das ist die Pendelphase, die schon am 15.11. auffiel. Der Kopf ist in dieser Zeit nicht im freien Fall, die Integration verliert dort Geschwindigkeit. Vermutlich ist das der Hauptgrund für die zu kleinen Absprung-Höhen. Ohne Video ist das aber nicht belegt.

Lokale Auswertung: `takeoff_check.py` (Rohdaten bleiben lokal).

**Offen:**

- Erste Session mit ±8 g und 240-fps-Video, vor jedem Sprung etwa 1 s still stehen: Genauigkeit der Absprung-Höhe, Toleranz festlegen, ein paar Sprünge absichtlich mit angezogenen Beinen.
- Die Kopfgeschwindigkeit ist nicht die Schwerpunktgeschwindigkeit. Streckt sich der Rumpf beim Abdruck stärker als die Beine, ist sie größer. Ob das systematisch ist, zeigt erst der Video-Vergleich.
- Schritte und Wiederholungen behandeln Werte über 19,4 m/s² weiter als harten Stoß (alte 2-g-Grenze), damit sich ihr Verhalten nicht ändert. Ob die Grenze mit ±8 g fallen kann, z. B. für Laufschritte, ist ungeprüft.
- Die App dekodiert das kompakte IMU-Format seit 01.12.2026 mit dem 8-g-Faktor. Dafür liegt `open_earable_flutter` 2.5.0 gepatcht unter [`open_wearable/third_party/`](../../open_wearable/third_party/open_earable_flutter/README.md). Ein Earable mit Standard-Firmware (±2 g) liefert damit viermal zu große Werte, der Tracker meldet dann „IMU range mismatch · check firmware“. Am Gerät noch nicht nachgetestet.

### Session 7: angezogene Beine und Video ohne Bodenkontakt (12.12.2026)

**Aufbau:** 1 Person (JP), OpenEarable-CBE6 mit ±8 g, 100 Hz, App-Stand `19f73a5` (`heuristic-4`), Sprung-Test mit 17 Sprüngen in 75 s. Die Testperson hat bewusst zwischen gestreckten und angezogenen Beinen gewechselt, um die Markierung „legs tucked?“ auszuprobieren. Welcher Sprung welche Technik hatte, ist nicht protokolliert. Referenz: Pixel-Slow-Motion mit 240 fps (`capture.fps` gesetzt), Kamera in der Hand auf Schienbeinhöhe. Ein Replay der Roh-CSV reproduziert alle exportierten Werte exakt.

**Einschränkung der Referenz:** Die Füße sind im Stand unterhalb des Bildrands. Sichtbar ist nur der Teil des Flugs, in dem die Zehen über dem Bildrand sind. Abheben und Landen lassen sich deshalb nicht ablesen. Ausgewertet wurde stattdessen automatisch, in welchen Frames die türkisen Sockenspitzen zu sehen sind (Dauer `τ`). Weil die Füße dann sicher in der Luft sind, ist `τ` eine **Untergrenze der echten Flugzeit** und `g·τ²/8` eine Untergrenze der Höhe. 15 von 17 Sprüngen sind so sichtbar. Sprung 2 und 3 (App 8,3 und 4,0 cm) kommen nicht über den Bildrand. Die Uhren wurden an den Flugmitten der 6 Sprünge ohne Auffälligkeiten ausgerichtet (Rest-Streuung < 10 ms, Drift 2 ms/s).

**Befund:**

| Gruppe | Sprünge | App-Absprung relativ zum Video | App-Höhe gegen Untergrenze |
| --- | --- | --- | --- |
| sauber | 7, 9, 10, 13, 14, 16 | Zehen erscheinen 6–48 ms **nach** dem App-Absprung und verschwinden 16–48 ms vor der App-Landung (symmetrisch) | über der Untergrenze, bei 14 und 16 knapp darunter (−0,3 und −1,8 cm) |
| zu später Absprung | 4, 5, 6, 8, 12, 15, 17 | Zehen sind schon 20–180 ms **vor** dem App-Absprung in der Luft | 5–18 cm **unter** der Untergrenze, z. B. Sprung 5: 10,6 cm gegenüber mindestens 23,5 cm, Sprung 15: 4,2 gegenüber mindestens 22,1 cm |
| früher Absprung | 1, 11 | App-Absprung 78 bzw. 102 ms vor dem Erscheinen der Zehen, Landung passt | über der Untergrenze (19,4 ≥ 15,0 und 14,2 ≥ 8,7 cm) |

**Ursache (Roh-CSV, Sample für Sample geprüft):** Direkt nach dem Abheben ist der Kopf bei diesen Sprüngen nicht im freien Fall, sondern hängt 30–200 ms lang bei 0,3–0,7 g (3–7 m/s²), teils mit Spitzen über 12 m/s². Vermutlich bremst das Anziehen der Beine den Rumpf. Bei Sprung 5–8 kommen die Füße auch am höchsten ins Bild. Daraus entstehen drei verschiedene Fehler:

- **Absprung verworfen (Sprung 15):** Die erste Unterschreitung war richtig. Danach blieb |a| über 120 ms knapp über der Schwelle, und der Detektor hielt den Absprung für einen Einbruch beim Stehen. Den neuen Absprung setzte er 180 ms später.
- **Schwelle zu spät (Sprung 4, 5, 8, 12):** |a| fällt erst 30–70 ms nach dem Erscheinen der Zehen unter 3,5 m/s². Es gibt keinen Neustart, die Schwelle greift einfach zu spät.
- **Spitze in der Luft (Sprung 6, 17):** Bei 6 kommt eine Spitze über 12,3 m/s² weniger als 80 ms nach dem Absprung, obwohl die Zehen schon zu sehen sind. Der Detektor nimmt an, der Fuß drücke noch. Bei 17 wird eine Spitze mitten im Flug als Landung gewertet.

Am 13.11. gab es dasselbe bei Sprung 4 und 8 mit hochgezogenen Beinen (−116 bzw. −120 ms). Meine erste Erklärung vom selben Tag („eine zweite Spitze setzt den Absprung neu“) trifft nur auf Sprung 6 zu.

**Folgen für die Gegenprobe:**

- Die Integration der Absprunggeschwindigkeit endet am selben, zu späten Absprung. Bei Sprung 5 liefern deshalb beide Methoden fast denselben falschen Wert (10,6 und 9,7 cm, „consistent“), obwohl der Sprung mindestens 23,5 cm hoch war. Die Gegenprobe erkennt diesen Fehler nicht, weil beide Werte am gleichen Zeitpunkt hängen.
- Eine Absprung-Höhe gab es nur bei 8 von 17 Sprüngen (keine Ruhephase vor den anderen). Davon 4 „consistent“ (2, 5, 11, 14) und 3 markiert: 1 und 8 mit Absprung-Höhe 35,0 und 32,5 cm gegen Flugzeit 19,4 und 19,7 cm („early landing?“), 12 mit 2,9 gegen 8,9 cm („legs tucked?“).
- Die Markierungen zeigen in die falsche Richtung. Am Ohr machen angezogene Beine die gemessene Flugzeit **kürzer**, nicht länger. „legs tucked?“ kommt aber nur, wenn die Flugzeit-Höhe über der Absprung-Höhe liegt. Das erklärt den Eindruck der Testperson, dass die Markierung „mal greift und mal nicht“.

**Vergleich mit früheren Sessions:** Am Flugzeit-Teil hat sich seit 21.11. nichts geändert (Session 6 lief mit `heuristic-3`, der Unterschied betrifft nur die Absprung-Höhe). Der Detektor ist also nicht schlechter geworden. Session 7 enthält aber viel mehr Sprünge mit angezogenen Beinen als Session 4 (13 saubere Sprünge, MAE 1,4 cm). Für saubere Sprünge passt das Timing weiter: Absprung und Landung liegen symmetrisch um die sichtbare Flugphase.

**Fix (12.12.2026, `heuristic-5`):** Kam der Freifall weniger als 80 ms nach dem Absprung zurück und bleibt |a| danach länger als 120 ms ohne Aufprall über der Schwelle, wird der Absprung nur noch verworfen, wenn |a| wieder über 0,75 g liegt, also beim Stehen. Bleibt der Kopf darunter, behält der Detektor den ersten Absprung. Der Sprung wird dann als `legPull` markiert, und die App zeigt „Legs pulled up? · take-off kept“. Außerdem setzt eine Aufprall-Spitze den Absprung nur noch neu, wenn sie innerhalb von 80 ms nach dem Absprung kommt. So stand es schon im Code-Kommentar, umgesetzt war aber eine andere Bedingung. Auf den vorhandenen Daten ändert dieser zweite Teil nichts.

Replay aller Sessions mit Rohdaten:

| Session | Referenz | Änderung |
| --- | --- | --- |
| 2, 4, 5 | Video mit Bodenkontakt | keine, alle 28 Sprünge identisch |
| 6 | keine | Sprung 7: 10,9 → 23,1 cm. Die Absprung-Höhe liegt jetzt bei 30,3 cm und stimmt innerhalb der Toleranz (vorher 5,0 cm, markiert) |
| 7 | Untergrenze aus Video | Sprung 15: 4,2 → 19,7 cm (Untergrenze 22,1 cm). Alle anderen unverändert |

Die anderen Fehler bleiben: Schwelle zu spät (4, 5, 8, 12) und Spitze in der Luft (6, 17). Diese Sprünge sind weiter zu niedrig und nicht markiert. `legPull` ist deshalb **kein vollständiger Detektor** für angezogene Beine. Die Markierung zeigt nur an, dass der Absprung behalten wurde. Test: `a partly unloaded head after take-off keeps the take-off` schlägt ohne den Fix fehl.

**Verworfen (Prototyp, lokal `s7_variant.py`):**

**Nächste Schritte:**

1. Video-Session mit Kamera **auf einem Stativ, Linse auf Bodenhöhe, Füße mit Boden im Bild**, etwa 2 m Abstand. Protokoll pro Sprung: gestreckt oder angezogen. Etwa 10 + 10 Sprünge, vor jedem 1 s ruhig stehen.
2. Daran die verbleibenden Fehler angehen: Schwelle für den Absprung höher legen (z. B. 5–7 m/s²) und den Offset neu fitten, Spitzen in der Luft nach Dauer und Gyro von Abdruck und Landung unterscheiden. Eine Landung erkennt man daran, dass danach kein Freifall mehr kommt. Dafür müsste die Entscheidung etwa 100 ms verzögert werden.
3. Die Markierung „legs tucked?“ der Gegenprobe ersetzen. Sie setzt voraus, dass die Flugzeit bei angezogenen Beinen länger wird, am Ohr wird sie kürzer.
4. Die Live-Anzeige zeigt im Sprung-Modus immer „Ready for next jump“, auch ohne die 0,2-s-Ruhephase, die die Absprung-Höhe braucht. In Session 7 gab es sie nur vor 8 von 17 Sprüngen. Die Anzeige sollte sagen, ob die Gegenprobe möglich ist.

Lokale Auswertung: `s7_imu.py`, `s7_teal.py`, `s7_video.py`, `s7_variant.py` (Rohdaten und Video bleiben lokal).

### Session 8: Video mit Bodenkontakt (13.12.2026)

**Aufbau:** 1 Person (JP), OpenEarable-CBE6 mit ±8 g, 100 Hz, App-Stand `heuristic-4` (der Fix vom 12.12. war noch nicht auf dem Gerät), Sprung-Test mit 16 Sprüngen in 72 s. Technik pro Sprung nicht protokolliert. Referenz: Pixel-Slow-Motion mit 240 fps, Handy frontal auf dem Boden, **Füße und Boden im Bild**, Zollstock an der Wand. Abheben = letzter Frame mit Zehenkontakt, Landung = erster Frame mit Kontakt, von Hand an Bildstreifen abgelesen (der Schatten unter dem Fuß hilft, ±2 Frames ≈ ±8 ms pro Ende). Zeitbasis: Die Landungen von Sprung 5–13 stimmen bei 240 fps auf ±12 ms mit den Landungen der IMU überein.

**Abdeckung:** Im Video sind die App-Sprünge 4–13. Sprung 4 liegt im Anlauf am Videoanfang, dort ist die Zeitbasis unklar. Ausgewertet sind 8 Sprünge mit App-Höhe und ein Sprung, den die App nicht erkannt hat.

| Nr | Flug Video | Höhe Video | Flug App | Höhe App | Diff | Füße am höchsten Punkt |
| --- | --- | --- | --- | --- | --- | --- |
| 5 | 0,250 s | 7,7 cm | 0,204 s | 5,1 cm | −2,6 cm | im Bild |
| 6 | 0,342 s | 14,3 cm | 0,247 s | 7,5 cm | −6,8 cm | im Bild |
| 7 | 0,538 s | 35,4 cm | 0,422 s | 21,8 cm | −13,6 cm | oben raus, Grätsche (±4 Frames) |
| 8 | 0,546 s | 36,5 cm | – | – | – | Hocksprung in tiefe Hocke, **nicht erkannt** |
| 9 | 0,504 s | 31,2 cm | 0,386 s | 18,3 cm | −12,9 cm | oben raus |
| 10 | 0,333 s | 13,6 cm | 0,331 s | 13,4 cm | −0,2 cm | im Bild |
| 11 | 0,425 s | 22,1 cm | 0,343 s | 14,5 cm | −7,7 cm | oben raus |
| 12 | 0,500 s | 30,7 cm | 0,402 s | 19,8 cm | −10,8 cm | oben raus |
| 13 | 0,538 s | 35,4 cm | 0,469 s | 27,0 cm | −8,5 cm | oben raus |

Über 8 Sprünge: **MAE 7,9 cm, Bias −7,9 cm**, Max. 13,6 cm, Flugzeit-MAE 78 ms. „Oben raus“ heißt: Die Füße verlassen das Bild nach oben, die Beine waren deutlich angezogen. Den Hocksprung (Nr. 8) übersieht die App. Sie meldet 0,9 s später beim Aufstehen aus der Hocke einen Schein-Sprung von 1,9 cm (App-Nr. 8).

**Ursache:** Die Landung passt bei allen Sprüngen (±12 ms). Der Fehler liegt beim Absprung: Die App setzt ihn 30–80 ms nach dem Abheben der Zehen. Zwischen Abdruck und Freifall hängt |a| am Kopf noch bei 0,4–1 g, und kurz nach dem Abheben kommen beim Anziehen der Beine Spitzen über 12,3 m/s², die der Detektor als „Fuß drückt noch“ liest. Der 40-ms-Offset kommt obendrauf. Damit bestätigt Session 8 mit echter Referenz, was Session 7 nur als Untergrenze zeigen konnte.

**Replay mit `heuristic-5`:** Alle Höhen unverändert. Nur der Schein-Sprung Nr. 8 bekommt keine Höhe mehr (`legPull`). Der Fix vom 12.12. hilft hier also nicht.

**Varianten** (lokal, dieselben 8 Sprünge):

| Variante | MAE | Bias | Max. |
| --- | --- | --- | --- |
| App (`heuristic-4`) | 7,9 cm | −7,9 cm | 13,6 cm |
| ohne 40-ms-Offset | 5,1 cm | −4,3 cm | 9,3 cm |
| Absprung am Ende des Haupt-Abdrucks (längste Phase > 12,3 m/s²) | 3,8 cm | −3,8 cm | 10,8 cm |
| dasselbe ohne Offset | 4,0 cm | +0,3 cm | 6,7 cm |

Die Variante „Ende des Haupt-Abdrucks“ trifft Sprung 6, 7 und 9 auf 0,3 cm und lässt den sauberen Sprung 10 unverändert. An 5, 11, 12 und 13 ändert sie nichts. Am 12.12. war sie verworfen worden, weil sie saubere Sprünge um etwa 70 ms verlängert. Das zeigt sich hier nicht. Gegen alle Video-Sessions geprüft und am selben Tag übernommen, siehe nächster Abschnitt.

**Gegenprobe:** Die Absprung-Höhe endet am selben zu späten Absprung und liegt bei den großen Sprüngen ebenfalls viel zu niedrig (Sprung 9: 13,1 cm, Sprung 12: 13,6 cm gegenüber 31 cm im Video). Markiert war keiner der Sprünge im Video.

**Nächste Schritte:** Variante gegen alle Video-Sessions replayen, Offset danach neu fitten, nächste Session pro Sprung notieren, ob gestreckt oder angezogen.

Lokale Auswertung: `s8_teal.py`, `s8_feet.py`, `s8_strip.sh`, `s8_compare.py` (Bildstreifen unter `s8_strips/`, Rohdaten und Video bleiben lokal).

## Umbau: Absprung am Ende des Haupt-Abdrucks (`heuristic-6`, 13.12.2026)

**Warum:** Session 7 und 8 zeigen, dass der Absprung mit angezogenen Beinen 30–120 ms zu spät kam. Schuld war vor allem die Neustart-Regel („doppelter Absprung“): Spitzen beim Anziehen der Beine sahen aus wie ein zweiter Abdruck.

**Datengrundlage:** alle Sessions mit Video-Referenz, zusammen 45 Sprünge von 2 Personen. Session 1 (8 Sprünge), 2 (9), 4 (13) und 5 (6, zweite Person, teils 120/30 fps) mit ±2 g, Session 8 (9 Sprünge) mit ±8 g. „Sauber“ heißt: laut Notiz bzw. Video keine angezogenen Beine und kein Doppelhüpfer, das sind 36 Sprünge. 9 Sprünge mit angezogenen Beinen. Session 7 hat nur Untergrenzen aus dem Video und ging nur als Plausibilitätscheck ein.

**Vorgehen:** Prototyp in Python (`algo/proto.py`), Gitter über Absprung-Schwelle (3,5–9,8 m/s²) und Offset, bewertet mit Leave-one-session-out: Offset an vier Sessions fitten, an der fünften messen. Danach Port nach Dart und Replay aller Aufnahmen mit `tool/replay_activity_trace.dart` (`algo/eval_dart.py`).

**Ergebnis (Replay der App, Höhenfehler gegen Video):**

| Gruppe | n | alt (`heuristic-5`) MAE | neu MAE | neu Bias | neu Max. | neu ≤ 2 cm |
| --- | --- | --- | --- | --- | --- | --- |
| saubere Sprünge | 36 | 2,3 cm | **1,5 cm** | −0,2 cm | 4,5 cm | 72 % |
| angezogene Beine | 9 | 9,4 cm (1 ohne Höhe) | **1,5 cm** | −0,5 cm | 3,4 cm | 67 % |
| zweite Person (Session 5) | 6 | 3,4 cm | 2,1 cm | +1,1 cm | 3,4 cm | 50 % |

Leave-one-session-out im Prototyp: saubere Sprünge 1,6 cm MAE (max. 4,8 cm), angezogene 1,5 cm. Pro Session (sauber): S1 0,7, S2 2,0, S4 1,5, S5 2,4, S8 0,3 cm.

- Kein Sprung verpasst. Den Hocksprung aus Session 8, den `heuristic-4` übersah, erkennt die App jetzt (40,0 statt 36,5 cm). Der Schein-Sprung beim Aufstehen aus der Hocke ist weg.
- Session 7: Alle Höhen liegen jetzt über den Untergrenzen aus dem Video. Vorher lagen viele darunter.
- Kleine Sprünge (< 6 cm) kommen 1–3 cm zu hoch heraus (Session 4 und 5). Der feste Offset passt für sie schlechter.

**Warnungen:**

- „Legs pulled up?“ (`legPull`) markiert 7 von 9 Sprüngen mit angezogenen Beinen und 2 von 36 sauberen. Auf ±8 g kommt die Gegenprobe dazu: In Session 8 lag die Absprung-Höhe bei 5 von 6 angezogenen Sprüngen 8–31 cm über der Flugzeit-Höhe. Zusammen zeigt die App bei allen 6 eine Warnung, bei den 3 sauberen einmal.
- „Landed on bent knees?“, wenn die Flugzeit-Höhe mehr als 5 cm bzw. 30 % über der Absprung-Höhe liegt. Physikalisch zu erwarten, im Video aber noch nicht vorgekommen, also **ungeprüft**.
- Bis 12.12. bedeutete eine längere Flugzeit „Beine angezogen?“. Die Daten zeigen das Gegenteil: Mit angezogenen Beinen kam die Flugzeit-Höhe zu *niedrig* heraus, weil der Absprung zu spät gesetzt wurde. Die Texte sind entsprechend getauscht.

**Verworfen:**

- Absprung bei 3,5 m/s² nach dem Haupt-Abdruck: bei angezogenen Beinen 5,0 cm MAE, einzelne saubere Sprünge bis 14 cm daneben.
- Offset abhängig von der Flugzeit (linear): im Leave-one-session-out nicht besser als der feste Wert.

**Grenzen:** 2 Personen, 4 von 5 Sessions mit ±2 g. Die Absprung-Höhe der ±2-g-Sessions ist wegen abgeschnittener Abdrücke nicht aussagekräftig, die Gegenprobe ist deshalb nur an Session 8 (6 + 3 Sprünge) bewertet. Die Einordnung „angezogen“ beruht bei Session 1, 2, 5 auf Notizen, bei Session 8 auf dem Video.

## Verworfene Alternativen

- **Abhebegeschwindigkeit integrieren** (`h = v²/2g`) als Ersatz für die Flugzeit: Seit 01.12.2026 als Gegenprobe umgesetzt (siehe oben), aber noch nicht als Hauptwert, weil die Referenz fehlt.
- **Doppelte Integration der Kopfbewegung:** Driftet schnell, und die Kopfhöhe ist nicht die Schwerpunkthöhe, weil Rumpf und Knie mitarbeiten.
- **ML-Regressor:** Ohne Datensatz nicht trainierbar. Erst sinnvoll, wenn die Flugzeit-Methode einen systematischen Restfehler zeigt.

## Bekannte Grenzen

- Angezogene Beine: Bis 12.12. hat die App die Höhe um bis zu 14 cm unterschätzt. Seit `heuristic-6` liegt der Fehler dort bei 1,5 cm MAE (9 Sprünge, Video). Die Warnung erkennt 7 von 9 solcher Sprünge allein am Signal.
- Landet jemand mit stark gebeugten Knien, wird die Flugzeit länger und die Höhe überschätzt. Das ist eine Eigenschaft der Methode, nicht des Sensors.
- Die Schwellen sind an einer einzigen Hardware-Aufnahme (1 Person) und synthetischen Signalen geprüft.
- Messbereich: bis 30.11.2026 ±2 g (Firmware-Standard), seit 01.12.2026 ±8 g auf umgestellten Earables (bestätigt: OpenEarable-CBE6). Ein Earable mit Standard-Firmware liefert in der angepassten App falsche Werte und kalibriert nicht.
- Referenz bisher Video von 2 Personen (45 Sprünge, davon 6 der zweiten Person). Die Flugzeit am Ohr ist systematisch etwa 58 ms zu lang, das korrigiert `jumpFlightOffset`. Ob das für weitere Personen gilt, ist offen.

## Evaluationsplan

**Referenz:** Slow-Motion-Video mit 240 fps von der Seite, Kamera auf Fußhöhe. Flugzeit = Anzahl Frames zwischen dem letzten Frame mit Bodenkontakt und dem ersten Frame mit Bodenkontakt, geteilt durch 240 (Auflösung ≈ 4 ms, ca. 0,5 cm). Das ist kostenlos und in der Literatur gegen Kraftmessplatten validiert (My-Jump-Methode). Falls der Lehrstuhl eine Kontaktmatte hat, ist die besser.

**Ablauf je Person:** Counter-Movement-Jumps mit Händen an der Hüfte, 3 Höhenstufen (niedrig, mittel, maximal), je 5 Sprünge. Dazu ein paar Squat Jumps aus der Hocke und als Negativkontrolle Hüpfen auf der Stelle und Joggen.

**Metriken:**

- Mittlerer absoluter Fehler (MAE) und Bias der Höhe in cm, Bland-Altman-Diagramm
- Anteil der Sprünge mit gültiger Höhe (Abdeckung) und Anteil verpasster Sprünge
- Falsch erkannte Sprünge in den Negativkontrollen

**Vorgehen:** `jumpFlightOffset` (Stand: 40 ms aus einer Person) auf einigen Personen neu fitten (Median der Flugzeit-Differenz), auf den übrigen auswerten. Die App bietet dafür schon den Study-Modus mit Referenzhöhe und exportiert Roh-CSV. Mit `dart run tool/replay_activity_trace.dart <session.csv>` lässt sich jede Aufnahme mit geänderten Parametern erneut auswerten.
