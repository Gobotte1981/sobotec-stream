const fs=require('node:fs');fs.mkdirSync('public',{recursive:true});for(const f of ['index.html','manifest.json','sw.js','icon.svg'])fs.copyFileSync(f,'public/'+f);
fs.writeFileSync('public/_headers','/\n  Cache-Control: no-cache\n/index.html\n  Cache-Control: no-cache\n/sw.js\n  Cache-Control: no-store\n');

console.log('Sobotec Stream 1.2: assets ready for deployment');
