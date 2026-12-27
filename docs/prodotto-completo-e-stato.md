# Il Piccolo Imprenditore — prodotto, funzioni e stato reale

Documento di riferimento per valutare il prodotto prima del rilascio commerciale.
Aggiornato al 27 dicembre 2026. Riferimento tecnico: branch `sviluppo-accademia-ai`.

## 1. Che cos'è

Il Piccolo Imprenditore è una simulazione competitiva, collegata a un rendiconto di attività imprenditoriali che i partecipanti dichiarano di aver realizzato nel mondo reale. Non è un gioco di lavoro a ore: premia la capacità di costruire attività, sistemi, automazioni, deleghe, asset, partecipazioni e collaborazioni che generano flussi economici.

La partita dura 180 giorni di gioco, suddivisi in sei mesi da 30 giorni. Il capitale iniziale di riferimento è 500 euro per partecipante.

L'obiettivo non è semplicemente incassare di più nel breve periodo, ma costruire ricchezza e un cashflow mensile crescente, positivo e stabile.

## 2. Esperienza del giocatore

### Account e accesso
- La registrazione richiede email, nickname e una password personale.
- La password deve avere almeno 12 caratteri e contenere almeno una maiuscola, una minuscola, un numero e un simbolo; il modulo mostra in tempo reale i criteri soddisfatti.
- La password va inserita due volte per evitare errori di digitazione.
- Supabase Auth invia un link via email. La conferma dell'indirizzo è obbligatoria prima dell'assegnazione alla partita.
- L'accesso successivo avviene tramite email e password; è previsto anche il recupero password via email.
- Il nickname viene salvato nel profilo e mostrato agli altri partecipanti.
- Il client è configurato con Project URL e Publishable Key pubblica del progetto; nessun utente deve inserire configurazioni tecniche. La Service Role Key non deve mai essere inserita nel browser.
- Dopo l'accesso, il sistema assegna automaticamente l'utente alla prima partita non terminata con meno di 100 membri; non esistono codici di accesso visibili.

### Partita
- L'assegnazione avviene automaticamente dopo la registrazione o l'accesso.
- Ogni partita ammette al massimo 100 membri, proprietario compreso.
- Il sistema assegna i nuovi utenti alla partita non terminata più vecchia con posti liberi; quando tutte sono piene, crea automaticamente una nuova partita.
- La selezione del posto è serializzata lato database per evitare che accessi simultanei superino il limite.
- Ogni partita ha dati separati: partecipanti, attività, movimenti, quote, partnership, capitale, calendario, classifica e risultati.
- I codici tecnici eventualmente mantenuti nello schema sono interni e non vengono mostrati né richiesti agli utenti.
- I dati di partita sono condivisi online e aggiornati periodicamente nel browser.
- Il proprietario è attualmente l'unico autorizzato dalla policy database ad avanzare il giorno della partita.
- Il gioco termina al giorno 180; il flusso di chiusura e proclamazione finale va ancora completato.

### Dashboard personale
La dashboard mostra:
- giorno e mese della partita;
- reddito ricorrente giornaliero netto;
- reddito mensile netto previsto (flusso giornaliero × 30);
- reddito netto effettivo maturato nel mese in corso;
- entrata netta cumulata;
- liquidità disponibile;
- numero di attività possedute o partecipate;
- situazione degli altri concorrenti e grafici mensili.

I grafici esistenti sono barre mensili dei movimenti ricorrenti netti. Sono un riepilogo, non ancora una serie storica analitica con filtri o esportazione.

### Attività imprenditoriali
Per ogni attività si registrano:
- nome e descrizione;
- entrata ricorrente lorda giornaliera;
- costi ricorrenti giornalieri;
- valore stimato dell'attività e dei suoi asset;
- giorno di avvio e stato attivo/non attivo nel database.

L'app calcola il netto giornaliero e la proiezione mensile moltiplicando per 30. Quando si avanza il giorno, il database matura entrate e costi ricorrenti per i titolari delle quote, ripartendoli secondo le percentuali di proprietà.

L'attività deve essere basata su un sistema imprenditoriale. Il contributo personale è ammesso solo se marginale e non deve richiedere presenza costante o trasformare il reddito in compenso per ore lavorate.

### Movimenti
Il partecipante registra entrate e uscite non ricorrenti con:
- tipo;
- importo;
- descrizione;
- attività collegata, se pertinente;
- giorno della partita.

