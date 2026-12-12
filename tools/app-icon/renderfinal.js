const {chromium}=require('playwright');const fs=require('fs');
(async()=>{const b=await chromium.launch();const p=await b.newPage();
for(const f of fs.readdirSync('final/svg')){const s=fs.readFileSync('final/svg/'+f,'utf8');
 const m=s.match(/width="(\d+)" height="(\d+)"/);await p.setViewportSize({width:+m[1],height:+m[2]});
 await p.setContent('<html><body style="margin:0;background:transparent">'+s+'</body></html>');
 await p.screenshot({path:'final/png/'+f.replace('.svg','.png'),omitBackground:true});}
await b.close();})();
