    # Schrittzähler

Stand: 19.11.2026. Code: [`activity_engine.dart`](../../open_wearable/lib/apps/activity_tracker/models/activity_engine.dart), Klasse `_StepDetector`. Grundlage ist Phils Prototyp vom 06.11.2026.

## Ansatz

1. **Vertikale Beschleunigung:** Nach 1,5 s Stillstand ist die Schwerkraftrichtung bekannt. Ein Komplementärfilter führt sie mit dem Gyroskop nach und korrigiert sie langsam, wenn |a| nahe 1 g liegt. Die Beschleunigung wird auf diese Richtung projiziert, g abgezogen und mit einem Tiefpass (Zeitkonstante 55 ms) geglättet.
2. **Band-Pass:** Nur für den Schrittzähler kommt ein Hochpass bei 0,5 Hz dazu. Zusammen mit dem Tiefpass ergibt das ein Band von 0,5–2,9 Hz.
3. **Peak-Erkennung:** Ein Peak zählt, wenn er über max(0,65 m/s², 28 % der laufenden Amplitude) liegt, mindestens 1,1 m/s² über dem letzten Tal und mindestens 280 ms nach dem letzten akzeptierten Peak.
4. **Regelmäßigkeit:** Abstände von 0,28–1,5 s, höchstens ±40 % Abweichung von der Kadenz (Median der letzten 4 Schrittabstände). Gezählt wird erst nach 3 regelmäßigen Peaks, die ersten 3 dann rückwirkend.
5. **Bestätigte Gehphase:** Ein Abstand von etwa 2× oder 3× der Kadenz zählt die fehlenden Schritte mit. Ein einzelner unregelmäßiger Peak wird ignoriert, erst ein zweiter in Folge beendet die Gehphase.
6. **Unterdrückung:** Keine Schritte während Sprüngen, bei abgeschnittenen Samples und bei schneller Kippbewegung des Kopfs (siehe unten).
7. **Form des Peaks:** Vor jedem Peak wird gemessen, wie lange das Signal unter seiner langsamen Grundlinie lag (Mulde). Ist die Mulde länger als eine Kadenz, wird der Peak ignoriert. So zählt Hinsetzen nicht als Schritt (siehe unten).

## Parameter

| Parameter | Wert | Bedeutung |
| --- | --- | --- |
| Tiefpass | 55 ms (≈ 2,9 Hz) | Glättung der vertikalen Beschleunigung |
| Hochpass | 0,32 s (0,5 Hz) | entfernt langsame Kopf- und Haltungsbewegungen |
| Mindesthöhe | max(0,65 m/s², 28 % Amplitude) | adaptive Schwelle |
| Amplitude ohne Peak | nach 1,0 s Richtung 2 m/s², Zeitkonstante 2,0 s | Schwelle sinkt nach großen Peaks wieder |
| Mindest-Prominenz | 1,1 m/s² | Peak über letztem Tal |
| Schrittabstand | 0,28–1,5 s | plausible Kadenz |
| Kadenz | Median der letzten 4 Abstände | Referenz für die Regelmäßigkeit |
| Regelmäßigkeit | ±40 % | gegenüber der Kadenz |
| Überbrücken | 2× oder 3× Kadenz, ±25 % der Kadenz | nur in bestätigter Gehphase |
| Ausreißer | 1 in Folge | nur in bestätigter Gehphase |
| Bestätigung | 3 Peaks | gegen einzelne Kopfbewegungen |
| Kipprate | < 1,6 rad/s | Gyro-Anteil senkrecht zur Schwerkraft |
| Mulden-Hochpass | 1,6 s (≈ 0,1 Hz) | Grundlinie nur für die Muldenlänge |
| Max. Muldenlänge | 1,0 × Kadenz | länger: Peak wird ignoriert |
| Max. Muldenlänge ohne Kadenz | 0,75 s | solange noch keine Kadenz bekannt ist |

## Änderung 08.11.2026: Kopfschütteln beim Gehen

**Problem:** Bei Tests mit der Hardware wurden Schritte nicht gezählt, solange der Kopf beim Gehen seitlich geschüttelt wurde.

**Ursache:** Peaks wurden verworfen, sobald der *Betrag* der Drehrate über 1,6 rad/s lag. Ein normales Kopfschütteln (±30° bei ca. 1,5 Hz) erreicht etwa 5 rad/s. Jeder unterdrückte Peak verdoppelt außerdem den nächsten Schrittabstand, die Regelmäßigkeitsprüfung bricht die Gehphase ab und es braucht 3 neue Peaks, bis wieder gezählt wird.