I movimenti costituiscono lo storico contabile del gioco. Non è richiesta prova documentale o link di verifica: questa scelta è intenzionale e coerente con il regolamento attuale.

### Quote e proprietà
- Ogni attività nasce con il 100% della proprietà attribuito al titolare.
- Un titolare può offrire in vendita una percentuale della propria quota.
- Un altro partecipante può presentare una proposta di acquisto al titolare.
- Il trasferimento accettato aggiorna le percentuali di proprietà e registra un movimento di uscita per l'acquirente e di entrata per il venditore.
- Non è richiesta documentazione nel mercato delle quote.

Il trasferimento è una registrazione interna alla partita: non è un pagamento reale, non usa un conto bancario e non garantisce la disponibilità effettiva del denaro. Il sistema attuale non impedisce che la liquidità virtuale diventi negativa.

### Partnership
- Un giocatore può proporre una collaborazione a un altro partecipante.
- Il destinatario può accettare o rifiutare.
- La partnership può essere collegata a un'attività oppure essere generale.

Attualmente la partnership registra l'accordo e il suo stato, ma non definisce quote di ricavo, responsabilità, scadenze, obiettivi o una ripartizione automatica dei flussi. Questi elementi andrebbero aggiunti solo se si desidera che la partnership produca effetti contabili automatici.

### Regolamento
La versione attuale nell'interfaccia stabilisce:
1. durata 180 giorni / sei mesi;
2. capitale di riferimento 500 euro;
3. attività basate su sistemi e asset, non su lavoro personale continuativo;
4. divieto di duplicazione delle attività altrui, salvo partnership e acquisizioni di quote;
5. registrazione di entrate e uscite senza prove documentali;
6. mercato quote bilaterale e partnership;
7. riservatezza delle idee private;
8. punteggio complessivo composto da cashflow, stabilità e ricchezza.

## 3. Classifica e punteggio

Il punteggio attualmente calcolato nell'interfaccia è la media di tre componenti, ciascuna con peso di un terzo:

- **Cashflow mensile netto:** flusso ricorrente netto delle attività, ripartito secondo le quote possedute. È normalizzato rispetto al valore più alto della partita.
- **Stabilità:** percentuale dei mesi trascorsi in cui il flusso ricorrente netto del partecipante è positivo.
- **Ricchezza stimata:** liquidità virtuale più valore autodichiarato degli asset, ripartito secondo le quote. È normalizzata rispetto al valore più alto della partita.

Il punteggio è provvisorio e relativo agli altri partecipanti. Non è una valutazione finanziaria certificata. La ricchezza usa valori degli asset autodichiarati; non esiste ancora una procedura di valutazione indipendente. Anche la formula di stabilità e la normalizzazione vanno congelate nel regolamento prima delle partite ufficiali, così che non cambino a partita in corso.

## 4. Accademia AI

L'Accademia non è necessaria per giocare: il gioco, la registrazione e la partecipazione alle partite sono gratuiti. È un servizio facoltativo e un valore aggiunto distinto dal gioco.

La sua proposta di valore deve essere comunicata come formazione e crescita dell'intelligenza finanziaria, non soltanto come aiuto a ottenere un punteggio migliore. Deve aiutare l'utente a comprendere e valutare opportunità del mondo reale, imparando a ragionare su investimenti, attività imprenditoriali, immobili, strumenti finanziari, partecipazioni, attività digitali, automazioni e partnership. Le analisi devono spiegare capitale necessario, costi, flussi di cassa, rischi, scenari e sostenibilità, senza promettere guadagni.

L'Accademia è un consulente privato che riceve il contesto aggiornato del giocatore (giorno, liquidità, attività, flussi, movimenti e partnership attive) e può aiutarlo a:
- comprendere i propri numeri;
- individuare criticità e opportunità;
- ragionare su modelli di business e cashflow;
- valutare proposte, rischi, capitale necessario e possibili perdite;
- distinguere ipotesi e fatti, senza promettere rendimenti.

Le risposte devono essere in italiano e indicare il rischio delle proposte d'investimento (basso, medio o alto), i rischi concreti e l'assenza di rendimenti garantiti.

### Affari e scelta «Accetta»
La regola di prodotto richiesta è che ogni proposta di investimento/affare presenti tre scelte, tra cui «Accetta». Accettare significa assumere l'impegno personale a realizzare l'operazione nel mondo reale entro i tempi proposti e registrare successivamente nell'app i dati effettivi. Non deve eseguire pagamenti, acquisti o investimenti in automatico.

