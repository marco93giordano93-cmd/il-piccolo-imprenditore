import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const html=fs.readFileSync(new URL('../index.html',import.meta.url),'utf8');
const src=[...html.matchAll(/<script>\s*([\s\S]*?)<\/script>/g)].map(x=>x[1]).find(x=>x.includes('const SUPABASE_URL'));
const sql=fs.readFileSync(new URL('../supabase/drafts/real-ledger-security.sql',import.meta.url),'utf8');
const funcs=src.slice(src.indexOf('function confirmedTransactions'),src.indexOf('async function addTransaction'));
const series=src.slice(src.indexOf('function monthlyNetSeries'),src.indexOf('function renderPersonalTrend'));
const {totals,monthlyNetSeries}=vm.runInNewContext(funcs+'\n'+series+'\n({totals,monthlyNetSeries})');
const tx=(amount,type,confirmation,day=1,recurring=false)=>({amount,type,confirmation,day,recurring});
test('legacy forecast does not enter real ledger',()=>assert.equal(totals([tx(100,'income','legacy'),tx(22,'income','pending'),tx(1,'income',undefined)]).net,0));
test('confirmed recurring and ordinary payments count once each',()=>assert.equal(totals([tx(10,'income','confirmed',1,true),tx(7,'expense','confirmed'),tx(3,'income','legacy')]).net,3));
test('invalid amounts and movement types are excluded',()=>assert.equal(totals([tx(NaN,'income','confirmed'),tx(-1,'income','confirmed'),tx(5,'other','confirmed')]).net,0));
test('monthly report excludes not-yet-confirmed rows and future days',()=>{let m=monthlyNetSeries([tx(8,'income','confirmed',30),tx(5,'expense','confirmed',31),tx(100,'income','legacy',31),tx(200,'income','confirmed',32)],31);assert.equal(m.length,2);assert.equal(m[0].net,8);assert.equal(m[1].net,-5);assert.equal(m[1].count,1)});
test('day advance uses only constrained server operation, no accrual',()=>{let f=src.slice(src.indexOf('async function advanceDay'),src.indexOf('async function sendAIMessage'));assert.match(f,/pi_cf_advance_day/);assert.doesNotMatch(f,/pi_accrue_daily_income|transactions\.push/)});
test('AI is disabled in this build',()=>{assert.match(src,/let CF_AI_ENABLED=false/);assert.match(src,/async function sendAIMessage\(\) \{\s*if\(!CF_AI_ENABLED\)return/);assert.match(html,/id="aiSendButton"[^>]+disabled/)});
test('ledger is not persisted as a common browser cache',()=>assert.doesNotMatch(src,/localStorage\.(setItem|getItem)\(STORAGE_KEY/));
test('SQL draft has explicit auth guards, read isolation and revokes direct mutations',()=>{assert.match(sql,/revoke insert,update,delete on public.pi_transactions/i);assert.match(sql,/pi_transactions_read_self/);assert.match(sql,/revoke execute on function public.pi_accrue_daily_income/);assert.match(sql,/where id=p_game_id and owner_id=auth.uid\(\)/);assert.match(sql,/t.confirmation_state='confirmed'/)});
test('all five academy views available; no duplicate DOM ids',()=>{for(const t of ['opportunita','strategia','formazione','analisi','ottimizzazione'])assert.match(html,new RegExp('data-academy="'+t+'"'));const ids=[...html.matchAll(/\bid="([^"]+)"/g)].map(m=>m[1]);assert.equal(new Set(ids).size,ids.length)});
test('entire frontend starts without network and account switch clears previous data',()=>{
 const ids=[...html.matchAll(/\bid="([^"]+)"/g)].map(m=>m[1]);
 const mk=()=>({textContent:'',value:'',innerHTML:'',checked:false,options:[],style:{},children:[],classList:{toggle(){},contains(){return false}},replaceChildren(...args){this.children=args},append(...args){this.children.push(...args)},appendChild(n){this.children.push(n)},addEventListener(){},setAttribute(){},removeAttribute(){},querySelectorAll(){return[]}});
 const nodes=Object.fromEntries(ids.map(id=>[id,mk()]));
 const document={getElementById:id=>nodes[id]??null,createElement:mk,querySelectorAll:()=>[],querySelector:()=>null};
 const context=vm.createContext({window:{},document,localStorage:{getItem(){return null},setItem(){}},console,setInterval(){},setTimeout(){},alert(){},confirm(){return false}});
 vm.runInContext(src,context);
 const run=expr=>vm.runInContext(expr,context);
 assert.equal(nodes.cash.textContent,'—');
 run('sbUser={id:"A"};updateOnlineStatus();state.transactions=[{userId:"A",type:"income",amount:123,confirmation:"confirmed",description:"private"}];ledgerReady=true;render()');
 assert.match(nodes.transactionList.innerHTML,/private/);
 run('sbUser={id:"B"};updateOnlineStatus()');
 assert.doesNotMatch(nodes.transactionList.innerHTML,/private/);
 assert.equal(run('state.transactions.length'),0);
 assert.equal(nodes.cash.textContent,'—');
 assert.equal(nodes.transactionSubmit.disabled,true);
});
const analytics=src.slice(src.indexOf('function financialPeriod('),src.indexOf('let dashboardPeriod='));
const {financialPeriod}=vm.runInNewContext(funcs+'\n'+analytics+'\n({financialPeriod})');
test('7-day interval respects game start and includes exactly 7 days',()=>{
 const rows=[tx(5,'income','confirmed',1),tx(10,'income','confirmed',2),tx(20,'income','confirmed',8),tx(100,'income','confirmed',9)];
 let r=financialPeriod(rows,8,'week');assert.equal(r.start,2);assert.equal(r.end,8);assert.equal(r.actual.net,30);
 assert.equal(financialPeriod(rows,2,'week').start,1);
});
test('month and whole-game filters, recurring totals and pending excluded',()=>{
 const rows=[tx(30,'income','confirmed',28,true),tx(20,'income','confirmed',31,true),tx(8,'expense','confirmed',33,false),tx(5,'expense','confirmed',34,true),tx(99,'income','pending',35,true),tx(999,'income','confirmed',40,true)];
 const r=financialPeriod(rows,35,'month',500);
 assert.equal(r.actual.income,20);assert.equal(r.actual.expense,13);assert.equal(r.actual.net,7);assert.equal(r.recurring.net,15);assert.equal(r.pending,1);
 assert.equal(r.months[0].balance,530);assert.equal(r.months[1].balance,537);assert.equal(r.months[1].partial,true);
 assert.equal(financialPeriod(rows,35,'all').actual.net,37);
});
test('negative balances and empty periods are faithfully retained',()=>{
 const r=financialPeriod([tx(700,'expense','confirmed',4),tx(80,'income','legacy',5)],65,'all',500);
 assert.equal(r.months[0].balance,-200);assert.equal(r.months[1].balance,-200);assert.equal(r.months[1].count,0);
 assert.equal(r.months[2].partial,true);
});
test('pending does not inflate balance or income and unlinked transactions are included in totals',()=>{
 const r=financialPeriod([tx(50,'income','legacy',1,true),tx(10,'income','confirmed',1)],1,'month',500);
 assert.equal(r.pending,1);assert.equal(r.actual.net,10);assert.equal(r.months[0].balance,510);
});
const learning=src.slice(src.indexOf('function contextLessons('),src.indexOf('const academyGuides='));
test('learning state is validated and isolated by account and game',()=>{
 const store=new Map();const ctx=vm.createContext({localStorage:{getItem:k=>store.get(k),setItem:(k,v)=>store.set(k,v)},key:'A:room1'});
 vm.runInContext('function goalKey(){return key;}\n'+learning,ctx);
 const run=s=>vm.runInContext(s,ctx);
 assert.equal(run('parseLearning("{bad").completed.length'),0);
 assert.equal(run('parseLearning(JSON.stringify({completed:["00000000-0000-4000-8000-000000000001","00000000-0000-4000-8000-000000000001","unknown"],visited:1})).completed.length'),1);
 assert.equal(run('parseLearning(JSON.stringify({visited:1})).visited'),false);
 assert.equal(run('writeLearning({completed:["00000000-0000-4000-8000-000000000001"],visited:true})'),true);
 assert.equal(run('readLearning().completed[0]'),'00000000-0000-4000-8000-000000000001');
 run('key="B:room1"');assert.equal(run('readLearning().completed.length'),0);
 run('key="A:room2"');assert.equal(run('readLearning().visited'),false);
 run('key=null');assert.equal(run('writeLearning({completed:["00000000-0000-4000-8000-000000000001"]})'),false);
 run('key="A:room1"');assert.equal(run('readLearning().visited'),true);
 assert.equal(run('parseLearning(JSON.stringify({completed:["cash","risk"]})).completed.length'),0);
});
test('learning activities do not trigger payments, money records, or AI calls',()=>{
 assert.doesNotMatch(learning,/fetch\(|\.rpc\(|\.insert\(|sendAIMessage\(|transactions\.push/);
 assert.match(html,/id="learningProgress" max="1"/);
});
test('daily quota validates server counts and fails closed at zero',()=>{
 const code=src.slice(src.indexOf('function parseQuota('),src.indexOf('async function refreshQuestionQuota('));
 const {parseQuota}=vm.runInNewContext(code+'\n({parseQuota})');
 for(const n of [0,1,10])assert.equal(parseQuota([{daily_limit:10,remaining:n}]).remaining,n);
 for(const n of [-1,11,0.5,'10',null])assert.equal(parseQuota([{daily_limit:10,remaining:n}]),null);
 assert.equal(parseQuota([{daily_limit:20,remaining:10}]),null);
 assert.match(src,/quotaRemaining<=0/);
 assert.match(src,/functions\.invoke\("beta-tutor"/);
});
test('quota uses server day, row lock, deduplication and private server reservation',()=>{
 const draft=fs.readFileSync(new URL('../supabase/drafts/beta-daily-quota.sql',import.meta.url),'utf8');
 assert.match(draft,/Europe\/Rome/);
 assert.match(draft,/for update;/i);
 assert.match(draft,/check\(used between 0 and 10\)/i);
 assert.match(draft,/on conflict\(request_id\) do nothing/i);
 assert.match(draft,/grant execute on function public\.pi_cf_reserve_question\(uuid,uuid\) to service_role/);
 assert.doesNotMatch(draft,/grant execute on function public\.pi_cf_reserve_question\(uuid,uuid\) to authenticated/);
 const edge=fs.readFileSync(new URL('../supabase/functions/beta-tutor/tutor.mjs',import.meta.url),'utf8');
 assert.match(edge,/CF_ACADEMY_LIVE"\)!=="approved"/);
 assert.ok(edge.indexOf("pi_cf_reserve_ai")<edge.indexOf("https://api.openai.com"));
});

test('learning only uses assigned in-scope opportunities, not a generic catalogue',()=>{
 const ctx=vm.createContext({CF_OPP_CATEGORIES:["asset","digital","resale","licensing"],oppLabels:{available:"Disponibile"}});
 vm.runInContext(learning,ctx);
 const rows=[{opportunity:{id:"00000000-0000-4000-8000-000000000001",category:"resale",lesson:"Lezione specifica verificata",title:"Occasione"}},{opportunity:{id:"00000000-0000-4000-8000-000000000002",category:"stocks",lesson:"Excluded"}},{opportunity:{id:"00000000-0000-4000-8000-000000000003",category:"asset",lesson:""}}];
 ctx.rows=rows;
 assert.equal(vm.runInContext("contextLessons(rows).length",ctx),1);
 assert.equal(vm.runInContext("contextLessons([]).length",ctx),0);
 assert.doesNotMatch(html,/name="oppInterest" value="(?:stocks|bonds)"/);
 assert.doesNotMatch(src,/const cfLessons=/);
});
test('beginner dashboard guides without urging spending or inventing results',()=>{
 const code=src.slice(src.indexOf('function beginnerStep('),src.indexOf('let nextDashboardSection='));
 const {beginnerStep}=vm.runInNewContext(code+'\n({beginnerStep})');
 assert.equal(beginnerStep(false,false,0,[],0).section,'account');
 assert.equal(beginnerStep(true,false,0,[],0).section,'academy');
 assert.match(beginnerStep(true,false,0,[],0).insight,/non sono ancora disponibili/);
 assert.equal(beginnerStep(true,true,0,[],0).section,'academy');
 assert.equal(beginnerStep(true,true,1,[],0).section,'transactions');
 assert.match(beginnerStep(true,true,1,[{}],-20).insight,/speso più/);
 assert.match(beginnerStep(true,true,1,[{}],20).insight,/incassato più/);
 assert.match(beginnerStep(true,true,1,[{}],0).insight,/si equivalgono/);
 assert.match(html,/<details class="dashboard-more">/);
 assert.match(html,/<details class="panel dashboard-analysis dashboard-collapsible">/);
 assert.match(html,/Soldi.*incassati|soldi incassati/);
 assert.match(src,/("daily"\)\.textContent = ledgerReady\?money\(daily\):"—")/);
});
