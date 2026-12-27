export const CATEGORIES=Object.freeze(["asset","digital","business","property","partnership","resale","licensing"]);
export function safeHttps(value) {
  if(typeof value!=="string"||value.length>2000) return null;
  try { const u=new URL(value); if(u.protocol!=="https:"||u.username||u.password||!u.hostname.includes("."))return null; return u.href; }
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
function requireText(raw,key,max=6000){ const v=raw?.[key]; if(typeof v!=="string"||!v.trim()||v.trim().length>max)throw Error("Campo non valido: "+key); return v.trim(); }
function inCitations(url, research){ const safe=safeHttps(url); if(!safe||!Array.isArray(research.sources)||!research.sources.some(s=>safeHttps(s.url)===safe))throw Error("Fonte non presente nelle citazioni della ricerca");return safe; }
function parseDate(value){ if(typeof value!=="string"||!value.includes("T"))throw Error("Data non valida"); const time=Date.parse(value); if(!Number.isFinite(time))throw Error("Data non valida");return time; }
export function reviewFields(raw,research,now=Date.now()){
  if(raw.reviewed!==true)throw Error("Revisione della fonte primaria necessaria");
  if(!["available","recheck","expired"].includes(raw.market_status))throw Error("Stato di mercato non valido");
  const checked=parseDate(research.checked_at), next=parseDate(raw.recheck_at);
  if(checked>now+60000||now-checked>24*3600000||next<=now||next>checked+7*86400000)throw Error("Ricerca non recente o scadenza verifica non valida");
  const deadline=raw.verified_deadline==null?null:parseDate(raw.verified_deadline);
  if(raw.market_status==="available"&&deadline!==null&&deadline<=now)throw Error("Scadenza già trascorsa");
  return {market_status:raw.market_status,market_reason:requireText(raw,"market_reason",4000),market_evidence_url:inCitations(raw.market_evidence_url,research),checked_at:new Date(checked).toISOString(),recheck_at:new Date(next).toISOString(),verified_deadline:deadline===null?null:new Date(deadline).toISOString()};
}
export function buildOpportunity(raw,research,now=Date.now()){
  if(raw.market_status!=="available")throw Error("Pubblicare solo una disponibilità verificata");
  if(!CATEGORIES.includes(research.category)||!/^[A-Z]{2}$/.test(research.country))throw Error("Ricerca non valida");
  const capital=raw.min_capital_eur;
  if(typeof capital!=="number"||!Number.isFinite(capital)||capital<0||capital>100000000||Math.round(capital*100)/100!==capital)throw Error("Capitale minimo non valido");
  if(!["basso","medio","alto"].includes(raw.risk_level))throw Error("Rischio non valido");
  const source=inCitations(raw.source_url,research);
  const fields={};for(const [k,max] of Object.entries({title:200,description:6000,costs:6000,risks:6000,development_plan:10000,scenario_down:6000,scenario_base:6000,scenario_up:6000,assumptions:6000,lesson:12000}))fields[k]=requireText(raw,k,max);
  return {...fields,...reviewFields(raw,research,now),research_id:research.id,source_url:source,source_key:canonicalSource(source),category:research.category,country:research.country,min_capital_eur:capital,risk_level:raw.risk_level,sources:research.sources};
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
