# Duet Forever

Addon do **World of Warcraft: Forever** (interface 16001) do grania w duecie i solo: partner, pingi, wspólne cele, porównanie questów, przypomnienia o buffach i sealach.

## Instalacja przez WowUp (zalecane)

1. Zainstaluj [WowUp](https://wowup.io) i dodaj w nim klienta **World of Warcraft: Forever**.
2. W WowUp: **Get Addons → Install from URL**, wklej adres tego repozytorium i kliknij **Import**.
3. Aktualizacje pojawią się w zakładce **My Addons** jak w każdym innym addonie.

## Instalacja ręczna

Pobierz `DuetForever-<wersja>-forever.zip` z [Releases](../../releases) i rozpakuj do
`World of Warcraft/_forever_/Interface/AddOns/` (powstanie folder `DuetForever`).

## Wydawanie nowej wersji

1. Zmień `## Version:` w `DuetForever/DuetForever.toc` i dopisz sekcję w `DuetForever/CHANGELOG.md` (`## <wersja> (data) – opis`).
2. Commit i push na `main`.
3. GitHub Actions (`.github/workflows/release.yml`) zobaczy nową wersję, zbuduje `DuetForever-<wersja>-forever.zip` i `release.json` (flavor `forever`) i opublikuje wydanie z tagiem `v<wersja>`. WowUp pokaże aktualizację automatycznie. Push bez zmiany wersji nic nie wydaje.

Lokalnie zip buduje `scripts/build-release.sh` (wynik w `dist/`).

## Testy

`tests/` to symulacje w Lua 5.1, np. `lua5.1 tests/sim.lua DuetForever/DuetForever.lua`.
