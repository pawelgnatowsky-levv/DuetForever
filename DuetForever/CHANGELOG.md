# Duet Forever – changelog

## 0.3.4 (2026-12-07) – poprawka bledu przy klikaniu moba
- Funkcje gry, ktore w Forever moga zwracac wartosci "secret" (UnitIsDead, UnitIsPlayer, UnitCanAttack, UnitExists przy celu, nameplate'ach i tooltipie moba), sprawdzane bezpiecznie (ns.Flag).
- Wszystkie zdarzenia i odswiezanie w modulach oraz strzalka/licznik seala dzialaja przez ns.Safe: blad nie wyskakuje okienkiem, tylko raz w czacie jako "Duet blad (prosze zglos)".

## 0.3.3 (2026-12-07) – nawigacja w lochach 35-50 dla tanka (nowy plik Dungeon.lua)
- Gra nie podaje pozycji w lochach, wiec etap trasy ustalany jest z zabitych bossow (ENCOUNTER_END, BOSS_KILL, smierc celu), nazwy podstrefy i przyciskow Dalej/Wstecz.
- Gotowe trasy z wskazowkami: Scarlet Monastery (Library, Armory, Cathedral, Graveyard: /duet loch skrzydlo), Razorfen Downs, Uldaman, Zul'Farrak, Maraudon, Sunken Temple.
- Nowe lochy Forever (Drowned City, Krol'dok Stronghold, Alcaz Island Prison) i kazdy inny bez trasy: addon nagrywa trase przy pierwszym przejsciu (bossowie + podstrefy) i prowadzi po niej nastepnym razem.
- Krok i notatki (/duet loch notatka) synchronizuja sie z partnerem (DS, DN).
- Test: tests/dungeon.lua.

## 0.3.2 (2026-12-07) – respawn, oplacalnosc, trasa questow, poprawka przyciskow (nowy plik Farm.lua)
- Respawn obozow: zabicia (cel, loot) zapisywane jako obozy; odliczanie na mapie swiata, minimapie i w panelu /duet farma. Czas respawnu uczy sie z obserwacji (mediana), synchronizowany z partnerem (KL, RS). Domyslnie 5 min.
- Oplacalnosc mobow: XP/min i zloto/min (pieniadze + wartosc lootu: vendor albo AH) na typ moba; w tooltipie moba i w zakladce "Farma".
- Trasa questow: cele questow z mapy (twoje i partnera, QP), kolejnosc "najblizszy nastepny", zakladka "Trasa" i zolta strzalka (/duet trasa).
- Poprawka: przyciski pingow maja szerokosc liczona z napisu (nic nie wychodzi poza ramke), tooltip z opisem i potwierdzenie "Wyslano do ..."; ostrzezenie, gdy partner nie ma addonu.
- Test: tests/farm.lua.

## 0.3.1 (2026-12-07) – tank, rare'y, cooldowny, zloto, ziola (nowy plik Field.lua)
- Tank: kazde z was wykrywa aggro na sobie i wysyla AG; paladyn dostaje alarm "Mob bije: Julcia!". Przypomnienie o Righteous Fury w lochach (i wszedzie z /duet tank on).
- Rare/elita: alarm z dzwiekiem u obojga i pinezka na mapie swiata (plus waypoint w TomTom, jesli jest). Elity opcjonalnie: /duet rare elity.
- Wspolne cooldowny: ikony waznych CD partnera pod panelem (Levv: Lay on Hands, Divine Shield, BoP, Divine Intervention, Hammer of Justice; Julcia: Innervate, Rebirth, Dash, Barkskin, Frenzied Regeneration).
- Zloto duetu pod panelem, /duet zloto: co wystawic na AH, ile za szare, razem w duecie.
- Ziola i rudy: najechanie myszka na wezel wysyla pinezke partnerowi (na 15 min).
- Test: tests/field.lua.

## 0.3.0 (2026-12-07) – loot, profesje, dropy na mobach (nowy plik Loot.lua)
- Tooltip przedmiotu: czy to upgrade dla Ciebie czy dla partnera i kto roluje (wagi: ret paladyn / feral druid, porownanie z zalozonym ekwipunkiem; partner wysyla swoj ekwipunek przez EQ).
- Materialy: cloth (Linen–Runecloth, Felcloth) dla Tailoringu i materialy do Enchantingu oznaczone "Potrzebne: Julcia (...)". Profesje wykrywane automatycznie i wysylane partnerowi (PR). Wlasna lista: /duet material [link].
- Werdykt: sprzedaj u vendora / wystaw na AH (ceny z Auctionatora) / daj do disenchantu (szacowana wartosc materialow z DE).
- Tooltip moba: jaki cloth moze dropic humanoid na tym poziomie + dropy zapamietane z lootu (procent na zabicie).
- /duet dlajulci: lista z toreb (materialy, do disenchantu, upgrade dla partnera). /duet profesje, /duet loot [on/off].
- Rdzen: API dla modulow (ns.handlers, ns.slash, ns.help, ns.onLoad). Test: tests/loot.lua.

## 0.2.4 (2026-12-07) – seal, SOS, gdzie jest partner
- Paladyn: licznik seala (ikona + pasek z odliczaniem, zloty -> pomaranczowy -> czerwony, puls w ostatnich 5 s). W walce czas liczony od rzucenia seala, poza walka korygowany z aury; Judgement konczy licznik. W walce bez seala: wyszarzona ikona "BRAK SEALA". /duet sealtimer [on/off/dzwiek], /duet sealtest. Shift + przeciagnij.
- Przycisk SOS w rogu panelu i /duet ping sos: u partnera czerwony alarm z dzwiekiem.
- Gdzie jest partner: strzalka na ekranie z odlegloscia (auto od 40 jardow), pulsujaca pinezka w kolorze klasy na mapie swiata i wyrazna kropka na minimapie (na krawedzi, gdy partner jest dalej). Pozycja z gry, a gdy jej nie ma, z wiadomosci PO od partnera (co ~3 s w ruchu, poza lochami). W lochach gra nie podaje pozycji. /duet strzalka auto/on/off, /duet mapa [on/off].
- Test: tests/seal-sos-locator.lua.

## 0.2.3 (2026-12-07) – poprawki po szybkim review 0.2.2

- Status do partnera (ST) nie wychodzi, gdy XP albo mana sa "secret" (walka), takze przy wymuszonym wysylaniu (awans, HI). Wczesniej partner dostawal 0% XP i tracil linie "Mana w formie".
- Status idzie tez w walce co 15 s, gdy wartosci sa czytelne, oraz 3 s po zmianie formy druida: partner szybciej widzi mane w formie kota.
- W kolejce czeka najwyzej jeden status (nowszy zastepuje starszy), wiec zmiany formy nie opozniaja pingow.
- Kolejka ma twardy limit 80 wiadomosci.
- UNIT_DISPLAYPOWER rejestrowany tylko dla gracza (RegisterUnitEvent), nie dla kazdej jednostki.

## 0.2.1 (2026-12-07) – tylko poprawki, bez nowych funkcji

Wysylanie wiadomosci (addon chat)
- Kolejka trzyma sie limitu serwera (10 wiadomosci na prefix, +1/s): bufor 6, potem ~1/s. 0.2.0 wysylal 5/s i gubil wiadomosci bez slowa.
- Sprawdzany jest wynik SendAddonMessage. Przy "za szybko" albo blokadzie (AddOnMessageLockdown) wiadomosc czeka i idzie ponownie.
- Kolejka stoi, gdy klient blokuje addon chat (C_RestrictedActions: Chat / Encounter, walka z bossem).
- Kanal INSTANCE_CHAT tylko gdy stala LE_PARTY_CATEGORY_INSTANCE istnieje i gracz nie jest w zwyklym party.
- Te same wiadomosci w kolejce nie dubluja sie. Przy zatorze wypadaja tylko synchronizacja i status, nigdy HI/QR/QS/QE.
- Wiele GROUP_ROSTER_UPDATE pod rzad daje jedno HI. Odpowiedzi na HI i QR sa ograniczone do 1/10 s, ale opoznione, nie gubione.
- Status (ST) idzie tylko po zmianie albo raz na minute zamiast co 15 s.
- Lista questow idzie w paczkach (kilka questow w jednym QI): ~3 wiadomosci zamiast 20+.
- Zgodnosc z partnerem na 0.2.0: do starej wersji idzie GA i po jednym questcie na QI.

Odbior i walidacja
- Wiadomosci tylko z kanalow PARTY/RAID/INSTANCE_CHAT i tylko od osoby z naszej grupy.
- Wszystkie pola od partnera czyszczone (bez kodow |c, |T itd.), liczby sprawdzane zakresem, klasa tylko z RAID_CLASS_COLORS.
- Naprawiony blad Lua "table index is nil" przy zlym QI/GA/GD.
- Pingi od partnera: ten sam ping max raz na 1,5 s.

Partner
- Automatycznie wykryty partner nie jest juz zapisywany na stale (0.2.0 zapisywal pierwsza osobe z addonem dla calego konta). Na stale tylko /duet partner <Imie>. Jednorazowo przy aktualizacji zapisany partner jest czyszczony (z podpowiedzia w czacie).
- Porownanie imion bez wielkosci liter i realmu (takze polskie litery). "/duet partner julcia" dziala.
- Dane partnera (mana, poziom, questy) czyszczone, gdy wyjdzie z grupy albo zmieni sie partner.
- W raidzie nie zgadujemy partnera po "party1".

Wspolne cele
- Usuniety cel nie wraca po synchronizacji od partnera, ktory byl offline (znacznik usuniecia przez 30 dni).
- Synchronizacja (nowe GS) laczy stan: "zrobione" wygrywa. Jawne zmiany dalej przez GA. 0.2.0 potrafil zamienic stany miejscami.
- Cele synchronizowane po poznaniu wersji partnera (w odpowiedzi na HI).
- Teksty przycinane bez rozcinania polskich liter (UTF-8).

/duet questy
- QR idzie na poczatek kolejki. Po 45 s komunikat, ze partner jeszcze nie odpowiedzial; spozniona odpowiedz (do 3 min) i tak sie pokaze.

Wydajnosc
- UNIT_AURA tylko dla gracza i partnera; zdarzenia oznaczaja "do odswiezenia", okno rysuje sie max 5x/s (i co 1 s).
- Lista questow liczona raz i trzymana do QUEST_LOG_UPDATE (0.2.0 skanowal ja co sekunde i przy kazdej aurze).
- Ukryte okno nic nie liczy poza alarmem seala.

Okno i przycisk blessingu
- Przycisk blessingu wiaze czlonka grupy z jego tokenem (party1...), wiec w walce nie rzuca blessingu na zlego gracza po zmianie celu. Dla obcego celu w walce etykieta "(walka)" i podpowiedz w tooltipie.
- Przycisk tworzony po walce, jesli /reload byl w walce (bez ADDON_ACTION_BLOCKED).
- Mana druida pokazywana tylko w trybie duet; okno i przycisk nie wyjada poza ekran.
- XP/h: pierwszy odczyt przy wejsciu do swiata, odczyty 0/0 ignorowane (zawyzone XP/h po zalogowaniu).
- Wartosci "secret" (imie, GUID, online) sprawdzane przed porownaniem.
- Nazwy czarow odswiezane po SPELLS_CHANGED.

Paczka
- Usuniety przypadkowy plik luac.out. Wersja 0.2.1 w TOC i w kodzie.

## 0.2.2
- Druid: osobny pasek many widoczny w formie kota i niedzwiedzia (pod ramka postaci, Shift + przeciagnij, aby przesunac). Wlacz/wylacz: /duet kotmana [on/off].
