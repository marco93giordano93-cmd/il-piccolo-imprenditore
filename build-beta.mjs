import fs from 'node:fs/promises';
import path from 'node:path';
const assets=JSON.parse(await fs.readFile('app-assets.json','utf8'));
await fs.mkdir('dist/icons',{recursive:true});
for(const f of ['index.html','admin.html','manifest.webmanifest','sw.js','_headers'])await fs.copyFile(f,'dist/'+f);
for(const [f,b64] of Object.entries(assets)){
 if(!['office-background.webp','icons/icon-192.png','icons/icon-512.png','icons/icon-180.png'].includes(f))throw Error('Asset not allowed');
 await fs.writeFile(path.join('dist',f),Buffer.from(b64,'base64'));
}
console.log('PWA build complete (online-only).');
