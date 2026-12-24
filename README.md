# Proxy

Asystent na iPhone'a: mówisz albo piszesz polecenie, a Claude patrzy na ekran i sam stuka, przewija i pisze w innych aplikacjach. Bez komputera, kabla i płatnego API: pracuje zwykła sesja Claude Code w chmurze, w ramach Twojego planu Claude.

```
polecenie w Proxy → zadanie Claude Code w chmurze → konektor (relay/) → Proxy → ekran iPhone'a
```

## Wymagania

- iOS 27, włączony Tryb programisty, Wi-Fi.
- LocalDevVPN z domyślnym adresem `10.7.0.1`.
- Obraz dewelopera zamontowany przez StikDebug. Po każdym restarcie telefonu trzeba to powtórzyć.
- Plan Claude z Claude Code (Pro lub wyższy) i własny serwer z nginx, domeną i HTTPS.

## Instalacja w LiveContainer

1. Zbuduj IPA: na GitHubie w Actions uruchom „Proxy IPA” i pobierz `Proxy.ipa` z Releases, albo na Macu z Xcode 27 uruchom `bash build.sh`.
2. Dodaj `Proxy.ipa` w LiveContainer i uruchom.
3. Podłącz Claude według części poniżej, włącz LocalDevVPN i sparuj telefon według wskazówek na ekranie.
4. W Ustawieniach Proxy wybierz „Sprawdź połączenie”. Proxy sprawdzi po kolei przekaźnik, zadanie, ekran, mikrofon, mowę i Dynamic Island. To nie zużywa limitu.

## Podłączenie Claude

Robisz to raz, około 10 minut.

1. **Przekaźnik.** To mały program na Twoim serwerze, bo iPhone'a nie da się wywołać z internetu wprost. Serwer musi mieć domenę i działać z internetu po HTTPS na porcie 443, bo łączą się z nim serwery Anthropic. Potrzebny jest Node.js 22 lub nowszy. W folderze `relay`:

   ```
   sudo mkdir -p /opt/proxy-relay
   sudo cp server.js tools.js package.json package-lock.json /opt/proxy-relay/
   sudo npm ci --omit=dev --prefix /opt/proxy-relay
   sudo cp proxy-relay.service /etc/systemd/system/
   sudo systemctl enable --now proxy-relay
   ```

   W nginx, w bloku `server` swojej domeny z HTTPS, dodaj to i zrób `sudo nginx -t && sudo systemctl reload nginx`:

   ```
   location /proxy/ {
       proxy_pass http://127.0.0.1:8787/;
       proxy_http_version 1.1;
       proxy_set_header Upgrade $http_upgrade;
       proxy_set_header Connection $http_connection;
   }
   ```

   Adres `https://twoja-domena.pl/proxy` wpisz w Proxy i stuknij „Połącz z przekaźnikiem”. Zrób to od razu, bo pierwszy telefon staje się właścicielem przekaźnika.
2. **Konektor.** Na claude.ai w Customize → Connectors dodaj własny konektor o nazwie Proxy. Adres i token skopiujesz w aplikacji. Jako logowanie wybierz „Authorization: Bearer”.
3. **Zadanie.** Na claude.ai/code/routines utwórz zadanie z instrukcją skopiowaną z Proxy i wyzwalaczem API. Claude może wymagać wybrania repozytorium. Wystarczy dowolne, najlepiej puste. Wśród konektorów zostaw tylko Proxy. Adres (Fire URL) i token zadania wklej w Proxy.

Z konektora możesz też korzystać w zwykłej rozmowie w aplikacji Claude, gdy Proxy słucha.

Ograniczenia: Claude w chmurze potrzebuje chwili na start, jedno zadanie można uruchomić 30 razy na godzinę, a każde polecenie zużywa limit planu. Gdy Proxy słucha, przez niecałe dwie minuty po odpowiedzi następne polecenie trafia do tej samej sesji i rusza od razu. Wyzwalacz API jest u Anthropic w fazie testów i może się zmienić.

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
- Zrzuty ekranu przechodzą przez Twój przekaźnik do Anthropic i zostają w sesji na claude.ai. Przekaźnik niczego nie zapisuje. Zakończ Proxy, zanim otworzysz coś, czego nie chcesz pokazywać.
- Kto zna token konektora, może sterować telefonem, gdy Proxy działa. Jeśli wycieknie, zatrzymaj przekaźnik i usuń konektor w Claude.
- Tokeny są w Pęku kluczy, a historia i skróty tylko w plikach Proxy na telefonie. Token zadania potrafi jedynie uruchomić to zadanie.
- Proxy nie loguje się na Twoje konto Claude i nie zna jego hasła.

## Sprawdzenie kodu

`bash build.sh` na Macu buduje IPA i uruchamia testy aplikacji, a `npm test` w folderze `relay` testuje przekaźnik z udawanym telefonem.

## Polskie znaki

Proxy pisze jak klawiatura z układem Polski Pro (Option + litera). Jeśli zamiast ą i ł pojawiają się inne symbole, dodaj polską klawiaturę w Ustawieniach i przełącz się na nią.
