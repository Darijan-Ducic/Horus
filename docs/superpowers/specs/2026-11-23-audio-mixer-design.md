# Mixer audio e webcam circolare

Due slider separati: Microfono e Audio del Mac. Scala 0–200%, valori iniziali 100%; 0% muto, 100% originale. Il guadagno viene applicato a copie dei buffer audio prima della codifica AAC, mantenendo formato e timestamp; i valori oltre il picco vengono limitati per evitare overflow. I due stream restano distinti fino al mix finale. Le modifiche durante la registrazione incidono solo sui fotogrammi audio successivi.

Abilitare o disabilitare una sorgente richiede una registrazione ferma, perché determina stream, permessi e tracce disponibili. I livelli delle sorgenti attive restano regolabili mentre si registra. Il controllo flottante offre accesso al mixer per riaprire la finestra principale. Forma e dimensione webcam restano modificabili durante la registrazione; il cerchio si trascina nel display scelto.

Per lo screenshot richiesto si usa un avatar vettoriale dichiaratamente dimostrativo in modalità --demo, senza aprire videocamera o registrazione schermo. La demo usa gli stessi pannelli e controlli, blocca l’avvio di una registrazione e consente di mostrare e spostare il cerchio. L’avvio normale resta quello della vera webcam.

Verificare buffer originali invariati, formati PCM reali, volumi separati, mute, guadagno, variazione temporale e campioni decodificati nell’MP4. Compilare release e verificare firma, interfaccia nativa, slider e pannello mobile. Consegnare screenshot locale e app aggiornata; dichiarare i limiti della prova hardware.
