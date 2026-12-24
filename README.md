# Proxy

Asystent głosowy na iPhone'a: mówisz polecenie, a Claude patrzy na ekran i sam stuka, przewija i pisze w innych aplikacjach. Działa na samym telefonie, bez komputera i kabla.

## Wymagania

- iOS 27, włączony Tryb programisty, Wi-Fi.
- LocalDevVPN z domyślnym adresem `10.7.0.1`.
- Obraz dewelopera zamontowany przez StikDebug. Po każdym restarcie telefonu trzeba to powtórzyć.
- Klucz Claude API z platform.claude.com. Zużycie jest płatne osobno od abonamentu Claude.

## Instalacja w LiveContainer

1. Zbuduj IPA: na GitHubie w Actions uruchom „Proxy IPA” i pobierz `Proxy.ipa` z Releases, albo na Macu z Xcode 27 uruchom `bash build.sh`.
2. Dodaj `Proxy.ipa` w LiveContainer i uruchom.
3. Wpisz klucz API, włącz LocalDevVPN, stuknij Start i sparuj telefon według wskazówek na ekranie.

## Używanie

- Stuknij Start, a potem w dowolnej aplikacji powiedz „Proxy” i polecenie, np. „Proxy, włącz budzik na siódmą”. Na pytanie Proxy odpowiadasz już bez imienia.
- Pomarańczowa kropka oznacza, że mikrofon jest włączony.
- Słowo „stop” albo powrót do Proxy przerywa pracę.
- Przed wysłaniem, zakupem lub usunięciem Claude ma zapytać o zgodę. To instrukcja dla modelu, a nie techniczna blokada, więc nie zostawiaj go bez nadzoru przy banku i płatnościach.
- Zrzuty ekranu trafiają do Anthropic. Zakończ Proxy, zanim otworzysz coś, czego nie chcesz pokazywać.

## Polskie znaki

Proxy pisze jak klawiatura z układem Polski Pro (Option + litera). Jeśli zamiast ą i ł pojawiają się inne symbole, dodaj polską klawiaturę w Ustawieniach i przełącz się na nią.
