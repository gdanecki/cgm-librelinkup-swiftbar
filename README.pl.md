# cgm-librelinkup-swiftbar

*[English](README.md)*

Mała wtyczka do [SwiftBar](https://github.com/swiftbar/SwiftBar), która pokazuje poziom glukozy na pasku menu macOS,
na podstawie danych z sensora FreeStyle Libre udostępnianych przez LibreLinkUp.

```
112 →                                  <- pasek menu: wartość (mg/dL lub mmol/L) i strzałka trendu
─────────────────────────────────────
A1C: 6.9% (14 d)                       <- podmenu z szacowanym A1C (GMI)
Narzędzia                              <- podmenu; jego pierwsza pozycja Informacje: czas pomiaru, zmiana, sensor, Ostatnie 24 h (statystyki)
```

<p align="center"><img src="docs/images/menu.png" alt="Pozycja na pasku menu (wykres z ostatnich 24 godzin, wartość i strzałka trendu) i jej rozwinięte menu z otwartym podmenu Notatki" width="720"></p>

> **Zastrzeżenie:** projekt korzysta z nieoficjalnego API LibreLinkUp i nie jest związany z firmą Abbott.
> **Nie jest wyrobem medycznym** i nie może zastępować oficjalnej aplikacji ani czytnika FreeStyle Libre przy
> podejmowaniu decyzji o leczeniu. API może się zmienić bez uprzedzenia.

## Funkcje

- Glukoza w **mg/dL lub mmol/L** ze strzałką trendu (`↓ ↘ → ↗ ↑`), kolorami dla wartości niskich i wysokich oraz zmianą
  względem poprzedniego pomiaru.
- **Alarmy** (okno systemowe + dźwięk): niska glikemia, **predykcyjne ostrzeżenie „glikemia spada"** zanim próg zostanie
  osiągnięty (oraz „rośnie" przed progiem wysokim), opcjonalnie wysoka glikemia i „brak danych", gdy pomiary przestają napływać.
- Linia **sensora**: wiek bieżącego sensora i czas, który mu został, z jednorazowym alarmem przed jego końcem.
- **Wiele osób**: konto obserwujące kilka osób może wybrać, kogo pokazywać (`LLU_PATIENT`).
- Podmenu **Ostatnie 24 h**: wykres godzinowy, min / maks / średnia, czas w zakresie, zmienność (SD, CV) i epizody niskiej glikemii.
- **Raporty HTML** (7 lub 14 dni, miesiąc albo dowolny zakres dat; opcjonalnie zapisywane co tydzień i co miesiąc): czas w zakresach, profil dobowy w stylu AGP, porównanie z poprzednim okresem, podział na noc
  i dzień oraz tabela dzień po dniu; **eksport CSV** logu.
- **Diagnostyka** (`--doctor` albo *Tools → Diagnostics*): sprawdza narzędzia, ustawienia, Pęk kluczy, połączenie, logi i SwiftBar i drukuje raport, który można bezpiecznie udostępnić.
- **Notatki** (posiłek, insulina, wysiłek) z menu (także jednym kliknięciem); raport pokazuje je razem z glikemią wokół nich.
- **Drzemka** alarmów z menu (odczyt poniżej 54 mg/dL nadal alarmuje); progi podążają za **zakresem docelowym z aplikacji Libre**,
  chyba że ustawisz własne.
- Podmenu **GMI (szacowane A1C)** dla ostatnich 14, 30 i 90 dni.
- **Logi CSV** każdego pomiaru, z automatycznym uzupełnianiem luk z historii serwera.
- **Tryb offline** (ostatni znany pomiar oznaczony `⚠️offline`), ostrzeżenie o nieaktualnych danych i czytelna linia z przyczyną,
  gdy coś jest nie tak (złe hasło, nowe warunki użytkowania, brak sieci, ...).
- Interfejs po angielsku, polsku, niemiecku i hiszpańsku, wykrywany automatycznie (albo wybierany w *Ustawienia → Język*); dodanie języka to jeden plik.
- Opcjonalny **tryb obrazka** na pasku menu, przydatny z menedżerami paska w rodzaju Bartendera.
- Hasło w **Pęku kluczy** macOS; sekrety nigdy nie trafiają do argumentów procesów (`ps`); niezaufane dane z API są walidowane.

## Jak to wygląda

Obrazek powyżej to prawdziwy zrzut ekranu pozycji na pasku menu (wykres z ostatnich 24 godzin, wartość i strzałka trendu) i jej rozwiniętego menu z otwartym podmenu *Notatki*;
poniżej kompletny 7-dniowy raport HTML, cała strona, taka jak z *Reports → Last 7 days* (kliknij obrazek, by zobaczyć go w pełnym rozmiarze). Raport powstał z **danych syntetycznych**,
nie od prawdziwej osoby.

<p align="center"><a href="docs/images/report.png"><img src="docs/images/report.png" alt="Kompletny 7-dniowy raport HTML: podsumowanie, cele, czas w zakresach, mapa cieplna, najlepszy i najtrudniejszy dzień, epizody niskiej glikemii, notatki, posiłki, jakość danych i analiza" width="640"></a></p>

Ten sam raport jako PDF, który GitHub pokazuje w przeglądarce: [docs/examples/report-7d.pdf](docs/examples/report-7d.pdf); sama strona, tak jak zapisuje ją wtyczka, to [docs/examples/report-7d.html](docs/examples/report-7d.html) (pobierz ją i otwórz w przeglądarce, żeby zobaczyć podpowiedzi i tryb ciemny).

## Wymagania

| Składnik | Do czego | Instalacja |
|---|---|---|
| macOS | Pęk kluczy (`security`), `shasum`, BSD `date` | |
| [SwiftBar](https://github.com/swiftbar/SwiftBar) | uruchamia wtyczkę | `brew install --cask swiftbar` |
| `jq` | parsowanie JSON | wbudowany w nowsze macOS (`/usr/bin/jq`); inaczej `brew install jq` |
| `curl` | zapytania HTTP | wbudowany w macOS |
| Konto LibreLinkUp | źródło danych | patrz niżej |

### Konto LibreLinkUp

Wtyczka loguje się jako **obserwujący** w LibreLinkUp, a nie jako właściciel sensora:

1. W aplikacji FreeStyle Libre (konto osoby noszącej sensor) otwórz ustawienia udostępniania
   (*Connected Apps → LibreLinkUp*) i zaproś adres e-mail obserwującego.
2. Zainstaluj aplikację **LibreLinkUp** na telefonie, załóż konto na ten adres i zaakceptuj zaproszenie.
3. Upewnij się, że LibreLinkUp pokazuje bieżące odczyty. Wtyczka zadziała dopiero wtedy.

## Szybki start

```bash
brew install --cask swiftbar                                 # raz; także `brew install jq`, jeśli `jq --version` nie działa
git clone git@github.com:gdanecki/cgm-librelinkup-swiftbar.git
cd cgm-librelinkup-swiftbar
./install.sh                                                 # zapyta o e-mail i hasło
```

Następnie uruchom SwiftBar (przy pierwszym starcie wybierz folder wtyczek) i wybierz *Refresh All*; *Ustawienia → Konfiguracja…* (po angielsku *Settings → Setup…*) zapyta w dwóch okienkach o e-mail i region (resztę wybierzesz w menu Ustawienia i Alarmy). `install.sh` kopiuje wtyczkę
do folderu wtyczek SwiftBar, umieszcza tłumaczenia i plik konfiguracji w `~/.cgm-librelinkup-swiftbar/` i proponuje zapis
hasła w Pęku kluczy. Przydatne opcje: `--symlink` (dowiązanie zamiast kopii, wygodne przy rozwoju), `--email`, `--plugin-dir`,
`--no-password`, `--yes`; `./install.sh --uninstall` usuwa instalację (`--help` pokazuje wszystko). Ponowne uruchomienie
aktualizuje wtyczkę i zachowuje konfigurację.

<details>
<summary>Instalacja ręczna</summary>

```bash
cp cgm-librelinkup-swiftbar.1m.sh ~/SwiftBar/ && chmod +x ~/SwiftBar/cgm-librelinkup-swiftbar.1m.sh
mkdir -m 700 -p ~/.cgm-librelinkup-swiftbar && cp -r i18n ~/.cgm-librelinkup-swiftbar/    # NIE do folderu wtyczek
cp config.example ~/.cgm-librelinkup-swiftbar/config && open -e ~/.cgm-librelinkup-swiftbar/config   # ustaw LLU_EMAIL
security add-generic-password -s librelinkup -a "twoj-adres@example.com" -w              # zapyta o hasło
```

`.1m.` w nazwie pliku ustawia odświeżanie co minutę; częstsze odpytywanie nie ma sensu.
</details>

Minimalna konfiguracja to Twój e-mail (`LLU_EMAIL`) i hasło w Pęku kluczy. Reszta ma wartości domyślne; zobacz
[Configuration](docs/configuration.md).

## Dokumentacja

Szczegółowa dokumentacja jest po angielsku.

| Dokument | Zawartość |
|---|---|
| [docs/configuration.md](docs/configuration.md) | katalog roboczy, wszystkie ustawienia, Pęk kluczy, region, język, jednostki, logi, alarmy |
| [docs/menu.md](docs/menu.md) | co pokazuje menu: sensor, ostatnie 24 h, GMI, narzędzia, notatki, wiele osób, pasek menu jako obrazek |
| [docs/reports.md](docs/reports.md) | raporty HTML (każda sekcja, okresy, zapisywane raporty, jasny i ciemny motyw) i eksport CSV |
| [docs/how-it-works.md](docs/how-it-works.md) | przebieg zapytań, wydajność, uwagi o bezpieczeństwie |
| [docs/troubleshooting.md](docs/troubleshooting.md) | objawy i rozwiązania, linie z przyczyną, aktualizacja, znane ograniczenia |
| [CHANGELOG.md](CHANGELOG.md) | co zmieniło się w każdej wersji |
| [CONTRIBUTING.md](CONTRIBUTING.md) | jak budować, testować i zmieniać wtyczkę |
| [SECURITY.md](SECURITY.md) | jak zgłosić podatność, co wtyczka chroni |

## Rozwój

`tests/run.sh` uruchamia cały zestaw testów (ok. tysiąca sprawdzeń, dwie do trzech minut; zwykły bash, nic się nie instaluje, a Twoje prawdziwe
ustawienia nie są ruszane). Wtyczka jest uruchamiana jako czarna skrzynka na symulowanym API LibreLinkUp, a raport i statystyki są
weryfikowane niezależnym obliczeniem w Pythonie. Zobacz [tests/README.md](tests/README.md). GitHub Actions uruchamia testy przy
każdym pushu. Skrypt jest budowany z plików w `src/` i z `i18n/en.lang`: edytuj je, uruchom `tools/build.sh` i zacommituj zbudowany skrypt razem z nimi (zob. `CONTRIBUTING.md`).

## Licencja

BSD 2-Clause, zobacz [LICENSE](LICENSE).
