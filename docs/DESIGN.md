# Re:Sound — direzione design «Hardware vivo»

Tavola di riferimento: https://claude.ai/artifact/6hV1VE19NjmQKHkWvpgiRG

## Regole generali
- Un unico linguaggio in tutta l'app: telaio scuro, tasti fisici, LED per gli stati, colori dall'album.
- **Un solo font**: Doto (dot-matrix, open-source) per tutto il testo dell'app.
- **Tasti**: tutti della stessa misura, niente gerarchia di grandezze. Faccia in rilievo, bordo luminoso in alto,
  ombra solida sotto; premuti affondano di 4 px.
- **Colore**: solo l'azione principale è colorata (play). Tutti gli altri tasti sono uguali e scuri.
- **Simboli**: vintage da lettore CD (|◀◀ ▶▶|, triangolo, barre squadrate), scritte incise (RANDOM, REPEAT)
  e icone in pixel art (testi, AirPlay, playlist, coda).
- **LED**: un tasto attivo ha il LED acceso.
- **Vibrazioni**: play = colpo pieno, avanti/indietro = medio, funzioni = click secco, tacche = tic leggero.

## Vivo
- Il battito segue il brano in tempo reale (analisi dell'audio), non un ritmo fisso.
- Colori: 4–5 sfumature prese dalla copertina. Copertina scura ma brano veloce/energico → colori vivi comunque.
- Umore approssimato: BPM + energia (energico/calmo), tonalità maggiore/minore + brillantezza + tag Last.fm (allegro/triste).
- In pausa tutto si ferma. Schermo spento e «Riduci movimento» di iOS: animazioni ferme.

## Player
- Display: tempo e info in Doto. Info secondarie: BPM e qualità del file (es. FLAC 24·96). Niente etichetta umore.
- Barra di avanzamento a tacche; mentre la trascini diventa la forma d'onda del brano, al rilascio torna a tacche.
- RANDOM con LED. REPEAT con due LED: spenti = off, uno = ripeti brano, due = ripeti album/playlist.
- Tasto VOLUME al posto del cuore: toccato si allunga verso l'alto e diventa la rotella a tacche (vibra a ogni tacca),
  la copertina si sposta a sinistra; dopo 3 s torna tasto. Tenuto premuto: la rotella resta aperta finché non lo ritocchi.
- Fila in basso: AirPlay · PLAYLIST · TESTI. PLAYLIST apre ai lati CREA (sinistra) e AGGIUNGI (destra), LED acceso quando aperto.
- Scorrimento a sinistra/destra sulla copertina e sul mini-player per cambiare brano.

## Home
- Saluto casuale a ogni apertura (lista sotto).
- Riquadri mix: I tuoi più ascoltati, Radio infinita, Dai tuoi artisti preferiti.
- In basso un unico modulo: mini-player (pannello con sfumatura calda) + 5 tasti uguali:
  Libreria · Radio · Home · Podcast · Cerca. La sezione attiva ha il disegno acceso in arancione.
- Mini-player: 24 LED di avanzamento, quello attuale pulsa a tempo. Play colorato, avanti scuro.

## Schermata di blocco (fatta)
- Niente widget e niente Live Activity.
- Video 3:4 (720×960, 30 fps, giro di 12 s senza stacchi) creato dall'app solo quando iOS lo chiede, in cache per album (ultimi 40).
- Si spegne con l'interruttore «animazioni» delle impostazioni. Solo musica e podcast, non la radio.
- Copertina a schermo intero di iOS 26+: copertina ferma con bordi sfumati nello sfondo, sfondo animato con i colori del brano
  (video generato dall'app, API MPMediaItemAnimatedArtwork).

## Radio
- Stazioni da Navidrome. Sintonia da autoradio (scala, lancetta, ON AIR), 6 memorie: quella in onda resta abbassata con LED.
- Accanto ai tasti: logo della stazione (Navidrome → sito della radio → Radio Browser → targhetta col nome).

## Podcast (gestiti nell'app, feed RSS, solo streaming)
- Tocca l'episodio per ascoltarlo. Due tasti: riproduci dopo (freccia su) e in fondo alla coda (freccia giù).
- LED: arancione = in coda (vince sul verde), verde = già ascoltato, spento = nuovo.
- Mini-player: +30 s al posto di «successivo».

## Riproduzione
- Crossfade sì. Automix più avanti. Gapless non serve.

## Icona
- Proposta R: tasto chiaro grigio perla con simbolo di espulsione ⏏ arancione e LED.

## Saluti (23)
Giù di corda? · Una gioia? · Giornata tosta? · Tutto a posto, capo? · Serve una carica? · Che aria tira oggi? ·
Respira. Play. · Spacca tutto · Cosa droppiamo oggi? · Alza il volume · Fuoco alle trombe · Sotto cassa! · Oggi si suda ·
Concentriamoci. · Caffè e cassa dritta? · Vai di {artista} · Oggi {genere}? · Ancora {artista}? Ok. ·
È da un po' che non senti {artista} · {genere} a palla? · Lunedì, eh? · Venerdì, si parte · Buongiorno, si fa per dire

## Radio (fase 2, fatta)
- Fonte unica: catalogo libero Radio Browser (ricerca; a vuoto mostra le più ascoltate in Italia). Le radio di Navidrome sono state tolte.
- Logo: quello del catalogo (anche preso da un doppione con lo stesso nome); se manca o è minuscolo si cerca sul sito della radio (icona per iPhone, icona del sito, anteprima, favicon). L'indirizzo trovato si ricorda.
- Titolo in onda: metadati dentro lo stream (ICY o HLS); se non arrivano, ogni 20 s si chiede al server della radio (ICY diretto, stato Icecast, Shoutcast v2/v1). Non tutte le radio lo comunicano.
- 6 preset salvati sul telefono: tocco = accendi, preset vuoto = cerca e riempi, pressione lunga = cambia/svuota.
- Display: LED verde in onda, stato (SPENTO / SINTONIZZO / IN ONDA / PAUSA), formato, logo, titolo in onda, scala 88–108 con l'ago sul preset.
- Avanti/indietro (anche da schermata di blocco e cuffie) passano da un preset all'altro. Accendere la radio svuota la coda della musica.
- Il mini-player mostra la stazione; toccandolo si apre la scheda Radio.

## Podcast (fase 2, fatta)
- Si aggiungono col tasto +: ricerca per nome (il catalogo pubblico di Apple serve solo a trovare l'indirizzo RSS) oppure incollando il feed RSS.
- Tutto in streaming, niente download. Gli episodi entrano nella stessa coda della musica.
- Scheda: SEGUITI (copertine) + ULTIMI EPISODI. Pagina del podcast con tutti gli episodi; trascina giù per aggiornare.
- Riga episodio: tocco = ascolta subito (la coda resta), tasti «riproduci dopo» e «in fondo alla coda».
- LED: arancione = in coda (vince sul verde), verde = ascoltato, spento = nuovo. Tieni premuto per segnarlo ascoltato / da ascoltare.
- Riprende da dove eri rimasto; quasi alla fine diventa «ascoltato».
- Mini-player: +30 s al posto di «successivo». Schermata di blocco: −15 / +30. Niente crossfade con i podcast.
- Scheda: IN CORSO (episodi lasciati a metà, ultimi ascoltati in alto) · SEGUITI · NUOVI EPISODI (senza ascoltati e in corso).
- Barretta a segmenti arancione sotto gli episodi iniziati.
- Pagina podcast: gli ascoltati sono nascosti (tasto ASCOLTATI con LED per mostrarli); menu: segna tutti ascoltati / da ascoltare; tieni premuto: «questo e i precedenti».
- SALTA INIZIO / SALTA FINALE per ogni podcast (passi da 5 s, max 10 min). Il salto finale segna l'episodio come ascoltato e passa al successivo.
- Le pubblicità in mezzo all'episodio non si possono riconoscere in modo affidabile (non c'è un archivio aperto come SponsorBlock per i podcast).

## Riprendi ovunque e profili (fatto)
- La coda (finestra di ~200 brani attorno a quello attuale), il brano e il punto si salvano su Navidrome (savePlayQueue): al cambio brano, alla pausa, ogni 30 s e quando l'app esce.
- All'avvio e tornando nell'app (se non sta suonando) si riprende la coda dal server, in pausa al punto giusto: vale anche se hai ascoltato dal sito di Navidrome o da un altro dispositivo.
- Gli episodi dei podcast non vanno sul server (hanno il loro punto salvato sul telefono). La radio non si salva.
- Profili: più utenti di Navidrome sul telefono; in Impostazioni › PROFILI tocchi per cambiare (LED verde = in uso), + AGGIUNGI PROFILO, tieni premuto per togliere. Radio e podcast in comune.
- Schermata di blocco animata anche per la radio: logo su targhetta chiara + sfondo con i colori del logo.

## Testi ed equalizzatore (fatti)
- Testi: prima Navidrome (getLyricsBySongId, testo nel file o .lrc accanto; poi getLyrics), se mancano o non sono sincronizzati LRCLIB. Riga in corso accesa e al centro, tocco su una riga = salta lì.
- Equalizzatore a 6 bande (60 · 230 · 910 · 3.6K · 8K · 14K, ±12 dB) agganciato al lettore attuale con un filtro audio (MTAudioProcessingTap + biquad vDSP): niente motore nuovo, il crossfade resta. Preimpostazioni PIATTO · BASSI · VOCE · ALTI · LOUD. In Impostazioni › EQUALIZZATORE.
- Non funziona sui flussi HLS (alcune radio e podcast).
- Tolta la sezione SINCRONIA BATTITO dalle impostazioni. Timer di spegnimento: non interessa.

## Sfondo del player (rifatto)
- Pannello di LED quadrati fitti (passo 4,5 pt, lato 3,2 pt, fessure scure, LED spenti visibili).
- Onde di luce con i 4 colori della copertina; velocità = BPM del brano × intensità del momento, che cambia piano (mai a tempo col battito). In basso sfuma nel nero.
- Colori della copertina: i pixel grigi/neri/bianchi non contano più (prima finivano tutti nel "rosso" e quasi ogni brano aveva gli stessi toni). 18 gruppi di tinta, tinte diverse fra loro; copertine in bianco e nero hanno una tinta "di firma" propria.

## Home nuova (C sopra + A sotto)
- In alto il pannello LED del player (colori dell'ultimo brano, si muove solo se sta suonando) con ora, tasto profilo, saluto grande e «IN ASCOLTO / RIPRENDI DA» (tocca → player). Sotto l'ora diventa fondo pieno solo quando scorri.
- MIX: 4 tasti uguali con LED — PIÙ ASCOLTATI · RADIO INFINITA (dall'artista in ascolto) · RISCOPRI (album che ascoltavi, artisti che non senti da un po') · PODCAST (nuovi episodi, porta alla scheda). Poi le file di album.

## Da fare (lista)
- Gestire le compilation create da Navidrome / Last.fm (playlist smart, "mix" del server) e dare più varietà ai mix della Home.
- Automix. CarPlay (serve account sviluppatore).

## Schermata di blocco (v2)
- Stesso stile del player: pannello LED (54×72) a onde con i colori del brano, copertina ferma con angoli arrotondati, ombra e filo di luce. Giro di 10 s senza stacchi.
- Il video si prepara appena parte il brano (non quando iOS lo chiede). In Impostazioni › INFO: «Copertina animata» (supportata o no) e «Ultimo stato».

## Logo e LED (deciso)
- Logo: i due punti di Re:Sound, due LED quadrati con riflesso e alone — verde sopra (#4ADE80), arancio sotto (#FF7A3D). Icona dell'app, schermata di accesso/avvio, scritta RE:SOUND in Impostazioni, i due punti dell'orologio in Home.
- Linguaggio dei LED: ROSSO (#FF3B3B) = in onda / sta suonando adesso (radio, preset, mini-player, luce IN ONDA del player, episodio in ascolto, Radio infinita) · ARANCIO = in coda, scelte, interruttori · VERDE = ascoltato, fatto, in uso. Il turchese non si usa più.

## Fluidità (dicembre)
- Nel video il player andava a ~15 fotogrammi al secondo. Cause: sfondo LED disegnato pixel per pixel dal processore a tutto schermo, pannello della Home che lavorava anche sotto il player, Home ricalcolata a ogni movimento dello scorrimento, lavori pesanti ad alta priorità al cambio brano.
- Ora: il processore calcola solo un colore per LED (con tabelle di seni precalcolate); ingrandimento, fessure (piastrella ripetuta allineata ai pixel) e sfumature li fa la scheda grafica, fino a 60 fps. Pannello della Home fermo quando non si vede o quando il player è aperto. Scorrimento: cambia stato solo alla soglia. Analisi, buffer e video della schermata di blocco a priorità bassa.
- Logo scelto: A5 DIRITTA — due LED quadrati (verde sopra, arancio sotto) con sfumatura, filo di luce, riflesso e alone, scritta RE:SOUND (Doto) sotto, tutto centrato. Icona dell'app e logo di avvio/accesso.

## Player dei podcast
- Tasti: PUNTATE (apre la pagina di quel podcast con tutte le puntate) · −15 · PLAY · +30 · velocità ×1 → ×1.5 → ×2 (LED arancio se non è ×1; ricordata). La voce resta naturale a velocità alta (timeDomain).
- Il display del player è una vista a parte: il tempo che scorre non ridisegna più tutto il player. Copertine oltre 1000 px rimpicciolite prima di mostrarle.
- Player podcast: il tasto TESTI diventa INFO — puntata (descrizione completa con link toccabili, data, durata, stagione/puntata, esplicito, quanto ascoltato), PAGINA PUNTATA / SITO PODCAST, e il podcast (descrizione, categorie, lingua, diritti, numero di puntate). Tutto dal feed RSS, nessuna ricerca.
- Aperture a tendina: lo sfondo LED parte 0,5 s dopo (a tendina arrivata), pannello della Home fermo anche con le Impostazioni aperte, piastrella delle fessure creata una sola volta.
- RIPRODUCI NUOVE PUNTATE: tasto PODCAST della Home (tra i MIX) e tasto ▶ TUTTI accanto a NUOVI EPISODI. Coda = puntate a metà + nuove (quelle mostrate), dalla meno recente alla più recente. Se non ce ne sono, il tasto della Home apre la scheda.
- Tasto INFO del player podcast: icona pixel art "foglio con righe" (note della puntata), senza scritta.

## Versione 1.0 (revisione generale)
- Avvisi del compilatore: zero. Tolto il codice inutilizzato (vecchia sincronia del battito, segnaposto, mix preferiti, vecchi riquadri).
- Memoria delle copertine limitata a ~120 MB; alla chiusura/cambio profilo nessun lavoro resta appeso.
- Video della schermata di blocco creato solo se iOS lo chiede (niente consumo inutile).
- Home: un intoppo di rete si riprova da solo; l'avviso compare solo se la Home è vuota.
- Interruttore «Sfondi animati» (prima «Animazioni a tempo»).


## Versione 1.1 — fluidità e tatto (dicembre 2026)
- **Sfondo LED su GPU**: `LEDShader.metal` (`ledField`) calcola per ogni pixel a quale LED appartiene (13 px di passo, 9 di luce a 3x) e ne colora la luce con le stesse onde di prima. La CPU passa solo tempo, intensità e 4 colori. Il workflow scarica il compilatore Metal (Xcode 26+ non lo include più).
- **Zoom dal mini-player**: `matchedTransitionSource` sulla copertina del mini-player e `navigationTransition(.zoom)` sul player (iOS 18+). La chiusura col dito la gestisce iOS; è bloccata mentre si usa la rotella del volume o si scorre il brano. Su iOS 17 resta la tendina con il trascinamento fatto a mano.
- **Vibrazioni a livelli** (`Haptics`): heavy+rigid per play, heavy per avanti/indietro e gesti, rigid pieno per i tasti, tick rigid 0.8 per ogni tacca, detent ogni 5, doppio colpo a fine corsa, notifiche per successo/errore. Generatori tenuti pronti per non avere ritardi.
- **Riflessi al movimento** (`TiltSensor`, `KeySheen`): giroscopio a 30 Hz solo con app aperta e opzione attiva; la posizione di riposo si adatta, conta solo il movimento. Il riflesso dei tasti è un livello a parte (non ridisegna l'ombra); sul pannello LED è nello shader.
- **Home per momento** (`DayMoment`): mattina 5–12, pomeriggio 12–18, sera 18–23, notte. Mix del momento in cima (filtri su BPM, generi o brani mai ascoltati, su 1000 brani a caso; se non bastano si completa a caso), tasti e scaffali riordinati.
- **Accessibilità (da decidere)**: tavole sul canvas con tre modi per distinguere i LED senza colore, testo che segue la dimensione di iOS, stati dei LED letti da VoiceOver.

## Numerazione
`MARKETING_VERSION` nel formato `1.1.02`: le ultime due cifre salgono a ogni aggiornamento, il secondo numero cambia con le novità grosse (decise con Antonio). Il numero di build lo mette GitHub Actions.

## 1.1.02 — Impostazioni
Cinque sezioni con tasti di salto in alto (selettore d'ingresso). Vibrazioni a 4 livelli (`HapticLevel`, scala tutte le intensità; chi le aveva spente le ritrova OFF), tasto PROVA (`Haptics.demo()`), crossfade e qualità con lo stesso `presetRow`, diagnostica della schermata di blocco a scomparsa.
