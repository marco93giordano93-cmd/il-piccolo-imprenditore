# Aggiornamento Supabase

Per attivare le nuove funzioni del ramo `sviluppo-accademia-ai`:

1. Aprire il progetto Supabase e scegliere **SQL Editor**.
2. Aprire su GitHub il file `supabase/AGGIORNAMENTO_COMPLETO_20261227.sql`.
3. Copiare tutto il contenuto e incollarlo in una nuova query SQL.
4. Premere **Run** una sola volta.
5. Verificare che Supabase termini senza errori.

Lo script è incrementale: aggiunge le nuove colonne, tabelle, policy e funzioni senza cancellare i movimenti esistenti. Non eseguire anche i singoli file dentro `supabase/migrations` se è già stato eseguito lo script completo.

## Funzioni attivate

- Lettura dei nickname tra partecipanti della stessa partita.
- Maturazione giornaliera dei flussi ricorrenti.
- Ripartizione dei flussi in base alle quote possedute.
- Mercato quote in entrambe le direzioni, con trasferimento della proprietà e registrazione del prezzo.
- Valore dichiarato degli asset per il calcolo della ricchezza.

## Ancora da completare

L'accettazione degli affari proposti dall'Accademia AI richiede l'aggiornamento della Edge Function `super-function`. Il suo sorgente non è attualmente presente nel repository; non sostituire la funzione esistente finché non viene recuperato e verificato il codice.
