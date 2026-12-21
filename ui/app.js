'use strict'
const $=id=>document.getElementById(id)
const post=(op,args={})=>webkit.messageHandlers.pulse.postMessage({op,...args})
window.onerror=(s,f,l)=>post('log',{s:s+' @'+l})
let hosts=[],client='',edit=null,live=false,side=false,timer
let credentials=[],selected=null,editingCredential=null
const panes=new Map()
const uuid=()=>crypto.randomUUID()
function el(tag,text='',cls=''){
  const e=document.createElement(tag);e.className=cls;e.textContent=text;return e
}
function btn(text,fn,cls='plain',title=''){
  const b=el('button',text,cls);b.onclick=fn;b.title=title;return b
}
function toast(s){
  const t=$('toast'),dialog=[...document.querySelectorAll('dialog[open]')].pop()
  ;(dialog||document.body).append(t)
  t.textContent=s;t.hidden=false;clearTimeout(timer);timer=setTimeout(()=>t.hidden=true,4000)
}
function ask(q,d,yes,fn){
  $('question').textContent=q;$('detail').textContent=d;$('yes').textContent=yes
  $('yes').onclick=()=>{$('ask').close();fn()}
  $('ask').showModal()
}
$('no').onclick=()=>$('ask').close()
function selectCredential(c){
  selected=c
  $('choose').textContent=c?`${c.name} · ${c.user}`:'Kayıt seç…'
  $('manual').hidden=!c
  $('username').hidden=$('secret').hidden=!!c
  const f=$('form').elements
  f.user.disabled=f.password.disabled=f.clear.disabled=!!c
  const saved=edit?.saved&&!edit.credentialID
  f.password.placeholder=saved?'Kayıtlı · boş bırakırsanız korunur':'SSH anahtarı veya elle giriş'
  $('clearbox').hidden=!!c||!saved
}
function usage(c){return hosts.filter(h=>h.credentialID===c.id).length}
function renderPool(){
  const list=$('records'),q=$('filter').value.trim().toLowerCase()
  list.replaceChildren()
  for(const c of credentials){
    if(!(c.name+' '+c.user).toLowerCase().includes(q))continue
    const row=el('div','','row'),info=el('div','','grow')
    info.append(el('strong',c.name),el('span',`${c.user} · ${usage(c)} makine`))
    row.append(info)
    if($('editor').open)row.append(btn('Seç',()=>{selectCredential(c);$('pool').close()},'primary'))
    else row.append(btn('Düzenle',()=>credentialEditor(c),''))
    list.append(row)
  }
  if(!list.childElementCount)list.append(el('p',credentials.length?'Eşleşen kayıt yok.':'Henüz kayıt yok. “Yeni kayıt” ile başlayın.'))
}
function openPool(){
  disarm()
  $('poolTitle').textContent=$('editor').open?'Kimlik bilgisi seç':'Kimlik bilgileri'
  $('filter').value='';renderPool();$('pool').showModal();$('filter').focus()
}
function credentialEditor(c=null){
  editingCredential=c
  const f=$('credentialForm').elements,count=c?usage(c):0
  $('credentialTitle').textContent=c?'Kimlik bilgisini düzenle':'Yeni kimlik bilgisi'
  f.name.value=c?.name||'';f.user.value=c?.user||''
  f.password.value='';f.password.required=!c
  f.password.placeholder=c?'Boş bırakırsanız korunur':''
  $('usage').textContent=count?`${count} makine kullanıyor. Silmek için önce bağlantıları kaldırın.`:''
  $('deleteCredential').hidden=!c;$('deleteCredential').disabled=count>0
  $('credentialEditor').showModal();f.name.focus()
}
$('credentials').onclick=$('choose').onclick=openPool
$('manual').onclick=()=>selectCredential(null)
$('filter').oninput=renderPool
$('closePool').onclick=()=>$('pool').close()
$('addCredential').onclick=()=>credentialEditor()
$('closeCredential').onclick=()=>$('credentialEditor').close()
$('credentialEditor').onclose=()=>{$('credentialForm').reset();$('toast').hidden=true}
$('deleteCredential').onclick=()=>post('deleteCredential',{id:editingCredential.id})
$('credentialForm').onsubmit=e=>{
  e.preventDefault()
  const f=e.target.elements
  post('saveCredential',{id:editingCredential?.id||uuid(),name:f.name.value.trim(),user:f.user.value.trim(),password:f.password.value})
}
function editor(h=null){
  disarm();edit=h
  $('form').reset()
  $('formtitle').textContent=h?'Makineyi düzenle':'Makine ekle'
  const fields=$('form').elements
  for(const k of ['name','client','cluster','role','host','port','user'])
    fields[k].value=(h||{client,port:22})[k]||''
  selectCredential(credentials.find(c=>c.id===h?.credentialID))
  $('remove').hidden=!h
  $('editor').showModal();fields.name.focus()
}
$('form').onsubmit=e=>{
  e.preventDefault()
  const obj=Object.fromEntries(new FormData(e.target))
  if(selected){obj.credentialID=selected.id;obj.user=selected.user}
  for(const k in obj)if(k!=='password')obj[k]=obj[k].trim()
  post('save',{...obj,id:edit?.id||uuid(),star:edit?.star||false,clear:!!obj.clear})
}
$('editor').onclose=()=>{$('form').reset();$('toast').hidden=true}
$('cancel').onclick=()=>$('editor').close()
$('remove').onclick=()=>post('delete',{id:edit.id})
$('first').onclick=$('new').onclick=()=>editor()
$('search').oninput=render
$('search').onkeydown=e=>{
  if(e.key==='Enter')document.querySelector('.open')?.click()
  if(e.key==='Escape'){$('search').value='';render();$('search').blur()}
}
function render(){
  const clients=[...new Set(hosts.map(h=>h.client))].sort()
  if(!clients.includes(client))client=''
  $('clients').replaceChildren(...clients.map(x=>new Option(x,x)))
  $('clusters').replaceChildren(...[...new Set(hosts.map(h=>h.cluster))].map(x=>new Option(x,x)))
  $('tabs').replaceChildren(...['',...clients].map(c=>btn(c||'Tümü',()=>{
    client=c;$('search').value='';disarm();render()
  },client===c?'active':'')))
  $('tabs').querySelector('.active')?.scrollIntoView({block:'nearest',inline:'nearest'})
  const q=$('search').value.toLowerCase().trim()
  const list=hosts.filter(h=>(!client||h.client===client)&&
    [h.name,h.host,h.role,h.user,h.cluster,h.client].join(' ').toLowerCase().includes(q))
    .sort((a,b)=>b.star-a.star||a.name.localeCompare(b.name,'tr'))
  $('count').textContent=list.length
  const inv=$('inventory');inv.replaceChildren()
  if(!list.length)inv.append(el('p',hosts.length?'Eşleşen makine yok.':'Henüz makine yok. Müşteri ve cluster grupları ilk kayıtta oluşur.'))
  const groups=new Map()
  for(const h of list){
    const key=JSON.stringify([h.client,h.cluster])
    if(!groups.has(key))groups.set(key,[])
    groups.get(key).push(h)
  }
  for(const group of groups.values()){
    const h=group[0],title=(client?'':h.client+' / ')+h.cluster
    const box=el('details'),sum=el('summary',title)
    box.open=true
    sum.prepend(btn('▷ '+group.length,e=>{
      e.preventDefault()
      ask('Grubu aç?',group.map(x=>x.name+' · '+x.host).join('\n'),'Bağlan',()=>group.forEach(x=>start(x)))
    },'plain','Listelenen makineleri aç'))
    box.append(sum)
    for(const m of group){
      const row=el('div','','machine')
      const link=btn('',()=>start(m),'open plain',m.user+'@'+m.host+':'+m.port+' · '+m.role)
      link.append(el('strong',m.name),el('span',m.host+(m.role?' · '+m.role:''),'meta'))
      row.append(btn(m.star?'★':'☆',()=>post('star',{id:m.id}),m.star?'plain star':'plain','Favori'),link,
        btn('⧉',()=>{post('copy',{s:m.host});toast('Adres kopyalandı')},'plain','IP kopyala'),
        btn('•••',()=>editor(m),'plain','Düzenle'))
      box.append(row)
    }
    inv.append(box)
  }
  $('quick').replaceChildren()
  $('hint').textContent=hosts.length?'Sol listeden bir makine seçin veya ▷ ile bir cluster açın.':'İlk makinenizi ekleyin veya üç yerel terminalde ortak yazmayı deneyin.'
  $('quickTitle').textContent=list.length?'Hızlı bağlantı':'Hızlı başlangıç'
  function card(icon,title,desc,fn){
    const c=btn('',fn,'card');c.append(el('em',icon),el('strong',title),el('p',desc));$('quick').append(c)
  }
  if(list.length)list.slice(0,6).forEach(h=>card(h.star?'★':'›_',h.name,h.client+' / '+h.cluster+' · '+h.host,()=>start(h)))
  else {
    card('⌘ N','SSH bağlantısı','Müşteri ve cluster ile kaydet.',()=>editor())
    card('⌘ T','Yerel terminal','Mac üzerinde zsh aç.',()=>start())
    card('◎','Ortak yazma','Üç yerel oturumla dene.',lab)
  }
}
function active(){return [...panes.values()].filter(p=>!p.ended&&p.check.checked)}
function disarm(){
  live=false
  $('warning').hidden=true;$('cast').classList.remove('live');$('cast').textContent='◎　Ortak yaz'
  for(const p of panes.values()){p.box.classList.remove('live');p.key.disabled=false}
}
window.disarm=disarm
$('cast').onclick=()=>{
  if(live)return disarm()
  const a=active()
  if(a.length<2)return toast('En az iki açık terminalin sol üst kutusunu seçin.')
  ask('Ortak yazma açılsın mı?',a.map(p=>p.label).join('\n')+'\n\nSeçili bir terminalde yazdığınız ve yapıştırdığınız her şey bu hedeflere gider. Önce girişleri tamamlayın. Parola yazmayın.','Yayını aç',()=>{
    if(a.some(p=>p.ended))return
    live=true;$('warning').hidden=false
    $('warning').textContent='●  YAYINDA　'+a.length+' oturuma yazılıyor. Parola girmeyin.　⌘ ⇧ B ile durdurun.'
    $('cast').classList.add('live');$('cast').textContent='■　Durdur'
    for(const p of panes.values()){p.box.classList.toggle('live',a.includes(p));p.key.disabled=true}
    a[0].term.focus()
  })
}
function arrange(){
  const n=panes.size
  $('grid').hidden=!n;$('home').hidden=!!n
  $('total').textContent=n+' panel'
  $('grid').style.gridTemplateColumns='repeat('+(side?n:n===1?1:n>4?3:2)+',minmax('+(side?'280px':'0')+',1fr))'
  for(const p of panes.values())p.box.style.gridColumn=''
  if(!side&&n===3)[...panes.values()][2].box.style.gridColumn='1/-1'
}
$('layout').onclick=()=>{side=!side;arrange()}
let seq=0
function start(h=null){
  disarm()
  const id=uuid(),box=el('div','','pane'),bar=el('div','','bar'),area=el('div','','term')
  const label=h?h.client+' / '+h.name+' · '+h.user+'@'+h.host+':'+h.port:'Yerel · zsh '+(++seq)
  const check=el('input');check.type='checkbox';check.title='Ortak yazma hedefi';check.onchange=disarm
  const key=btn('Parola',()=>{if(!live)post('password',{id})},'plain','SSH istemine kayıtlı parolayı gönder')
  key.hidden=!h?.saved
  const title=el('span',label);title.title=label
  const term=new Terminal({fontFamily:'Menlo, monospace',fontSize:13,lineHeight:1.16,cursorBlink:true,scrollback:5000,theme:{background:'#090e13',foreground:'#d7e5eb',cursor:'#51efbd',green:'#56e5ae',blue:'#71aef4',selectionBackground:'#265450'}})
  const fit=new FitAddon.FitAddon()
  const observer=new ResizeObserver(()=>{if(area.clientWidth>40&&area.clientHeight>40)fit.fit()})
  const p={id,box,check,term,label,key,title}
  panes.set(id,p)
  function close(){
    disarm();post('stop',{id});observer.disconnect();term.dispose();panes.delete(id);box.remove();arrange()
  }
  const retry=btn('↻',()=>{
    const current=h?hosts.find(m=>m.id===h.id):null
    if(h&&!current)return toast('Makine artık kayıtlı değil.')
    close();start(current)
  },'plain','Yeniden bağlan');retry.hidden=true;p.retry=retry
  bar.append(check,title,key,retry,btn('×',()=>p.ended?close():ask('Oturumu kapat?',label,'Kapat',close)))
  box.append(bar,area);$('grid').append(box);arrange()
  term.loadAddon(fit);term.open(area)
  post('start',{id:h?.id||'',sid:id})
  term.onResize(({cols,rows})=>post('resize',{id,cols,rows}))
  // xterm 6 emits this marker synchronously before user data, but not protocol replies.
  let typed=false
  term._core.coreService.onUserInput(()=>{typed=true})
  term.onData(s=>{
    const user=typed
    typed=false
    if(p.ended)return
    const targets=live&&check.checked&&user?active():[p]
    for(const t of targets)post('input',{id:t.id,s})
  })
  term.attachCustomKeyEventHandler(e=>{
    if(!e.metaKey)return true
    if(e.key==='c'&&term.hasSelection()&&e.type==='keydown'){post('copy',{s:term.getSelection()});e.preventDefault()}
    return false
  })
  observer.observe(area);fit.fit();term.focus()
  return p
}
function lab(){for(let i=0;i<3;i++)start().check.checked=true;toast('Üç yerel terminal seçildi. “Ortak yaz” ile yayını başlatın.')}
$('local').onclick=()=>start();$('lab').onclick=lab
document.addEventListener('keydown',e=>{
  if(!e.metaKey||document.querySelector('dialog[open]'))return
  switch(e.key.toLowerCase()){
    case 'n':editor();break
    case 'k':$('search').focus();$('search').select();break
    case 't':start();break
    case 'b':if(e.shiftKey)$('cast').click();else return;break
    default:return
  }
  e.preventDefault()
},true)
window.receive=(type,data)=>{
  switch(type){
    case 'credentials':credentials=data.sort((a,b)=>a.name.localeCompare(b.name,'tr'));break
    case 'credentialSaved':{
      $('credentialEditor').close()
      if($('editor').open){
        selectCredential(credentials.find(c=>c.id===data));$('pool').close()
      }else{
        $('filter').value='';renderPool()
      }
      break
    }
    case 'hosts':hosts=data;render();$('status').textContent='◇　Yerel kasa · AES-256';break
    case 'saved':
      if(data==='save'){client=$('form').elements.client.value.trim();$('search').value='';render()}
      $('editor').close();break
    case 'error':toast(data);break
    case 'out':panes.get(data[0])?.term.write(Uint8Array.from(atob(data[1]),c=>c.charCodeAt(0)));break
    case 'end':{
      const p=panes.get(data);if(!p)return
      disarm();p.ended=true;p.check.disabled=true;p.key.hidden=true;p.retry.hidden=false
      p.title.textContent='Bitti · '+p.label;p.term.writeln('\r\n[Oturum kapandı]');break
    }
    case 'test':test();break
  }
}
function globe(){
  const c=document.querySelector('canvas').getContext('2d')
  c.translate(418,265);c.rotate(-.32)
  for(let j=-32;j<=32;j++){
    const lat=j*Math.PI/65,r=200*Math.cos(lat)
    for(let i=0;i<r*.77;i++){
      const a=i*2*Math.PI/(r*.77)+j*.009
      const x=r*Math.cos(a),z=r*Math.sin(a),y=200*Math.sin(lat)
      const k=1+z/1000
      c.fillStyle='rgba(87,251,193,'+(z<0?.085:.45+.35*Math.sin(a*4+j*.18))+')'
      c.beginPath();c.arc(x*k,y*k,1.65*k,0,7);c.fill()
    }
  }
  for(let i=0;i<3;i++){
    c.rotate(.67);c.strokeStyle='#5aeab959';c.beginPath();c.ellipse(0,0,294,92,0,0,7);c.stroke()
    const a=1.2+i*2,x=294*Math.cos(a),y=92*Math.sin(a)
    c.shadowBlur=18;c.shadowColor='#5effce';c.fillStyle='#94ffe3';c.beginPath();c.arc(x,y,5,0,7);c.fill();c.shadowBlur=0
  }
}
function clock(){$('time').textContent=new Date().toLocaleTimeString('tr-TR')}
clock();setInterval(clock,1000);globe();render();arrange();post('init')
function test(){
  const fixture={id:uuid(),name:'test',client:'Lab',cluster:'Demo',role:'web',host:'example.test',user:'test',port:'22',saved:true}
  hosts=[fixture];render()
  editor(fixture)
  if(!$('form').elements.host.value || !document.querySelector('.open'))throw Error('editor')
  credentials=[{id:uuid(),user:'admin',name:'Lab admin'}]
  $('choose').click();$('records').querySelector('button').click()
  if(selected!==credentials[0]||new FormData($('form')).has('password'))throw Error('selection')
  $('manual').click()
  if(selected||$('form').elements.user.disabled||$('clearbox').hidden)throw Error('manual')
  credentials=[]
  $('cancel').click()
  hosts=[];render()
  lab()
  $('cast').click();$('yes').click()
  const a=[...panes.values()]
  a[0].term.input("printf 'PULSE_%d\\n' 347\r")
  setInterval(()=>{
    if(a.every(p=>{
      const b=p.term.buffer.active
      for(let i=0;i<b.length;i++)if(b.getLine(i).translateToString(true).includes('PULSE_347'))return true
      return false
    }))post('pass')
  },250)
}
