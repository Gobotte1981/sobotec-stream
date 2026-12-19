const fs=require('node:fs');fs.mkdirSync('public',{recursive:true});for(const f of ['index.html','manifest.json','sw.js','icon.svg','AppIcon.png'])fs.copyFileSync(f,'public/'+f);
fs.copyFileSync('node_modules/hls.js/dist/hls.min.js','public/hls.min.js');
fs.writeFileSync('public/_headers','/\n  Cache-Control: no-cache\n/index.html\n  Cache-Control: no-cache\n/sw.js\n  Cache-Control: no-store\n');

console.log('Sobotec Stream 2.5: assets ready for deployment');