**Lösung:** Die Drehrate wird in einen Anteil um die Schwerkraftachse (Gieren, `yawRate`) und den Rest (Kippen, `tiltRate`) zerlegt. Nur `tiltRate` unterdrückt Peaks. Begründung: Eine Drehung um die vertikale Achse ändert die Projektion auf die Vertikale nicht, Nicken und Neigen dagegen schon.

**Verworfen:** Die Schwelle einfach anheben. Das würde auch schnelles Nicken durchlassen, das die vertikale Beschleunigung tatsächlich verfälscht.

**Ergebnis:** Nur synthetische Tests (100 Hz). Gehen mit 2 Hz und gleichzeitigem Kopfschütteln (Gieren, Spitze 4,9 rad/s) ergibt 20 von 20 Schritten. Kopfschütteln im Stehen ergibt 0 Schritte. Schnelles Kippen (3 rad/s) beim Gehen unterdrückt die Peaks weiterhin. Keine Messung mit Personen.

**Grenzen:** Neigt jemand den Kopf zur Schulter (Rollen), hilft die Änderung nicht. Unterdrückte Peaks überbrückt die Änderung danach (siehe unten), solange es höchstens 2 in Folge sind.

## Änderung 08.11.2026: Gehphasen stabiler

**Problem:** Ein einzelner verpasster oder unregelmäßiger Peak beendete die Gehphase. Danach brauchte es 3 neue regelmäßige Peaks, bis wieder gezählt wurde, also gingen mindestens 2–3 Schritte verloren. Langsames Nicken und Haltungswechsel lagen außerdem ungefiltert im Signal.

**Lösung:** Vier Änderungen, die mehr echte Schritte durchlassen, ohne die Schwellen zu senken:

1. **Band-Pass:** Hochpass bei 0,5 Hz vor der Peak-Erkennung. Er entfernt langsames Nicken, Aufstehen und Restfehler der Schwerkraftschätzung, bevor Peaks gesucht werden. Der Wiederholungszähler nutzt weiter das ungefilterte Signal.
2. **Median-Kadenz:** Referenz für die Regelmäßigkeit ist der Median der letzten 4 Schrittabstände statt nur des vorigen. Ein einzelner abweichender Schritt (z. B. in einer Kurve) verschiebt die Referenz nicht.
3. **Lücken überbrücken:** In einer bestätigten Gehphase zählt ein Abstand von etwa 2× oder 3× der Kadenz die fehlenden Schritte mit. Die Toleranz ist mit ±25 % der Kadenz enger als für einzelne Schritte, damit zufällige Peaks nicht zu mehreren Schritten werden.
4. **Ein Ausreißer erlaubt:** Ein einzelner unregelmäßiger Peak in einer bestätigten Gehphase wird ignoriert. Der nächste Abstand wird weiter ab dem letzten akzeptierten Schritt gemessen. Ein zusätzlicher Störpeak fällt so heraus, ein vorgezogener echter Schritt wird über das Überbrücken nachgezählt. Erst ein zweiter unregelmäßiger Peak in Folge beendet die Gehphase.

**Warum so:** Überbrücken und Ausreißer gelten nur, wenn bereits 3 regelmäßige Peaks eine Gehphase bestätigt haben. Der Start einer Gehphase bleibt damit so streng wie vorher, und das ist der Schutz gegen falsche Schritte durch einzelne Kopfbewegungen. Der Hochpass liegt bei 0,5 statt 0,7 Hz, damit sehr langsames Gehen (ca. 0,8 Schritte/s) nicht zu stark gedämpft wird: Bei 0,8 Hz bleiben etwa 85 % der Amplitude.

**Verworfen:** Schwellen für Höhe und Prominenz senken. Das hätte mehr schwache Schritte erfasst, aber auch mehr Kopfbewegungen. Erst sinnvoll, wenn eine Periodizitätsprüfung (Autokorrelation) zusätzliche Sicherheit gibt.

**Ergebnis:** Nur synthetische Tests (100 Hz). Alle 29 Activity-Tracker-Tests bestehen weiterhin, darunter Gehen mit 0,8–3 Hz (je 20 von 20 Schritten) und langsame Kopfbewegungen ohne Schritte. Für die vier Änderungen gibt es noch keine eigenen Tests. Keine Messung mit Personen.

**Grenzen:** Ein vorgezogener echter Schritt wird nur nachgezählt, wenn der folgende Schritt wieder im Takt liegt. Ein verspäteter echter Schritt (etwa 1,5× Kadenz) geht verloren und beendet beim nächsten Peak meist die Gehphase.

