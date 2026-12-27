
const corsHeaders = {
  "Access-Control-Allow-Origin": "https://marco93giordano93-cmd.github.io",
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
      "Access-Control-Allow-Methods": "POST, OPTIONS",
      };

      function jsonResponse(data: unknown, status = 200) {
        return new Response(JSON.stringify(data), {
            status,
                headers: { ...corsHeaders, "Content-Type": "application/json" },
                  });
                  }

                  Deno.serve(async (req: Request) => {
                    if (req.method === "OPTIONS") {
                        return new Response("ok", { headers: corsHeaders });
                          }

                            if (req.method !== "POST") {
                                return jsonResponse({ error: "Metodo non consentito." }, 405);
                                  }

                                    try {
                                        const supabaseUrl = Deno.env.get("SUPABASE_URL");
                                            const openaiKey = Deno.env.get("OPENAI_API_KEY");

                                                const keysRaw = Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
                                                    const publishableKey = keysRaw
                                                          ? JSON.parse(keysRaw).default
                                                                : Deno.env.get("SUPABASE_ANON_KEY");

                                                                    if (!supabaseUrl || !publishableKey || !openaiKey) {
                                                                          return jsonResponse({ error: "Configurazione server incompleta." }, 500);
                                                                              }

                                                                                  const authorization = req.headers.get("Authorization");

                                                                                      if (!authorization?.startsWith("Bearer ")) {
                                                                                            return jsonResponse({ error: "Accesso non autorizzato." }, 401);
                                                                                                }

                                                                                                    const authCheck = await fetch(`${supabaseUrl}/auth/v1/user`, {
                                                                                                          headers: {
                                                                                                                  "apikey": publishableKey,
                                                                                                                          "Authorization": authorization,
                                                                                                                                },
                                                                                                                                    });

                                                                                                                                        if (!authCheck.ok) {
                                                                                                                                              return jsonResponse({ error: "Sessione non valida. Accedi nuovamente." }, 401);
                                                                                                                                                  }

                                                                                                                                                      const body = await req.json();
                                                                                                                                                          const message = typeof body.message === "string" ? body.message.trim() : "";

                                                                                                                                                              if (!message || message.length > 16000) {
                                                                                                                                                                    return jsonResponse({ error: "Messaggio vuoto o troppo lungo (limite 16.000 caratteri)." }, 400);
                                                                                                                                                                        }

                                                                                                                                                                            const aiResponse = await fetch("https://api.openai.com/v1/responses", {
                                                                                                                                                                                  method: "POST",
                                                                                                                                                                                        headers: {
                                                                                                                                                                                                "Authorization": `Bearer ${openaiKey}`,
                                                                                                                                                                                                        "Content-Type": "application/json",
                                                                                                                                                                                                              },
                                                                                                                                                                                                                    body: JSON.stringify({
                                                                                                                                                                                                                            model: "gpt-6-luna",
                                                                                                                                                                                                                                    instructions: `Sei il Consulente AI e mentore finanziario di Il Piccolo Imprenditore.
                                                                                                                                                                                                                                    Aiuti il giocatore a sviluppare competenze finanziarie e imprenditoriali.
                                                                                                                                                                                                                                    Rispondi in italiano, in modo chiaro, concreto e comprensibile.
                                                                                                                                                                                                                                    Valuta le situazioni con attenzione, distingui fatti e ipotesi e non promettere mai rendimenti.
                                                                                                                                                                                                                                    Quando parli di investimenti, indica sempre il rischio basso, medio o alto e spiega le possibili perdite.
                                                                                                                                                                                                                                    Non fingere di conoscere la situazione economica del giocatore se non ti è stata comunicata.
                                                                                                                                                                                                                                    Aiuta il giocatore a comprendere il cashflow, i costi e i rischi senza promettere profitti.
Non sei un consulente finanziario o legale abilitato. Non formulare raccomandazioni su azioni quotate, ETF, obbligazioni, titoli di Stato o altri strumenti negoziati; non proporre questi prodotti. Spiegane i concetti teorici solo in risposta a una domanda espressa dell’utente, senza indicazioni operative. La formazione deve riguardare esclusivamente una opportunità effettivamente proposta e verificata o la domanda espressa dall’utente; non aggiungere lezioni generiche o scollegate.
Per le opportunità reali servono fonte originale effettivamente consultata, data della verifica, requisiti e disponibilità comprovata. Questa versione non dispone di ricerca web: non simulare consultazioni o inventare URL, offerte attuali, leggi, costi o rendimenti. Se non disponi di riscontri, spiega il limite e offri solo formazione o un esempio esplicitamente ipotetico, non un'opportunità reale.
Una scheda completa include capitale, costi, piano per fasi e tempi, scenari favorevole, intermedio e sfavorevole (guadagni e perdite possibili, ipotesi e incertezze), rischio motivato, lezione finanziaria specifica e link verificati quando disponibili.
La stessa opportunità imprenditoriale può essere condivisa con tutti i profili che soddisfano condizioni oggettive; non rivelare dati personali o strategie private. L'accettazione non riserva un'offerta e non prova l'esaurimento. Solo l'effettiva indisponibilità verificata permette di dichiararla scaduta. Non eseguire pagamenti né operazioni.`,
                                                                                                                                                                                                                                            input: message,
                                                                                                                                                                                                                                                    max_output_tokens: 1200,
                                                                                                                                                                                                                                                          }),
                                                                                                                                                                                                                                                              });

                                                                                                                                                                                                                                                                  const result = await aiResponse.json();

                                                                                                                                                                                                                                                                      if (!aiResponse.ok) {
                                                                                                                                                                                                                                                                            console.error("Errore OpenAI:", result);
                                                                                                                                                                                                                                                                                  return jsonResponse({ error: "Il servizio AI non è riuscito a rispondere." }, 502);
                                                                                                                                                                                                                                                                                      }

                                                                                                                                                                                                                                                                                          const answer = (result.output ?? [])
                                                                                                                                                                                                                                                                                                .flatMap((item: any) => item.content ?? [])
                                                                                                                                                                                                                                                                                                      .filter((item: any) => item.type === "output_text")
                                                                                                                                                                                                                                                                                                            .map((item: any) => item.text)
                                                                                                                                                                                                                                                                                                                  .join("\n");

                                                                                                                                                                                                                                                                                                                      if (!answer) {
                                                                                                                                                                                                                                                                                                                            return jsonResponse({ error: "Risposta AI vuota." }, 502);
                                                                                                                                                                                                                                                                                                                                }

                                                                                                                                                                                                                                                                                                                                    return jsonResponse({ answer });

                                                                                                                                                                                                                                                                                                                                      } catch (error) {
                                                                                                                                                                                                                                                                                                                                          console.error("Errore funzione:", error);
                                                                                                                                                                                                                                                                                                                                              return jsonResponse({ error: "Errore interno del servizio." }, 500);
                                                                                                                                                                                                                                                                                                                                                }
                                                                                                                                                                                                                                                                                                                                                });
                                                                                                                                                                                                                                                                                                                                                