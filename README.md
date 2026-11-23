# Webcam

App nativa macOS per registrare lo schermo con la propria webcam trascinabile. SwiftUI, AppKit, ScreenCaptureKit e AVFoundation, senza dipendenze esterne o upload.

## Avvio

Richiede **macOS 15 o successivo**, Xcode 16 o successivo per compilare.

```sh
./scripts/build-app.sh
open build/Webcam.app
```

Il bundle compilato è `build/Webcam.app`; puoi copiarlo in Applicazioni. Per modificare il progetto, apri `Package.swift` in Xcode. Per provare fotocamera e microfono, esegui il bundle `.app`, che contiene le descrizioni dei permessi.

## Come registrare

1. Scegli lo schermo, la fotocamera e l’audio. “Attiva anteprima” mostra la webcam sul desktop.
2. Scegli rettangolo o cerchio, una dimensione e trascina la webcam nella posizione desiderata.
3. Premi **Registra**, oppure **⇧⌘R** quando l’app è attiva. Un conto alla rovescia di tre secondi precede l’avvio.
4. Concedi i permessi macOS richiesti. Per la registrazione schermo potrebbe essere necessario chiudere e riaprire Webcam dopo aver autorizzato l’app.
5. Premi **Stop** sul controllo flottante o dalla barra dei menu. Il salvataggio deve terminare prima di chiudere l’app.
6. Il video `.mp4` è nella cartella **Download**, con data e nome univoco. Aprilo o mostralo nel Finder dalla schermata finale.

Durante la registrazione puoi spostare la webcam nello schermo selezionato, modificarne forma e dimensione e regolare i due volumi. La selezione di schermo, fotocamera e sorgenti audio resta bloccata fino allo Stop. Il file include il cursore, la webcam specchiata e l’audio scelto; finestre e controlli di Webcam sono esclusi. Risoluzione fino a 2560 pixel sul lato lungo, 30 fps, H.264 con audio AAC. Se sono abilitati sia microfono sia audio del Mac, la finalizzazione miscela le due sorgenti in una traccia riproducibile.

## Mixer audio

**Microfono** e **Audio del Mac** hanno slider separati da 0% a 200%: 0% scrive silenzio, 100% mantiene il livello originale e 200% lo amplifica. All’avvio entrambe le sorgenti sono incluse al 100%; gli interruttori permettono di escluderle prima di registrare.

Puoi cambiare i volumi anche durante la registrazione: i nuovi livelli si applicano all’audio da quel momento in poi, senza modificare ciò che hai già registrato. Il mixer regola l’audio nell’MP4; il volume degli altoparlanti del Mac resta quello impostato nel sistema. Il pulsante con gli slider sul controllo flottante riapre la finestra del mixer. Usa le cuffie se registri audio del Mac e microfono insieme.

La webcam parte in forma circolare. S/M/L ne cambiano la dimensione; il pulsante rettangolo ne cambia la forma. Trascina il pannello sul desktop per posizionarlo.

## Anteprima senza fotocamera

Per vedere gli stessi controlli e il cerchio con un volto illustrato, senza attivare hardware o permessi, chiudi Webcam e avviala così:

```sh
open build/Webcam.app --args --demo
```

La demo è etichettata “Anteprima dimostrativa”, consente di mostrare e spostare il pannello e blocca la registrazione. Chiudila e riapri l’app normalmente per usare la vera webcam.

![Mixer audio e webcam circolare con volto illustrato](docs/screenshots/webcam-mixer-circle.png)

## Permessi

Impostazioni di Sistema → Privacy e sicurezza:

- **Registrazione schermo e audio di sistema** per lo schermo.
- **Fotocamera** per la webcam.
- **Microfono** per la voce.

Il microfono può essere disattivato per registrare senza voce; la webcam può essere disattivata per registrare solo lo schermo. Nessun permesso viene richiesto all’apertura dell’app. Il bundle di sviluppo è firmato ad hoc e non notarizzato; una nuova compilazione può richiedere una nuova autorizzazione macOS.

La scorciatoia funziona quando Webcam è attiva; il pulsante flottante e la barra dei menu rimangono disponibili quando usi altre app. Le registrazioni vengono salvate localmente. I file temporanei nascosti in Download vengono rimossi dopo il salvataggio; se una finalizzazione audio fallisce, l’app conserva il video originale e segnala l’errore.

## Verifica

```sh
swift test
./scripts/build-app.sh
codesign --verify --deep --strict build/Webcam.app
```

I test verificano geometria su monitor multipli e MP4 prodotti da fotogrammi sintetici, senza acquisire schermo, fotocamera o microfono. La prova end-to-end con hardware e permessi macOS richiede l’interazione dell’utente.

Verifica del 23 novembre 2026: **32 test superati**. Il test del mixer decodifica l’AAC dell’MP4 finale e confronta le due frequenze sorgente prima e dopo una modifica live: verifica attenuazione indipendente, mute del microfono e aumento dell’audio del Mac. I test PCM verificano anche formati planari/interleaved, metadati e campioni originali invariati, clip sicuro e guadagno zero.

Build release e verifica firma riuscite. Controllati interfaccia nativa, valori dei due slider indipendenti, dimensioni S/M/L, modalità demo senza acquisizione, selezione forma, modalità solo schermo, chiusura/riapertura finestra, countdown e annullamento tramite scorciatoia. Le sessioni di prova sono state chiuse; nessuna registrazione reale del desktop è stata eseguita.

Riferimento tecnico: [esempio ufficiale Apple ScreenCaptureKit](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos).
