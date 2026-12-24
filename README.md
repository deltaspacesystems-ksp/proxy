# Proxy

Asystent na iPhone'a: mówisz albo piszesz polecenie, a Claude patrzy na ekran i sam stuka, przewija i pisze w innych aplikacjach. Działa na samym telefonie, bez komputera i kabla.

## Wymagania

- iOS 27, włączony Tryb programisty, Wi-Fi.
- LocalDevVPN z domyślnym adresem `10.7.0.1`.
- Obraz dewelopera zamontowany przez StikDebug. Po każdym restarcie telefonu trzeba to powtórzyć.
- Klucz Claude API z platform.claude.com. Zużycie jest płatne osobno od abonamentu Claude.

## Instalacja w LiveContainer

1. Zbuduj IPA: na GitHubie w Actions uruchom „Proxy IPA” i pobierz `Proxy.ipa` z Releases, albo na Macu z Xcode 27 uruchom `bash build.sh`.
2. Dodaj `Proxy.ipa` w LiveContainer i uruchom.
3. Wpisz klucz API, włącz LocalDevVPN i sparuj telefon według wskazówek na ekranie.
4. W Ustawieniach Proxy wybierz „Sprawdź połączenie”. Proxy sprawdzi po kolei klucz, ekran, mikrofon, mowę i Dynamic Island. To nic nie kosztuje.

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
- **Historia**: każde polecenie z ruchami, odpowiedzią, czasem i kosztem. Obrazy ekranu są tylko w pamięci i znikają po zamknięciu Proxy.
- **Pamięć**: „Proxy, zapamiętaj, że Ania to moja siostra”. Listę zmienisz w Ustawieniach.
- **Internet**: Claude może sam wyszukać odpowiedź i pokazuje źródła. Jedno wyszukiwanie kosztuje 0,01 $.
- **Koszty**: limit na jedno polecenie i suma z miesiąca. To szacunek, dokładny rachunek jest na platform.claude.com.

## Bezpieczeństwo

- Przed wysłaniem, zakupem lub usunięciem Claude ma zapytać o zgodę. To instrukcja dla modelu, a nie techniczna blokada, więc nie zostawiaj go bez nadzoru przy banku i płatnościach.
- Zrzuty ekranu trafiają do Anthropic. Zakończ Proxy, zanim otworzysz coś, czego nie chcesz pokazywać.
- Klucz API jest w Pęku kluczy, a historia i skróty tylko w plikach Proxy na telefonie.

## Polskie znaki

Proxy pisze jak klawiatura z układem Polski Pro (Option + litera). Jeśli zamiast ą i ł pojawiają się inne symbole, dodaj polską klawiaturę w Ustawieniach i przełącz się na nią.
