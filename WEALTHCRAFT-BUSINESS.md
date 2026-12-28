# Wealthcraft — modello commerciale beta v1

## Operativo senza spese
- Catalogo centrale già condiviso: chiave sorgente unica, distribuzione agli utenti compatibili. Il nuovo archivio privato cattura le versioni delle schede pubblicate e le verifiche di mercato; non replica i dati degli utenti nelle schede.
- Indice documentato in sei dimensioni, solo su revisione del gestore; non è una probabilità di profitto.
- Esiti economici dichiarati degli affari effettivamente segnati come realizzati; nessuna modifica al registro reale o al punteggio. Il gestore può validarli solo con riscontro.
- Profilo personale e feedback facoltativo, anche in pre-apertura (feedback riservato agli invitati a partita aperta).
- Listino mensile invariato e semestrale proposto: 21,99 / 54,99 / 82,99 / 139,99 / 279,99 euro. Non acquistabile.
- Segnalazione a un livello, senza ricompense nella beta; dopo commercio autorizzato, solo primo abbonamento definitivo, 1 euro credito AI, storno in caso di rimborso.
- Growth: piano personale dopo 180 giorni, non riapre partita e non emette transazioni.
- Report riservato alle autorizzazioni specifiche; incassi netti IVA e fee, costi registrati, risultati parziali, AI in microUSD, feedback e condivisione. I valori non sono bilancio certificato, non sono ricavi per competenza, i costi non inseriti sono esclusi.

## Attivazioni future (non eseguire senza ordine del titolare)
1. Verificare l'UUID dell'account Wealthcraft del titolare e l'email confermata; soltanto via console SQL del progetto beta, inserire quell'UUID in wc_business_private.admins. Non usare il ruolo giocatore/owner della partita per autorizzare il report.
2. Non attivare alcunché finché non sono verificati termini, privacy, monetizzazione, webhooks di pagamento autenticati, scadenze, idempotenza, recesso/rimborsi, attribuzione dei ricavi per competenza e conversione EUR/USD.
3. Il registro di pagamenti non è collegato a un provider. Gli importi del report sono registrati dal gestore autorizzato nel database; nessun costo è dedotto se non registrato. Non importare dati di carta.
4. Motore credito: release_credits verifica stato e termine di rimborso; reserve_credit riserva atomicamente centesimi; settle_credit chiude al costo effettivo entro il massimo. Non è collegato al tutor/research e nessuna chiamata a pagamento è abilitata. Prima del lancio, implementare prenotazione prima delle API, idempotenza a fronte di timeout, rimborsi e riconciliazione per evitare saldi errati; nessuna esposizione di chiavi.
5. Le quote effettive dei piani commerciali, la fatturazione e il rinnovo non sono ancora attivi; la beta conserva i suoi limiti. Growth non offre ancora il registro post-sessione o una nuova partita. Le partnership commerciali non sono ancora stipulate; non inserire affiliazioni o pubblicità occulte.
6. Nessun costo autorizzato: cf_academy_private.settings enabled=false/budget=0; wc_business_private.settings commercial_enabled=false.

## KPI da verificare in beta
- 7/10 attivi dopo 30 giorni (misurazione giornaliera minima, una riga al giorno dopo accesso alla partita; report aggregato con finestra 30–36 giorni).
- 5/10 disposti a pagare, media 8/10 (feedback facoltativo; piccolo campione).
- Nessuna opportunità inventata; evidenze/revisione umana e controllo accessi.
- Misurazione effettiva di costi AI, review, hosting, supporto e margini per piano. Report mostra dati rilevati e non ipotetici. Piano economico obiettivo: 650 EUR/mese fisso, 4,25 EUR/cliente variabile, da validare; compenso amministratore invariato.

