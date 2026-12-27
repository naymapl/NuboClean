<p align="center">
  <img src="docs/icon.png" width="128" alt="Ikona NuboClean">
</p>

<h1 align="center">NuboClean</h1>

<p align="center">
  <b>Sprząta Maca i odinstalowuje programy razem z ich plikami.</b><br>
  Najpierw pokazuje listę z rozmiarami, a usuwa dopiero po Twoim potwierdzeniu.
</p>

<p align="center">
  <a href="https://github.com/naymapl/NuboClean/releases/latest"><img src="https://img.shields.io/github/v/release/naymapl/NuboClean?label=wersja&color=6b73fa" alt="Najnowsza wersja"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-M1%2B-555555" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white" alt="Swift i SwiftUI">
  <img src="https://img.shields.io/badge/j%C4%99zyk-PL%20%7C%20EN-38bdf8" alt="Polski i angielski">
  <a href="LICENSE"><img src="https://img.shields.io/badge/licencja-MIT-22c55e" alt="Licencja MIT"></a>
</p>

<p align="center">
  <a href="https://github.com/naymapl/NuboClean/releases/latest"><b>⬇︎ Pobierz NuboClean dla macOS</b></a>
  &nbsp;·&nbsp;
  <a href="#instalacja">Instalacja</a>
  &nbsp;·&nbsp;
  <a href="#bezpieczeństwo">Bezpieczeństwo</a>
  &nbsp;·&nbsp;
  <a href="#english">English</a>
</p>

![Przegląd: miejsce na dysku, rzeczy do posprzątania i dane Maca](docs/screenshot.png)

## Co robi

- **Zbędne pliki:** stare instalatory z Pobranych, foldery po budowaniu projektów, pliki tymczasowe i dzienniki.
- **Pamięć podręczna:** programy, przeglądarki i narzędzia programistyczne.
- **Duże foldery i pliki:** co zajmuje najwięcej miejsca, do czego należy i kiedy ostatnio się zmieniło.
- **Odinstaluj:** usuwa program razem z jego plikami.
- **Resztki:** pliki po programach, których już nie ma, złożone w jeden wiersz na program.
- **Aktualizacje:** znajduje nowe wersje programów u ich twórców, w katalogu Homebrew i na GitHubie, a potem je instaluje. Aktualizuje też pakiety Homebrew. Programy z App Store aktualizuje App Store.
- **Historia:** co i kiedy usunięto. Rzeczy z Kosza można przywrócić.

Program jest natywny, napisany w Swifcie i SwiftUI, bez zewnętrznych bibliotek. Zajmuje około 4 MB.

![Pamięć podręczna: lista z rozmiarami i zaznaczonymi pozycjami](docs/screenshot-cache.png)

<sub>Zrzuty pokazują przykładowe dane.</sub>

## Instalacja

