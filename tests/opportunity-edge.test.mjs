import test from "node:test";
import assert from "node:assert/strict";
let handler;
const token="test-token-not-real-00000000000000000000";
globalThis.Deno={env:{get:k=>({CF_OPPORTUNITY_ADMIN_TOKEN:token,SUPABASE_URL:"https://test-db.invalid",SUPABASE_SERVICE_ROLE_KEY:"test-key-not-real",OPENAI_API_KEY:"test-ai-key",CF_OPPORTUNITY_RESEARCH_MODEL:"test-model"})[k]},serve:f=>handler=f};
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
 const calls=[];globalThis.fetch=async(url,opt)=>{
   calls.push([url,JSON.parse(opt.body)]);
   if(url.includes("api.openai.com"))return Response.json({status:"completed",output:[{type:"web_search_call",status:"completed"},{type:"message",content:[{type:"output_text",text:"Fixture, not real offer",annotations:[{type:"url_citation",url:"https://example.org/fixture",title:"Test citation"}]}]}]});
   return Response.json([{id:"draft-test"}]);
 };
 const r=await handler(request({action:"research",category:"asset",country:"IT",capital_eur:500,email:"private@example.org"}));
 assert.equal(r.status,200);assert.equal((await r.json()).status,"da_revisionare");
 assert.equal(calls.length,2);assert.equal(calls[0][1].tools[0].type,"web_search");assert.ok(!JSON.stringify(calls[0][1]).includes("private@example.org"));assert.ok(calls[1][0].endsWith("/pi_opportunity_research"));
});
test("uncited output does not create draft",async()=>{
 let calls=0;globalThis.fetch=async()=>{calls++;return Response.json({status:"completed",output:[{type:"message",content:[{type:"output_text",text:"No citation"}]}]});};
 const r=await handler(request({action:"research",category:"asset",country:"IT",capital_eur:500}));assert.equal(r.status,400);assert.equal(calls,1);
});