## Änderung 19.11.2026: Hinsetzen nach dem Gehen

**Problem:** Beim Testen mit der Hardware zählte Hinsetzen nach dem Gehen als Schritt. In einer Aufnahme (Gehen, Drehen, Hinsetzen) kamen beim Hinsetzen 2 Schritte auf einmal dazu.

**Ursache:** Hinsetzen erzeugt im vertikalen Signal einen Peak wie ein Schritt: erst eine lange Absenkphase, dann das Abbremsen auf dem Stuhl. Lag dieser Peak etwa beim 2- oder 3-Fachen der Kadenz nach dem letzten Schritt, hat das Überbrücken (Änderung vom 08.11.) ihn als 2 oder 3 Schritte gezählt. Ohne Überbrücken wäre es höchstens 1 Schritt gewesen.

**Lösung:** Die Form des Peaks wird geprüft. Ein Schritt senkt den Kopf nur kurz ab, Hinsetzen senkt den ganzen Körper fast eine Sekunde lang. Gemessen wird, wie lange das Signal vor dem Peak unter seiner Grundlinie lag. Ist diese Mulde länger als eine Kadenz (ohne bekannte Kadenz: 0,75 s), wird der Peak ignoriert. Er zählt nicht, verschiebt den letzten Schritt nicht und kann daher weder überbrückt werden noch eine Gehphase beenden.

Die Muldenlänge wird auf einer eigenen, langsameren Grundlinie gemessen (Hochpass ≈ 0,1 Hz). Der Hochpass des Schrittbands (0,5 Hz) teilt die lange Mulde beim Hinsetzen: dort maß sie nur 0,47 s statt 0,82 s, zu nah an den 0,39 s echter Schritte. Ganz ohne Hochpass würde ein geneigter Kopf (Restfehler der Schwerkraft) als lange Mulde erscheinen.

**Grundlage:** 3 Aufnahmen einer Person mit OpenEarable 2.0 (linkes Ohr), 100 Hz, 18.11.2026: Gehen und Laufen (64 s), Gehen und Hinsetzen (10 s), dreimal Hinsetzen und Aufstehen und Gehen (26 s). Die Rohdaten bleiben lokal. Keine Referenzmessung (kein Video, keine gezählten Schritte), die Phasen wurden aus dem Signal abgelesen. Die Aufnahmen beginnen ohne Stillstand, die Schwerkraftrichtung wurde für die Auswertung aus den ersten 0,3 s geschätzt.

| | Muldenlänge | Mulde / Kadenz |
| --- | --- | --- |
| Echte Schritte (Gehen und Laufen, 135 Ereignisse) | höchstens 0,40 s | höchstens 0,70 |
| Hinsetzen nach dem Gehen (1 Ereignis) | 0,82 s | 1,39 |

Abbildungen: [Laufen](../figures/step_replay_run.png), [Gehen und Hinsetzen](../figures/step_replay_walk_sit.png), [Hinsetzen und Aufstehen](../figures/step_replay_sit_sit_sit_walk.png).

**Verworfen:**

- *Gezählte Überbrückung erst nach dem nächsten Schritt bestätigen.* Hätte den Fall in der Aufnahme gelöst, aber auch echte überbrückte Schritte verworfen, wenn jemand direkt danach stehen bleibt. Eine Pause nach dem Gehen bedeutet nicht, dass sich jemand hingesetzt hat.
- *Höhenänderung des Kopfs durch doppelte Integration.* Hinsetzen ergab −28 cm, ein Stehenbleiben ohne Hinsetzen aber auch −25 cm. Die Drift über einige Sekunden ist so groß wie der Effekt.
- *Neigung des Kopfs.* Hinsetzen 18°, Stehenbleiben 23°. Trennt nicht.
- *Stillstand danach.* Stehenbleiben und Hinsetzen sehen gleich aus.

**Ergebnis:** Replay der 3 Aufnahmen, vorher → nachher:

| Aufnahme | Schritte vorher | nachher | Unterschied |
| --- | --- | --- | --- |
| Gehen und Hinsetzen | 11 | 9 | die 2 Schritte beim Hinsetzen fallen weg, die 9 Schritte beim Gehen bleiben |
| Hinsetzen und Aufstehen, dann Gehen | 11 | 10 | siehe Grenzen |
| Gehen und Laufen | 135 | 135 | keine Änderung |

3 neue synthetische Tests: Hinsetzen 0,2 s und 0,3 s nach dem Gehen fügt keine Schritte hinzu (vorher je 3 zu viel), und asymmetrische Schritte mit einer Mulde von 70 % der Kadenz zählen weiterhin. Alle 80 Activity-Tracker-Tests und 222 Tests insgesamt bestehen.

