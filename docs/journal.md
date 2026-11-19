# Journal

Neueste Einträge oben. Format siehe [README](README.md#journal-eintrag).

## 2026-11-19: Laufen als Übung, automatisch erkannt

**Was:** Neue Laufen-Funktion im Activity Tracker, Details in [algorithmen/laufen.md](algorithmen/laufen.md). Manuell startbar, startet nach 4 Minuten Laufen automatisch (rückdatiert) und endet nach 4 Minuten ohne Laufen. Gehen am Anfang und Ende wird abgeschnitten, Gehen dazwischen zählt mit. Erfasst werden Laufzeit, Distanz, Pace, Kadenz und Herzfrequenz, als Mittelwerte und Verläufe in der Zusammenfassung. Die Distanz lässt sich korrigieren und kalibriert die Schrittlänge für spätere Läufe. Export: Zeitachse der Läufe, Herzfrequenz und Roh-PPG als CSV. Alle Schritte zählen weiter im Schrittzähler. Der Bildschirm bleibt während einer Session an. Dabei gefunden und behoben: Nach dem Laufen wurden keine Gehschritte mehr gezählt ([Schrittzähler](algorithmen/schrittzaehler.md#änderung-19112026-schwelle-sinkt-nach-dem-laufen-wieder)).

**Warum:** Laufen wird an der Flugphase erkannt: Pro Laufschritt fällt die gesamte Beschleunigung unter 3 m/s², beim Gehen nie. Die Distanz kommt aus Schritten × Schrittlänge, weil das Earable keine Position kennt. Verworfen: GPS des Handys (Berechtigung, neue Abhängigkeit, geht nicht drinnen oder auf dem Laufband) und ein Hintergrunddienst (viel nativer Code). Die Herzfrequenz nutzt den vorhandenen Filter der Heart-Tracker-App, aber mit der 100-Hz-Beschleunigung als Bewegungsreferenz, weil 50 Hz die Sprunghöhe unbrauchbar machen würden.

**Ergebnis:** Eine Aufnahme mit Laufen, eine Person, OpenEarable 2.0 links, 100 Hz, 18.11.2026, ohne Referenz. 96 % von 89 Laufschritten hatten eine Flugphase, keiner von 46 Gehschritten. Laufen erkannt etwa 1 s nach Beginn und 1,5 s nach dem letzten Laufschritt beendet. 18 neue Tests (Tracker, Controller, Oberfläche bei 320 und 390 px, PPG-Konfiguration), alle 240 Tests bestehen.

**Offen:**

- Distanz, Pace und Herzfrequenz sind ungeprüft. Nötig sind Läufe auf bekannter Strecke mit Brustgurt, mehrere Personen und Tempi.
- Herzfrequenz beim Laufen: Der Filter verwirft Fenster mit starker Bewegung, und die Kadenz liegt im Pulsbereich. Mit Lücken und Artefakten ist zu rechnen.
- Die Schwelle 3 m/s² stammt aus einer Aufnahme einer Person.

## 2026-11-19: Hinsetzen nach dem Gehen zählt nicht mehr als Schritt

**Was:** Der Schrittzähler prüft die Form jedes Peaks. Lag das Signal davor länger als eine Kadenz unter seiner langsamen Grundlinie (ohne bekannte Kadenz: 0,75 s), wird der Peak ignoriert. Details in [algorithmen/schrittzaehler.md](algorithmen/schrittzaehler.md#änderung-19112026-hinsetzen-nach-dem-gehen).

**Warum:** Beim Testen zählte Hinsetzen nach dem Gehen als 2 Schritte. Das Hinsetzen erzeugt einen schrittähnlichen Peak, und das Überbrücken vom 08.11. zählte ihn als 2 Schritte, weil er etwa beim 2-Fachen der Kadenz kam. Die Absenkphase davor dauert beim Hinsetzen aber etwa doppelt so lang wie bei einem Schritt. Verworfen: Überbrückung erst nach dem nächsten Schritt zählen (verwirft echte Schritte, wenn man danach stehen bleibt), Höhenänderung durch doppelte Integration (Drift so groß wie der Effekt), Kopfneigung (trennt nicht).

**Ergebnis:** 3 Aufnahmen einer Person, OpenEarable 2.0 links, 100 Hz, 18.11.2026, ohne Referenzmessung. Echte Schritte: Mulde höchstens 0,40 s bzw. 0,70 Kadenzen (135 Ereignisse), Hinsetzen: 0,82 s bzw. 1,39 Kadenzen (1 Ereignis). Replay vorher → nachher: Gehen und Hinsetzen 11 → 9 (die 2 beim Hinsetzen fallen weg), Hinsetzen/Aufstehen und Gehen 11 → 10, Gehen und Laufen 135 → 135. Abbildungen unter `figures/step_replay_*.png`. 3 neue synthetische Tests, alle 80 Activity-Tracker-Tests und 222 Tests insgesamt bestehen. Rohdaten bleiben lokal.

**Offen:**

- Nur ein Beispiel für Hinsetzen nach dem Gehen. Mehr Aufnahmen mit gezählten Schritten, mehreren Personen, Stühlen und Tempi.
- Der eine Schritt weniger bei Hinsetzen/Aufstehen kommt vom Start der Gehphase (3 regelmäßige Peaks), nicht von einem abgelehnten Schritt. Ob 10 oder 11 stimmt, ist ohne Referenz offen.
- Barometer als zweites Signal für Hinsetzen und Aufstehen prüfen. In den Aufnahmen war es nicht aktiv.
- Das Skript für Replay und Abbildungen liegt noch nicht im Repo.

## 2026-11-10: Push-up-Erkennung leicht empfindlicher eingestellt

Absenkschwelle 0,020 → 0,019 m/s und Rückkehrbeginn 0,015 → 0,013 m/s.
Mindesthub, Rückwegprüfung und Mindestdauer bleiben bestehen. Auf Wunsch
nur die vorhandenen Push-up-Tests und den lokalen Replay erneut geprüft.
Rohdaten unter `data/` bleiben außerhalb des Commits.

## 2026-11-10: Lowering-Blockade anhand einer lokalen Aufnahme geprüft

**Befund:** Die lokale Aufnahme hat etwa 100 Hz und keine Zeitlücken über 120 ms.
Mit dem bisherigen Code werden 3 Wiederholungen gezählt; die qualitative
Selbstauskunft liegt bei ungefähr 5–7, eine Videoannotation fehlt.

**Änderung:** Gedämpfte Integratoren begrenzen Offsetdrift. Ein separater,
ungedämpfter Rückweg-Proxy schützt Teilbewegungen nach Pausen. Für kontinuierliche
Zyklen wird zusätzlich die Dauer und Stärke beider Bewegungsphasen verglichen.

**Ergebnis:** Replay zählt 6 Wiederholungen. Alle 49 Push-up-Tests und 216 Tests
insgesamt bestehen, einschließlich Teilrückkehr und neuer Offsetwechsel-Fälle.
Das ist ein Entwicklungsvergleich an einer einzelnen, nicht exakt annotierten
Aufnahme; keine unabhängige Genauigkeitsevaluation. Rohdaten bleiben lokal.

## 2026-11-10: Kontinuierliche Push-ups nach Praxisrückmeldung

**Was:** Lokale Bewegungsabbrüche behalten jetzt die Satzkalibrierung. Kein neuer
Startpositions-Halt nach verworfenen Zyklen, Kopfrotationen oder Clipping.
Kleinere Bewegungen werden sensitiver erkannt; Umkehrpunkt und Driftkorrektur
berücksichtigen langsame Bewegungen. Englische UI erklärt den einmaligen Halt.

**Warum:** Der vollständige Reset blockierte nach einer unsicheren Wiederholung
erneut für die Startposition. Nur die Stillhaltezeit zu verkürzen hätte die
Ursache nicht beseitigt. Echte Datenlücken und Pausen verlangen weiter eine
neue Kalibrierung. Parameter und Gegenproben im
[Algorithmusbericht](algorithmen/liegestuetze.md#anpassung-nach-erstem-praxistest-am-10112026).

**Evaluation:** Synthetische Regressionen für nahtlose kleinere Zyklen, Störungen,
Teilbewegungen und ungleiches Tempo. Keine neuen Probandenaufnahmen oder
quantitativen Hardware-Messungen; die Praxisrückmeldung ist qualitativ.
46 Push-up-Tests und 213 Tests insgesamt bestanden, `flutter analyze` ohne Befund.

**Offen:** Erneuter Test am Earable, danach anhand synchronisierter Referenzen
prüfen, ob die höhere Sensitivität zusätzliche Fehlzählungen erzeugt.

## 2026-11-10: Push-up-Zähler nach Rebase geprüft und korrigiert

**Was:** `feat/activity-tracker` auf `origin/main` rebased; neuere Android-Toolchain
bei einem Konflikt beibehalten. Weiterentwicklung auf `fix/pushup-tracker-review`.
Eigener Push-up-Detektor mit Startpositions-Offsetkorrektur, erhaltener Absenkung
bei Pausen und Abbruch bei starken Kopfrotationen. Squat-Algorithmus unverändert.

**Warum:** Die bisherige Integrationsdämpfung konnte eine kleine Rückbewegung nach
einer Pause als vollständige Wiederholung zählen. Stattdessen wird der Weg über
den kurzen Zyklus erhalten; Restgeschwindigkeit wird zwischen Zyklen nicht
künstlich zurückgesetzt. Details und verworfene Alternativen unter
[Liegestütz-Algorithmus](algorithmen/liegestuetze.md).

**Ergebnis:** 38 gezielte Regressionstests. In 15 idealen Signalen mit je 6 Zyklen,
100 Hz, 8/16/25 cm simuliertem Hub und 1–7 s Zyklusdauer: zuvor 82/90, jetzt 90/90
gezählte Wiederholungen. Eine Teilrückkehr von 2 cm nach 16 cm Absenken und 3 s
Pause zählt jetzt 0 statt 1. Personenzahl: 0, keine realen Messdaten.
`flutter analyze` ohne Befund; vollständige Testsuite: 205 bestanden;
Formatierungsprüfung der geänderten Dart-Dateien ohne Änderungen.

**Offen:** Hardware-/Nutzerevaluation, belastbare Parameter und Abgrenzung von
Kopfbewegungen gegenüber echten Körperzyklen. Kein Nachweis von Ausführungsqualität.

## 2026-11-08: Schrittzähler robuster gemacht

**Was:** Fünf Änderungen am `_StepDetector` in `activity_engine.dart`:

1. **Kopfschütteln:** Die Drehrate wird in Gieren (um die Schwerkraftachse) und Kippen zerlegt. Nur Kippen über 1,6 rad/s unterdrückt Peaks.
2. **Band-Pass:** Zusätzlicher Hochpass bei 0,5 Hz vor der Peak-Erkennung, zusammen mit dem bestehenden Tiefpass ein Band von 0,5–2,9 Hz. Gilt nur für den Schrittzähler.
3. **Median-Kadenz:** Die Regelmäßigkeit wird gegen den Median der letzten 4 Schrittabstände geprüft statt nur gegen den vorigen.
4. **Lücken überbrücken:** In einer bestätigten Gehphase zählt ein Abstand von etwa 2× oder 3× der Kadenz (±25 %) die fehlenden Schritte mit, statt die Gehphase abzubrechen.
5. **Ein Ausreißer erlaubt:** Ein einzelner unregelmäßiger Peak in einer bestätigten Gehphase wird ignoriert. Erst ein zweiter in Folge beendet sie.

**Warum:** Bei Tests mit der Hardware fielen Schritte weg, solange der Kopf beim Gehen geschüttelt wurde. Die Gyro-Schwelle galt für den Betrag der Drehrate, Kopfschütteln erreicht etwa 5 rad/s, verändert die vertikale Beschleunigung aber nicht. Jeder unterdrückte Peak verdoppelte außerdem den nächsten Schrittabstand, die Gehphase brach ab und es brauchte 3 neue Peaks. Punkte 2–5 sollen mehr echte Schritte durchlassen, ohne die Schwellen zu senken: Überbrücken und Ausreißer gelten nur in bereits bestätigten Gehphasen, der Start einer Gehphase bleibt so streng wie vorher. Der Hochpass liegt bei 0,5 statt 0,7 Hz, damit sehr langsames Gehen (ca. 0,8 Schritte/s) nicht zu stark gedämpft wird.

**Verworfen:** Die Gyro-Schwelle einfach anheben, weil dann auch schnelles Nicken durchkäme, das die vertikale Beschleunigung tatsächlich verfälscht.

**Ergebnis:** Nur synthetische Tests mit 100 Hz. Gehen mit 2 Hz und gleichzeitigem Kopfschütteln (Gieren, Spitze 4,9 rad/s): 20 von 20 Schritten. Kopfschütteln im Stehen: 0 Schritte. Auf dem aktuellen `main` (Stand 2026-11-18) bestehen alle 77 Activity-Tracker-Tests und 219 Tests insgesamt. Für Punkte 2–5 gibt es noch keine eigenen Tests. Keine Messung mit Personen.

**Offen:**

- Mit echten Aufnahmen vorher/nachher vergleichen, besonders die Negativbeispiele (Kopfschütteln und Nicken im Stehen, Hinsetzen, Aufstehen).
- Eigene Tests für Band-Pass, Überbrücken und Ausreißer.
- Kopf zur Schulter neigen (Rollen) unterdrückt weiterhin Schritte.
- Einzelne langsame Schritte werden weiterhin nicht gezählt.
- [algorithmen/schrittzaehler.md](algorithmen/schrittzaehler.md) beschreibt erst Änderung 1.

## 2026-11-06: Android-Build auf Java 25 umgestellt

**Was:** Gradle von 8.14 auf 9.3.1 aktualisiert, AGP von 8.12.1 auf 9.1.0, Kotlin von 2.2.21 auf 2.4.0.

**Warum:** Der Build brach unter Java 25 ab, weil Gradle das erst ab Version 9.1 unterstützt. Wir nehmen 9.3.1 statt einer neueren Version, weil das die höchste ist, die Flutter 3.47 kennt. AGP und Kotlin entsprechen der Vorlage von Flutter 3.47. Die Alternative, lokal ein älteres JDK zu installieren und per `flutter config --jdk-dir` einzustellen, hätte jeder im Team einzeln machen müssen.

**Folgeänderungen, die dafür nötig waren:**

- `flutter_headset_detector` entfernt. Es nutzt `jcenter()`, das in Gradle 9 nicht mehr existiert, und es gibt keine neuere Version. Die App verwendete das Paket nirgends.
- `android.newDsl` und `android.builtInKotlin` auf `false` gesetzt, wie in der Flutter-Vorlage. Mit AGP 9 gehen sonst Flutter-Plugins kaputt.
- `proguard-android.txt` durch `proguard-android-optimize.txt` ersetzt, weil AGP 9 die alte Datei ablehnt. Mit `-dontoptimize` in `proguard-rules.pro` bleibt das Verhalten der Release-App wie bisher.

**Ergebnis:** Mit Java 25.0.3 und Flutter 3.47.6 laufen Debug- und Release-APK durch, `flutter analyze` ist sauber und alle 142 Tests bestehen.

**Offen:**

- Noch nicht auf einem echten Gerät ausprobiert.
- `ios/Podfile.lock` wurde von Hand angepasst, weil unter Windows kein `pod install` läuft.
- `-dontoptimize` kann raus, sobald ein Release-Build mit R8-Optimierung auf einem Gerät getestet wurde.
- Flutter warnt, dass künftige Versionen Plugins mit eigenem Kotlin-Plugin nicht mehr bauen (`flutter_archive`, `mcumgr_flutter`). Das betrifft uns erst beim nächsten Flutter-Update.
