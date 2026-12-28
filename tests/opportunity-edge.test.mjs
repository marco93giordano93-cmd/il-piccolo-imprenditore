import test from "node:test";
import assert from "node:assert/strict";
let handler,live=false;
const request_id="12345678-1234-1234-1234-123456789abc";
const token="test-token-not-real-00000000000000000000";
globalThis.Deno={env:{get:k=>({CF_OPPORTUNITY_ADMIN_TOKEN:token,SUPABASE_URL:"https://test-db.invalid",SUPABASE_SERVICE_ROLE_KEY:"test-key-not-real",OPENAI_API_KEY:"test-ai-key",CF_ACADEMY_LIVE:live?"approved":"off"})[k]},serve:f=>handler=f};
await import("../supabase/functions/opportunity-research/edge-runtime.mjs");
const request=(data,secret=token)=>new Request("https://test.invalid",{method:"POST",headers:{"x-cf-admin-token":secret,"content-type":"application/json"},body:JSON.stringify(data)});
test("operator authentication required before network calls",async()=>{
  let called=false;globalThis.fetch=async()=>{called=true;throw Error("unexpected");};
  const r=await handler(request({action:"research"},"wrong"));assert.equal(r.status,401);assert.equal(called,false);
});
test("invalid category does not call AI or database",async()=>{
  let called=false;globalThis.fetch=async()=>{called=true;throw Error("unexpected");};
  const r=await handler(request({action:"research",category:"stock",country:"IT",capital_eur:10}));assert.equal(r.status,400);assert.equal(called,false);
});
test("research saves only a draft with citations, never sends private user fields",async()=>{
 live=true;const calls=[];globalThis.fetch=async(url,opt)=>{
   calls.push([url,JSON.parse(opt.body)]);
   if(url.endsWith("/rpc/pi_cf_reserve_ai"))return Response.json({accepted:true});
   if(url.includes("api.openai.com"))return Response.json({status:"completed",output:[{type:"web_search_call",status:"completed"},{type:"message",content:[{type:"output_text",text:"Fixture, not real offer",annotations:[{type:"url_citation",url:"https://example.org/fixture",title:"Test citation"}]}]}]});
   return Response.json([{id:"draft-test"}]);
 };
 const r=await handler(request({action:"research",category:"asset",country:"IT",capital_eur:500,request_id,email:"private@example.org"}));
 assert.equal(r.status,200);assert.equal((await r.json()).status,"da_revisionare");
 assert.equal(calls.length,3);assert.equal(calls[1][1].tools[0].type,"web_search");assert.ok(!JSON.stringify(calls[1][1]).includes("private@example.org"));assert.ok(calls[2][0].endsWith("/pi_opportunity_research"));
});
test("uncited output does not create draft",async()=>{
 let calls=0;globalThis.fetch=async(url)=>{calls++;if(url.endsWith("/rpc/pi_cf_reserve_ai"))return Response.json({accepted:true});return Response.json({status:"completed",output:[{type:"message",content:[{type:"output_text",text:"No citation"}]}]});};
 const r=await handler(request({action:"research",category:"asset",country:"IT",capital_eur:500,request_id}));assert.equal(r.status,400);assert.equal(calls,2);
});

test("AI disabled blocks every paid request",async()=>{live=false;globalThis.fetch=async()=>{throw Error("unexpected network");};const r=await handler(request({action:"research",category:"bonus",country:"IT",capital_eur:0,request_id}));assert.equal(r.status,503);});

test("manual reviewed sources save draft without AI or spend reservation",async()=>{live=false;let calls=0;globalThis.fetch=async(url,opt)=>{calls++;assert.ok(url.endsWith("/pi_opportunity_research"));assert.match(JSON.parse(opt.body).research_text,/REVISIONE MANUALE/);return Response.json([{id:"draft-test"}]);};const r=await handler(request({action:"manual_draft",category:"bonus",country:"IT",capital_eur:0,sources_reviewed:true,research_text:"Synthetic testing only",sources:[{url:"https://official.example.org/terms",title:"Test terms"},{url:"https://registry.example.net/provider",title:"Test ID"}]}));assert.equal(r.status,200);assert.equal(calls,1);});
