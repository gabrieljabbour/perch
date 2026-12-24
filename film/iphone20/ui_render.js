// node ui_render.js cues.json assetsDir outDir
const {chromium}=require('playwright'),fs=require('fs'),path=require('path');
(async()=>{const [,,cues,assets,out]=process.argv;fs.mkdirSync(out,{recursive:true});
const h=fs.readFileSync(path.join(__dirname,'ui.html'),'utf8').replace('FONT','data:font/woff2;base64,'+fs.readFileSync(path.join(assets,'inter-latin-wght-normal.woff2')).toString('base64'));
const b=await chromium.launch(),L=JSON.parse(fs.readFileSync(cues)),seen={};let i=0;
await Promise.all([0,1,2,3].map(async()=>{const p=await b.newPage({viewport:{width:720,height:1500},deviceScaleFactor:1.5});p.on('pageerror',e=>{console.error(e.message);process.exit(1)});await p.setContent(h);await p.evaluate(()=>document.fonts.ready);
while(i<L.length){const [n,...a]=L[i++];await p.evaluate(a=>draw(...a),a);await p.screenshot({path:`${out}/${n}.png`})}}));await b.close();console.log(L.length,'ui frames')})()
