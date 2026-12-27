# Crediti personali dell'Accademia AI

## Modello commerciale concordato

Il modello previsto è ibrido: abbonamento + crediti a consumo. Ogni giocatore sostiene esclusivamente i costi della propria Accademia AI. I crediti sono personali e non trasferibili.

Listino discusso in via provvisoria (non ancora definitivo):
- Free: gratuito, con accesso AI limitato.
- Starter: €7,99/mese oppure €79,90/anno.
- Plus: €12,99/mese oppure €129,90/anno.
- Pro: €24,99/mese oppure €249,90/anno.

I piani potranno includere quantità differenti di crediti; i pacchetti extra saranno acquistabili separatamente. Non è previsto AI illimitato. Quantità incluse, dimensione dei pacchetti e costo per credito restano da definire dopo misurazioni reali dei consumi e dei costi.

## Regole tecniche

1. Il saldo è mantenuto sul server e non è modificabile dal client.
2. Ogni utente ha un portafoglio individuale.
3. Prima della chiamata al modello, il server prenota una quantità massima di crediti.
4. A risposta completata, il server calcola il consumo effettivo dai dati di utilizzo restituiti dal provider e addebita il valore effettivo.
5. La quota prenotata ma non consumata viene restituita.
6. Se la richiesta fallisce, la prenotazione viene rimborsata integralmente.
7. Ogni richiesta ha un identificativo idempotente: ripetizioni o retry non devono causare doppi addebiti.
8. Acquisti e ricariche vengono accreditati solo dopo conferma server-side del pagamento da parte del provider.
9. Lo storico è consultabile dal solo proprietario del portafoglio.
10. I crediti non sono trasferibili tra giocatori e non alterano il punteggio della partita.

## Separazione contabile

Tenere distinti:
- prezzo pagato dall'utente per abbonamento o pacchetto;
- crediti assegnati all'utente;
- consumo AI effettivo valorizzato secondo il modello e le tariffe applicabili;
- costi di pagamento, IVA e altri costi operativi;
- margine netto del servizio.

Il listino e i quantitativi di crediti non devono essere resi definitivi prima di aver misurato i consumi reali.

## Stato implementazione

La migrazione SQL iniziale aggiunge portafogli, richieste, registro movimenti e funzioni server-side per prenotazione, rimborso e accredito idempotente. La migrazione è nel ramo di sviluppo e non è stata applicata al database di produzione. La funzione AI online non è stata modificata né ridistribuita.

## Prossime attività

- Validare la migrazione su un ambiente di test.
- Integrare le funzioni RPC nella Edge Function, mantenendo la verifica dell'identità utente.
- Usare i token effettivi restituiti dall'API per calcolare il consumo, con tariffe configurabili e aggiornabili.
- Mostrare saldo e storico nell'area Accademia AI.
- Integrare un provider pagamenti e accreditare solo webhook verificati.
- Eseguire test di saldo insufficiente, richieste simultanee, retry, errori del modello, rimborsi e webhook duplicati.

## Aggiornamento: contabilità verificabile prima dell'integrazione

- La prenotazione, la finalizzazione e l'accredito acquisiscono il lock sul portafoglio nello stesso ordine. Il controllo della chiave di pagamento avviene dopo il lock, evitando che un acquisto ripetuto sullo stesso portafoglio tenti un secondo accredito.
- `supabase/functions/super-function/credit-accounting.mjs` contiene funzioni pure per contabilizzare i token in ingresso (inclusi i token in cache) e in uscita, arrotondare in modo intero, calcolare la prenotazione massima e restituire la parte inutilizzata.
- Le tariffe in crediti per milione di token e il costo del provider in microunità monetarie per milione di token sono due configurazioni distinte. Non sono ancora state selezionate tariffe commerciali o del provider; i valori usati nei test sono sintetici.
- Test locali senza API: `node --test tests/ai-credit-accounting.test.mjs` (9 casi superati).
- Test SQL predisposti: `psql "$TEST_DATABASE_URL" -v ON_ERROR_STOP=1 -f tests/ai-credits-db.sql`, esclusivamente su un database Supabase di test dopo applicazione della migrazione. Non ancora eseguiti: occorre una vera istanza di test. Non usare il database di produzione.
- Prima della pubblicazione, verificare anche la concorrenza da due connessioni: prenotazioni simultanee con saldo appena sufficiente; retry di una richiesta mentre viene finalizzata; conferme contemporanee dello stesso pagamento per lo stesso utente e per due utenti diversi. Verificare assenza di deadlock, addebiti duplicati e saldi negativi. L'indice univoco sul riferimento del pagamento impedisce due accrediti tra utenti diversi.
- La Edge Function attuale **non usa ancora** il nuovo calcolo né le RPC. Non distribuire o attivare pagamenti. L'integrazione dovrà usare tariffe server-side validate, identificativi di richiesta idempotenti dal client, dati di utilizzo del provider, persistenza separata dei costi, e un meccanismo per recuperare prenotazioni rimaste sospese dopo timeout/interruzioni. Una richiesta duplicata non deve avviare un'ulteriore chiamata AI.
