// Follows the small event file written by completion-hook.mjs and passes new
// events to the widget, one JSON line each.
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

export class CompletionMonitor {
  constructor({file,intervalMs=1000,onNotification=()=>{}}) {
    this.file=file;this.intervalMs=intervalMs;this.onNotification=onNotification;
    this.offset=0;this.pending='';this.seen=new Set();this.timer=null;
  }
  start() {
    // Events from before the widget started are old news.
    try{this.offset=fs.statSync(this.file).size;}catch{this.offset=0;}
    this.timer=setInterval(()=>this.scan(),this.intervalMs);
  }
  scan() {
    let size;try{size=fs.statSync(this.file).size;}catch{this.offset=0;this.pending='';return;}
    if(size<this.offset){this.offset=0;this.pending='';}
    if(size===this.offset)return;
    let bytes,fd;
    try{
      fd=fs.openSync(this.file,'r');bytes=Buffer.alloc(Math.min(size-this.offset,1024*1024));
      bytes=bytes.subarray(0,fs.readSync(fd,bytes,0,bytes.length,this.offset));
    }catch{return;}finally{if(fd!==undefined)fs.closeSync(fd);}
    this.offset+=bytes.length;
    const lines=(this.pending+bytes.toString('utf8')).split('\n');this.pending=lines.pop().slice(0,4096);
    for(const line of lines){
      let event;try{event=JSON.parse(line);}catch{continue;}
      if(event?.type!=='completion' || typeof event.sessionId!=='string' || typeof event.turnId!=='string' || !Number.isFinite(event.endedAt) || this.seen.has(event.turnId))continue;
      this.seen.add(event.turnId);if(this.seen.size>512)this.seen.delete(this.seen.values().next().value);
      this.onNotification({type:'completion',sessionId:event.sessionId,turnId:event.turnId,endedAt:event.endedAt});
    }
  }
  stop() {clearInterval(this.timer);this.timer=null;}
}

if(process.argv[1] && fileURLToPath(import.meta.url)===path.resolve(process.argv[1])){
  if(!process.argv[2])throw new Error('Missing completion event file');
  const monitor=new CompletionMonitor({file:process.argv[2],onNotification:event=>process.stdout.write(JSON.stringify(event)+'\n')});
  monitor.start();process.stdin.resume();
  const exit=()=>{monitor.stop();process.exit(0);};
  process.stdin.on('end',exit);process.on('SIGTERM',exit);
}
