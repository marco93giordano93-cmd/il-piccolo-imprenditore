# Metodo Forge — aggiornamento del 28 dicembre 2026

- Piano quotidiano con tre azioni autodichiarate, non legate alla spesa, per account/partita e data italiana. I progressi sono locali e non incidono sulla classifica.
- Radar con filtri di settore/stato, indicazione della data di verifica e qualità documentale (non una certificazione indipendente), accesso alla simulazione delle schede.
- Simulatore senza API né scritture sul registro: costi fissi, riserva, commissioni, orizzonte, ricavi, pareggio e quattro scenari; nessuna stima automatica di tasse o probabilità.
- Direttore in modalità deterministica basato sul registro del concorrente; bozza di domanda personalizzata, invio AI non automatico.
- Formazione contestuale con verifica qualitativa della comprensione, nessun punteggio ingannevole.
- Risposte HTTP anti-embedding, referrer policy, nosniff, restrizioni sui sensori, no-store sulle pagine.
- Le funzioni di mercato restano in sola lettura. Non vengono raccolti nuovi dati aggregate/analytics, non è attivata ricerca AI automatica e non viene modificato il database.
- Restano da collaudare: autenticazione con utenti reali invitati, mobile fisico, PWA, tutor e radar automatizzato dopo autorizzazione esplicita di budget. La beta resta chiusa fino alla data approvata. Il controllo password compromesse è segnalato come disattivato; nessun piano a pagamento attivato.

## Verifica locale
`node build-beta.mjs`, `node test-forge-method.cjs`. Il precedente test Playwright richiede un Chromium funzionante. 
