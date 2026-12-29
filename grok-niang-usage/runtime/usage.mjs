// Adapted from GPT-Niang (MIT, T7moris and contributors) and Claude-Niang
// (MIT, Gryphus-Triune): the snapshot format and file helpers come from the
// former, the WebView2 helper protocol from the latter.
import fs from 'node:fs';
import path from 'node:path';
import {spawn} from 'node:child_process';
import {createHash,randomUUID} from 'node:crypto';
import {identifyPlan,isUnifiedPlan} from './plan.mjs';

// cursor.com, and grok.com for plans shared with it, are read through the widget's own signed-in WebView2 profile
// (runtime/grok-browser.ps1). This module only turns that raw reply into a
// quota snapshot; it never sees session cookies, and Grok Build's own stored
// credentials are never opened.
export const errorMessages={
  NOT_LOGGED_IN:'还没有登录，点气泡打开登录窗口',
  CHALLENGE:'需要网页验证，点气泡打开窗口完成',
  RATE_LIMITED:'查询太频繁，请稍后再刷新',
  GROK_LOGIN:'没能读取 grok.com 的每周用量，请在右键菜单的账号里退出，再重新登录',
  NETWORK:'连不上额度服务，请检查网络或代理',
  SERVER:'额度服务暂时异常，请稍后再刷新',
  NO_WEBVIEW2:'缺少 Microsoft Edge WebView2 运行时，请先安装',
  NO_SDK:'挂件文件不完整（缺少 WebView2 组件），请重新安装',
  BROWSER_BUSY:'登录窗口还开着，关闭后再刷新',
  BROWSER_ERROR:'内置浏览器启动失败，稍后重试',
  TIMEOUT:'查询超时，稍后重试',
  NO_WINDOWS:'当前账户未提供可显示的额度',
  INVALID:'额度接口返回的数据无法识别，可能接口有变化'
};

export function failure(errorCode,{accountKey=null,detail=null}={}) {
  const code=Object.hasOwn(errorMessages,errorCode)?errorCode:'BROWSER_ERROR';
  // Signing out must drop the old numbers; a network hiccup must not.
  return {ok:false,queryOk:false,source:'cursor.com',windows:[],...identifyPlan(null),errorCode:code,error:errorMessages[code],
    ...(detail?{detail:String(detail).slice(0,200)}:{}),accountKey,clearPrevious:!accountKey || code==='NOT_LOGGED_IN'};
}

const round=value=>Math.round(value*10)/10;
function percent(value) {
  return typeof value==='number' && Number.isFinite(value) && value>=0?Math.min(100,value):null;
}
function cents(value) {
  return typeof value==='number' && Number.isFinite(value) && value>=0?value:null;
}
export function resetSeconds(value) {
  const ms=typeof value==='number'?value:typeof value==='string'?(/^\d{12,}$/.test(value)?Number(value):Date.parse(value)):NaN;
  return Number.isFinite(ms) && ms>0 && ms<=253402271999000?Math.floor(ms/1000):null;
}

// Reply of GET https://cursor.com/api/usage-summary.
export function normalizeSummary(summary,{now=Date.now(),accountKey=null}={}) {
  const personal=summary?.individualUsage,plan=personal?.plan;
  if(!summary || typeof summary!=='object' || Array.isArray(summary) || (!personal && !summary.membershipType))return failure('INVALID',{accountKey});
  const resetsAt=resetSeconds(summary.billingCycleEnd),startsAt=resetSeconds(summary.billingCycleStart);
  const minutes=resetsAt && startsAt && resetsAt>startsAt?Math.round((resetsAt-startsAt)/60):null;
  const windows=[];
  const add=(kind,label,used,extra={})=>{if(used!==null)windows.push({kind,label,minutes,used:round(used),remaining:round(100-used),resetsAt,...extra});};
  if(plan && plan.enabled!==false){
    const used=cents(plan.used),limit=cents(plan.limit);
    // Prefer the service's own percentage; derive it only when it is absent.
    const total=percent(plan.totalPercentUsed)??(used!==null && limit>0?Math.min(100,100*used/limit):null);
    add('included','总额度',total,limit>0?{usedCents:used,limitCents:limit}:{});
    add('first-party','自家模型',percent(plan.autoPercentUsed));
    add('third-party','其他模型',percent(plan.apiPercentUsed));
  }
  const demand=personal?.onDemand;
  const onDemand=demand?.enabled===true?{usedCents:cents(demand.used),limitCents:cents(demand.limit)}:null;
  const result={ok:windows.length>0,queryOk:true,source:'cursor.com',observedAt:now,...identifyPlan(summary.membershipType),period:'cycle',
    unlimited:summary.isUnlimited===true,windows,onDemand,accountKey,clearPrevious:windows.length===0 || !accountKey};
  if(!windows.length){result.errorCode='NO_WINDOWS';result.error=result.unlimited?'当前套餐不限量':errorMessages.NO_WINDOWS;}
  return result;
}

