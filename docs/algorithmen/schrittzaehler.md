    # Schrittzähler

Stand: 08.11.2026. Code: [`activity_engine.dart`](../../open_wearable/lib/apps/activity_tracker/models/activity_engine.dart), Klasse `_StepDetector`. Grundlage ist Phils Prototyp vom 06.11.2026.

## Ansatz

1. **Vertikale Beschleunigung:** Nach 1,5 s Stillstand ist die Schwerkraftrichtung bekannt. Ein Komplementärfilter führt sie mit dem Gyroskop nach und korrigiert sie langsam, wenn |a| nahe 1 g liegt. Die Beschleunigung wird auf diese Richtung projiziert, g abgezogen und mit einem Tiefpass (Zeitkonstante 55 ms) geglättet.
2. **Band-Pass:** Nur für den Schrittzähler kommt ein Hochpass bei 0,5 Hz dazu. Zusammen mit dem Tiefpass ergibt das ein Band von 0,5–2,9 Hz.
3. **Peak-Erkennung:** Ein Peak zählt, wenn er über max(0,65 m/s², 28 % der laufenden Amplitude) liegt, mindestens 1,1 m/s² über dem letzten Tal und mindestens 280 ms nach dem letzten akzeptierten Peak.
4. **Regelmäßigkeit:** Abstände von 0,28–1,5 s, höchstens ±40 % Abweichung von der Kadenz (Median der letzten 4 Schrittabstände). Gezählt wird erst nach 3 regelmäßigen Peaks, die ersten 3 dann rückwirkend.
5. **Bestätigte Gehphase:** Ein Abstand von etwa 2× oder 3× der Kadenz zählt die fehlenden Schritte mit. Ein einzelner unregelmäßiger Peak wird ignoriert, erst ein zweiter in Folge beendet die Gehphase.
6. **Unterdrückung:** Keine Schritte während Sprüngen, bei abgeschnittenen Samples und bei schneller Kippbewegung des Kopfs (siehe unten).

## Parameter

| Parameter | Wert | Bedeutung |
| --- | --- | --- |
| Tiefpass | 55 ms (≈ 2,9 Hz) | Glättung der vertikalen Beschleunigung |
| Hochpass | 0,32 s (0,5 Hz) | entfernt langsame Kopf- und Haltungsbewegungen |
| Mindesthöhe | max(0,65 m/s², 28 % Amplitude) | adaptive Schwelle |
| Mindest-Prominenz | 1,1 m/s² | Peak über letztem Tal |
| Schrittabstand | 0,28–1,5 s | plausible Kadenz |
| Kadenz | Median der letzten 4 Abstände | Referenz für die Regelmäßigkeit |
| Regelmäßigkeit | ±40 % | gegenüber der Kadenz |
| Überbrücken | 2× oder 3× Kadenz, ±25 % der Kadenz | nur in bestätigter Gehphase |
| Ausreißer | 1 in Folge | nur in bestätigter Gehphase |
| Bestätigung | 3 Peaks | gegen einzelne Kopfbewegungen |
| Kipprate | < 1,6 rad/s | Gyro-Anteil senkrecht zur Schwerkraft |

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

## Bekannte Grenzen

- Einzelne langsame Schritte werden nicht gezählt (Bestätigung nach 3 Peaks, Abstand höchstens 1,5 s, Mindestamplitude).
- Gehphasen mit 1–2 Schritten gehen verloren.
- Kopf zur Schulter neigen (Rollen) unterdrückt Schritte.
- Alle Schwellen sind nur an synthetischen Signalen geprüft.

## Nächste Schritte

- Vorher/nachher-Vergleich mit echten Aufnahmen, besonders die Negativbeispiele (Kopfschütteln und Nicken im Stehen, Hinsetzen, Aufstehen).
- Eigene Tests für Band-Pass, Überbrücken und Ausreißer.
- Periodizitätsprüfung per Autokorrelation, danach Schwellen für langsames Gehen senken.
- Beide Ohrstöpsel nutzen: Schritte bewegen beide Ohren gleich, Rollen des Kopfs gegensinnig.
