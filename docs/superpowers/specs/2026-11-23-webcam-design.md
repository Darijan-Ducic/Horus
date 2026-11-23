# Webcam — app macOS nativa

## Risultato richiesto

Aprire Webcam, scegliere lo schermo, attivare la webcam, posizionare la propria immagine sul desktop e premere Registra. Stop conclude il file MP4 e lo salva nella cartella Download. Il video include la webcam nella posizione visibile sullo schermo.

## Interfaccia

Un’unica finestra principale avorio, testo grafite, accento arancione. Titolo Webcam, stato pronto/in registrazione, selettore schermo, controlli webcam e audio, dimensione e forma della webcam, pulsante Registra. Una card finale permette di aprire il file e mostrarlo nel Finder. Etichette italiane e scorciatoia Cmd-Shift-R.

La webcam appare in un pannello AppKit flottante, inizialmente in basso a destra sullo schermo selezionato. Si sposta trascinandola. Un controllo flottante separato mostra il tempo e consente Stop mentre si usa un’altra app. Entrambi i pannelli restano esclusi dalla cattura; il motore aggiunge soltanto i pixel della webcam al file.

## Architettura

- `AppModel`: selezioni, countdown, stato utente, coordinamento cattura e pannelli.
- `CameraService`: autorizzazione videocamera, AVCaptureSession, ultimo fotogramma protetto da lock e preview AVFoundation.
- `RecordingEngine`: acquisizione ScreenCaptureKit, composizione CoreImage, codifica AVAssetWriter, audio opzionale e finalizzazione MP4.
- `OverlayGeometry`: trasformazione posizione globale del pannello in rettangolo normalizzato del display, limitazione ai bordi, dimensioni output.
- `OverlayController`: pannelli AppKit e notifiche movimento.
- Viste SwiftUI separate per finestra principale, pannello webcam e controllo Stop.

## Comportamento

La cattura registra un display intero con cursore a 30 fps, risoluzione massima 2560 sul lato lungo, senza upscaling. Il microfono e l’audio del sistema sono opzioni distinte. Webcam specchiata nella preview e nel file. La forma è rettangolo arrotondato o cerchio. Durante la cattura le impostazioni sorgenti restano bloccate; è possibile spostare la webcam nel display scelto.

Un breve countdown precede l’avvio; la finestra principale si minimizza e rimangono webcam e Stop flottanti. Stop attende la scrittura prima di mostrare il file. Se non arrivano fotogrammi non viene presentato un video vuoto come riuscito. I permessi negati e gli errori di scrittura sono comunicati in italiano, con accesso alle impostazioni Privacy.

## Privacy e distribuzione locale

L’app non invia dati in rete. Permessi fotocamera e microfono solo quando necessari; il sistema gestisce l’autorizzazione allo schermo. Il bundle include usage descriptions, identificatore stabile e firma ad hoc per sviluppo. Non è notarizzato. Un comando crea `build/Webcam.app`, apribile con Finder.

## Verifica

Build release, test geometria su monitor con origini negative e output a dimensioni pari, test MP4 con fotogrammi sintetici quando supportato dal motore. Verifica visiva dell’interfaccia senza registrare il desktop privato o attivare la fotocamera automaticamente. La verifica completa dei permessi e del video con webcam richiede interazione dell’utente sul Mac.