// Reply of GET https://grok.com/dashboard/api/dashboard/v2/usage-status?scope=user. These
// plans have one weekly limit; other models are paid from separate credits.
export function normalizeWeekly(value,plan,{now=Date.now(),accountKey=null}={}) {
  if(!value || typeof value!=='object' || Array.isArray(value))return failure('INVALID',{accountKey});
  const weekly=value.weeklyIncludedUsage,used=cents(weekly?.usedCents),limit=cents(weekly?.budgetCents);
  if(used===null || !(limit>0))return {...failure('NO_WINDOWS',{accountKey}),...identifyPlan(plan)};
  const percentUsed=round(Math.min(100,100*used/limit)),resetsAt=resetSeconds(weekly.resetsAt);
  return {ok:true,queryOk:true,source:'grok.com',observedAt:now,...identifyPlan(plan),period:'weekly',unlimited:false,
    windows:[{kind:'included',label:'每周额度',minutes:10080,used:percentUsed,remaining:round(100-percentUsed),resetsAt,usedCents:used,limitCents:limit}],
    onDemand:null,accountKey,clearPrevious:!accountKey};
}

function requestText(request) {
  if(typeof request?.body!=='string')return '';
  if(request.bodyEncoding!=='json-string')return request.body;
  try{const text=JSON.parse(request.body);return typeof text==='string'?text:'';}catch{return '';}
}

// Raw helper result -> snapshot. Web challenges are reported, never solved.
export function normalizeBundle(bundle,{now=Date.now(),accountKey=null}={}) {
  if(!bundle || typeof bundle!=='object')return failure('BROWSER_ERROR',{accountKey});
  if(bundle.errorCode)return failure(bundle.errorCode,{accountKey,detail:bundle.error});
  const summary=readReply(bundle.requests?.usage,{accountKey,signedOut:'NOT_LOGGED_IN'});
  if(summary.failed)return summary.failed;
  if(summary.value?.error==='not_authenticated')return failure('NOT_LOGGED_IN',{accountKey});
  const plan=identifyPlan(summary.value?.membershipType).plan;
  if(!isUnifiedPlan(plan))return normalizeSummary(summary.value,{now,accountKey});
  // Never fall back to the summary here: its 0 used would look like a real number.
  const weekly=readReply(bundle.requests?.weekly,{accountKey,signedOut:'GROK_LOGIN'});
  return weekly.failed??normalizeWeekly(weekly.value,plan,{now,accountKey});
}
function readReply(request,{accountKey,signedOut}) {
  const code=(errorCode,detail)=>({failed:failure(errorCode,{accountKey,detail})});
  if(!request)return code('BROWSER_ERROR');
  const status=Number.isSafeInteger(request.status)?request.status:0,text=requestText(request).trim();
  if(!status)return code(request.error==='TIMEOUT'?'TIMEOUT':'NETWORK',request.error);
  if(status===401 || (status>=300 && status<400))return code(signedOut);
  if(request.cfMitigated || (status===403 && /text\/html/i.test(request.contentType??'')))return code('CHALLENGE');
  if(status===403)return code(signedOut);
  if(status===429)return code('RATE_LIMITED');
  if(status>=500)return code('SERVER');
  if(status!==200)return code('INVALID','HTTP '+status);
  try{return {value:JSON.parse(text)};}catch{return code('INVALID','HTTP '+status);}
}

