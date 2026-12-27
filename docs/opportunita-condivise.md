# Registro delle opportunità condivise — specifica di sviluppo

Stato: progettazione; nessuna modifica al database di produzione. Il motore attuale non effettua ricerca web; un'opportunità non deve essere presentata come disponibile senza riscontro.

## Scheda verificata
- Identificativo stabile e deduplicazione tramite fonte/identificativo dell'annuncio, titolo, categoria, ambito geografico, valuta, capitale minimo e costi.
- Fonte primaria effettivamente consultata, link esatto, data e ora della verifica; altre fonti per norme e approfondimento. Non inventare dati mancanti.
- Piano di sviluppo: fasi, tempi, risorse, vincoli e indicatori di avanzamento.
- Scenari favorevole, intermedio e sfavorevole; ipotesi e orizzonte espliciti, flussi, costi, perdite possibili, rischio motivato, assenza di garanzie.
- Lezione economico-finanziaria specifica, link verificabili per approfondire e spiegazione dei limiti.
- Stato del mercato distinto dallo stato personale: disponibile, da riverificare, scaduta. Conservare motivo, data e fonte di ogni cambio.

## Distribuzione
Una campagna/opportunità imprenditoriale viene salvata una sola volta e mostrata in una stessa partita a tutti i concorrenti che soddisfano i requisiti oggettivi, senza esclusiva e senza trasmettere il profilo dei concorrenti agli altri. Le condizioni possono includere interesse dichiarato, area, capitale minimo autodichiarato, termini dell'offerta. Per strumenti finanziari la mera selezione tecnica non è idoneità professionale; non fornire raccomandazioni personalizzate o effettuare operazioni fino a specifica verifica legale. L'Accademia è informativa e formativa.

## Stati individuali
- Proposta: visualizzabile se il concorrente è compatibile.
- Rifiutata: archiviata, mai riproposta allo stesso concorrente.
- Standby: massimo sette giorni; non riserva la disponibilità. Alla scadenza, ricalcolare la disponibilità.
- Accettata: intenzione, non acquistata; non riduce la disponibilità del mercato.
- Realizzata: il concorrente dichiara di aver eseguito l'operazione reale e la registra; non è una verifica indipendente della proprietà.
- Se il mercato è verificato esaurito, tutti i destinatari non beneficiari vedono Scaduta e una notifica di indisponibilità; chi ha rifiutato conserva lo stato personale e l'archivio, senza riproposta. I beneficiari conservano lo storico. Le lezioni restano consultabili.
- Non dichiarare esaurita un'offerta per una mera accettazione o per una dichiarazione non corroborata. In assenza di una verifica aggiornata, mostrare Da riverificare. Se l'offerta è ancora accessibile, non interrompere la condivisione.

## Architettura da implementare e collaudare
1. Ricerca pubblica separata dai dati privati: endpoint server con web search e citazioni verificate del provider, budget di chiamate, controllo fonte originaria e data. Nessuna credenziale, nickname, cronologia privata o patrimonio del singolo nella ricerca web.
2. Catalogo per partita e tabella delle verifiche mercato (sole scritture server autorizzate); tabella destinatari e stati per giocatore; consensi/interessi minimi gestiti privatamente; scadenze lato server e notifiche idempotenti. RLS su ogni tabella, nessun accesso da parte di anon. Accesso ai contenuti condivisi solo se l'assegnazione al destinatario è autorizzata; gli altri dati privati rimangono inaccessibili.
3. Task di distribuzione/revisione lato server, aggiornamenti transazionali e deduplicazione; nessun esaurimento fittizio, nessuna prenotazione o pagamento automatico. Tracciare le fonti e lo storico per audit.
4. UI Accademia: scheda condivisa, stato mercato/data verifica, azioni individuali, piano, scenari, lezione, link cliccabili, storico e notifiche. Non condividere chat o dati di altri partecipanti.
5. Budget: generare e verificare una scheda una volta, non fare una chiamata AI per ciascun destinatario. Decidere prima dell'attivazione come finanziare ricerca comune e accesso premium; non addebitare crediti a giocatori all'insaputa.
6. Test minimi: due profili idonei ricevono la stessa scheda, uno non idoneo non la vede, standby e rifiuto non bloccano altri, accettazione non esaurisce, esaurimento verificato aggiorna tutti i non beneficiari, beneficiari conservano storico, fonte non verificata non produce opportunità disponibile, RLS impedisce letture o modifiche altrui; nessun dato privato nelle query pubbliche.

Riferimenti tecnici e regolamentari per revisione:
- https://developers.openai.com/api/docs/guides/tools-web-search
- https://www.esma.europa.eu/press-news/esma-news/esma-provides-guidance-firms-using-artificial-intelligence-investment-services
- https://www.esma.europa.eu/sites/default/files/2025-03/ESMA_Warning_on_the_use_of_AI_-_EN.pdf

Prima del lancio, verificare la qualificazione giuridica del servizio e le modalità di elaborazione dei dati con professionisti qualificati. Questa specifica non certifica conformità.
