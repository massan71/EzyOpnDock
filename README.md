# EzyOpnDock

App macOS per il Dock e la barra dei menu che mostra e governa la tua rete attraverso [EzyOpn](https://github.com/massan71/ezyopn), l'app semplice per OPNsense. In italiano e in inglese.

*A macOS Dock and menu bar app for [EzyOpn](https://github.com/massan71/ezyopn), the home network manager for OPNsense. Available in Italian and English: Settings → Language. Alarms, rules and other texts written by EzyOpn itself stay in Italian.*

- **Panoramica**: OPNsense, Internet, telefono, allarmi, dispositivi in rete, traffico delle ultime 24 ore, riepilogo del mattino
- **Allarmi**: segna come gestito, ignora sempre, accetta un dispositivo nuovo, metti in pausa o blocca il dispositivo, blocca l'indirizzo. Numero sul Dock e nella barra dei menu, notifiche del Mac
- **Dispositivi**: ricerca, pausa a tempo, blocco, nome e appunto, traffico, destinazioni, posizione nel Wi-Fi, «Intoccabile» e «BitTorrent OK», accensione da remoto
- **Traffico** e **Linea**: grafici, ritardo, perdite, interruzioni, prova di velocità, linea telefonica
- **Persone e modalità**: pausa dei gruppi, tempo in più, Notte, Ospiti e Vacanza
- **Regole**: accendi, spegni, conferma ed elimina; approva o rifiuta le proposte di Claude
- **Trappola** (EzyOpn 0.55 o successivo): chi l'ha toccata e perché, scheda di ogni visitatore, scudo che blocca chi attacca, tentativi fermati dal firewall. Dall'app si può chiudere verso Internet, non aprire
- **Filtri**, **Protezione**, **Wi-Fi e switch** Omada, **Stato** delle funzioni e aggiornamenti

Per creare regole, gruppi e configurare le funzioni si apre la pagina giusta di EzyOpn nel browser.

## Installazione

```bash
brew install --cask massan71/tap/ezyopndock
```

Oppure scarica lo zip dalle [Releases](https://github.com/massan71/EzyOpnDock/releases). L'app ha una firma ad hoc e non è notarizzata da Apple: Homebrew toglie da solo la quarantena, con lo zip va premuto **Apri comunque** in Impostazioni di Sistema → Privacy e sicurezza.

## Collegamento

1. Nelle Impostazioni (⌘,) scrivi l'indirizzo di EzyOpn, per esempio `https://192.168.1.20:8787`, e la password con cui entri dal browser.
2. Premi **Salva e prova**. Se il certificato è autofirmato, l'app mostra la sua impronta SHA-256: confrontala con quella del container, poi approvala.

```bash
pct exec ID -- openssl x509 -in /etc/ezyopn/cert.pem -noout -fingerprint -sha256
```

Pause, blocchi, regole e filtri richiedono le modifiche attive in EzyOpn (`ezyopn --enable-control`). L'ingresso tramite Cloudflare Access non è supportato: da fuori casa usa Tailscale.

## Sicurezza

- La password sta nel Portachiavi e viaggia solo in HTTPS, verso un certificato valido o approvato da te. I reindirizzamenti non vengono seguiti.
- Dopo una password errata l'app non riprova, per non far scattare il blocco dei tentativi di EzyOpn.
- L'app parla solo con EzyOpn: nessun altro servizio, nessuna statistica.
- Le notifiche degli avvisi sui siti non dicono né il sito né il dispositivo.

## Lingua

In Impostazioni, Lingua: come il Mac, italiano o inglese. Cambia al riavvio dell'app. Allarmi, regole e altri testi scritti da EzyOpn restano in italiano, tranne quelli fissi più comuni.

I testi sono in `EzyOpnDock/it.lproj` e `en.lproj`. Dopo una build Debug, `scripts/check-strings.py` controlla che non ne manchi nessuno.

## Compilare

Serve Xcode e macOS 14 o successivo.

```bash
xcodebuild -project EzyOpnDock.xcodeproj -scheme EzyOpnDock -configuration Release -derivedDataPath build/DerivedData build
```

Progetto indipendente, non affiliato a OPNsense o Deciso. Licenza MIT.
