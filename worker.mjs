const HOSTS=new Set(['huhu.to','www.huhu.to']);
const PATHS=new Set(['/mhub-site.json','/vod/mhub-addon.json','/live/mhub-addon.json','/subtitle/mhub-addon.json']);
const LIMIT=1024*1024;
function allowed(raw){try{const u=new URL(raw);return u.protocol==='https:'&&HOSTS.has(u.hostname)&&!u.port&&!u.username&&!u.password&&!u.search&&!u.hash&&PATHS.has(u.pathname)}catch{return false}}
function json(data,status=200){return Response.json(data,{status,headers:{'Cache-Control':'no-store','X-Content-Type-Options':'nosniff'}})}
function str(v){return typeof v==='string'?v.slice(0,160):typeof v==='number'?String(v).slice(0,80):''}
function resourceName(v){return str(typeof v==='object'&&v!==null?v.name||v.resource||v.id||v.type:v)}
function safeAddon(raw,base){try{const u=new URL(raw,base);if(!u.pathname.endsWith('.json'))u.pathname=u.pathname.replace(/\/$/,'')+'/mhub-addon.json';return allowed(u.href)?u.href:null}catch{return null}}
async function boundedJSON(r){
 if(Number(r.headers.get('content-length'))>LIMIT)throw Error('Manifest zu groß');
 const reader=r.body?.getReader();if(!reader)throw Error('Leere Serverantwort');
 const decoder=new TextDecoder();let raw='',total=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;total+=value.byteLength;if(total>LIMIT){await reader.cancel();throw Error('Manifest zu groß')}raw+=decoder.decode(value,{stream:true})}raw+=decoder.decode()}finally{reader.releaseLock()}
 try{return JSON.parse(raw)}catch{throw Error('Server liefert kein JSON-Manifest')}
}
async function metadata(target){
 let url=target;const signal=AbortSignal.timeout(12000);
 for(let i=0;i<4;i++){
  const r=await fetch(url,{redirect:'manual',signal,headers:{Accept:'application/json'}});
  if([301,302,303,307,308].includes(r.status)){
   const loc=r.headers.get('location');await r.body?.cancel();if(!loc)throw Error('Weiterleitung ohne Ziel');
   const dest=new URL(loc,url).href;if(!allowed(dest))throw Error('Weiterleitung außerhalb der erlaubten öffentlichen Manifest-Adressen');url=dest;continue
  }
  if(!r.ok){await r.body?.cancel();throw Error('Medienserver antwortet mit HTTP '+r.status)}
  const data=await boundedJSON(r);if(!data||typeof data!=='object'||Array.isArray(data))throw Error('Ungültiges Manifest');
  if(new URL(url).pathname==='/mhub-site.json'){
   if(!Array.isArray(data.addons)){
    if(Array.isArray(data.endpoints))return {name:str(data.name||data.id),specVersion:str(data.specVersion),siteKind:'directory',endpointCount:Math.min(data.endpoints.length,100),addons:[]};
    return {name:str(data.name||data.id),specVersion:str(data.specVersion),siteKind:'unrecognized',addons:[]};
   }
   return {name:str(data.name),specVersion:str(data.specVersion),siteKind:'addons',addons:data.addons.slice(0,100).flatMap(a=>{const endpoint=safeAddon(a?.url,url);return endpoint?[{name:str(a?.name),url:endpoint,enabled:a?.enabled!==false}]:[]})}
  }
  if(!Array.isArray(data.resources))throw Error('Kein Add-on-Manifest');
  return {name:str(data.name),resources:[...new Set(data.resources.slice(0,100).map(resourceName).filter(Boolean))],catalogs:Array.isArray(data.catalogs)?data.catalogs.slice(0,50).filter(c=>c&&typeof c==='object').map(c=>({name:str(c.name),id:str(c.id),type:str(c.type)})):[]}
 }
 throw Error('Zu viele Weiterleitungen');
}
export default {async fetch(request,env){
 const u=new URL(request.url);if(u.pathname!=='/api/mhub/manifest')return env.ASSETS.fetch(request);
 if(request.method!=='GET')return json({error:'Nur GET erlaubt'},405);
 const target=u.searchParams.get('url');if(!allowed(target))return json({error:'Nur bekannte öffentliche MHUB-Manifest-Adressen erlaubt'},400);
 try{return json(await metadata(target))}catch(e){return json({error:e.name==='TimeoutError'?'Zeitlimit beim Medienserver überschritten':e instanceof TypeError?'Medienserver nicht erreichbar':e.message},502)}
}};
