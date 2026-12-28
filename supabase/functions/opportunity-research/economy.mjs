// Reviewed, integer-cent inputs only. No AI or network used in calculation.
import {safeHttps,canonicalSource} from "./opportunity-core.mjs";
const keys=["gross_cents","purchase_cents","other_cents","fees_cents","reserve_cents"];
function cite(url,research){
 const safe=safeHttps(url);
 if(!safe||!research.sources?.some(x=>safeHttps(x.url)===safe))throw Error("Fonte documentale non presente");
 return safe;
}
export function operationalReview(card,raw,research){
 const s=raw.verification?.supply_review;
 if(!s||s.reviewed!==true||!["repeatable","finite"].includes(s.mode)||typeof s.conditions!=="string"||s.conditions.trim().length<5||s.conditions.length>3000)throw Error("Disponibilità effettiva non documentata");
 if(s.mode==="finite"&&(!Number.isSafeInteger(s.units_available)||s.units_available<1||s.units_available>999999999))throw Error("Quantità verificata obbligatoria");
 const supply_review={mode:s.mode,reviewed:true,conditions:s.conditions.trim(),evidence_url:cite(s.evidence_url,research),...(s.mode==="finite"?{units_available:s.units_available}:{})};
 const v=card.verification,e=raw.verification?.economics;
 let inputs;
 if(research.category==="resale"){
 const r=v.resale_review;inputs={gross_cents:r.expected_revenue_cents,purchase_cents:r.acquisition_cents,other_cents:r.channel_fixed_cents+r.inbound_cents+r.fulfillment_cents,fees_cents:r.selling_fees_cents,reserve_cents:r.refund_reserve_cents,evidence_url:r.market_comparable_url};
 }else if(research.category==="bonus"){
 inputs={gross_cents:Math.round(v.gross_eur*100),purchase_cents:Math.round(v.required_spend_eur*100),other_cents:Math.round(v.other_cost_eur*100),fees_cents:0,reserve_cents:0,evidence_url:v.terms_url};
 }else{
 if(!e)throw Error("Dati economici verificati obbligatori");
 inputs={...Object.fromEntries(keys.map(k=>[k,e[k]])),evidence_url:cite(e.evidence_url,research)};
 }
 const economics={...inputs,...calculate(inputs,raw.min_capital_eur)};
 return {...card,verification:{...v,supply_review,economics}};
}
export function calculate(e,capital){
 for(const k of keys)if(!Number.isSafeInteger(e[k])||e[k]<0||e[k]>10000000000)throw Error("Importo non valido: "+k);
 const total_cents=keys.slice(1).reduce((sum,k)=>sum+e[k],0),margin_cents=e.gross_cents-total_cents;
 if(margin_cents<=0||!Number.isFinite(capital)||Math.round(capital*100)<total_cents)throw Error("Margine prudenziale o liquidità insufficiente");
 return {total_cents,margin_cents,margin_percent:Math.round(margin_cents*10000/e.gross_cents)/100};
}
export function researchKey(criteria,source){return source?"source:"+canonicalSource(source):"target:"+criteria.country+":"+criteria.category;}
