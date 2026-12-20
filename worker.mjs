const HOSTS=new Set(['huhu.to','www.huhu.to']);
const PATHS=new Set(['/mhub-site.json','/vod/mhub-addon.json','/live/mhub-addon.json','/subtitle/mhub-addon.json']);
const LIMIT=1024*1024;
const WATCH_PROVIDERS='https://www.mhub.mx/watch-providers/mhub-addon.json';
const TMDB='https://www.mhub.mx/tmdb/mhub-addon.json';
const ZDF='https://www.mhub.mx/@jonas/zdf-live/mhub-addon.json';
const segment=v=>typeof v==='string'&&/^[a-zA-Z0-9_-]{1,100}$/.test(v);
function allowed(raw){try{const u=new URL(raw);if(u.href===ZDF||u.href===TMDB||u.href===WATCH_PROVIDERS)return true;return u.protocol==='https:'&&HOSTS.has(u.hostname)&&!u.port&&!u.username&&!u.password&&!u.search&&!u.hash&&PATHS.has(u.pathname)}catch{return false}}
function json(data,status=200){return Response.json(data,{status,headers:{'Cache-Control':'no-store','X-Content-Type-Options':'nosniff'}})}
function str(v){return typeof v==='string'?v.slice(0,160):typeof v==='number'?String(v).slice(0,80):''}
function resourceName(v){return str(typeof v==='object'&&v!==null?v.name||v.resource||v.id||v.type:v)}
function safeAddon(raw,base){try{const u=new URL(raw,base);if(!u.pathname.endsWith('.json'))u.pathname=u.pathname.replace(/\/$/,'')+'/mhub-addon.json';return allowed(u.href)?u.href:null}catch{return null}}
async function boundedJSON(r,limit=LIMIT){
 if(Number(r.headers.get('content-length'))>limit)throw Error('Manifest zu groß');
 const reader=r.body?.getReader();if(!reader)throw Error('Leere Serverantwort');
 const decoder=new TextDecoder();let raw='',total=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;total+=value.byteLength;if(total>limit){await reader.cancel();throw Error('Manifest zu groß')}raw+=decoder.decode(value,{stream:true})}raw+=decoder.decode()}finally{reader.releaseLock()}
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
  if(!r.ok){await r.body?.cancel();if(target===LIVE_ADDON)throw httpLiveError(r.status);throw Error('Medienserver antwortet mit HTTP '+r.status)}
  const data=await boundedJSON(r);if(!data||typeof data!=='object'||Array.isArray(data))throw Error('Ungültiges Manifest');
  if(new URL(url).pathname==='/mhub-site.json'){
   if(!Array.isArray(data.addons)){
    if(Array.isArray(data.endpoints))return {name:str(data.name||data.id),specVersion:str(data.specVersion),siteKind:'directory',endpointCount:Math.min(data.endpoints.length,100),addons:[]};
    return {name:str(data.name||data.id),specVersion:str(data.specVersion),siteKind:'unrecognized',addons:[]};
   }
   return {name:str(data.name),specVersion:str(data.specVersion),siteKind:'addons',addons:data.addons.slice(0,100).flatMap(a=>{const endpoint=safeAddon(a?.url,url);return endpoint?[{name:str(a?.name),url:endpoint,enabled:a?.enabled!==false}]:[]})}
  }
  if(!Array.isArray(data.resources))throw Error('Kein Add-on-Manifest');
  return {name:str(data.name),identity:str(data.identity),idPrefixes:Array.isArray(data.idPrefixes)?data.idPrefixes.slice(0,40).map(str):[],types:Array.isArray(data.types)?data.types.slice(0,20).map(str):[],urlPatterns:Array.isArray(data.urlPatterns)?data.urlPatterns.slice(0,20).map(str).filter(Boolean):[],resources:[...new Set(data.resources.slice(0,100).map(resourceName).filter(Boolean))],catalogs:Array.isArray(data.catalogs)?data.catalogs.slice(0,50).filter(c=>c&&typeof c==='object').map(c=>({name:str(c.name),id:str(c.id),type:str(c.type)})):[]}
 }
 throw Error('Zu viele Weiterleitungen');
}
const VOD_ADDON='https://huhu.to/vod/mhub-addon.json';
const LIVE_ADDON='https://huhu.to/live/mhub-addon.json';
function liveId(v){const id=typeof v==='number'&&Number.isSafeInteger(v)?String(v):v;return typeof id==='string'&&/^[A-Za-z0-9_:-]{1,160}$/.test(id)?id:''}
function catalogCursor(v){if(typeof v==='number'&&Number.isSafeInteger(v))v=String(v);return typeof v==='string'&&v.length>0&&v.length<=2048&&!/[\x00-\x1f\x7f]/.test(v)?v:''}
function catalogItems(data,includeSources){
 if(!data||!Array.isArray(data.items))throw Error('Keine Katalogeinträge erhalten');
 const nextCursor=catalogCursor(data.nextCursor);return {total:data.items.length,nextCursor:nextCursor||null,truncated:Boolean(data.next||data.nextCursor||data.hasMore),items:data.items.filter(x=>x&&typeof x.name==='string').map(x=>{
  const result={name:str(x.name),type:str(x.type),description:str(x.description)};const languages=[x.languages,x.language,x.audioLanguages].flatMap(v=>Array.isArray(v)?v:[v]).filter(v=>typeof v==='string'&&v.trim()&&v.length<=120).slice(0,20);if(languages.length)result.languages=languages;const id=liveId(x.id);if(id)result.id=id;
  if(includeSources)result.sources=[...(typeof x.url==='string'?[{url:x.url,mimeType:x.mimeType,type:x.sourceType}]:[]),...(Array.isArray(x.sources)?x.sources:[])].slice(0,8).flatMap(s=>{try{const u=new URL(s?.url);return u.protocol==='https:'&&!u.username&&!u.password?[{url:u.href,name:str(s.name),type:str(s.type),mimeType:str(s.mimeType)}]:[]}catch{return []}});
  return result
 })};
}
async function loadCatalog(manifest,type,id,cursor=null){
 if(!allowed(manifest)||new URL(manifest).pathname==='/mhub-site.json'||!segment(type)||!segment(id))throw Error('Ungültiger Add-on-Katalog');
 const m=await metadata(manifest);if(!m.catalogs?.some(c=>c.type===type&&c.id===id))throw Error('Katalog ist nicht im öffentlichen Manifest angegeben');
 const u=new URL('catalog/'+type+'/'+id+'.json',manifest);
 if(cursor!==null){const next=catalogCursor(cursor);if(!next)throw new Error('Ungültiger Katalog-Cursor');u.searchParams.set('cursor',next)}
 const r=await fetch(u.href,{redirect:'manual',signal:AbortSignal.timeout(35000),headers:{Accept:'application/json'}});
 if(!r.ok){await r.body?.cancel();throw httpLiveError(r.status)}
 return catalogItems(await boundedJSON(r,4*1024*1024),manifest===ZDF);
}

