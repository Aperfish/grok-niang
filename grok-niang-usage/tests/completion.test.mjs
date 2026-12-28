import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {completionRecord} from '../runtime/completion-hook.mjs';
import {CompletionMonitor} from '../runtime/completion-monitor.mjs';

const hook=fileURLToPath(new URL('../runtime/completion-hook.mjs',import.meta.url));
const temporary=t=>{const dir=fs.mkdtempSync(path.join(os.tmpdir(),'grok-niang-hook-'));t.after(()=>fs.rmSync(dir,{recursive:true,force:true}));return dir;};

test('only completed replies are recorded, without the original ids',()=>{
  const record=completionRecord({status:'completed',conversation_id:'conversation',generation_id:'turn'},5);
  assert.equal(record.endedAt,5);assert.doesNotMatch(JSON.stringify(record),/conversation|"turn"/);
  for(const event of [null,{},{status:'aborted'},{status:'error'},'completed'])assert.equal(completionRecord(event),null);
});
test('the hook always answers {} and never fails',t=>{
  const dir=temporary(t),run=(input,...args)=>spawnSync(process.execPath,[hook,...args],{input,encoding:'utf8'});
  for(const [input,args] of [['not json',[dir]],['',[dir]],['{"status":"completed"}',[]],['{"status":"completed"}',['relative']],['\uFEFF{"status":"completed","conversation_id":"c","generation_id":"g","prompt":"private text"}',[dir]]]){
    const result=run(input,...args);assert.equal(result.status,0);assert.equal(result.stdout.trim(),'{}');
  }
  const text=fs.readFileSync(path.join(dir,'completions.jsonl'),'utf8');
  assert.equal(text.trim().split('\n').length,1);assert.doesNotMatch(text,/private/);
});
test('the monitor skips old events, joins split lines and reports each reply once',t=>{
  const file=path.join(temporary(t),'completions.jsonl'),seen=[];
  const line=(turnId,endedAt=1)=>JSON.stringify({type:'completion',sessionId:'s',turnId,endedAt})+'\n';
  fs.writeFileSync(file,line('old'));
  const monitor=new CompletionMonitor({file,intervalMs:3600000,onNotification:event=>seen.push(event.turnId)});t.after(()=>monitor.stop());
  monitor.start();monitor.scan();assert.deepEqual(seen,[]);
  const next=line('new');fs.appendFileSync(file,next.slice(0,20));monitor.scan();assert.deepEqual(seen,[]);
  fs.appendFileSync(file,next.slice(20)+'garbage\n'+next);monitor.scan();monitor.scan();assert.deepEqual(seen,['new']);
  // The hook starts a new file once the old one is large.
  fs.writeFileSync(file,line('after-reset'));monitor.scan();assert.deepEqual(seen,['new','after-reset']);
  fs.unlinkSync(file);monitor.scan();fs.writeFileSync(file,line('recreated'));monitor.scan();assert.deepEqual(seen,['new','after-reset','recreated']);
});
