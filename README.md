<p align="center">
  <img src="docs/images/banner.png" alt="Re:Sound — Il tuo Navidrome, con l'anima di un hi-fi" width="100%">
</p>

<p align="center">
  <a href="https://github.com/RevolutKH/ReSound/actions/workflows/build.yml"><img src="https://github.com/RevolutKH/ReSound/actions/workflows/build.yml/badge.svg" alt="Build"></a>
  <img src="https://img.shields.io/badge/versione-1.1.02-FF7A3D" alt="Versione 1.1.02">
  <img src="https://img.shields.io/badge/iOS-17%2B-4ADE80" alt="iOS 17+">
  <img src="https://img.shields.io/badge/SwiftUI-Swift%205-F05138" alt="SwiftUI">
  <img src="https://img.shields.io/badge/server-Navidrome-0D0A10" alt="Navidrome">
</p>

**Re:Sound** è un'app per iPhone che ascolta la musica dal tuo server **[Navidrome](https://www.navidrome.org/)** (API Subsonic / OpenSubsonic), con in più **radio** e **podcast**.
Ha un design tutto suo, chiamato «hardware vivo»: tasti che sembrano fisici e vibrano quando li premi, LED che raccontano lo stato delle cose, un unico font a puntini e uno sfondo a LED che prende i colori della copertina.

---

