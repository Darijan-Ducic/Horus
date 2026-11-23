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

Durante la registrazione puoi spostare la webcam nello schermo selezionato. Le altre impostazioni restano bloccate. Il file include il cursore, la webcam specchiata e l’audio scelto; finestre e controlli di Webcam sono esclusi. Risoluzione fino a 2560 pixel sul lato lungo, 30 fps, H.264 con audio AAC. Se sono abilitati sia microfono sia audio del Mac, la finalizzazione miscela le due sorgenti in una traccia riproducibile.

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

Verifica del 23 novembre 2026: **25 test superati**, build release e verifica firma riuscite. Controllati anche interfaccia nativa, selezione forma, modalità solo schermo, chiusura/riapertura finestra, countdown e annullamento tramite scorciatoia. La sessione di prova è stata chiusa; nessuna registrazione reale del desktop è stata eseguita.

Riferimento tecnico: [esempio ufficiale Apple ScreenCaptureKit](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos).
