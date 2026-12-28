// Grok Build "stop" hook. Records only that a reply ended: a hashed
// conversation id and the time. Prompts, replies and paths are not stored.
import fs from 'node:fs';
import path from 'node:path';
import {createHash,randomUUID} from 'node:crypto';
import {fileURLToPath} from 'node:url';

export function completionRecord(event,now=Date.now()) {
  if(!event || typeof event!=='object' || event.status!=='completed')return null;
  const id=typeof event.conversation_id==='string'?event.conversation_id:'';
  const turn=typeof event.generation_id==='string' && event.generation_id?event.generation_id:randomUUID();
  const hash=value=>createHash('sha256').update(value).digest('hex').slice(0,16);
  return {type:'completion',sessionId:hash(id||'unknown'),turnId:hash(id+'\0'+turn),endedAt:now};
}
export function appendCompletion(file,record) {
  fs.mkdirSync(path.dirname(file),{recursive:true});
  // Only the newest events matter; keep the file from growing without bound.
  try{if(fs.statSync(file).size>65536)fs.unlinkSync(file);}catch{}
  fs.appendFileSync(file,JSON.stringify(record)+'\n');
}

if(process.argv[1] && fileURLToPath(import.meta.url)===path.resolve(process.argv[1])){
  // A reminder must never disturb the agent: always answer {} and exit 0.
  const done=()=>{process.stdout.write('{}\n',()=>process.exit(0));};
  setTimeout(done,3000).unref();
  let input='';process.stdin.setEncoding('utf8');
  process.stdin.on('data',chunk=>{input+=chunk;if(input.length>4*1024*1024)done();});
  process.stdin.on('end',()=>{
    try{
      const record=completionRecord(JSON.parse(input.replace(/^\uFEFF/,'')));
      const dataDir=process.argv[2];
      if(record && dataDir && path.isAbsolute(dataDir))appendCompletion(path.join(dataDir,'completions.jsonl'),record);
    }catch{}
    done();
  });
}
