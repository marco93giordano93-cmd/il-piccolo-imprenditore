import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const html=fs.readFileSync(new URL('../index.html',import.meta.url),'utf8');
const scripts=[...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(x=>x[1]);
const early=scripts.find(x=>x.includes('window.cfInstallPrompt=null')&&x.includes('beforeinstallprompt'));
const handler=scripts.find(x=>x.includes('const instructions=()=>'));
function context({rejectWorker=false,badManifest=false,framed=false}={}){
 const b={hidden:false,addEventListener:(name,fn)=>{b[name]=fn}},m={textContent:''},events={};
 const win={addEventListener:(name,fn)=>events[name]=fn};
 win.self=win;win.top=framed?{}:win;
 const ctx={window:win,document:{getElementById:x=>x==='installCapitalForge'?b:m},navigator:{userAgent:'Android Chrome',serviceWorker:{register:()=>rejectWorker?Promise.reject(new Error('worker')):Promise.resolve({})}},location:{protocol:'https:'},matchMedia:()=>({matches:false}),fetch:async()=>({ok:!badManifest,headers:{get:()=>badManifest?'text/html':'application/manifest+json'},json:async()=>({name:'CAPITAL FORGE',icons:[]})})};
 vm.runInNewContext(early,ctx);vm.runInNewContext(handler,ctx);return {win,b,m,events};
}
test('private manifest requests authentication and prompt handler is registered before page content',()=>{assert.match(html,/<link rel="manifest"[^>]+crossorigin="use-credentials"/);assert.ok(html.indexOf('beforeinstallprompt')<html.indexOf('</head>'));});
test('Android button invokes installation prompt and gives explicit success request feedback',async()=>{const {b,m,events}=context();let called=false;events.beforeinstallprompt({preventDefault(){},async prompt(){called=true},userChoice:Promise.resolve({outcome:'accepted'})});await b.click();assert.equal(called,true);assert.match(m.textContent,/Installazione richiesta/);});
test('when prompt rejects it gives clear fallback instead of silence',async()=>{const {b,m,events}=context({rejectWorker:true});events.beforeinstallprompt({preventDefault(){},async prompt(){throw Error('failure')}});await Promise.resolve();await b.click();assert.match(m.textContent,/Chrome non ha aperto/);assert.match(m.textContent,/schermata Home/);});
test('private manifest HTML response is exposed as diagnostic, no false installation success',async()=>{const {b,m}=context({badManifest:true});await b.click();assert.match(m.textContent,/file di installazione non è accessibile/);});
test('embedded browser directs user to Chrome rather than silently failing',async()=>{const {b,m}=context({framed:true});await b.click();assert.match(m.textContent,/direttamente in Chrome/);});
