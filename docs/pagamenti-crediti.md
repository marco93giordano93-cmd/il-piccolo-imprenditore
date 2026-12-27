# Pagamenti e crediti Accademia AI — progettazione multi-provider

Stato: proposta tecnica, checkout reale non attivo. Il gioco rimane gratuito. Crediti AI personali, non denaro reale investibile, non trasferibili tra concorrenti; saldo separato dal patrimonio del gioco.

## Metodi da offrire
- Stripe Checkout come primo provider: carte di credito/debito e prepagate compatibili (Visa, Mastercard, American Express), Apple Pay, Google Pay, Link, PayPal quando disponibile per il soggetto commerciale registrato e abilitato. Ulteriori metodi secondo paese, valuta, dispositivo, tipo di acquisto e contratto con il provider.
- Skrill Quick Checkout come integrazione indipendente, subordinata all'approvazione del conto merchant e alla compatibilità del prodotto.
- In base al mercato, SEPA, Bancontact, iDEAL/Wero, altri metodi locali abilitati. Non pubblicizzare un metodo non effettivamente attivo. Nessuna opzione di credito/rateizzazione prevista di default per acquistare crediti AI.
- PayPal diretto come alternativa qualora non sia disponibile nel checkout principale; evitare di addebitare due volte lo stesso ordine.

## Flusso
1. Catalogo server di pacchetti e abbonamenti; prezzo/valuta/crediti definiti sul backend, controllo di disponibilità e condizioni visibili prima di pagare. Prezzi finali da approvare.
2. Utente autenticato seleziona un pacchetto e metodo. Server crea un solo ordine univoco collegato al proprietario e una sessione presso il provider. Nessun dato di carta raccolto direttamente da Capital Forge.
3. Il checkout del provider raccoglie i dati di pagamento e gestisce l'autenticazione. Il ritorno al sito mostra lo stato dell'ordine, non accredita.
4. Webhook server verificato dal provider e recupero dello stato effettivo: importo, valuta, ordine e pagamento devono corrispondere. Accreditamento una sola volta tramite operazione transazionale sul libro mastro dei crediti. Pagamento pendente non accredita; fallito o annullato non accredita; gestire rimborsi e storni senza cancellare la storia. Chiavi segrete sul server; RLS per ordine, saldo e storico personali.
5. Abbonamenti: metodo compatibile con ricorrenza, importo e periodicità dichiarati, rinnovo esplicito, gestione annullamento, accredito per periodo solo a fattura effettivamente saldata. Ricarica automatica facoltativa con consenso e limite; mai automatica per default.
6. Crediti AI: costo visibile prima della richiesta quando preventivabile, limiti di consumo e registro transazioni; nessun saldo negativo o costo addebitato ad altri concorrenti; test prima dell'attivazione.
7. Test sandbox: successo, fallimento, pagamento ritardato, webhook ripetuto e falsificato, importo/valuta non corrispondenti, rimborsi, rinnovi, annullamento, autorizzazioni tra utenti. Passaggio a produzione solo dopo approvazione del titolare, condizioni commerciali e controllo fiscale/legale.

## Riferimenti ufficiali
- https://docs.stripe.com/checkout/fulfillment
- https://stripe.com/en-it/payments/Payment-methods
- https://stripe.com/en-it/payment-method/paypal
- https://www.skrill.com/fileadmin/content/pdf/Skrill_Quick_Checkout_Guide_v11.pdf

Per avviare: definire entità commerciale, conto merchant, listino, mercati/currency e condizioni di utilizzo; confrontare costi effettivi prima della scelta. Non inserire segreti o credenziali nel repository.
