import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {normalizeSummary,normalizeBundle,readUsage,sessionKey,freshness,STALE_MS} from '../runtime/usage.mjs';
import {mergeUsageSnapshot} from '../runtime/refresh-queue.mjs';

const now=Date.parse('2026-12-28T00:00:00Z');
const summary=(plan={},extra={})=>({billingCycleStart:'2026-12-26T06:05:31Z',billingCycleEnd:'2027-01-26T06:05:31Z',membershipType:'free',
  individualUsage:{plan:{enabled:true,used:13,limit:100,remaining:87,autoPercentUsed:26,apiPercentUsed:0,totalPercentUsed:13,...plan},onDemand:{enabled:false}},...extra});
const reply=(status,body,extra={})=>({ok:true,requests:{usage:{status,contentType:'application/json',body:typeof body==='string'?body:JSON.stringify(body),bodyEncoding:'text',...extra}}});
function dataDir(t,session) {
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'grok-niang-usage-'));t.after(()=>fs.rmSync(dir,{recursive:true,force:true}));
  if(session)fs.writeFileSync(path.join(dir,'session.json'),JSON.stringify(session));return dir;
}

test('the three quota rows, plan and shared reset time are read from the summary',()=>{
  const result=normalizeSummary(summary(),{now,accountKey:'k'});
  assert.equal(result.ok,true);assert.equal(result.planLabel,'Free');
  assert.deepEqual(result.windows.map(w=>[w.kind,w.used,w.remaining]),[['included',13,87],['first-party',26,74],['third-party',0,100]]);
  assert.ok(result.windows.every(w=>w.resetsAt===Date.parse('2027-01-26T06:05:31Z')/1000));
});
// Shape of a signed-in reply for a new Premium subscription (2026-12-28).
test('a Premium reply is weekly and never shows the month end as its reset',()=>{
  const r=normalizeSummary({billingCycleStart:'2026-12-01T00:00:00.000Z',billingCycleEnd:'2027-01-01T00:00:00.000Z',membershipType:'premium',limitType:'user',isUnlimited:false,
    individualUsage:{plan:{enabled:true,used:0,limit:4615,remaining:4615,breakdown:{included:0,bonus:0,total:0},autoPercentUsed:0,apiPercentUsed:0,totalPercentUsed:0},onDemand:{enabled:false,used:0,limit:null,remaining:null}},teamUsage:{}},{accountKey:'k'});
  assert.equal(r.planLabel,'Premium');assert.equal(r.planKnown,true);assert.equal(r.onDemand,null);
  assert.deepEqual(r.windows.map(w=>[w.label,w.remaining,w.resetsAt]),[['每周额度',100,null],['自家模型',100,null],['其他模型',100,null]]);
  assert.equal(r.period,'weekly');assert.ok(r.windows.every(w=>w.minutes===10080));
});
test('a missing percentage is never invented',()=>{
  const missing=normalizeSummary(summary({autoPercentUsed:undefined,apiPercentUsed:'12',totalPercentUsed:undefined,limit:0}),{now,accountKey:'k'});
  assert.equal(missing.ok,false);assert.equal(missing.errorCode,'NO_WINDOWS');assert.deepEqual(missing.windows,[]);
  const derived=normalizeSummary(summary({totalPercentUsed:undefined,used:500,limit:2000}),{now,accountKey:'k'});
  assert.equal(derived.windows[0].used,25);
  assert.equal(normalizeSummary(summary({totalPercentUsed:140}),{now,accountKey:'k'}).windows[0].remaining,0);
});
test('on-demand spending is kept in cents and only when enabled',()=>{
  const value=summary();assert.equal(normalizeSummary(value,{now,accountKey:'k'}).onDemand,null);
  value.individualUsage.onDemand={enabled:true,used:250,limit:null};
  assert.deepEqual(normalizeSummary(value,{now,accountKey:'k'}).onDemand,{usedCents:250,limitCents:null});
});
test('failed replies map to a reason without quota numbers',()=>{
  const code=(...args)=>normalizeBundle(reply(...args),{now,accountKey:'k'}).errorCode;
  assert.equal(code(401,{error:'not_authenticated'}),'NOT_LOGGED_IN');
  assert.equal(code(403,'<html>',{contentType:'text/html'}),'CHALLENGE');assert.equal(code(200,'{}',{cfMitigated:'challenge'}),'CHALLENGE');
  assert.equal(code(429,''),'RATE_LIMITED');assert.equal(code(503,''),'SERVER');
  assert.equal(code(200,'not json'),'INVALID');assert.equal(code(200,{}),'INVALID');assert.equal(code(200,'[]'),'INVALID');
  assert.equal(code(0,'',{error:'TIMEOUT'}),'TIMEOUT');assert.equal(code(0,''),'NETWORK');
  assert.equal(normalizeBundle({ok:false,errorCode:'NO_WEBVIEW2'},{accountKey:'k'}).errorCode,'NO_WEBVIEW2');
  assert.equal(normalizeBundle({ok:false,errorCode:'something-new'},{accountKey:'k'}).errorCode,'BROWSER_ERROR');
  assert.equal(normalizeBundle(null).errorCode,'BROWSER_ERROR');
});
test('without a sign-in no browser is started',async t=>{
  const fetchBundle=()=>assert.fail('Must not start');
  for(const session of [null,{state:'signed-out',id:'x'},{state:'signed-in'}]){
    const result=await readUsage({dataDir:dataDir(t,session)},{fetchBundle});assert.equal(result.errorCode,'NOT_LOGGED_IN');
  }
});
test('the account key hides the sign-in id and changes with it',t=>{
  const one=sessionKey(dataDir(t,{state:'signed-in',id:'one'})),two=sessionKey(dataDir(t,{state:'signed-in',id:'two'}));
  assert.match(one,/^[0-9a-f]{64}$/);assert.notEqual(one,two);
});
test('a network failure keeps the last numbers; signing out clears them',()=>{
  const good=normalizeBundle(reply(200,summary()),{now,accountKey:'k'});
  const offline=mergeUsageSnapshot(good,normalizeBundle(reply(0,''),{now,accountKey:'k'}));
  assert.equal(offline.windows.length,3);assert.ok(offline.error);
  const signedOut=mergeUsageSnapshot(good,normalizeBundle(reply(401,''),{now,accountKey:'k'}));
  assert.deepEqual(signedOut.windows,[]);assert.equal(signedOut.errorCode,'NOT_LOGGED_IN');
});
test('old and expired windows are recognised',()=>{
  const window={resetsAt:now/1000+60};
  assert.equal(freshness(window,now,now),'fresh');assert.equal(freshness(window,now-STALE_MS-1,now),'stale');
  assert.equal(freshness(window,now,now+61000),'expired');assert.equal(freshness(null,now,now),'unavailable');
});
