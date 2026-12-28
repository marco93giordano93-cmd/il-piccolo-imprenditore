export const CATEGORIES=Object.freeze(["asset","digital","business","property","partnership","resale","licensing","bonus"]);
export function safeHttps(value) {
  if(typeof value!=="string"||value.length>2000) return null;
  try { const u=new URL(value); if(u.protocol!=="https:"||u.username||u.password||!u.hostname.includes(".")||u.port||/^(?:\d+\.){3}\d+$/.test(u.hostname)||u.hostname.includes("xn--")||/\.(?:local|localhost|internal|test|invalid)$/.test(u.hostname))return null; return u.href; }
  catch { return null; }
}
export function canonicalSource(value) {
  const valid=safeHttps(value); if(!valid) throw Error("Fonte HTTPS non valida");
  const u=new URL(valid); u.hash=""; for(const k of [...u.searchParams.keys()])if(/^utm_/i.test(k)||["gclid","fbclid"].includes(k.toLowerCase()))u.searchParams.delete(k); u.searchParams.sort(); return u.href;
}
export function researchInput(raw) {
  if(!raw||!CATEGORIES.includes(raw.category)||typeof raw.country!=="string"||!/^[A-Z]{2}$/.test(raw.country))throw Error("Categoria o paese non validi");
  if(typeof raw.capital_eur!=="number"||!Number.isFinite(raw.capital_eur)||raw.capital_eur<0||raw.capital_eur>100000000)throw Error("Fascia di capitale pubblica non valida");
  return {category:raw.category,country:raw.country,capital_eur:raw.capital_eur};
}
export function extractResearch(result) {
  if(result?.status!=="completed"||!Array.isArray(result.output)||!result.output.some(i=>i.type==="web_search_call"&&i.status==="completed"))throw Error("Ricerca web non completata");
  const parts=result.output.filter(i=>i.type==="message").flatMap(i=>Array.isArray(i.content)?i.content:[]).filter(i=>i.type==="output_text");
  const text=parts.map(i=>typeof i.text==="string"?i.text:"").join("\n").trim();
  if(!text||text.length>30000)throw Error("Testo della ricerca non valido");
  const sources=new Map();
  for(const p of parts)for(const a of Array.isArray(p.annotations)?p.annotations:[]){
    if(a.type!=="url_citation")continue; const url=safeHttps(a.url); if(url&&!sources.has(url))sources.set(url,{url,title:typeof a.title==="string"?a.title.slice(0,250):url});
  }
  if(!sources.size)throw Error("Nessuna fonte web effettivamente citata");
  return {research_text:text,sources:[...sources.values()]};
}
// Operator-only manual research: no AI API request. These are reviewed source
// declarations, not machine-verified citations. The same publication gate applies.
export function manualResearch(raw){
  const criteria=researchInput(raw);
  if(raw.sources_reviewed!==true||!Array.isArray(raw.sources)||raw.sources.length<2||raw.sources.length>12)throw Error("Occorrono almeno due fonti realmente consultate dall’operatore");
  const sources=raw.sources.map(s=>({url:safeHttps(s?.url),title:requireText(s,"title",250)}));
  if(sources.some(s=>!s.url)||new Set(sources.map(s=>new URL(s.url).hostname)).size<2||new Set(sources.map(s=>s.url)).size!==sources.length)throw Error("Fonti manuali distinte e HTTPS obbligatorie");
  return {category:criteria.category,country:criteria.country,research_text:"[REVISIONE MANUALE — non ricerca AI] "+requireText(raw,"research_text",29000),sources};
}
function requireText(raw,key,max=6000){ const v=raw?.[key]; if(typeof v!=="string"||!v.trim()||v.trim().length>max)throw Error("Campo non valido: "+key); return v.trim(); }
function inCitations(url, research){ const safe=safeHttps(url); if(!safe||!Array.isArray(research.sources)||!research.sources.some(s=>safeHttps(s.url)===safe))throw Error("Fonte non presente nelle citazioni della ricerca");return safe; }
function parseDate(value){ if(typeof value!=="string"||!value.includes("T"))throw Error("Data non valida"); const time=Date.parse(value); if(!Number.isFinite(time))throw Error("Data non valida");return time; }
// A citation proves discovery, not legitimacy. The authorized reviewer must
// independently check the organizer, terms, identity and actual availability.
export const RESALE_CHECKS=Object.freeze(["standard_access_checked","no_negotiation_required","channel_compatibility_checked","product_orderable_checked","provenance_checked","authenticity_checked","product_safety_checked","recalls_checked","inventory_checked","logistics_checked","delivery_checked","returns_checked","warranty_checked","secure_payment_checked","price_disclosure_checked","seller_identity_checked","marketplace_rules_checked","privacy_checked"]);
export const RESALE_LINKS=Object.freeze(["supplier_terms_url","sales_channel_url","channel_compatibility_url","product_evidence_url","market_comparable_url","logistics_url","sales_channel_terms_url","returns_url","payment_url","safety_gate_url"]);
export function resaleReview(raw,research){
  const r=raw.verification?.resale_review;
  if(!r||!RESALE_CHECKS.every(k=>r[k]===true))throw Error("Tutela consumatori: controlli di rivendita mancanti");
  const out={};
  for(const k of RESALE_CHECKS)out[k]=true;
  for(const k of RESALE_LINKS){out[k]=inCitations(r[k],research);if([...new URL(out[k]).searchParams.keys()].some(k=>/^(ref|referral|invite|aff|affiliate|promo_code|friend_code|codice_amico)$/i.test(k)))throw Error("Link commerciale affiliato non ammesso");}
  if(!["ec.europa.eu","commission.europa.eu"].includes(new URL(out.safety_gate_url).hostname)||!/safety[-_ ]?gate/i.test(new URL(out.safety_gate_url).pathname))throw Error("Consultazione Safety Gate ufficiale richiesta");
  const direct=r.logistics_model==="professional_buyback";
  if(!["stock_owned_fulfillment","wholesale_direct","professional_buyback"].includes(r.logistics_model))throw Error("Modello logistico non ammesso");
  if(r.comparable_kind!==(direct?"buyer_quote":"completed_sale"))throw Error("Riscontro di vendita o preventivo professionale obbligatorio");
  if(direct){
    if(r.professional_eligibility_checked!==true||r.quote_conditions_checked!==true||r.no_customer_search!==true||r.fulfillment_prearranged!==true)throw Error("Acquirente professionale: requisiti, preventivo, ritiro e assenza di ricerca clienti non verificati");
    if(!Number.isInteger(r.cash_cycle_days)||r.cash_cycle_days<1||r.cash_cycle_days>30)throw Error("Ciclo di incasso documentato: massimo 30 giorni");
    const quote=inCitations(r.buyer_quote_url,research);
    if(new URL(quote).hostname!==new URL(out.sales_channel_url).hostname||new URL(quote).hostname===new URL(out.product_evidence_url).hostname)throw Error("Preventivo dell’acquirente distinto dal venditore richiesto");
    if([...new URL(quote).searchParams.keys()].some(k=>/^(ref|referral|invite|aff|affiliate|promo_code|friend_code|codice_amico)$/i.test(k)))throw Error("Link affiliato non ammesso");
    if(parseDate(r.quote_valid_until)<parseDate(raw.recheck_at))throw Error("Preventivo scade prima della prossima verifica");
    if(!Number.isSafeInteger(r.quote_cents)||r.quote_cents!==r.expected_revenue_cents)throw Error("Il ricavo deve coincidere con il preventivo documentato");
    Object.assign(out,{professional_eligibility_checked:true,quote_conditions_checked:true,no_customer_search:true,fulfillment_prearranged:true,cash_cycle_days:r.cash_cycle_days,buyer_quote_url:quote,quote_valid_until:r.quote_valid_until,quote_cents:r.quote_cents,quote_conditions:requireText(r,"quote_conditions",1500),cash_cycle_evidence:requireText(r,"cash_cycle_evidence",1500)});
  }
  if(!["new","used","refurbished"].includes(r.condition))throw Error("Condizione del bene non valida");
  out.logistics_model=r.logistics_model;out.comparable_kind=r.comparable_kind;out.condition=r.condition;
  for(const k of ["purchase_channel","sales_channel","execution_steps","product_identifier","supplier_details","safety_review","delivery_plan","returns_plan","warranty_plan","payment_plan","price_vat_basis","market_comparable_details"])out[k]=requireText(r,k,1500);
  for(const k of ["channel_fixed_cents","acquisition_cents","inbound_cents","fulfillment_cents","selling_fees_cents","refund_reserve_cents","expected_revenue_cents"]){if(!Number.isSafeInteger(r[k])||r[k]<0||r[k]>10000000000)throw Error("Importo non valido: "+k);out[k]=r[k];}
  if(out.acquisition_cents<=0||out.refund_reserve_cents<=0)throw Error("Capitale e riserva resi devono essere previsti");
  const costs=out.channel_fixed_cents+out.acquisition_cents+out.inbound_cents+out.fulfillment_cents+out.selling_fees_cents+out.refund_reserve_cents;
  if(out.expected_revenue_cents<=costs)throw Error("Margine prudenziale non positivo");
  out.capital_cents=costs;out.margin_cents=out.expected_revenue_cents-costs;
  if(/spocket/i.test([raw.verification?.provider,raw.verification?.official_domain,JSON.stringify(r)].join(" "))){
    if(r.channel_plan!=="spocket_empire"||!Number.isSafeInteger(r.monthly_margin_before_channel_cents)||r.monthly_margin_before_channel_cents<30000||r.monthly_margin_before_channel_cents>10000000000||out.channel_fixed_cents<=0||r.monthly_margin_before_channel_cents<=out.channel_fixed_cents)throw Error("Spocket Empire: margine mensile prudenziale 300 EUR prima del canone; primo accesso subordinato alla soglia personale di 2500 EUR");
    out.channel_plan=r.channel_plan;out.monthly_margin_before_channel_cents=r.monthly_margin_before_channel_cents;
    out.monthly_margin_basis=requireText(r,"monthly_margin_basis",1500);
    out.monthly_margin_evidence_url=inCitations(r.monthly_margin_evidence_url,research);
    if([...new URL(out.monthly_margin_evidence_url).searchParams.keys()].some(k=>/^(ref|referral|invite|aff|affiliate|promo_code|friend_code|codice_amico)$/i.test(k)))throw Error("Link affiliato non ammesso");
  }
  return out;
}
export function fraudReview(raw,research,now=Date.now()){
  const a=raw.verification;
  if(!a||!["identity_checked","terms_checked","legality_checked","availability_checked","no_fraud_indicators","location_checked","costs_checked"].every(k=>a[k]===true))throw Error("Controlli antifrode obbligatori non completati");
  if(a.remote_or_national!==true)throw Error("Fattibilità remota o nazionale non verificata");
  const domain=requireText(a,"official_domain",253).toLowerCase();
  if(!/^[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?$/.test(domain)||!domain.includes(".")||domain.includes("..")||domain.includes("xn--"))throw Error("Dominio ufficiale non valido");
  const terms=inCitations(a.terms_url,research), independent=inCitations(a.identity_url,research);
  const primary=inCitations(raw.source_url,research), market=inCitations(raw.market_evidence_url,research);
  for(const u of [terms,primary,market])if(new URL(u).hostname!==domain)throw Error("Fonte non sul dominio ufficiale verificato");
  if(new URL(independent).hostname===domain||new URL(independent).hostname.endsWith("."+domain)||domain.endsWith("."+new URL(independent).hostname))throw Error("Occorre riscontro indipendente sull'identità");
  for(const u of [terms,primary,market,independent])if([...new URL(u).searchParams.keys()].some(k=>/^(ref|referral|invite|aff|affiliate|promo_code|friend_code|codice_amico)$/i.test(k)))throw Error("Link di invito o affiliazione non ammesso");
  const out={remote_or_national:true,official_domain:domain,terms_url:terms,identity_url:independent,reviewed_at:new Date(now).toISOString()};
  for(const k of ["provider","eligibility","location","legal_basis","tax_note","payout_conditions","payout_timing","review_notes"])out[k]=requireText(a,k,3000);
  for(const k of ["identity_checked","terms_checked","legality_checked","availability_checked","no_fraud_indicators","location_checked","costs_checked"])out[k]=true;
  if(research.category==="resale")out.resale_review=resaleReview(raw,research);
  if(research.category==="bonus"){
    if(!["welcome","referral","cashback","commercial","affiliate","other"].includes(a.bonus_kind)||!["cash","withdrawable_credit"].includes(a.payout_type)||a.monetizable!==true||a.no_abuse!==true)throw Error("Bonus non monetizzabile o condizioni non verificate");
    for(const k of ["gross_eur","required_spend_eur","other_cost_eur"]){const v=a[k];if(typeof v!=="number"||!Number.isFinite(v)||v<0||v>100000000||Math.round(v*100)/100!==v)throw Error("Importo bonus non valido: "+k);out[k]=v;}
    if(out.gross_eur<=out.required_spend_eur+out.other_cost_eur)throw Error("Margine prudenziale del bonus non positivo");
    if(!Number.isInteger(a.payout_days)||a.payout_days<1||a.payout_days>180)throw Error("Orizzonte di pagamento documentato obbligatorio (1–180 giorni)");
    out.payout_days=a.payout_days;out.bonus_kind=a.bonus_kind;out.payout_type=a.payout_type;out.monetizable=true;out.no_abuse=true;out.net_before_tax_eur=Math.round((out.gross_eur-out.required_spend_eur-out.other_cost_eur)*100)/100;
  }
  return out;
}
export function reviewFields(raw,research,now=Date.now()){
  if(raw.reviewed!==true)throw Error("Revisione della fonte primaria necessaria");
  if(!["available","recheck","expired"].includes(raw.market_status))throw Error("Stato di mercato non valido");
  const checked=parseDate(research.checked_at), next=parseDate(raw.recheck_at);
  if(checked>now+60000||now-checked>24*3600000||next<=now||next>checked+(raw.market_status==="available"?24:168)*3600000)throw Error("Ricerca non recente o scadenza verifica non valida");
  const deadline=raw.verified_deadline==null?null:parseDate(raw.verified_deadline);
  if(raw.market_status==="available"&&deadline!==null&&deadline<=now)throw Error("Scadenza già trascorsa");
  return {...(raw.market_status==="available"?{verification:fraudReview(raw,research,now)}:{}),market_status:raw.market_status,market_reason:requireText(raw,"market_reason",4000),market_evidence_url:inCitations(raw.market_evidence_url,research),checked_at:new Date(checked).toISOString(),recheck_at:new Date(next).toISOString(),verified_deadline:deadline===null?null:new Date(deadline).toISOString()};
}
export function buildOpportunity(raw,research,now=Date.now()){
  if(raw.market_status!=="available")throw Error("Pubblicare solo una disponibilità verificata");
  if(!CATEGORIES.includes(research.category)||!/^[A-Z]{2}$/.test(research.country))throw Error("Ricerca non valida");
  const capital=raw.min_capital_eur;
  if(typeof capital!=="number"||!Number.isFinite(capital)||capital<0||capital>100000000||Math.round(capital*100)/100!==capital)throw Error("Capitale minimo non valido");
  if(!["basso","medio","alto"].includes(raw.risk_level))throw Error("Rischio non valido");
  const source=inCitations(raw.source_url,research);
  if(research.category==="bonus"&&capital<raw.verification?.required_spend_eur+raw.verification?.other_cost_eur)throw Error("Capitale minimo inferiore agli esborsi richiesti");
  const fields={};for(const [k,max] of Object.entries({title:200,description:6000,costs:6000,risks:6000,development_plan:10000,scenario_down:6000,scenario_base:6000,scenario_up:6000,assumptions:6000,lesson:12000}))fields[k]=requireText(raw,k,max);
  const reviewed=reviewFields(raw,research,now);
  if(research.category==="resale"&&Math.round(capital*100)<reviewed.verification.resale_review.capital_cents)throw Error("Capitale minimo inferiore agli esborsi e alla riserva");
  return {...fields,...reviewed,research_id:research.id,source_url:source,source_key:canonicalSource(source),category:research.category,country:research.country,min_capital_eur:capital,risk_level:raw.risk_level,sources:research.sources};
}
export function effectiveMarketStatus(card,now=Date.now()){
  if(card.market_status==="expired"||(card.verified_deadline&&Date.parse(card.verified_deadline)<=now))return "expired";
  if(card.market_status!=="available"||!Number.isFinite(Date.parse(card.recheck_at))||Date.parse(card.recheck_at)<=now)return "recheck";
  return "available";
}
export function eligible(card,profile){return CATEGORIES.includes(card.category)&&!!profile&&profile.country===card.country&&Number(profile.budget_eur)>=Number(card.min_capital_eur)&&Array.isArray(profile.interests)&&profile.interests.includes(card.category);}
export function decide(current,action,card,profile,now=Date.now()){
  if(!["rejected","standby","accepted","realized"].includes(action))throw Error("Scelta non valida");
  if(["rejected","realized"].includes(current.decision))throw Error("Scelta definitiva");
  if(action==="realized"){if(current.decision!=="accepted")throw Error("Occorre aver accettato prima");}
  else if(action!=="rejected"){
    if(effectiveMarketStatus(card,now)!=="available"||!eligible(card,profile))throw Error("Non disponibile");
    if((action==="standby"&&current.decision==="standby")||current.decision==="accepted")throw Error("Scelta già impostata");
  }
  return {...current,decision:action,decided_at:new Date(now).toISOString(),standby_until:action==="standby"?new Date(now+7*86400000).toISOString():null};
}

