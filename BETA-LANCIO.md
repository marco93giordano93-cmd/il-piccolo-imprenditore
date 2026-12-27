# CAPITAL FORGE — Beta privata
## Stato
- Progetto Supabase separato, piano gratuito, regione UE.
- Schema installato: lista inviti di 10 posti, finestra di accesso chiusa per default, partita unica, movimenti effettivi, RLS, opportunità con revisione e quota giornaliera.
- Ramo collegato al nuovo progetto mediante chiave publishable, nessuna chiave segreta nel client.
- Tutor in modalità dimostrativa, non abilitato nel client; nessuna generazione AI a pagamento.
- Il sito pubblico non è stato modificato.
- I test offline passano (36); il test SQL con identità sintetiche è stato rifiutato, deve essere autorizzato e superato prima della distribuzione.
## Checklist prima del lancio
1. Confermare 10 partecipanti, data/ora Europe/Rome e 30 giorni di beta; iscrivere solo le email autorizzate tramite operazioni amministrative.
2. Configurare il servizio SMTP con mittente verificato, URL di redirect e recupero password. Non aggiungere i tester al team Supabase.
3. Eseguire il collaudo SQL reversibile e i test di registrazione, login e isolamento tra utenti. Nessun dato di test permanente.
4. Verificare sito beta separato, mobile/desktop e aggiornamenti. L'anteprima dimostrativa non è il servizio beta.
5. Previa approvazione economica, configurare progetto API dedicato con limite di spesa enforced, chiave server, limite per richiesta, blocco globale e registrazione consumi; testare il tutor reale e il processo di ricerca/revisione. Non ripubblicare opportunità non verificabili; gli utenti non ricevono raccomandazioni di titoli.
6. Rivedere informativa privacy, termini, gestione cancellazione dati e natura educativa, con professionista se necessario prima del pubblico.
7. Definire la finestra nella tabella cf_beta_private.launch soltanto su ordine del proprietario, verificare gli inviti e dare il link ai partecipanti.
## Costi stimati (30 giorni, 10 tester)
3000 domande standard da 2500 token input e 700 output; 300 ricerche condivise da 2–4 chiamate web, 8000–16000 input e 1500–3000 output, modello GPT-5.4 mini (0.75 USD/M input, 4.50 USD/M output, web search 0.01 USD/chiamata più token).
Domande $15.075 + ricerche $9.825–19.65 = $24.90–34.725. Cambio BCE 24/12/2026 1.0695 USD/EUR: 23.28–32.47 EUR prima di eventuale IVA; con ipotesi IVA 22% 28.40–39.61 EUR. Budget prudenziale €50, non autorizzato. Ricerche aggiuntive, verifica di fonti e domande con ricerca possono aumentare le spese; nessun costo API oggi. Costi di revisione umana/consulenza ed eventuale dominio non inclusi.
Fonti: https://openai.com/index/introducing-gpt-5-4-mini-and-nano/ ; https://developers.openai.com/api/docs/pricing ; https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.it.html
