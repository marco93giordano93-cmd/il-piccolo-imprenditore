// Isolated beta endpoint, mock-only. No API billing or outbound AI calls.
// Activate CF_BETA_TUTOR_MODE=mock ONLY on a disposable beta project.
const allowed = Deno.env.get("CF_BETA_SITE_ORIGIN") || "";
const url = Deno.env.get("SUPABASE_URL") || "";
const publicKey = Deno.env.get("SUPABASE_ANON_KEY") || "";
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
Deno.serve(async req => {
  const headers = {"Access-Control-Allow-Origin":allowed,"Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json","Vary":"Origin"};
  const reply=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers});
  if (!allowed || req.headers.get("Origin")!==allowed) return reply({error:"Origine non autorizzata."},403);
  if (req.method==="OPTIONS") return new Response(null,{status:204,headers});
  if (req.method!=="POST") return reply({error:"Metodo non consentito."},405);
  if (Deno.env.get("CF_BETA_TUTOR_MODE")!=="mock" || !url || !publicKey || !serviceKey) return reply({error:"Tutor non attivo."},503);
  try {
    const authorization=req.headers.get("Authorization");
    if (!authorization?.startsWith("Bearer ")) return reply({error:"Accesso richiesto."},401);
    const auth=await fetch(url+"/auth/v1/user",{headers:{apikey:publicKey,Authorization:authorization}});
    if (!auth.ok) return reply({error:"Sessione non valida."},401);
    const user=await auth.json();
    if (!user.id || !user.email_confirmed_at) return reply({error:"Conferma l'email."},403);
    const raw=await req.text();
    if(raw.length>20000) return reply({error:"Richiesta troppo grande."},400);
    const body=JSON.parse(raw);
    const message=typeof body.message==="string"?body.message.trim():"";
    const requestId=body.request_id;
    if(!message || message.length>4000 || typeof requestId!=="string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(requestId)) return reply({error:"Richiesta non valida."},400);
    const reserved=await fetch(url+"/rest/v1/rpc/pi_cf_reserve_question",{method:"POST",headers:{apikey:serviceKey,Authorization:"Bearer "+serviceKey,"Content-Type":"application/json"},body:JSON.stringify({p_user:user.id,p_request:requestId})});
    if(!reserved.ok) return reply({error:"Contatore temporaneamente non disponibile."},503);
    const [quota]=await reserved.json();
    if(!quota?.accepted) return reply({error:quota?.reason==="daily_limit"?"Hai raggiunto il limite giornaliero.":"Richiesta già registrata.",remaining:quota?.remaining},429);
    return reply({answer:"Risposta dimostrativa: il contatore ha registrato la domanda. Nessuna chiamata a pagamento è stata eseguita.",mock:true,remaining:quota.remaining});
  }catch{return reply({error:"Richiesta non riuscita."},500);}
});
