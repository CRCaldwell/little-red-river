const {chromium}=require('playwright');const fs=require('fs');
(async()=>{const b=await chromium.launch();
for(const [f,scale] of [['tv-top-shelf-2320x720.svg',2],['tv-top-shelf-1920x720.svg',1],['tv-top-shelf-1920x720.svg',2]]){
 const p=await b.newPage({deviceScaleFactor:scale});const s=fs.readFileSync('final/svg/'+f,'utf8');
 const m=s.match(/width="(\d+)" height="(\d+)"/);await p.setViewportSize({width:+m[1],height:+m[2]});
 await p.setContent('<html><body style="margin:0">'+s+'</body></html>');
 await p.screenshot({path:'final/png/'+f.replace('.svg',scale==2?'@2x.png':'.png')});await p.close();}
await b.close();})();
