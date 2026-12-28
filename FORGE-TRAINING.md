# Forge Training / Virtual / Real — beta
## Funzionalità
- Per ogni membro invitato: 500 € virtuali, giorno personale server-side (calendario Europe/Rome), formazione iniziale giorni 1–30. Scelta reale esplicita dal giorno 31 fino alla scadenza comune dei 180 giorni. Nessun trasferimento virtuale/reale.
- Registro virtuale privato, operazioni atomiche, fonti HTTPS distinte (annuncio e comparabile), scenari didattici deterministici a orizzonte maturato. Prezzi personali non verificati automaticamente, non si inventano vendite reali. Il radar condiviso conserva le occasioni reali; la simulazione non le prenota.
- Mercato virtuale con cessione totale o frazionata, ripartizione proporzionale della base di costo e modello di stress comune alle quote. Collaborazioni con quota proposta e accettazione del piano; nessun contratto, ripartizione automatica di flussi o pagamento.
- Sei missioni con esercizi e attività guidate, indice basato esclusivamente sugli esercizi, passaporto, diario privato degli esiti e degli errori. La domanda per il tutor è una bozza locale.
- Classifiche separate; le missioni contano nella virtuale e il risultato delle posizioni con input approvati dal gestore è spareggio. Esiti autodichiarati sono visibili separatamente. La revisione degli input è al momento un'operazione amministrativa sul database, non un pannello pubblico.
- La modalità reale non scrive finché il server non conferma la scelta; le API legacy sono protette da trigger. Dopo la scelta la simulazione di analisi resta utilizzabile e il portafoglio virtuale è archiviato. 
- Accademia AI generativa e ricerca automatica restano sospese; nessun avvio beta, nessuna spesa, nessuna modifica alle quote giornaliere. Non si aggiungono opportunità inventate.

## Migrazioni applicate nell'ordine
1. training.sql
2. training-hardening.sql
3. training-shares.sql

## Collaudo
- test-db-shares.sql: fixture create in transazione e annullate; eseguibile SOLO su beta vuota, dati demo non pubblicati. Verifica blocco 30 giorni, acquisto virtuale, fonti distinte, isolamento, vendita frazionata, conservazione della base di costo e cambio modalità senza trasferimenti.
- node build-beta.mjs
- node test-forge-method.cjs
- Test con account invitati reali e PWA fisica ancora necessari. Le fonti fornite dai partecipanti non sono certificate automaticamente; per la competizione conta solo l'input verificato.
