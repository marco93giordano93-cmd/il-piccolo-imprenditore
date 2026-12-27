# Capital Forge — Beta release gate (27 dicembre 2026)

## Stato: NON PRONTO ALLA PUBBLICAZIONE

La branch `sviluppo-accademia-ai` contiene la nuova interfaccia dark e i settori di investimento ampliati. La branch `main` resta invariata fino al superamento dei controlli.

## Bloccanti confermati (verifica database 27/12/2026)
- [x] Installata RPC `pi_assign_game` e verificati permessi anon/auth; manca test end-to-end con utenti reali. Implementare e testare RPC `pi_assign_game` con autenticazione, email verificata, idempotenza, limite 100 utenti e protezione dalla concorrenza.
- [x] Creati archivio, profili e decisioni con RLS; testati permessi e feed vuoto senza identità. Mancano dati verificati e test end-to-end. Implementare e testare archivio `pi_opportunity_profiles` e RPC `pi_opportunity_refresh`, `pi_opportunity_feed`, `pi_opportunity_decide`, rispettando RLS e privacy.
- [ ] Valutare e correggere avvisi Supabase Security Advisor su funzioni SECURITY DEFINER accessibili via API; non revocare indiscriminatamente funzioni necessarie alle policy RLS.
- [ ] Verificare registrazione, conferma email, login, reset password, assegnazione e uscita con almeno due account distinti.
- [ ] Testare avanzamento giornate, transazioni, quote, classifiche, dati separati e mobile.
- [ ] Validare fonti, disponibilità e rischi delle opportunità: nessuna opportunità inventata, nessuna promessa di rendimento.
- [x] Bloccata l'invocazione dell'AI a pagamento nell'interfaccia di sviluppo. Resta da controllare il servizio Edge Function direttamente e i limiti di consumo prima di riattivarla.
- [ ] Test di sicurezza e performance prima di rendere pubblica la beta.
- [ ] Verificare dominio e configurazione di GitHub Pages; solo dopo approvazione dei gate effettuare merge in main.

## Regole di lavoro
Nessun pagamento o attivazione di servizi a pagamento. Nessuna cancellazione di dati dei giocatori. Nessuna esposizione di chiavi segrete. Ogni verifica va riportata con esito e data. Il timer di avanzamento deve misurare eventi di lavoro effettivi, non mostrare una percentuale stimata spacciata per misurazione.

## Risultati verificati 27/12/2026
- Migration Supabase `capital_forge_beta_auto_assignment`: riuscita. Assegnazione serializzata con advisory lock; limite 100; email verificata; partita esistente conservata.
- Migration Supabase `capital_forge_beta_opportunity_archive`: riuscita. 3 nuove tabelle, RLS, RPC feed/refresh/decide; 0 opportunità pubblicate (nessuna fonte inventata).
- Migration Supabase `capital_forge_beta_restrict_legacy_rpc`: riuscita; accesso ai vecchi ingressi tramite codice revocato.
- Verifica SQL: 4 RPC nuove non eseguibili da anon, eseguibili da authenticated.
- Verifica SQL con ruolo authenticated senza identità: feed vuoto, refresh false.
- Il consulente AI frontend è sospeso per evitare consumi a pagamento non autorizzati; la Edge Function non è stata eliminata né modificata.
- Security Advisor: rimangono avvisi per SECURITY DEFINER necessarie ad alcune operazioni e password leaked protection disattivata; non dichiarare sicurezza completa.
- Non eseguiti: registrazione reale, conferma email, 100 accessi concorrenti, test browser mobile, test finanziari end-to-end, verifiche disponibilità fonti.