class LiveError extends Error{constructor(message,status=502){super(message);this.status=status}}
function httpLiveError(status){
 if(status===401)return new LiveError('Anbieter verlangt eine gültige Anmeldung (HTTP 401).',401);
 if(status===403)return new LiveError('Anbieter verweigert den Zugriff (HTTP 403).',403);
 if(status===428)return new LiveError('Anbieter verlangt eine eigene Konfiguration (HTTP 428).',428);
 if(status===429)return new LiveError('Anbieter begrenzt die Anfragen (HTTP 429). Bitte später erneut versuchen.',429);
 return new LiveError('Anbieter antwortet mit HTTP '+status,status===404?404:502);
}
function safeHTTPS(value){try{const u=new URL(value);return u.protocol==='https:'&&!u.username&&!u.password?u:null}catch{return null}}
function requiredHeaders(obj){return !!(obj?.headers&&typeof obj.headers==='object'&&Object.keys(obj.headers).length)}
function streamResult(obj){
 const u=safeHTTPS(obj?.url);if(!u||requiredHeaders(obj)||obj?.kind==='website'||obj?.drm||obj?.clientFetch)return null;
 const f=String(obj.format||'').toLowerCase(),mime=String(obj.mimeType||'').toLowerCase();
 const type=f==='hls'||/\.m3u8$/i.test(u.pathname)||/mpegurl/.test(mime)?'application/vnd.apple.mpegurl':f==='mp4'||/\.(mp4|m4v)$/i.test(u.pathname)||mime==='video/mp4'?'video/mp4':f==='webm'||/\.webm$/i.test(u.pathname)||mime==='video/webm'?'video/webm':'';
 return type?{url:u.href,mimeType:type}:null;
}
function itemSources(item){
 if(!item||typeof item!=='object'||item.directory)return [];
 const own=typeof item.url==='string'?[{url:item.url,format:item.format,mimeType:item.mimeType,headers:item.headers,kind:item.kind,drm:item.drm,clientFetch:item.clientFetch}]:[];
 const all=[...own,...(Array.isArray(item.sources)?item.sources:[])];
 for(const c of (Array.isArray(item.children)?item.children:[]).slice(0,12)){
  if(c?.directory)continue;
  if(typeof c?.url==='string')all.push({url:c.url,format:c.format,mimeType:c.mimeType,headers:c.headers,kind:c.kind,drm:c.drm,clientFetch:c.clientFetch});
  if(Array.isArray(c?.sources))all.push(...c.sources.slice(0,8))
 }
 return all.slice(0,40).filter(s=>s&&s.kind!=='website'&&safeHTTPS(s.url)&&!requiredHeaders(s)&&!s.drm&&!s.clientFetch);
}
function liveResolveSource(value,patterns){
 const u=safeHTTPS(value);
 return !!(u&&HOSTS.has(u.hostname)&&!u.port&&u.pathname.startsWith('/live/play/')&&patterns.some(p=>p==='*/live/play/*'||p==='https://huhu.to/live/play/*'||p==='https://www.huhu.to/live/play/*'));
}
async function liveJSON(url){
 const first=new URL(url);let current=first;const signal=AbortSignal.timeout(20000);
 for(let i=0;i<3;i++){
  const r=await fetch(current.href,{redirect:'manual',signal,headers:{Accept:'application/json'}});
  if([301,302,303,307,308].includes(r.status)){
   const loc=r.headers.get('location');await r.body?.cancel();let dest;try{dest=new URL(loc,current)}catch{throw new LiveError('Ungültige Weiterleitung.')}
   if(!loc||dest.protocol!=='https:'||!HOSTS.has(dest.hostname)||dest.port||dest.username||dest.password||dest.pathname!==first.pathname||dest.search!==first.search||dest.hash)throw new LiveError('Nicht unterstützte Weiterleitung beim Anbieter.');
   current=dest;continue
  }
  if(!r.ok){await r.body?.cancel();throw httpLiveError(r.status)}
  const data=await boundedJSON(r);if(data?.clientFetch)throw new LiveError('Anbieter benötigt eine zusätzliche Client-Fetch-Funktion; derzeit nicht unterstützt.');
  if(!data||typeof data!=='object'||Array.isArray(data))throw new LiveError('Ungültige Anbieterantwort.');
  return data
 }
 throw new LiveError('Zu viele Weiterleitungen beim Anbieter.');
}
async function liveStage(stage,fn){try{return await fn()}catch(err){if(err instanceof LiveError&&err.status===404){const message=stage==='item'?'Senderkennung beim Anbieter nicht mehr vorhanden (HTTP 404).':stage==='resolve'?'Anbieter stellt für diesen Sender aktuell keine Stream-Adresse bereit (HTTP 404).':'Anbieterressource nicht verfügbar (HTTP 404).';const error=new LiveError(message,404);error.stage=stage;throw error}throw err}}
let liveManifestCache=null,liveManifestInFlight=null;
async function liveManifest(){
 if(liveManifestCache&&Date.now()<liveManifestCache.expires)return liveManifestCache.data;
 if(liveManifestInFlight)return liveManifestInFlight;
 const pending=metadata(LIVE_ADDON).then(data=>{liveManifestCache={data,expires:Date.now()+60000};return data});liveManifestInFlight=pending;
 try{return await pending}finally{if(liveManifestInFlight===pending)liveManifestInFlight=null}
}
async function resolveLive(id){
 if(!liveId(id))throw new LiveError('Senderkennung fehlt oder ist ungültig.',400);
 const manifest=await liveManifest();
 if(manifest.identity==='required')throw new LiveError('Der Anbieter verlangt eine gültige Client-Identität.',401);
 if(!manifest.resources?.includes('item')||!manifest.resources?.includes('resolve'))throw new LiveError('Anbieter stellt die benötigten Live-Ressourcen nicht bereit.');
 const item=await liveStage('item',()=>liveJSON(new URL('item/live/'+encodeURIComponent(id)+'.json',LIVE_ADDON)));
 const sources=itemSources(item);
 // Fetch only provider-declared public source routes; never proxy the media itself or forward credentials.
 const source=sources.find(s=>liveResolveSource(s.url,manifest.urlPatterns||[]));
 const direct=sources.filter(s=>!liveResolveSource(s.url,manifest.urlPatterns||[])).map(streamResult).find(Boolean);
 if(direct)return direct;
 if(source){const u=new URL('resolve',LIVE_ADDON);u.searchParams.set('url',source.url);const d=await liveStage('resolve',()=>liveJSON(u));const stream=streamResult(d);if(!stream)throw new LiveError('Anbieter liefert keinen direkt unterstützten oder freigegebenen Stream.');return stream}
 const error=new LiveError('Für diesen Sender wurde keine direkt unterstützte Quelle bereitgestellt.',404);error.stage='source';throw error;
}

