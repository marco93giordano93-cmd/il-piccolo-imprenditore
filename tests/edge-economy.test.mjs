import test from 'node:test';
import assert from 'node:assert/strict';
let handler;
const id='12345678-1234-1234-1234-123456789abc', token='test-token-not-real-00000000000000000000';
let live=false;
const origin='https://beta.example';
globalThis.Deno={env:{get:k=>({CF_OPPORTUNITY_ADMIN_TOKEN:token,CF_BETA_SITE_ORIGIN:origin,SUPABASE_URL:'https://test-db.invalid',SUPABASE_SERVICE_ROLE_KEY:'fake-service',SUPABASE_ANON_KEY:'fake-anon',CF_ACADEMY_LIVE:live?'approved':'off',OPENAI_API_KEY:'fake-test-key'})[k]},serve:f=>handler=f};
await import('../supabase/functions/opportunity-research/research.mjs');
const research=handler;
await import('../supabase/functions/beta-tutor/tutor.mjs');
const tutor=handler;
const req=(body,tut=false)=>new Request('https://mock.invalid',{method:'POST',headers:tut?{origin,authorization:'Bearer mock'}:{'x-cf-admin-token':token},body:JSON.stringify(body)});
test('reuses assigned cards before new exploration, no calls to OpenAI',async()=>{
 globalThis.fetch=async url=>{assert.ok(url.endsWith('/rpc/pi_wc_catalog_reuse'));return Response.json({new_deliveries:2});};
 const res=await research(req({action:'research_next'}));assert.equal((await res.json()).status,'catalogo_riutilizzato');
});
test('paid research suppressed when no liquidity targets or duplicate claim',async()=>{
 live=true;let permit=false;
 globalThis.fetch=async url=>{
 if(url.endsWith('/rpc/pi_wc_catalog_reuse'))return Response.json({new_deliveries:0});
 if(url.endsWith('/rpc/pi_cf_research_plan'))return Response.json({open_slots:1,targets:permit?[{country:'IT',category:'asset',capital_eur:100}]:[]});
 if(url.endsWith('/rpc/pi_wc_research_claim'))return Response.json(false);
 throw Error('unexpected paid call');
 };
 let r=await research(req({action:'research',category:'asset',country:'IT',capital_eur:100,request_id:id}));assert.equal((await r.json()).status,'nessuna_ricerca_necessaria');
 permit=true;r=await research(req({action:'research',category:'asset',country:'IT',capital_eur:100,request_id:id}));assert.equal((await r.json()).status,'ricerca_gia_in_corso_o_recente'); live=false;
});
test('approved common answer only uses auth and daily quota, no AI or user prompt sent to cache',async()=>{
 const paths=[];
 globalThis.fetch=async(url,opt)=>{paths.push(url);if(url.endsWith('/auth/v1/user'))return Response.json({id,email_confirmed_at:'2026-01-01'});if(url.endsWith('/rpc/pi_wc_reserve_faq')){assert.deepEqual(JSON.parse(opt.body),{p_user:id,p_request:id});return Response.json({accepted:true,remaining:9});}throw Error('unexpected call');};
 const r=await tutor(req({message:'Come si calcola il margine?',request_id:id},true));
 const result=await r.json();assert.equal(r.status,200);assert.equal(result.reused,true);assert.equal(result.remaining,9);assert.equal(paths.length,2);
 const p=await tutor(req({message:'Come si calcola il margine? Mio capitale privato 400 euro',request_id:id},true));assert.equal(p.status,503);assert.equal(paths.length,3);
});
