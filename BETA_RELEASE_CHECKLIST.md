# Capital Forge — Beta release gate (27 dicembre 2026)

## Stato: NON PRONTO ALLA PUBBLICAZIONE

La branch `sviluppo-accademia-ai` contiene la nuova interfaccia dark e i settori di investimento ampliati. La branch `main` resta invariata fino al superamento dei controlli.

## Bloccanti confermati (verifica database 27/12/2026)
- [ ] Implementare e testare RPC `pi_assign_game` con autenticazione, email verificata, idempotenza, limite 100 utenti e protezione dalla concorrenza.
- [ ] Implementare e testare archivio `pi_opportunity_profiles` e RPC `pi_opportunity_refresh`, `pi_opportunity_feed`, `pi_opportunity_decide`, rispettando RLS e privacy.
- [ ] Valutare e correggere avvisi Supabase Security Advisor su funzioni SECURITY DEFINER accessibili via API; non revocare indiscriminatamente funzioni necessarie alle policy RLS.
- [ ] Verificare registrazione, conferma email, login, reset password, assegnazione e uscita con almeno due account distinti.
- [ ] Testare avanzamento giornate, transazioni, quote, classifiche, dati separati e mobile.
- [ ] Validare fonti, disponibilità e rischi delle opportunità: nessuna opportunità inventata, nessuna promessa di rendimento.
- [ ] Verificare che l'Accademia AI non generi consumi API non autorizzati; lasciare disattivate funzioni a consumo se non controllabili.
- [ ] Test di sicurezza e performance prima di rendere pubblica la beta.
- [ ] Verificare dominio e configurazione di GitHub Pages; solo dopo approvazione dei gate effettuare merge in main.

## Regole di lavoro
Nessun pagamento o attivazione di servizi a pagamento. Nessuna cancellazione di dati dei giocatori. Nessuna esposizione di chiavi segrete. Ogni verifica va riportata con esito e data. Il timer di avanzamento deve misurare eventi di lavoro effettivi, non mostrare una percentuale stimata spacciata per misurazione.
