const {chromium}=require('playwright');const fs=require('fs');
const d=p=>'data:image/png;base64,'+fs.readFileSync('final/png/'+p).toString('base64');
(async()=>{const b=await chromium.launch();const p=await b.newPage();
// 1) build grayscale tint layer: diamond + trout, desaturated, contrast tuned
await p.setViewportSize({width:1024,height:1024});
await p.setContent(`<html><body style="margin:0;background:transparent"><div style="position:relative;width:1024px;height:1024px">
<img src="${d('layer-2-diamond.png')}" style="position:absolute;inset:0;filter:grayscale(1) brightness(1.45) contrast(1)"><img src="${d('layer-3-trout.png')}" style="position:absolute;inset:0;filter:grayscale(1) brightness(1.15) contrast(1.2)"></div></body></html>`);
await p.screenshot({path:'final/png/tinted-grayscale-layer.png',omitBackground:true});
const g=d('tinted-grayscale-layer.png');
const R=0.2237;
const darkT=(tint,name)=>`<div style="display:flex;flex-direction:column;align-items:center;gap:8px"><div style="position:relative;width:150px;height:150px;border-radius:${150*R}px;overflow:hidden;background:#0c0c0c;isolation:isolate">
<img src="${g}" style="position:absolute;inset:0;width:150px;height:150px"><div style="position:absolute;inset:0;background:${tint};mix-blend-mode:multiply"></div></div><span>${name}</span></div>`;
const lightT=(tint,bg,name)=>`<div style="display:flex;flex-direction:column;align-items:center;gap:8px"><div style="position:relative;width:150px;height:150px;border-radius:${150*R}px;overflow:hidden;background:${bg}">
<div style="position:absolute;inset:0;-webkit-mask:url(${g}) center/100% 100%;isolation:isolate"><div style="position:absolute;inset:0;background:${tint}"></div><img src="${g}" style="position:absolute;inset:0;width:150px;height:150px;mix-blend-mode:multiply"></div></div><span>${name}</span></div>`;
const tints=[['#7FB2FF','Blue'],['#8FD694','Green'],['#C7A3FF','Purple'],['#FF9EB5','Pink'],['#F2C66D','Gold'],['#E6E6E6','No color']];
const wallD='linear-gradient(160deg,#25313b,#0f161c 60%,#1d1a22)',wallL='linear-gradient(160deg,#e9eef3,#c9d6e2)';
const html=`<html><body style="margin:0;background:#1c1c1e;color:#eee;font:15px -apple-system,Helvetica,sans-serif"><div style="padding:30px 38px;width:1300px">
<div style="font-size:30px;font-weight:700">Breakout · Tinted icon, reworked</div>
<div style="opacity:.7;margin:6px 0 20px">Each person picks their own tint color in iOS (or lets it match the wallpaper). We only supply the gray layer below, and iOS colors it. The new layer keeps the diamond, the wave, the stripe and the eye, so it reads as the same icon in any tint.</div>
<div style="display:flex;gap:40px;align-items:flex-start">
<div><div style="background:repeating-conic-gradient(#3a3a3a 0% 25%,#2c2c2c 0% 50%) 50%/24px 24px;border-radius:12px"><img src="${g}" style="width:260px;height:260px;display:block"></div><div style="opacity:.6;margin-top:8px">The gray layer we ship</div></div>
<div><div style="font-weight:600;margin-bottom:10px">Tinted (dark)</div><div style="background:${wallD};padding:22px;border-radius:18px;display:flex;gap:18px">${tints.map(t=>darkT(t[0],t[1])).join('')}</div>
<div style="font-weight:600;margin:22px 0 10px">Tinted (light)</div><div style="background:${wallL};padding:22px;border-radius:18px;display:flex;gap:18px;color:#222">${[['#2F6FD6','#DCE9FF','Blue'],['#2E9A47','#E0F3E1','Green'],['#7A4FD0','#ECE2FF','Purple'],['#D84A72','#FFE3EA','Pink'],['#B8861B','#FBEFD3','Gold'],['#6b6b6b','#F1F1F1','No color']].map(t=>lightT(t[0],t[1],t[2])).join('')}</div></div></div>
<div style="opacity:.55;margin-top:16px;font-size:13px">These are simulations. iOS adds glass highlights, and the exact tint mapping varies a little by iOS version. Tinted is optional for each person: if you don't use it, you'll only ever see the full-color icon.</div>
</div></body></html>`;
await p.setViewportSize({width:1376,height:700});await p.setContent(html);await p.screenshot({path:'final/board-4-tinted.png',fullPage:true});
await b.close();})();
