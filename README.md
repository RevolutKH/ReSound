# Re:Sound 1.0

Client iOS personale per **Navidrome** (API Subsonic / OpenSubsonic), con radio e podcast.
Design «hardware vivo»: tasti fisici con vibrazione, LED, font a puntini (Doto), icone pixel art.

## Cosa fa
- **Musica da Navidrome**: libreria, ricerca, playlist (crea/aggiungi), coda, crossfade, scrobbling (Last.fm tramite Navidrome).
- **Buffer**: scarica in anticipo i prossimi brani (regolabile), qualità diversa in Wi-Fi e rete mobile.
- **Riprendi ovunque**: coda e punto salvati su Navidrome; **profili** per più utenti.
- **Home**: pannello LED con saluto casuale, «riprendi», mix (più ascoltati, radio infinita, riscopri, podcast).
- **Player**: sfondo a LED con i colori della copertina, display con tacche e forma d'onda, volume a rotella, testi sincronizzati (Navidrome, poi LRCLIB), equalizzatore a 6 bande.
- **Radio**: catalogo Radio Browser, 6 preset, logo e titolo in onda.
- **Podcast**: feed RSS in streaming, coda condivisa, riprendi, ascoltati, salta inizio/fine, velocità ×1 / ×1.5 / ×2, note della puntata, «riproduci nuove puntate».
- **Schermata di blocco**: comandi, copertina e (iOS 26+) copertina animata a LED.

## LED
Rosso = in onda / sta suonando · Arancio = in coda, scelte, interruttori · Verde = ascoltato, fatto, in uso.

## Compilazione e installazione
- Il progetto Xcode viene generato da `project.yml` con XcodeGen.
- GitHub Actions compila a ogni modifica su `main` e pubblica `ReSound.ipa` (non firmato) nella Release **latest**.
- Installazione: scarica l'.ipa dalla Release e aprilo con SideStore.

Tutte le scelte di design sono in [`docs/DESIGN.md`](docs/DESIGN.md).

Font Doto: licenza SIL Open Font License (`Resources/Fonts/Doto-OFL.txt`).
