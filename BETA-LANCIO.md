# CAPITAL FORGE — snapshot beta privata
**27 dicembre 2026 — versione installabile, chiusa fino all'ordine del proprietario.**

- App beta privata: https://capital-forge-beta.normalboot8.chatgpt.site/
- Anteprima dimostrativa separata: https://capital-forge-anteprima.normalboot8.chatgpt.site/
- Ramo GitHub: beta-privata-10
- Il progetto Supabase beta è separato dal precedente. Non eseguire le migrazioni sul database pubblico.
- La spesa API autorizzata è **zero**. La finestra temporale del server è vuota. Nessuna ricerca a pagamento è programmata.

## Ricostruzione e installazione
Richiede Node.js 22+ per la build. Aprire questa cartella in Visual Studio Code, quindi:
```sh
node build-beta.mjs
node --test tests/*.test.mjs
```
Il risultato è in dist/. Caricare tutta la cartella dist su un hosting HTTPS (Cloudflare Pages, impostando build command `node build-beta.mjs`, build output `dist`) o mantenere il sito beta privato. Non è un APK o un IPA: è una PWA online, senza cache dei dati finanziari. Da Chrome su Android usare Installa app/Aggiungi alla schermata Home; da Safari su iPhone Condividi > Aggiungi alla schermata Home. Il sito beta è owner-only fino a una futura condivisione autorizzata. L'installazione su dispositivi reali va collaudata.
L'immagine selezionata originale è in design/; WebP ottimizzato e icone vengono ricostruiti da app-assets.json.

## Regola opportunità
4 opportunità condivise ogni giorno per un gruppo beta di 10 concorrenti, 120 nei 30 giorni. L'arretrato si recupera durante il periodo, senza creare offerte prive di fonti. Il database impedisce pubblicazioni oltre il tetto cumulativo salvo recuperi individuali dovuti a perdita di mercato confermata. Priorità ai profili che hanno ricevuto meno offerte idonee; i criteri inviati alla ricerca sono paese/categoria/fascia capitale, senza dati identificativi. Tutti i concorrenti compatibili ricevono una scheda verificata. Una rinuncia personale resta conteggiata; una perdita indipendente dalla volontà documentata dall'operatore crea un recupero. Non sono garantiti guadagni, 4 nuove offerte verificabili ogni giorno, né pari esiti economici. Le quote sono obiettivi e limiti, non promesse.
Le lezioni si riferiscono a opportunità assegnate o domande esplicite; esclusione raccomandazioni azioni/ETF/obbligazioni/titoli di Stato.

## Database e Edge Functions
Nel solo nuovo database:
1. `supabase/drafts/isolated-beta.sql` (schema già applicato)
2. `supabase/drafts/academy-activation.sql` (già applicato)
3. `supabase/drafts/verification.sql` (test transazionale, da autorizzare ed eseguire PRIMA del lancio; non ripetere una migrazione già applicata).
4. Funzioni distribuite: `beta-tutor` entrypoint tutor.mjs, `opportunity-research` entrypoint research.mjs. Le rispettive cartelle contengono anche index.ts come avvio per CLI. Il tutor verifica il JWT e l'utente con Auth; ricerca controlla un token amministrativo forte. Nessun segreto nel frontend.
5. Il marketplace di quote/partnership resta in sola lettura in attesa di collaudo dei trasferimenti. Nessun pagamento o investimento viene eseguito dall'app.

