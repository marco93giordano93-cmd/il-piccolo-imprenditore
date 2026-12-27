// Online-only PWA. No account data, API responses, credentials or navigation cache.
self.addEventListener('install',()=>self.skipWaiting());
self.addEventListener('activate',event=>event.waitUntil(self.clients.claim()));
self.addEventListener('fetch',event=>{
 if(event.request.mode!=='navigate'||new URL(event.request.url).origin!==self.location.origin)return;
 event.respondWith(fetch(event.request,{cache:'no-store'}).catch(()=>new Response(
 '<!doctype html><html lang="it"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Capital Forge</title><body style="font:16px system-ui;background:#0b1019;color:white;padding:2rem"><h1>CAPITAL FORGE</h1><p>Connessione non disponibile. Ricollegati a Internet per consultare i tuoi dati.</p><a style="color:#e6bf77" href="./">Riprova</a></body></html>',
 {headers:{'Content-Type':'text/html;charset=utf-8','Cache-Control':'no-store'}})));
});