1. Pobierz **`NuboClean.zip`** z [najnowszego wydania](https://github.com/naymapl/NuboClean/releases/latest) i rozpakuj go.
2. Przenieś **`NuboClean.app`** do folderu **Aplikacje** i uruchom.
3. Aplikacja nie jest notaryzowana przez Apple, więc macOS najpierw ją zablokuje. Otwórz **Ustawienia systemowe → Prywatność i ochrona** i kliknij **Otwórz mimo to**.
4. Żeby listy były pełne, włącz NuboClean w **Prywatność i ochrona → Pełny dostęp do dysku** i uruchom go ponownie.

**Wymagania:** macOS 14 lub nowszy, Mac z procesorem Apple. Aplikacja była sprawdzana tylko na macOS 27.3.

**Aktualizacje:** NuboClean raz na dobę sprawdza, czy jest nowe wydanie, i po Twojej zgodzie sam się podmienia. Możesz też wybrać w menu **NuboClean → Sprawdź aktualizacje…**. Wersję starszą niż 0.15.0 trzeba podmienić ręcznie.

**Ustawienia (⌘,):** język polski lub angielski, ciemna albo jasna ikona i codzienne sprawdzanie aktualizacji.

## Bezpieczeństwo

NuboClean usuwa pliki, więc przed potwierdzeniem przejrzyj listę i miej kopię zapasową ważnych danych.

- **Skanowanie tylko czyta.** Każde usunięcie poprzedza lista z rozmiarami.
- **Kosz albo trwałe usunięcie.** Wybierasz za każdym razem. Miejsce po plikach w Koszu zwalnia się po jego opróżnieniu.
- **Chronione miejsca.** System, dokumenty, zdjęcia, hasła i dane komunikatorów są zablokowane.
- **Niepewne pliki są odznaczone.** To, co pasuje tylko po nazwie, ma znacznik „Do sprawdzenia”.
- **Dowiązania symboliczne** nie są śledzone, a ścieżka i numer pliku są sprawdzane jeszcze raz tuż przed usunięciem.
- **Hasło administratora** wpisujesz w oknie macOS. NuboClean go nie widzi.
- **Aktualizacje programów** są instalowane, gdy nowa wersja ma nienaruszony podpis tego samego twórcy, ten sam identyfikator i wyższy numer. Program z GitHuba bez stałego podpisu musi mieć zgodną sumę kontrolną z wydania tego samego projektu. To nie chroni przed przejęciem konta twórcy. Stara wersja jest po udanej podmianie usuwana z dysku.
- **Homebrew** działa bez `sudo` i bez `autoremove`.

## Prywatność

NuboClean niczego nie zbiera. Raz na dobę pyta GitHuba o swoje nowe wydanie, co można wyłączyć w Ustawieniach. Poza tym z internetem łączą się tylko Aktualizacje: po wejściu na ten ekran, najwyżej raz na dobę, albo po kliknięciu odświeżania. Twórca programu widzi wtedy pytanie o swój program, Apple o programy z App Store, a GitHub o wydania konkretnych projektów. Katalog Homebrew jest pobierany w całości.

## Budowanie ze źródeł

Wystarczą Command Line Tools; Xcode nie jest potrzebny.

```bash
git clone https://github.com/naymapl/NuboClean.git
cd NuboClean
swift run clean-tool test     # testy na sztucznych plikach
scripts/build.sh --install    # buduje i podmienia kopię w /Applications
```

Bez certyfikatu autora aplikacja dostaje podpis tymczasowy. Po każdej przebudowie trzeba wtedy usunąć NuboClean z Pełnego dostępu do dysku i dodać go ponownie.

Próba w oknie, na sztucznych plikach:

```bash
scripts/build.sh
swift run clean-tool fake /tmp/proba
open -n --env NUBOCLEAN_TEST_ROOT=/tmp/proba/mac build/NuboClean.app
```

Inne polecenia:

```bash
swift run clean-tool scan leftovers   # skan w Terminalu, tylko odczyt
scripts/make-icon.sh                  # ikony z rysunku w scripts/Icon.swift
scripts/check-strings.sh              # czy wszystko jest przetłumaczone
scripts/release.sh 0.16.0 opis.md     # nowe wydanie na GitHubie
```

```
Sources/
├── CleanCore/    # skanowanie, ochrona (Guardian), usuwanie (Remover), aktualizacje
├── NuboClean/    # okno programu
└── clean-tool/   # testy i skan w Terminalu, poza aplikacją
```

Przed napisaniem przejrzano PureMac i kudu (oba na licencji MIT). NuboClean nie zawiera ich kodu.

## Licencja

[MIT](LICENSE)

## English

**NuboClean** is a small native macOS app that cleans up junk files and uninstalls apps together with their files. The interface is in English and Polish.

![Overview: disk space, things to clean up and facts about the Mac](docs/screenshot-en.png)

- Finds junk files, caches, large folders and files, and leftovers of apps you no longer have.
- Uninstalls an app with its files, and updates apps and Homebrew packages.
- Scanning is read-only. You see a list with sizes first, and nothing is removed until you confirm.
- Items go to the Trash or are deleted for good; you choose each time.
- System files, documents, photos, passwords and messenger data are blocked. Uncertain matches are left unticked.
- No data collection. The app asks GitHub once a day about its own new version (you can turn this off in Settings); otherwise only the Updates screen uses the network.
- Updates itself from GitHub after you agree: **NuboClean → Check for Updates…**

**Install:** download `NuboClean.zip` from the [latest release](https://github.com/naymapl/NuboClean/releases/latest), move the app to Applications and open it. It is not notarized, so macOS blocks it at first: go to **System Settings → Privacy & Security** and click **Open Anyway**. For complete results, turn on NuboClean under **Full Disk Access** and restart it.

Requires macOS 14 or later on Apple silicon. Tested on macOS 27.3 only.
