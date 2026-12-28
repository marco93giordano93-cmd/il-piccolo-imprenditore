const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const h=fs.readFileSync(require('node:path').join(__dirname,'../index.html'),'utf8');
const x=h.slice(h.indexOf('function trainingRenderBonuses('),h.indexOf('function trainingRenderPositions('));
function node(type,text=''){return {type,text,children:[],append(...v){this.children.push(...v);},replaceChildren(){this.children=[];}};}
const root=node('div'), calls=[];
const c=vm.createContext({document:{getElementById:id=>{assert.equal(id,'trainingBonuses');return root;}},tNode:node,trainingPanel:(a,b)=>{const n=node('article',a);n.append(node('p',b));return n;},formatVirtual:n=>String(n),oppDate:d=>d.toISOString(),oppDetail:(n,t,v)=>n.append(node(t,v)),tButton:(text,fn,disabled)=>({type:'button',text,fn,disabled}),trainingCall:(a,b)=>calls.push([a,b]),Date,Number});
vm.runInContext(x,c);
const b={id:'fixture',title:'Test only',cost:10,expected_gross:50,payout_days:2,opened_at:new Date(Date.now()-3*86400000).toISOString(),lesson:'Test only',status:'open'};
c.b=b;vm.runInContext('trainingRenderBonuses({bonuses:[b],real:false,ended:false})',c);
let buttons=root.children[0].children.filter(x=>x.type==='button');assert.equal(buttons.length,2);assert.equal(buttons[0].disabled,false);buttons[1].fn();assert.equal(calls[0][0],'bonus_close');assert.equal(calls[0][1].scenario,'conditions_failed');
c.b={...b,opened_at:new Date().toISOString()};vm.runInContext('trainingRenderBonuses({bonuses:[b],real:false,ended:false})',c);assert.ok(root.children[0].children.filter(x=>x.type==='button').every(x=>x.disabled));
vm.runInContext('trainingRenderBonuses({bonuses:[b],real:true,ended:false})',c);assert.equal(root.children[0].children.filter(x=>x.type==='button').length,0);
const p=h.slice(h.indexOf('const WC_COMMERCIAL_PLANS='),h.indexOf('function renderCommercialPlans'));
vm.runInContext(p,c);assert.deepEqual(JSON.parse(vm.runInContext('JSON.stringify(WC_COMMERCIAL_PLANS.map(p=>[p.price,p.questions,p.opportunities]))',c)),[[3.99,3,1],[9.99,5,2],[14.99,7,3],[24.99,10,4],[49.99,25,5]]);
assert.ok(h.includes('CF_AI_ENABLED=false'));assert.ok(h.includes('non acquistabile'));
console.log('PASS: bonus UI scenarios, deadlines, virtual/real controls, five informational plans and disabled AI');
