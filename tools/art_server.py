# 出圖用接收視窗：/ 頁面把提示詞清單丟給 Gemini 分頁，並把傳回的圖存到 art/raw
import http.server,json,base64,re,os,sys
PORT=int(sys.argv[1]) if len(sys.argv)>1 else 5753;QF=sys.argv[2] if len(sys.argv)>2 else 'queue'
R=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','art')
P="""<!doctype html><meta charset=utf-8><title>lumibreak receiver</title><body>waiting<script>
const G='https://gemini.google.com';
addEventListener('message',async e=>{if(e.origin!==G)return;const m=e.data||{};
if(m.want){const q=await(await fetch('/todo')).json();e.source.postMessage({q},G)}
if(m.name){const r=await fetch('/save?name='+m.name,{method:'POST',body:m.data});document.body.append(' '+m.name+' '+await r.text());e.source.postMessage({saved:m.name},G)}});
if(!location.search.includes('tick'))opener&&opener.postMessage({ready:1},G);
new Worker(URL.createObjectURL(new Blob(['setInterval(()=>postMessage(1),500)']))).onmessage=()=>opener&&opener.postMessage({tick:1},G)</script>""".encode()
class H(http.server.BaseHTTPRequestHandler):
  def out(s,b,t='text/html'): s.send_response(200);s.send_header('Content-Type',t);s.send_header('Content-Length',str(len(b)));s.end_headers();s.wfile.write(b)
  def do_GET(s):
    if s.path=='/todo':
      q=json.load(open(R+f'/{QF}.json'));s.out(json.dumps([x for x in q if not os.path.exists(f'{R}/raw/{x[0]}.png')]).encode(),'application/json')
    else: s.out(P)
  def do_POST(s):
    n=re.sub(r'[^\w-]','',s.path.split('name=')[-1]);d=base64.b64decode(s.rfile.read(int(s.headers['Content-Length'])).split(b',',1)[1]);open(f'{R}/raw/{n}.png','wb').write(d);print(n,len(d),flush=True);s.out(b'ok')
  def log_message(s,*a):pass
http.server.ThreadingHTTPServer(('127.0.0.1',PORT),H).serve_forever()