// Public broadcaster catalogue: no media relay, credentials, or arbitrary upstream URL.
async function tmdbCatalog(params){
 const kind=params.get('kind'),cursor=params.get('cursor');
 if(!['film','serie'].includes(kind))throw new LiveError('Ungültige Kategorie.',400);
 const type=kind==='film'?'video':'series',id=kind==='film'?'movie':'series';
 const m=await metadata(TMDB);
 if(m.identity==='required')throw new LiveError('Katalog verlangt eine Anmeldung.',401);
 if(!m.catalogs?.some(c=>c.type===type&&c.id===id))throw new LiveError('Katalog nicht im Manifest angegeben.',404);
 const url=new URL('catalog/'+type+'/'+id+'.json',TMDB);
 if(cursor!==null){const c=catalogCursor(cursor);if(!c)throw new LiveError('Ungültiger Seitenzeiger.',400);url.searchParams.set('cursor',c)}
 const r=await fetch(url.href,{redirect:'error',headers:{Accept:'application/json'},signal:AbortSignal.timeout(22000)});
 if(!r.ok){await r.body?.cancel();throw httpLiveError(r.status)}
 const d=await boundedJSON(r,4*1024*1024);if(!Array.isArray(d.items))throw new LiveError('Keine Katalogdaten erhalten.');
 const items=d.items.slice(0,500).flatMap(x=>{
  const id=String(x?.ids?.tmdb||'');if(!/^\d{1,12}$/.test(id)||typeof x.name!=='string')return [];
  const poster=typeof x.images?.poster==='string'&&/^https:\/\/image\.tmdb\.org\/t\/p\/[a-zA-Z0-9_/.-]+$/.test(x.images.poster)?x.images.poster:'';
  return [{id,type:kind,title:str(x.name),year:str(x.releaseDate).slice(0,4),poster}];
 });
 return {items,nextCursor:catalogCursor(d.nextCursor)||null};
}
async function vodSearch(params){
 const q=(params.get('q')||'').trim(),offset=Number(params.get('offset')||0),kind=params.get('kind')||'film';
 if(!q||q.length>120||!['film','serie'].includes(kind)||!Number.isInteger(offset)||offset<0||offset>2400)throw new LiveError('Ungültige Suchanfrage.',400);
 const body={queries:[{fields:['title','topic'],query:q}],sortBy:'timestamp',sortOrder:'desc',future:false,offset,size:24,duration_min:kind==='film'?1800:0};
 const r=await fetch('https://mediathekviewweb.de/api/query',{method:'POST',redirect:'error',headers:{'Content-Type':'text/plain',Accept:'application/json'},body:JSON.stringify(body),signal:AbortSignal.timeout(18000)});
 if(!r.ok){await r.body?.cancel();throw httpLiveError(r.status)}
 const data=await boundedJSON(r,2*1024*1024);const rows=data?.result?.results;
 if(!Array.isArray(rows))throw new LiveError('Mediatheken liefern keine gültige Liste.');
 const items=rows.slice(0,24).flatMap(x=>{
  if(!x||typeof x.title!=='string')return [];
  const sources=[['HD',x.url_video_hd],['Standard',x.url_video],['SD',x.url_video_low]].filter(([label,u])=>typeof u==='string'&&safeHTTPS(u)).map(([label,url])=>({label,url})).filter((v,i,a)=>a.findIndex(y=>y.url===v.url)===i);
  const video=sources[0]?.url;
  const website=typeof x.url_website==='string'&&safeHTTPS(x.url_website)?x.url_website:'';
  if(!video&&!website)return [];
  return [{title:str(x.title),topic:str(x.topic),channel:str(x.channel),description:typeof x.description==='string'?x.description.slice(0,720):'',duration:Number.isFinite(x.duration)?x.duration:0,date:Number.isFinite(x.timestamp)?x.timestamp:0,url:video||'',sources,website}];
 });
 return {items,hasMore:rows.length===24,nextOffset:offset+24};
}
// Public availability listing only: links to provider websites, not a video resolver.
const PROVIDER_SITES=['justwatch.com','themoviedb.org','netflix.com','primevideo.com','amazon.de','amazon.com','disneyplus.com','apple.com','paramountplus.com','wowtv.de','sky.de','hbo.com','max.com','ardmediathek.de','zdf.de','arte.tv','3sat.de','rtlplus.de','rtl.de','joyn.de','pluto.tv','filmfriend.de','kividoo.de','rakuten.tv','magenta-tv.de','tubitv.com','youtube.com','youtu.be','mubi.com','mediathekviewweb.de','www.fernsehserien.de','plex.tv'];
function providerWebsite(value){
 const u=safeHTTPS(value);if(!u||u.port||!PROVIDER_SITES.some(host=>u.hostname===host||u.hostname.endsWith('.'+host)))return null;return u.href;
}
async function vodAvailability(params){
 const kind=params.get('kind'),id=params.get('id');if(!['film','serie'].includes(kind)||!/^\d{1,12}$/.test(id||''))throw new LiveError('Ungültige Titelkennung.',400);
 const type=kind==='film'?'video':'series';
 const manifest=await metadata(WATCH_PROVIDERS);
 if(manifest.identity==='required')throw new LiveError('Anbieter verlangt eine Anmeldung.',401);
 if(!manifest.resources.includes('source')||!manifest.idPrefixes.includes('tmdb')||(manifest.types.length&&!manifest.types.includes(type)))throw new LiveError('Anbieter unterstützt diese Titelkennung nicht.',404);
 const url=new URL('source/'+type+'/tmdb:'+id+'.json',WATCH_PROVIDERS);url.searchParams.set('language','de');url.searchParams.set('region','DE');
 const r=await fetch(url.href,{redirect:'error',headers:{Accept:'application/json'},signal:AbortSignal.timeout(18000)});
 if(!r.ok){await r.body?.cancel();throw httpLiveError(r.status)}
 const data=await boundedJSON(r);if(!Array.isArray(data?.sources))throw new LiveError('Keine gültige Anbieterantwort.',502);
 const sites=new Map();for(const s of data.sources.slice(0,50)){const url=providerWebsite(s?.url);if(!url||requiredHeaders(s)||s?.clientFetch||s?.drm)continue;sites.set(url,{name:str(s.name)||new URL(url).hostname,url})}
 return {providers:[...sites.values()],region:'DE'};
}
async function vodProviderSource(params){
 const kind=params.get('kind'),id=params.get('id'),name=(params.get('name')||'').slice(0,160);
 if(!['film','serie'].includes(kind)||!/^\d{1,12}$/.test(id||''))throw new LiveError('Ungültige Titelkennung.',400);
 const season=Number(params.get('season')||1),episode=Number(params.get('episode')||1);
 if(!Number.isInteger(season)||!Number.isInteger(episode)||season<0||season>999||episode<1||episode>9999)throw new LiveError('Ungültige Folge.',400);
 let manifest;try{manifest=await metadata(VOD_ADDON)}catch(e){throw new LiveError('VOD-Manifest nicht abrufbar: '+e.message)}
 if(manifest.identity==='required')throw new LiveError('Anbieter verlangt eine gültige Anmeldung.',401);
 if(!manifest.resources.includes('source'))throw new LiveError('Anbieter bietet keine Quellenabfrage an.',404);
 const body={type:kind==='film'?'movie':'series',ids:{tmdb:id},name,...(kind==='serie'?{episode:{ids:{},season,episode}}:{})};
 const r=await fetch(new URL('mediaurl-source.json',VOD_ADDON),{method:'POST',redirect:'error',headers:{'Content-Type':'application/json',Accept:'application/json'},body:JSON.stringify(body),signal:AbortSignal.timeout(20000)});
 if(!r.ok){await r.body?.cancel();if(r.status===400)throw new LiveError('VOD-Anfrage vom Anbieter abgelehnt (HTTP 400; Medientyp '+body.type+').',400);if(r.status===404)throw new LiveError('VOD-Quellenroute POST /vod/mediaurl-source.json nicht gefunden (HTTP 404). Anbieterprotokoll prüfen.',404);throw httpLiveError(r.status)}
 const d=await boundedJSON(r);const candidates=d===null?[]:Array.isArray(d)?d:Array.isArray(d?.sources)?d.sources:[d?.source||d];
 const sources=candidates.slice(0,40).map(streamResult).filter(Boolean);
 if(!sources.length){
 const keys=v=>v&&typeof v==='object'?Object.keys(v).slice(0,20).filter(k=>/^[a-zA-Z][a-zA-Z0-9_]{0,40}$/.test(k)):[];
 const shape=Array.isArray(d)?'Array('+d.length+')':d===null?'null':typeof d;
 throw new LiveError('Keine unterstützte Quelle. Antworttyp: '+shape+'; Felder: '+keys(d).join(', ')+'; Kandidaten: '+candidates.length+'; Quellfelder: '+keys(candidates[0]).join(', '),404);
 }
 return {sources};
}