## Archivio commerciale — sospensione nella beta (28 dicembre 2026)
Il modello commerciale resta archiviato, da riprendere soltanto su ordine esplicito del titolare. L'interfaccia beta e il regolamento non mostrano listini, abbonamenti, crediti aggiuntivi, prezzi, requisiti di acquisto, domande sulla disponibilità a pagare o premi di segnalazione. Il monitoraggio mostra indicatori di test, non dati commerciali. Il database commerciale resta inattivo. Il codice completo precedente è recuperabile dal commit 84f2724e42c87e4ffe8f11ccaa49da217851d6fe (index.html), senza sovrascrivere acriticamente gli aggiornamenti beta successivi.

| Piano | Mensile EUR | Semestrale EUR | Domande/giorno | Verifiche online/mese | Opportunità/giorno per 10 | Requisiti |
|---|---:|---:|---:|---:|---:|---|
| Virtuale | 3,99 | 21,99 | 3 | 5 | 1 | Solo virtuale, nessuna barriera di capitale |
| Essential | 9,99 | 54,99 | 5 | 15 | 2 | Nessuna barriera |
| Plus | 14,99 | 82,99 | 7 | 35 | 3 | Modalità reale |
| Pro | 24,99 | 139,99 | 10 | 70 | 4 | Reale, capitale dichiarato al primo acquisto ≥ 300 EUR |
| Ultra | 49,99 | 279,99 | 25 | 150 | 5 | Reale, capitale dichiarato al primo acquisto ≥ 500 EUR |

Pianificazione e analisi economica personale per tutti; crediti aggiuntivi prepagati facoltativi da collegare solo dopo autorizzazione. Compenso amministratore: 10% degli introiti netti ante imposte, minimo 800 EUR e massimo 2.500 EUR mensili, come ipotesi commerciale da verificare. Durante il test: 10 domande per invitato al giorno dopo attivazione; feedback di utilità, senza domanda di acquisto. L'indicatore della disponibilità a pagare è rinviato alla futura fase di validazione commerciale. Nessuna spesa autorizzata.

## Controllo e crescita — 28 dicembre 2026
- Nuovo pannello separato: /admin.html. Solo sessione autenticata e UUID presente in wc_business_private.admins; l'email del titolare è riservata nel database privato, mai nel codice pubblico. Confermare manualmente l'associazione UUID dopo registrazione e verifica dell'email; non consentire auto-elevazione. Nessuna credenziale condivisa.
- Compenso amministratore: 0 fino a 499 abbonati attivi; da 500, 10% del margine ante compenso e imposte, minimo 800 e massimo 2.500 EUR mensili. Calcolo indicativo, nessun pagamento. Contare abbonati attivi, non registrazioni o ricariche; le date sono stimate dai pagamenti confermati in attesa di entitlement reali del provider. Simulatore separato dai dati registrati. I costi AI USD devono essere riconciliati in EUR prima di contabilizzarli, non contarli due volte. Il report non è bilancio certificato.
- Nuova pianificazione base: infrastruttura incrementale, 100–250 EUR/mese a 50–100 paganti (ipotesi da collaudare); precedente 650 EUR non è minimo obbligatorio. Soglie 70/85/95 per misura tecnica del database rispetto a obiettivo pianificato e budget AI. Nessuna attivazione di spesa automatica, nessuna trasmissione di ordini. Non sono ancora alert push o monitor del traffico ufficiale del fornitore.
- Allocatore commerciale privato NON connesso alla beta: capienza iniziale configurata 100, pre-apertura 30 giorni, ammissione fino al giorno 40, durata personale 180 giorni, blocco transazionale contro posti duplicati. Occorre integrare autentiche sessioni di gioco, classifica, accessi e routing delle opportunità prima di attivare. Simulazione e test SQL effettuati con rollback. Nessuna modifica alle sessioni beta su invito.
- Commerciale e AI restano disattivati; nessuna spesa autorizzata. Il registro costi è manuale e protetto, senza collegamento ai pagamenti. La verifica di carico pubblico e riconciliazione fiscale restano da fare.
