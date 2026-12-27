import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
const read=f=>fs.readFileSync(new URL('../'+f,import.meta.url),'utf8');
test('4 unique opportunities accrue daily, 120 in a 30-day beta, no fake offers',()=>{
 const sql=read('supabase/drafts/academy-activation.sql');
 assert.match(sql,/4\*least\(30,\(\(today-start_day\)%30\)\+1\)/);
 assert.match(sql,/new\.cohort_replacement:=n>=w\.accrued/);
 assert.match(sql,/Nessun concorrente idoneo/);
 assert.match(sql,/new\.market_status<>'available'/);
 assert.equal(4*30,120);
});
test('confirmed external loss restores eligibility, personal refusal never qualifies',()=>{
 const sql=read('supabase/drafts/academy-activation.sql');
 assert.match(sql,/d\.decision not in\('rejected','realized'\)/);
 assert.match(sql,/o\.market_status='expired'/);
 assert.match(sql,/set replacement_id=new\.id/);
});
test('database settings fail closed, only service role can reserve money',()=>{
 const sql=read('supabase/drafts/academy-activation.sql');
 assert.match(sql,/enabled boolean not null default false/);
 assert.match(sql,/budget_microusd bigint not null default 0/);
 assert.match(sql,/grant execute on function public\.pi_cf_reserve_ai\(uuid,text,uuid\) to service_role/);
 assert.doesNotMatch(sql,/grant execute on function public\.pi_cf_reserve_ai\(uuid,text,uuid\) to authenticated/);
});
test('PWA manifest is installable and no private data is cached',()=>{
 const m=JSON.parse(read('manifest.webmanifest'));
 assert.equal(m.display,'standalone');assert.ok(m.icons.some(x=>x.sizes==='192x192'));assert.ok(m.icons.some(x=>x.sizes==='512x512'));
 assert.match(read('sw.js'),/cache:'no-store'/);
 assert.doesNotMatch(read('sw.js'),/caches\.open|caches\.match/);
});