export default {async fetch(request,env){
 const u=new URL(request.url);if(u.pathname==='/api/vod/artwork'){if(request.method!=='GET')return json({error:'Nur GET erlaubt'},405);try{const q=(u.searchParams.get('q')||'').trim(),kind=u.searchParams.get('kind')==='series'?'tvShow':'movie';if(!q||q.length>180)return json({error:'Ungültiger Titel'},400);if(env.TMDB_API_TOKEN){try{const target=new URL('https://api.themoviedb.org/3/search/'+(kind==='tvShow'?'tv':'movie'));target.search=new URLSearchParams({query:q,language:'de-DE',include_adult:'false'}).toString();const response=await fetch(target.href,{redirect:'error',headers:{Authorization:'Bearer '+env.TMDB_API_TOKEN,Accept:'application/json'},signal:AbortSignal.timeout(10000)});if(response.ok){const data=await boundedJSON(response);const results=(data.results||[]).filter(x=>typeof x.poster_path==='string'&&/^\/[a-zA-Z0-9_.-]+$/.test(x.poster_path)).map(x=>({trackName:str(x.title||x.name),releaseDate:str(x.release_date||x.first_air_date),artworkUrl100:'https://image.tmdb.org/t/p/w500'+x.poster_path}));if(results.length)return json({results})}}catch{}}else{try{const catalog=await tmdbCatalog(new URLSearchParams({kind:kind==='tvShow'?'serie':'film'}));const results=catalog.items.filter(x=>x.poster&&x.title.toLowerCase().trim()===q.toLowerCase().trim()).map(x=>({trackName:x.title,releaseDate:x.year,artworkUrl100:x.poster}));if(results.length)return json({results})}catch{}}const target=new URL('https://www.omdbapi.com/');if(!env.OMDB_API_KEY){const endpoint=new URL('https://v3-cinemeta.strem.io/catalog/'+(kind==='tvShow'?'series':'movie')+'/top/search='+encodeURIComponent(q)+'.json');const res=await fetch(endpoint.href,{redirect:'error',signal:AbortSignal.timeout(12000)});if(!res.ok)throw Error('Cinemeta HTTP '+res.status);const data=await boundedJSON(res,2*1024*1024);return json({results:(data.metas||[]).slice(0,30).map(x=>({trackName:str(x.name),releaseDate:str(x.releaseInfo||x.year),artworkUrl100:str(x.poster)}))})}target.search=new URLSearchParams({apikey:env.OMDB_API_KEY,s:q,type:kind==='tvShow'?'series':'movie'}).toString();const res=await fetch(target.href,{redirect:'error',signal:AbortSignal.timeout(12000)});if(!res.ok)throw Error('OMDb HTTP '+res.status);const data=await boundedJSON(res);return json({results:(data.Search||[]).map(x=>({trackName:str(x.Title),releaseDate:str(x.Year),artworkUrl100:str(x.Poster)}))})}catch(e){return json({error:e.message},502)}}if(u.pathname==='/api/vod/availability'){if(request.method!=='GET')return json({error:'Nur GET erlaubt'},405);try{return json(await vodAvailability(u.searchParams))}catch(e){return json({error:e.message},e instanceof LiveError?e.status:502)}}if(u.pathname==='/api/vod/provider-source'){if(request.method!=='GET')return json({error:'Nur GET erlaubt'},405);try{return json(await vodProviderSource(u.searchParams))}catch(e){return json({error:e.message},e instanceof LiveError?e.status:502)}}if(u.pathname==='/api/vod/provider-status'){if(request.method!=='GET')return json({error:'Nur GET erlaubt'},405);try{const manifest=await metadata(VOD_ADDON);return json({protocol:2,configured:true,manifest:VOD_ADDON,resources:manifest.resources,catalogs:manifest.catalogs,message:'Anbieter-Manifest geladen; Wiedergabe noch nicht geprüft.'})}catch(e){return json({protocol:2,configured:true,manifest:VOD_ADDON,error:e.message},502)}}if(u.pathname==='/api/vod/catalog'){if(request.method!=='GET')return json({error:'Nur GET erlaubt'},405);try{return json(await tmdbCatalog(u.searchParams))}catch(e){return json({error:e.name==='TimeoutError'?'Katalog antwortet zu langsam.':e.message},e instanceof LiveError?e.status:502)}}if(u.pathname==='/api/vod/search'){if(request.method!=='GET')return json({error:'Nur GET erlaubt'},405);try{return json(await vodSearch(u.searchParams))}catch(e){return json({error:e.name==='TimeoutError'?'Mediathek antwortet zu langsam.':e.message},e instanceof LiveError?e.status:502)}}if(!['/api/mhub/manifest','/api/mhub/catalog','/api/mhub/resolve-live'].includes(u.pathname))return env.ASSETS.fetch(request);
 if(request.method!=='GET')return json({error:'Nur GET erlaubt'},405);
 if(u.pathname==='/api/mhub/resolve-live'){
  try{return json(await resolveLive(u.searchParams.get('id')))}catch(e){return json({error:e.name==='TimeoutError'?'Zeitlimit beim Anbieter überschritten':e instanceof TypeError?'Anbieter nicht erreichbar':e.message,...(e.stage?{stage:e.stage}:{})},e instanceof LiveError?e.status:502)}
 }
 const target=u.searchParams.get('url');if(!allowed(target))return json({error:'Nur bekannte öffentliche MHUB-Manifest-Adressen erlaubt'},400);
 try{return json(u.pathname==='/api/mhub/catalog'?await loadCatalog(target,u.searchParams.get('type'),u.searchParams.get('id'),u.searchParams.get('cursor')):await metadata(target))}catch(e){return json({error:e.name==='TimeoutError'?'Zeitlimit beim Medienserver überschritten':e instanceof TypeError?'Medienserver nicht erreichbar':e.message},e instanceof LiveError?e.status:502)}
}};
