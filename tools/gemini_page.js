(()=>{window.LT={log:[],done:{},ticks:[],rw:null,q:null,run:0};const L=LT;
const sl=t=>new Promise(r=>{const e=Date.now()+t;L.ticks.push([e,r]);setTimeout(r,t)});
addEventListener('message',e=>{if(e.origin!=='http://127.0.0.1:5753')return;const d=e.data||{};if(d.tick){const n=Date.now();L.ticks=L.ticks.filter(([x,r])=>x>n||(r(),0))}if(d.ready)L.log.push('ready');if(d.q)L.q=d.q;if(d.saved)L.log.push('saved '+d.saved)});
document.addEventListener('click',e=>{e.preventDefault();e.stopPropagation();L.rw=open('http://127.0.0.1:5753/','lumibreak_rx','width=300,height=200')},{capture:true,once:true});
const big=()=>[...document.querySelectorAll('img')].filter(m=>m.naturalWidth>900&&!m.closest('user-query'));
const stop=()=>document.querySelector('button[aria-label*="停止"],button[aria-label*="Stop"]');
const fresh=async()=>{const n=[...document.querySelectorAll('a,button')].find(b=>/^(新對話|新增對話|發起新對話|New chat)$/.test((b.getAttribute('aria-label')||b.textContent).trim()));if(n){n.click();await sl(3500)}};
L.go=async(per=6)=>{const me=++L.run;L.q=null;L.rw.postMessage({want:1},'*');await sl(1500);let c=0,bad=0;
for(const [name,p,cont] of L.q||[]){if(me!==L.run)return;for(let t=0;t<3;t++){try{
 if(!(cont&&c>0&&c<per)||t){await fresh();c=0}
 const ed=document.querySelector('.ql-editor');ed.focus();document.execCommand('selectAll');document.execCommand('insertText',false,p);await sl(1500);const old=new Set(big().map(m=>m.src));
 const b=document.querySelector('button.send-button, button[aria-label*="傳送"]');if(!b){L.log.push(name+' nosend');continue}b.click();c++;
 let im=null,k=0;for(let i=0;i<120;i++){await sl(2000);im=big().find(m=>!old.has(m.src)&&m.complete);if(im&&!stop()){await sl(2500);break}const r=[...document.querySelectorAll('model-response')].pop();if(!stop()&&r&&/error|錯誤|limit|上限/.test(r.innerText))break;k=stop()?0:k+1;if(!im&&k>40)break}
 im=big().filter(m=>!old.has(m.src)).pop();const uq=[...document.querySelectorAll('user-query')].pop(),ky=(p.split('stickers: 1 ')[1]||p).slice(0,30);if(im&&uq&&!uq.textContent.includes(ky)){L.log.push(name+' MISMATCH');await sl(4000);continue}if(!im){const r=[...document.querySelectorAll('model-response')].pop();L.log.push(name+' FAIL '+(r?r.innerText.slice(-140):''));bad++;if(bad>5){L.log.push('STOP');return}await sl(20000);continue}
 const v=document.createElement('canvas');v.width=im.naturalWidth;v.height=im.naturalHeight;v.getContext('2d').drawImage(im,0,0);L.rw.postMessage({name,data:v.toDataURL('image/png')},'*');L.log.push(name+' '+v.width+'x'+v.height);bad=0;break}catch(e){L.log.push(name+' ERR '+e.message)}}}L.log.push('ALLDONE')};return 'ok'})()
