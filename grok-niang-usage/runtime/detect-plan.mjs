import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {requestRefresh} from './refresh-client.mjs';
import {readJson} from './worker-state.mjs';

const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..'),configPath=path.join(root,'installation.json');
const config=readJson(configPath);
if(!config){console.error('请先运行「安装Grok娘.cmd」。');process.exit(1);}
const result=await requestRefresh(config,configPath,{timeoutMs:90000});
const report={plan:result.plan??null,planLabel:result.planLabel??'未知套餐',queryOk:result.queryOk,windows:result.windows??[],onDemand:result.onDemand??null,errorCode:result.errorCode??null,error:result.error??null};
if(process.argv.includes('--json'))console.log(JSON.stringify(report,null,2));
else {
  console.log('当前套餐：'+report.planLabel);
  for(const window of report.windows)console.log(window.label+'：剩余 '+window.remaining+'%');
  if(report.error)console.log(report.error);
}
process.exitCode=report.queryOk?0:1;