**Stato reale:** il client inserisce questa istruzione nel prompt dell'AI, ma non esiste ancora un flusso strutturato che salvi una proposta, mostri pulsanti distinti per le tre scelte, registri l'accettazione, imposti una scadenza, ricordi l'impegno e colleghi l'esito a una nuova attività o ai movimenti. La funzione «Accetta» non è quindi ancora implementata come funzione applicativa.

## 5. Crediti AI e modello commerciale

Il gioco base è completamente gratuito per tutti: registrazione, accesso, partite e tutte le funzioni competitive non richiedono abbonamento o acquisto.

Il modello commerciale riguarda esclusivamente l'Accademia AI, che è facoltativa. Il modello progettato è ibrido:
- uso dell'Accademia con crediti personali;
- eventuali abbonamenti con quantità di crediti incluse;
- acquisto di pacchetti di crediti aggiuntivi;
- saldo e storico individuali;
- crediti personali non trasferibili;
- ciascun utente sostiene il costo del proprio utilizzo AI, senza scaricarlo sugli altri partecipanti.

I prezzi discussi sono soltanto ipotesi di lavoro, non un listino approvato:
- Starter: 7,99 euro/mese o 79,90 euro/anno;
- Plus: 12,99 euro/mese o 129,90 euro/anno;
- Pro: 24,99 euro/mese o 249,90 euro/anno;
- Il gioco base: gratuito senza necessità di utilizzare l'AI.
- L'accesso all'Accademia AI e le relative quantità di crediti/prezzi sono da definire.

Le quantità di crediti, il prezzo del credito e il margine vanno stabiliti dopo aver misurato i costi reali del modello AI, i costi di pagamento, l'IVA e gli altri costi operativi.

**Stato tecnico reale:** nel branch di sviluppo esiste una migrazione SQL che prepara portafogli, richieste, registro movimenti, prenotazioni, addebiti e rimborsi. Non è stata applicata al database. La Edge Function attiva non è ancora collegata a queste funzioni. Non risultano implementati acquisti, abbonamenti, webhook di pagamento, pagina saldo o storico crediti. Nessun pagamento reale è attivo.

## 6. Dati, privacy e sicurezza

- Supabase Auth gestisce gli account.
- Le tabelle di gioco hanno Row Level Security.
- I partecipanti possono leggere i dati della propria partita secondo le policy.
- Il contesto inviato all'AI è composto dal codice client con dati del giocatore e viene trasmesso alla Edge Function.
- La chiave OpenAI deve restare esclusivamente nei segreti server della Edge Function.
- La Service Role Key, se necessaria per operazioni server, deve restare esclusivamente lato server.
- Le idee e i messaggi privati dell'Accademia non devono essere visibili agli altri concorrenti.

Da completare prima di un rilascio pubblico: verifica completa delle policy RLS, protezione delle transizioni di stato, gestione dei duplicati e dei retry, limiti anti-abuso, log tecnici senza contenuti sensibili, conservazione/cancellazione dei dati, informativa privacy e termini del servizio.

## 7. Stato tecnico verificato al 27 dicembre 2026

### Già presente nel branch di sviluppo
- applicazione web in un unico file HTML;
- account, nickname e Supabase Auth (il nuovo flusso passwordless email+nickname è in sviluppo);
- assegnazione automatica alle partite con massimo 100 membri (migrazione e client nel branch di sviluppo);
- dashboard e riepiloghi economici;
- registrazione attività e movimenti;
- maturazione giornaliera dei ricavi/costi ricorrenti via funzione SQL;
- partecipazioni e offerte bilaterali sulle quote;
- partnership con proposta/accettazione/rifiuto;
- grafici mensili e punteggio provvisorio;
- sezione Accademia AI che invoca la Edge Function;
- documentazione tecnica iniziale dei crediti AI.

### Database collegato
La verifica delle tabelle ha rilevato le tabelle di gioco `pi_games`, `pi_game_members`, `pi_activities`, `pi_transactions`, `pi_share_offers`, `pi_partnerships`, `pi_activity_shares` e i profili. La funzione Edge `super-function` risulta attiva. Le tabelle `pi_ai_wallets`, `pi_ai_requests` e `pi_ai_credit_ledger` non risultavano presenti al momento del controllo.