## Checklist al momento del lancio (NON eseguire oggi)
- Il proprietario comunica la data e i dieci indirizzi di invito. Inserire inviti nelle 10 posizioni private e finestra di 30 giorni, in Europe/Rome; allineare preferibilmente l'inizio alla mezzanotte locale per la quota di 30 giornate.
- Configurare SMTP personalizzato in Supabase Auth per conferma email e recupero password. Impostare Site URL e Redirect URLs sul link effettivo del beta. Non aggiungere i tester al team amministrativo.
- Condividere il sito beta SOLO con i dieci indirizzi autorizzati (accesso visitatore, non editor). In alternativa distribuire dist/ in Cloudflare Pages separato, non sostituire il sito pubblico.
- Completare il test transazionale con identità sintetiche e rollback e il collaudo reale su due identità, smartphone e desktop. Verificare che un estraneo sia rifiutato, nessun accesso incrociato, contatore 10, reset, quote 4/8/12, recupero, fonti, mobile e installabilità. Le verifiche qui effettuate sono 44 test offline; la prova transazionale remota in precedenza è stata rifiutata, non considerarla superata.
- Visionare informativa privacy e regolamento; per il lancio commerciale richiedere revisione professionale. 
- Soltanto dopo autorizzazione economica del proprietario, usare un progetto API OpenAI dedicato e configurare un limite di spesa enforced e avvisi (il limite remoto può avere ritardo). Abilitare solo il modello GPT-5.4 mini; usare chiave limitata al servizio e impostare il budget in USD tenendo conto di cambio, eventuale imposta e margine. Non confondere ChatGPT Plus con fatturazione API.
- Inserire i segreti direttamente in Supabase, Edge Functions > Secrets, nel SOLO progetto beta:
  - OPENAI_API_KEY (chiave dedicata, mai in chat)
  - CF_BETA_SITE_ORIGIN (origine esatta senza slash finale: https://capital-forge-beta.normalboot8.chatgpt.site se questo resta il sito)
  - CF_OPPORTUNITY_ADMIN_TOKEN (random robusto di almeno 32 caratteri, privato)
  - CF_ACADEMY_LIVE = approved, solo con autorizzazione scritta e collaudo.
- Amministratore imposta nel database (solo dopo approvazione, non usare importi esempio come autorizzazione): cf_academy_private.settings.enabled=true e budget_microusd=budget USD autorizzato x 1.000.000. Oggi disabled e 0. Il codice prenota un margine prima della chiamata e riconcilia i consumi noti; timeout mantiene la riserva. Prezzo stimato dal modello fisso; se tariffe cambiano, aggiornare i coefficienti SQL prima del lancio. Un limite non è garanzia assoluta della fattura del provider; verificare anche la soglia provider.
- Testare una domanda su utente autorizzato, verificare saldo e costi effettivi. Le domande standard non navigano sul web; se servono informazioni attuali o norme il tutor deve dichiarare che non può verificarle. Le ricerche di opportunità interrogano il web, acquisiscono citazioni e creano BOZZE. La revisione delle fonti primarie e la pubblicazione sono un passaggio umano necessario prima di presentarle come disponibili.
- Per automatizzare la raccolta: predisporre Cron + pg_net tramite `supabase/drafts/cron-launch-template.sql` dopo verifica del piano gratuito e deposito del token nel Vault. NON è stato avviato. Il job controlla data, budget, coda bozze e profili, fino a 8 tentativi al giorno per recuperare arretrati. Il budget globale può fermare le ricerche; nessuna falsa scheda. Revisione manuale attraverso endpoint action=publish (vedi opportunity-core.mjs per campi), action=review_market e action=confirm_market_loss. Una azione di pubblicazione non esegue un acquisto.
- Interruzione: prima settings.enabled=false, poi rimuovere CF_ACADEMY_LIVE/chiave se necessario e disattivare job Cron. Nessuna nuova chiamata al provider dopo il blocco, salvo richieste già in corso.

## Valutazione spese
30 giorni, 3000 domande standard e 120 ricerche condivise: nelle ipotesi precedenti, circa 21,68–26,16 EUR IVA ipotetica inclusa. Tentativi non riusciti, riverifiche, token effettivi, imposte e cambio possono aumentare il costo; budget proposto 40 EUR non autorizzato. Revisione umana, eventuali domini o consulenze non inclusi. Nessun acquisto eseguito.
Tariffe: https://developers.openai.com/api/docs/pricing ; https://openai.com/index/introducing-gpt-5-4-mini-and-nano/
Guida: https://help.openai.com/en/articles/9186755-managing-projects-in-the-api-platform ; https://supabase.com/docs/guides/functions/secrets ; https://supabase.com/docs/guides/auth/auth-smtp