// Each sign-in writes a random id. It ties a snapshot to one sign-in without
// storing anything about the account itself.
export function sessionKey(dataDir) {
  try{
    const session=JSON.parse(fs.readFileSync(path.join(dataDir,'session.json'),'utf8').replace(/^\uFEFF/,''));
    if(session.state!=='signed-in' || typeof session.id!=='string' || !session.id)return null;
    return createHash('sha256').update('grok-niang:'+session.id).digest('hex');
  }catch{return null;}
}

export function runBrowserFetch(config,{spawnProcess=spawn,timeoutMs=75000}={}) {
  return new Promise(resolve=>{
    const outFile=path.join(config.dataDir,'fetch',randomUUID()+'.json');
    const command=path.join(process.env.WINDIR??'C:\\Windows','System32','WindowsPowerShell','v1.0','powershell.exe');
    const script=path.join(config.appDir,'runtime','grok-browser.ps1');
    let finished=false,child,timer;
    const finish=value=>{
      if(finished)return;finished=true;clearTimeout(timer);process.removeListener('exit',stop);
      try{fs.unlinkSync(outFile);}catch{}
      resolve(value);
    };
    const stop=()=>{try{child?.kill();}catch{}};
    try{
      fs.mkdirSync(path.dirname(outFile),{recursive:true});
      child=spawnProcess(command,['-NoLogo','-NoProfile','-NonInteractive','-STA','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File',script,'-Mode','fetch','-DataDir',config.dataDir,'-OutFile',outFile],{windowsHide:true,stdio:'ignore'});
    }catch(error){finish({errorCode:'BROWSER_ERROR',error:error.message});return;}
    timer=setTimeout(()=>{stop();finish({errorCode:'TIMEOUT'});},timeoutMs);
    process.once('exit',stop);
    child.on('error',error=>finish({errorCode:'BROWSER_ERROR',error:error.message}));
    child.on('close',code=>{
      let bundle=null;try{bundle=JSON.parse(fs.readFileSync(outFile,'utf8').replace(/^\uFEFF/,''));}catch{}
      finish(bundle??{errorCode:'BROWSER_ERROR',error:'helper exit '+code});
    });
  });
}

export async function readUsage(config,{onAccount=()=>{},fetchBundle=runBrowserFetch,now=Date.now}={}) {
  const accountKey=sessionKey(config.dataDir);
  onAccount(accountKey);
  // Without a sign-in there is nothing to ask, so no browser is started.
  if(!accountKey)return failure('NOT_LOGGED_IN');
  const bundle=await fetchBundle(config);
  // After a sign-in or sign-out during the request, this reply belongs to the
  // previous account: drop it and ask again.
  if(sessionKey(config.dataDir)!==accountKey)return readUsage(config,{onAccount,fetchBundle,now});
  return normalizeBundle(bundle,{now:now(),accountKey});
}

const pauseSync=ms=>Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,ms);
export function atomicJson(file,data) {
  fs.mkdirSync(path.dirname(file),{recursive:true});
  const tmp=file+'.'+process.pid+'.'+randomUUID()+'.tmp';
  try{
    fs.writeFileSync(tmp,JSON.stringify(data,null,2)+'\n');
    // Windows refuses the rename for a moment while a reader has the file open.
    for(let attempt=1;;attempt++){
      try{fs.renameSync(tmp,file);break;}
      catch(error){if(attempt>=5 || !['EPERM','EBUSY','EACCES'].includes(error?.code))throw error;pauseSync(15);}
    }
  }finally{try{fs.unlinkSync(tmp);}catch{}}
}

export const STALE_MS=660000;
export function freshness(window,observedAt,now=Date.now()) {
  if(!window || !Number.isFinite(observedAt))return 'unavailable';
  if(Number.isFinite(window.resetsAt) && window.resetsAt>0 && window.resetsAt*1000<=now)return 'expired';
  return now-observedAt>STALE_MS?'stale':'fresh';
}
