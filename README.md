# Proxy

Asystent na iPhone'a: mówisz albo piszesz polecenie, a Claude patrzy na ekran i sam stuka, przewija i pisze w innych aplikacjach. Bez komputera, kabla i płatnego API: pracuje zwykła sesja Claude Code w chmurze, w ramach Twojego planu Claude.

```
polecenie w Proxy → zadanie Claude Code w chmurze → konektor w Proxy → ekran iPhone'a
```

## Wymagania

- iOS 27, włączony Tryb programisty, Wi-Fi.
- LocalDevVPN z domyślnym adresem `10.7.0.1`.
- Obraz dewelopera zamontowany przez StikDebug. Po każdym restarcie telefonu trzeba to powtórzyć.
- Plan Claude z Claude Code (Pro lub wyższy) i darmowe konto Tailscale. Aplikacja Tailscale nie jest potrzebna.

## Instalacja w LiveContainer

1. Zbuduj IPA: na GitHubie w Actions uruchom „Proxy IPA” i pobierz `Proxy.ipa` z Releases, albo na Macu z Xcode 27 uruchom `bash build.sh`.
2. Dodaj `Proxy.ipa` w LiveContainer i uruchom.
3. Podłącz Claude według części poniżej, włącz LocalDevVPN i sparuj telefon według wskazówek na ekranie.
4. W Ustawieniach Proxy wybierz „Sprawdź połączenie”. Proxy sprawdzi po kolei swój adres, zadanie, ekran, mikrofon, mowę i Dynamic Island. To nie zużywa limitu.

## Podłączenie Claude

Robisz to raz, na samym iPhonie, w około 15 minut. Prowadzi Cię ekran „Połączenie z Claude”.

1. **Adres.** Claude musi znaleźć Twój telefon w internecie. Proxy ma wbudowaną bibliotekę Tailscale i dostaje dzięki niej własny adres `https://proxy.….ts.net` z certyfikatem. Stuknij „Włącz adres”, zaloguj się i zezwól na Funnel. Za pierwszym razem adres rozchodzi się po internecie nawet 10 minut.
2. **Konektor.** Na claude.ai w Customize → Connectors dodaj własny konektor o nazwie Proxy. Adres i token skopiujesz w aplikacji. Jako logowanie wybierz „Authorization: Bearer”. Zrób to w oknie otwartym z Proxy, bo Claude od razu łączy się z telefonem.
3. **Zadanie.** Na claude.ai/code/routines utwórz zadanie z instrukcją skopiowaną z Proxy i wyzwalaczem API. Claude może wymagać wybrania repozytorium. Wystarczy dowolne, najlepiej puste. Wśród konektorów zostaw tylko Proxy. Adres (Fire URL) i token zadania wklej w Proxy.

Z konektora możesz też korzystać w zwykłej rozmowie w aplikacji Claude, gdy Proxy słucha.

Ograniczenia: Claude w chmurze potrzebuje chwili na start, jedno zadanie można uruchomić 30 razy na godzinę, a każde polecenie zużywa limit planu. Gdy Proxy słucha, przez niecałe dwie minuty po odpowiedzi następne polecenie trafia do tej samej sesji i rusza od razu. Wyzwalacz API u Anthropic i Funnel w Tailscale są w fazie testów i mogą się zmienić. Tailscale domyślnie wylogowuje urządzenie po 180 dniach. Wtedy włącz adres jeszcze raz albo wyłącz wygasanie klucza w panelu Tailscale.

## Głosem

- Stuknij mikrofon, a potem w dowolnej aplikacji powiedz „Proxy” i polecenie, np. „Proxy, włącz budzik na siódmą”. Na pytanie Proxy odpowiadasz już bez imienia.
- Gdy Proxy pracuje, możesz coś dodać: „Proxy, jednak na ósmą”. Uwzględni to po bieżącym ruchu.
- Słowo „stop” albo powrót do Proxy przerywa pracę.
- Pomarańczowa kropka oznacza, że mikrofon jest włączony.

## Pisząc, z Dynamic Island

Wpisz polecenie i wyślij albo stuknij skrót. Proxy sam wyjdzie na ekran początkowy. Postęp pokazuje Dynamic Island: przytrzymaj ją, żeby zobaczyć szczegóły albo zatrzymać pracę. Odpowiedź przychodzi jako powiadomienie, a mikrofon jest wyłączony.

W LiveContainer potrzebna jest wersja nightly z listopada 2026 lub nowsza:

1. W LiveContainer przytrzymaj Proxy, otwórz jego ustawienia i włącz „Fix Background Processing Tasks”.
2. „Use LiveContainer's Bundle ID” zostaw wyłączone, a Proxy uruchamiaj normalnie, nie w trybie wielu okien.

Bez tego pisanie też działa, ale na czas pracy Proxy włącza mikrofon, żeby iOS go nie uśpił. Niczego wtedy nie rozpoznaje ani nie nagrywa.

## Co jeszcze umie

- **Skróty**: polecenia na jedno stuknięcie. Przytrzymaj skrót, żeby go zmienić. Skrót zakończony „…” dopisujesz przed wysłaniem.
- **Historia**: każde polecenie z ruchami, odpowiedzią, czasem i linkiem do sesji Claude Code. Obrazy ekranu są tylko w pamięci i znikają po zamknięciu Proxy.
- **Pamięć**: „Proxy, zapamiętaj, że Ania to moja siostra”. Listę zmienisz w Ustawieniach.
- **Internet**: Claude może sam wyszukać odpowiedź, a Proxy pokazuje źródła.
- **Pytania**: na pytanie z powiadomienia odpowiesz od razu, bez otwierania Proxy. Przytrzymaj powiadomienie.

## Bezpieczeństwo

- Przed wysłaniem, zakupem lub usunięciem Claude ma zapytać o zgodę. To instrukcja dla modelu, a nie techniczna blokada, więc nie zostawiaj go bez nadzoru przy banku i płatnościach.
- Zrzuty ekranu trafiają prosto z telefonu do Anthropic i zostają w sesji na claude.ai. Serwery Tailscale przekazują tylko zaszyfrowany ruch. Zakończ Proxy, zanim otworzysz coś, czego nie chcesz pokazywać.
- Kto zna token konektora, może sterować telefonem, gdy Proxy działa. Jeśli wycieknie, w Ustawieniach wybierz „Odłącz Claude” i połącz się od nowa. Adres jest publiczny, ale bez tokenu nic nie zrobi, a poza pracą Proxy jest wyłączony.
- Tokeny są w Pęku kluczy, a historia i skróty tylko w plikach Proxy na telefonie. Token zadania potrafi jedynie uruchomić to zadanie.
- Proxy nie loguje się na Twoje konto Claude i nie zna jego hasła.

## Sprawdzenie kodu

`bash build.sh` na Macu z Xcode 27, Go i Node.js uruchamia testy logiki i konektora, a potem buduje IPA. Konektor jest testowany z udawanym telefonem.

## Polskie znaki

Proxy pisze jak klawiatura z układem Polski Pro (Option + litera). Jeśli zamiast ą i ł pojawiają się inne symbole, dodaj polską klawiaturę w Ustawieniach i przełącz się na nią.