### Non ancora completato
- flusso applicativo strutturato delle proposte AI e dell'accettazione;
- salvataggio della cronologia chat AI;
- crediti AI end-to-end e tariffazione basata sui consumi effettivi;
- pagamenti, abbonamenti, ricariche e webhook;
- pagina personale per saldo e consumi AI;
- gestione amministrativa delle partite e moderazione;
- notifiche e promemoria;
- esportazione completa dei dati cloud e ripristino;
- chiusura partita e proclamazione ufficiale del vincitore;
- test automatici funzionali e di sicurezza, oltre al controllo sintattico.

### Limitazioni e difetti da correggere
1. I comandi di reset e l'esportazione presenti nella pagina agiscono sullo stato locale del browser, non costituiscono ancora strumenti completi per cancellare/esportare i dati cloud. Non vanno presentati agli utenti come reset della partita online.
2. La conversazione AI è visualizzata solo nella pagina corrente: non viene salvata come cronologia persistente.
3. Il pulsante di avanzamento giorno dipende dalle autorizzazioni del proprietario; la UI dovrebbe indicarlo e bloccare l'azione agli altri.
4. La logica di punteggio è calcolata nel browser e non è ancora un risultato ufficiale verificato lato server.
5. Le offerte di quote non hanno escrow né verifica di fondi virtuali sufficienti; il prezzo mancante può essere interpretato come zero nella funzione di accettazione.
6. La partnership non ripartisce automaticamente i ricavi.
7. L'app non dispone ancora di un controllo affidabile contro attività duplicate: il divieto è scritto nel regolamento ma non verificato dal sistema.
8. Il flusso AI non è ancora protetto da limiti di spesa/crediti; il consumo API può quindi generare costi al proprietario del servizio.

## 8. Pubblicazione e stato dei rami

- Branch di lavoro: `sviluppo-accademia-ai`.
- Pull request #1 verso `main`: aperta e in bozza; non è stata unita.
- `main` contiene una versione precedente e più ridotta dell'interfaccia.
- Il workflow di GitHub Pages presente nel repository è configurato per il branch `sviluppo-supabase`, non per `sviluppo-accademia-ai`. Non va cambiato alla cieca perché Pages potrebbe pubblicare sul dominio principale.
- Il controllo automatico GitHub Actions per la sintassi sul branch di sviluppo risultava completato con esito positivo al controllo del 27 dicembre 2026.
- Il database di produzione e la Edge Function attiva non sono stati modificati durante questa revisione.

## 9. Piano di completamento raccomandato

### Priorità 1 — affidabilità del gioco
- applicare e testare la migrazione di assegnazione automatica sul database di test prima del rilascio;
- spostare sul server i calcoli ufficiali di punteggio e classifica;
- rendere atomico l'avanzamento del giorno e la maturazione dei ricavi;
- chiarire i permessi di proprietario e partecipanti;
- impedire offerte non valide e definire il comportamento del prezzo e della liquidità virtuale;
- definire se e come una partnership può produrre flussi economici;
- correggere reset ed esportazione per distinguere chiaramente locale e cloud.

### Priorità 2 — Accademia AI
- concordare il formato strutturato delle proposte;
- salvare le proposte e le scelte del giocatore;
- implementare l'impegno «Accetta», le scadenze e il successivo rendiconto;
- salvare la cronologia privata della chat;
- collegare i crediti con prenotazione server-side, addebito effettivo, rimborso e storico;
- testare errori, richieste duplicate e richieste simultanee.

### Priorità 3 — commercializzazione
- misurare il costo reale per richiesta e fissare il listino definitivo;
- integrare un fornitore di pagamento e webhook idempotenti;
- implementare abbonamenti e ricariche;
- predisporre informativa privacy, termini, assistenza e procedure di cancellazione;
- verificare il prodotto su desktop e smartphone;
- creare un ambiente di test e un rilascio graduale internazionale.

## 10. Decisioni di prodotto ancora da confermare

Questi punti sono lasciati volutamente aperti per una revisione consapevole:
- la formula definitiva del punteggio e il trattamento dei flussi negativi;
- se il proprietario può avanzare da solo il giorno o se serve una conferma di tutti;
- se la liquidità virtuale può andare sotto zero;
- se un'offerta di acquisto deve essere indirizzata sempre al proprietario legale o al titolare effettivo della quota;
- se le partnership devono avere percentuali economiche o restare accordi non contabili;
- durata e gestione degli impegni AI accettati;
- listino, quantità crediti e limiti dei piani.

---

**Principio di rilascio:** nessuna funzione viene considerata pronta per il pubblico soltanto perché compare nell'interfaccia o nel regolamento. Deve essere implementata, protetta, testata e verificata nell'ambiente corretto.