## Indice
- [Funzioni](#funzioni)
- [Il design](#il-design)
- [Requisiti](#requisiti)
- [Installazione](#installazione)
- [Primo avvio](#primo-avvio)
- [Compilare l'app](#compilare-lapp)
- [Privacy e servizi esterni](#privacy-e-servizi-esterni)
- [Limiti noti](#limiti-noti)
- [In arrivo](#in-arrivo)
- [Struttura del progetto](#struttura-del-progetto)
- [Crediti](#crediti)

---

## Funzioni

### 🎵 Musica da Navidrome
- **Libreria completa**: artisti, album, brani, playlist; ricerca in tutto il server.
- **Playlist**: crea una playlist nuova o aggiungi il brano in ascolto a una esistente, direttamente dal player.
- **Coda** con «riproduci dopo» e «in fondo alla coda», casuale e ripetizione (brano o album).
- **Crossfade** regolabile fra un brano e l'altro.
- **Buffer intelligente**: scarica in anticipo i prossimi brani (da 0 a 5) per non fermarti in galleria; la cache si svuota da sola.
- **Qualità separata** per Wi-Fi e rete mobile (originale, 320, 192 o 128 kbps).
- **Scrobbling** su Last.fm tramite Navidrome.
- **Riprendi ovunque**: coda, brano e secondo esatto vengono salvati sul server. Riapri l'app (o passa dal sito di Navidrome a un altro dispositivo) e riparti da lì.
- **Profili**: più utenti di Navidrome sullo stesso telefono, si passa dall'uno all'altro con un tocco.

### 🏠 Home
- Pannello a LED con i colori dell'ultimo brano, l'ora e un **saluto diverso a ogni apertura**.
- **Riprendi da** / **In ascolto**: il brano corrente sempre a portata di mano.
- **Mix del momento**: la Home cambia con l'ora. Al mattino *Sveglia* (brani carichi), il pomeriggio *Mai sentiti* (brani tuoi mai ascoltati), la sera *Tranquillo*, la notte *Notturno*.
- **Mix**: *Più ascoltati*, *Radio infinita* (brani simili all'artista che stai ascoltando), *Riscopri* (artisti che non senti da un po'), *Podcast* (fa partire le puntate nuove). L'ordine cambia col momento della giornata.
- File di album: ascoltati di recente, aggiunti di recente, più ascoltati.

### ▶️ Player
- **Si apre dal mini-player**: il player cresce dalla copertina e ci rientra quando lo trascini giù.
- **Sfondo a LED** che si muove a onde con i colori della copertina, più veloce nei brani energici. Lo disegna la scheda grafica.
- **Display** con tempo, tacche, forma d'onda mentre trascini, BPM del brano e qualità del file (es. «FLAC 16·44.1»).
- **Volume a rotella**: il tasto si allunga e diventa una rotella; tienilo premuto per lasciarla aperta.
- **Testi sincronizzati**: la riga in corso si accende, tocca una riga per saltare lì.
- **Equalizzatore a 6 bande** con preimpostazioni (Piatto, Bassi, Voce, Alti, Loud).
- **AirPlay**, gesti sul mini-player (scorri per cambiare brano, in su per aprire il player).

### 📻 Radio
- Oltre 50.000 stazioni dal catalogo libero **[Radio Browser](https://www.radio-browser.info/)**; a ricerca vuota, le più ascoltate in Italia.
- **6 preset** come su un'autoradio, sintonizzatore con scala 88–108.
- **Logo** della stazione (dal catalogo o dal sito della radio) e **titolo in onda** quando la stazione lo comunica.

### 🎙️ Podcast
- Aggiungi un podcast cercandolo per nome o **incollando il feed RSS**. Tutto in streaming.
- Le puntate entrano **nella stessa coda della musica**.
- **Riprende da dove eri rimasto**, sezione *In corso*, barra di avanzamento sotto ogni puntata.
- **Riproduci nuove puntate**: tutte quelle non ascoltate, dalla meno recente alla più recente.
- **Salta inizio / salta finale** per ogni podcast (sigle, pubblicità iniziali, titoli di coda).
- Player dedicato: **−15 / +30**, velocità **×1 · ×1.5 · ×2**, tasto *Puntate* e **note della puntata** (descrizione completa, link, stagione e numero).
- Segna come ascoltate una puntata, tutte o «questa e le precedenti».

### 🔒 Schermata di blocco
- Comandi completi, copertina e titolo; per i podcast −15 / +30.
- Su iOS 26 e successivi: **copertina animata a tutto schermo** in stile LED.

---

## Il design

Re:Sound segue poche regole, sempre le stesse:

- **Tasti fisici**, tutti della stessa misura, con vibrazioni a livelli (colpo pieno, click, tacche, fine corsa) e un riflesso che segue l'inclinazione del telefono. La gerarchia la dà il colore, non la grandezza: solo l'azione principale (Play) è colorata.
- **Un solo font**, a puntini ([Doto](https://fonts.google.com/specimen/Doto)), e **icone in pixel art**.
- **LED** per gli stati:

| LED | Significato |
| --- | --- |
| 🔴 Rosso | In onda, sta suonando adesso |
| 🟠 Arancio | In coda, scelte e interruttori accesi |
| 🟢 Verde | Ascoltato, fatto, in uso |

- **Il logo** sono i due punti di «Re:Sound»: un LED verde e uno arancio.

<p align="center"><img src="docs/images/icon.png" alt="Icona di Re:Sound" width="128"></p>

Tutte le scelte di design, con il perché, sono in [`docs/DESIGN.md`](docs/DESIGN.md).

---

## Requisiti
- **iPhone con iOS 17** o successivo (la copertina animata della schermata di blocco richiede iOS 26).
- Un server **Navidrome** raggiungibile dal telefono (in casa o da fuori, anche in HTTP).
- Facoltativo: Last.fm collegato a Navidrome per scrobbling e *Radio infinita*.

## Installazione
L'app non è sull'App Store: si installa in sideload.

1. Installa **[SideStore](https://sidestore.io/)** sull'iPhone (segui la loro guida).
2. Apri la pagina **[Releases](https://github.com/RevolutKH/ReSound/releases)** di questo progetto.
3. Scarica **`ReSound.ipa`** dalla release più recente.
4. Apri il file con SideStore e conferma l'installazione.

La release **latest** viene ricompilata automaticamente a ogni modifica; la release **v1.0** resta fissa.

**Numeri di versione:** 1.1.02 = versione 1.1, aggiornamento 02. Le ultime due cifre salgono a ogni aggiornamento; il secondo numero cambia con le novità grosse.

## Primo avvio
1. Inserisci l'**indirizzo del server** (es. `http://192.168.1.10:4533` oppure il tuo indirizzo esterno con la porta).
2. Inserisci **utente e password** di Navidrome.
3. La password resta nel **Portachiavi** di iOS; con il server parla con token e «salt», come prevede l'API Subsonic.

Per aggiungere altri utenti: tocca la tua iniziale in alto a destra nella Home › **Profili** › **Aggiungi profilo**.

## Compilare l'app
Non serve un Mac: compila GitHub.

1. Fai un *fork* del progetto.
2. Ogni modifica su `main` avvia **Actions › Build IPA**: genera il progetto con [XcodeGen](https://github.com/yonaskolb/XcodeGen), compila con Xcode senza firma e pubblica `ReSound.ipa` nella release *latest*.
3. Puoi avviarla anche a mano da **Actions › Build IPA › Run workflow**.

Con un Mac: `brew install xcodegen && xcodegen generate`, poi apri `ReSound.xcodeproj`.

## Privacy e servizi esterni
Re:Sound **non raccoglie dati**, non ha statistiche né pubblicità. Si collega solo a:

| Servizio | Quando | Cosa riceve |
| --- | --- | --- |
| Il tuo Navidrome | sempre | richieste API, ascolti (scrobble), coda salvata |
| [Radio Browser](https://www.radio-browser.info/) | scheda Radio | ricerche delle stazioni, «clic» sulle stazioni ascoltate |
| Server e siti delle radio | radio in ascolto | stream audio, titolo in onda, logo |
| [LRCLIB](https://lrclib.net/) | testi mancanti in Navidrome | artista, titolo, album e durata del brano |
| Ricerca podcast di Apple (iTunes Search) | solo quando cerchi un podcast | il nome cercato (serve a trovare l'indirizzo RSS) |
| Feed e file dei podcast | podcast seguiti | download del feed e streaming delle puntate |

## Limiti noti
- **CarPlay** non c'è: richiede un permesso speciale di Apple con account sviluppatore a pagamento.
- La **copertina animata** della schermata di blocco viene gestita da iOS, che potrebbe non usarla per le app installate in sideload. Con «Riduci movimento» attivo resta ferma.
- L'**equalizzatore** non agisce sui flussi HLS (alcune radio e alcuni podcast).
- Le **pubblicità dentro i podcast** non si saltano in automatico: non esiste un archivio aperto che dica dove sono. C'è il tasto +30.

## In arrivo
- Compilation create da Navidrome e Last.fm, più varietà nei mix.
- Automix (transizioni a tempo fra i brani).
- CarPlay (se e quando ci sarà un account sviluppatore).

## Struttura del progetto
```
Sources/
  App/        avvio, schede, modulo in basso
  Core/       Navidrome (Subsonic), sessione e profili, radio, podcast, testi, mix
  Player/     lettore (crossfade, buffer, analisi del brano, equalizzatore, schermata di blocco)
  Design/     tasti, LED, colori dalle copertine, sfondo a LED, icone pixel art
  Features/   Home, Libreria, Cerca, Player, Radio, Podcast, Impostazioni, Accesso
Resources/    icona, font Doto
docs/         DESIGN.md e immagini
project.yml   progetto XcodeGen
```

## Crediti
- [Navidrome](https://www.navidrome.org/) e l'API [OpenSubsonic](https://opensubsonic.netlify.app/)
- [Radio Browser](https://www.radio-browser.info/) — catalogo libero di radio
- [LRCLIB](https://lrclib.net/) — testi sincronizzati
- Font [Doto](https://fonts.google.com/specimen/Doto) — SIL Open Font License (`Resources/Fonts/Doto-OFL.txt`)
- Ispirazioni: le app *Not Boring* e *Blockit*, l'hi-fi anni '80.

---

<p align="center"><sub>Progetto personale. Le novità di ogni versione sono in <a href="CHANGELOG.md">CHANGELOG.md</a>.</sub></p>