**Grenzen:**

- Nur ein einziges Beispiel für Hinsetzen nach dem Gehen, eine Person, ein Stuhl. Die Schwelle 1,0 × Kadenz liegt mittig zwischen 0,70 und 1,39, ist aber nicht an mehreren Personen geprüft.
- In der Aufnahme mit Hinsetzen und Aufstehen zählt das Replay jetzt 1 Schritt weniger. Abgelehnt wurden nur Peaks beim Hinsetzen und Aufstehen (Mulde 0,97 s), kein Schritt. Die Änderung verschiebt aber, welche Peaks die ersten 3 regelmäßigen Peaks beim Losgehen bilden: Jetzt beginnt die Kette mit einem schwachen Peak direkt nach dem Aufstehen, der erste echte Schritt passt nicht in diesen Takt und geht verloren. Ob vorher 11 oder jetzt 10 richtig ist, lässt sich ohne Referenz nicht sagen. Die Schwäche beim Start einer Gehphase bestand schon vorher.
- Sehr langsames Gehen unter etwa 0,7 Schritten/s mit symmetrischen Schritten hat Mulden über 0,75 s. Die ersten Peaks einer solchen Gehphase würden abgelehnt, solange noch keine Kadenz bekannt ist.

## Änderung 19.11.2026: Schwelle sinkt nach dem Laufen wieder

**Problem:** Beim Bau der Laufen-Funktion fiel auf, dass nach dem Laufen gar keine Gehschritte mehr gezählt wurden. Im synthetischen Test blieben es nach 50 s Gehen 741 Schritte, genauso viele wie vor dem Gehen.

**Ursache:** Die Mindesthöhe eines Peaks ist 28 % der laufenden Amplitude. Diese Amplitude wird nur bei akzeptierten Peaks nachgeführt. Nach dem Laufen ist sie hoch, die Schwelle liegt über den kleineren Gehpeaks, und weil kein Peak mehr akzeptiert wird, sinkt sie nie wieder.

**Lösung:** Wurde 1,0 s lang kein Peak akzeptiert, nähert sich die Amplitude mit einer Zeitkonstante von 2,0 s wieder dem Startwert 2 m/s². Nur nach unten, kleinere Amplituden bleiben unverändert.

**Ergebnis:** Replay der 3 Aufnahmen vom 18.11.2026 (eine Person, 100 Hz, keine Referenz): Gehen und Laufen 135 → 136 Schritte (ein zusätzlicher Schritt beim Loslaufen bei 15,7 s, Laufbeginn etwa 15,5 s), die beiden Aufnahmen mit Hinsetzen unverändert. Alle Tests bestehen. Die Schritte beim Abbremsen vom Laufen zum Gehen (50–54 s) fehlen weiterhin. Dort ändert sich die Kadenz schneller, als die Regelmäßigkeitsprüfung folgt.

## Bekannte Grenzen

- Einzelne langsame Schritte werden nicht gezählt (Bestätigung nach 3 Peaks, Abstand höchstens 1,5 s, Mindestamplitude).
- Gehphasen mit 1–2 Schritten gehen verloren.
- Kopf zur Schulter neigen (Rollen) unterdrückt Schritte.
- Die Schwellen sind an synthetischen Signalen und an 3 Aufnahmen einer Person ohne Referenzmessung geprüft.
- Beim Verlangsamen vom Laufen zum Gehen gehen Schritte verloren: Die Kadenz ändert sich schneller, als die Regelmäßigkeitsprüfung folgt (Aufnahme vom 18.11., etwa 6 Schritte in 4 s).

## Nächste Schritte

- Vorher/nachher-Vergleich mit echten Aufnahmen und gezählten Schritten, besonders die Negativbeispiele (Kopfschütteln und Nicken im Stehen, Hinsetzen, Aufstehen). Mehrere Personen, Stühle und Tempi für Hinsetzen nach dem Gehen.
- Barometer prüfen: Hinsetzen senkt den Kopf um etwa 40–50 cm, das sind etwa 5–6 Pa. Klären, ob das Barometer des OpenEarable das auflöst und ob Druck im Gehörgang stört. Hilft auch beim Treppensteigen.
- Eigene Tests für Band-Pass, Überbrücken und Ausreißer.
- Periodizitätsprüfung per Autokorrelation, danach Schwellen für langsames Gehen senken.
- Beide Ohrstöpsel nutzen: Schritte bewegen beide Ohren gleich, Rollen des Kopfs gegensinnig.
