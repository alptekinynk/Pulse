'use strict'
const $=id=>document.getElementById(id)
const post=(op,args={})=>webkit.messageHandlers.pulse.postMessage({op,...args})
window.onerror=(s,f,l)=>post('log',{s:s+' @'+l})
let hosts=[],client='',edit=null,live=false,side=false,timer
let credentials=[],selected=null,editingCredential=null
let catalog={clients:[],roles:[],clusters:{}},entry,revealToken,revealed=false
const kube='Kubernetes Node'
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
  $('choose').textContent=c?`${c.name} · ${c.user}`:edit?.user&&!edit.credentialID?`Mevcut · ${edit.user}`:'Kayıt seç…'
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
function visibility(show){
  $('secret').type=show?'text':'password'
  $('eye').setAttribute('aria-pressed',String(show))
  $('eye').title=show?'Parolayı gizle':'Parolayı göster'
  $('eye').setAttribute('aria-label',$('eye').title)
}
function hidePassword(){
  if(revealed)$('secret').value=''
  revealed=false;visibility(false)
}
window.hidePassword=hidePassword
window.addEventListener('blur',hidePassword)
$('secret').oninput=()=>{revealToken=null;revealed=false}
$('eye').onclick=()=>{
  if($('secret').type==='text')return hidePassword()
  if(!editingCredential||$('secret').value)return visibility(true)
  revealToken=uuid();post('reveal',{id:editingCredential.id,token:revealToken})
}
$('filter').oninput=renderPool
$('closePool').onclick=()=>$('pool').close()
$('addCredential').onclick=()=>credentialEditor()
$('closeCredential').onclick=()=>$('credentialEditor').close()
$('credentialEditor').onclose=()=>{revealToken=null;hidePassword();$('credentialForm').reset();$('toast').hidden=true}
$('deleteCredential').onclick=()=>post('deleteCredential',{id:editingCredential.id})
$('credentialForm').onsubmit=e=>{
  e.preventDefault()
  const f=e.target.elements
  post('saveCredential',{id:editingCredential?.id||uuid(),name:f.name.value.trim(),user:f.user.value.trim(),password:f.password.value})
}
const fields=$('form').elements
function options(select,values,value=''){
  const sorted=[...values].sort((a,b)=>a.localeCompare(b,'tr',{numeric:true}))
  select.replaceChildren(new Option('Seçin…',''),...sorted.map(x=>new Option(x,x)))
  select.value=values.includes(value)?value:''
}
function clusterNames(customer){
  return Object.hasOwn(catalog.clusters,customer)?catalog.clusters[customer]:[]
}
function renderSettings(){
  const kind=$('category').value,scope=$('scope').value
  $('scope').hidden=kind!=='cluster'
  $('addEntry').disabled=kind==='cluster'&&!scope
  const names=kind==='role'?catalog.roles.map(r=>r.name):kind==='client'?catalog.clients:clusterNames(scope)
  $('entries').replaceChildren()
  for(const name of [...names].sort((a,b)=>a.localeCompare(b,'tr'))){
    const row=el('div','','row')
    const count=hosts.filter(h=>h[kind]===name&&(kind!=='cluster'||h.client===scope)).length
    row.append(el('span',name,'grow'))
    if(kind==='role'&&catalog.roles.find(r=>r.name===name).clustered)row.append(el('small','Cluster'))
    row.append(el('small',count+' makine'))
    if(kind!=='role'||name!==kube)row.append(btn('Düzenle',()=>editEntry(kind,name,scope),''))
    $('entries').append(row)
  }
  if(!names.length)$('entries').append(el('p',kind==='cluster'&&!scope?'Müşteri seçin.':'Henüz kayıt yok.'))
}
function editEntry(kind,old='',scope=''){
  disarm();entry={kind,old,client:scope}
  const f=$('entryForm').elements
  $('entryTitle').textContent=({client:'Müşteri',role:'Rol',cluster:'Cluster'})[kind]+(old?' düzenle':' ekle')+(kind==='cluster'?' · '+scope:'')
  f.name.value=old;f.clustered.checked=!!catalog.roles.find(r=>r.name===old)?.clustered
  $('supportsCluster').hidden=kind!=='role';$('deleteEntry').hidden=!old
  $('entry').showModal();f.name.focus()
}
$('settings').onclick=()=>{
  disarm();options($('scope'),catalog.clients,client||catalog.clients[0])
  renderSettings();$('preferences').showModal()
}
$('closeSettings').onclick=()=>$('preferences').close()
$('category').onchange=$('scope').onchange=renderSettings
$('addEntry').onclick=()=>editEntry($('category').value,'',$('scope').value)
$('addClient').onclick=$('newClient').onclick=()=>editEntry('client')
$('newCluster').onclick=()=>editEntry('cluster','',fields.client.value)
$('closeEntry').onclick=()=>$('entry').close()
$('deleteEntry').onclick=()=>post('catalog',{...entry,name:''})
$('entryForm').onsubmit=e=>{
  e.preventDefault()
  const f=e.target.elements,name=f.name.value.trim()
  if(!name)return toast('Ad girin.')
  post('catalog',{...entry,name,clustered:f.clustered.checked})
}
function suggestNumber(){
  const type=fields.nodeType.value
  $('numberField').hidden=fields.nodeNumber.disabled=fields.nodeType.disabled||!type
  if(fields.nodeNumber.disabled)return
  const matches=h=>h.client===fields.client.value&&h.cluster===fields.cluster.value&&h.nodeType===type
  const taken=new Set(hosts.filter(matches).map(h=>h.nodeNumber))
  let number=0
  while(taken.has(number))number++
  fields.nodeNumber.value=edit&&matches(edit)?edit.nodeNumber:number
}
function dependentFields(cluster=''){
  const role=catalog.roles.find(r=>r.name===fields.role.value)
  const legacy=edit?.cluster&&(edit.role||'Diğer')===fields.role.value&&edit.client===fields.client.value
  $('clusterField').hidden=fields.cluster.disabled=!role?.clustered&&!legacy
  fields.cluster.required=!!role?.clustered
  options(fields.cluster,clusterNames(fields.client.value),cluster)
  $('newCluster').disabled=!fields.client.value
  $('typeField').hidden=fields.nodeType.disabled=role?.name!==kube
  suggestNumber()
}
fields.role.onchange=()=>{fields.nodeType.value='';dependentFields()}
fields.client.onchange=()=>dependentFields()
fields.cluster.onchange=fields.nodeType.onchange=suggestNumber
function editor(h=null){
  disarm();edit=h
  $('form').reset()
  $('formtitle').textContent=h?'Makineyi düzenle':'Makine ekle'
  for(const k of ['name','host','port','nodeType'])
    fields[k].value=(h||{client,port:22})[k]||''
  options(fields.client,catalog.clients,h?.client||client)
  options(fields.role,catalog.roles.map(r=>r.name),h?h.role||'Diğer':'')
  dependentFields(h?.cluster)
  selectCredential(credentials.find(c=>c.id===h?.credentialID))
  $('remove').hidden=!h
  $('editor').showModal();fields.name.focus()
}
$('form').onsubmit=e=>{
  e.preventDefault()
  const obj=Object.fromEntries(new FormData(e.target))
  if(selected){obj.credentialID=selected.id;obj.user=selected.user}
  else if(edit?.user&&!edit.credentialID)obj.user=edit.user
  else return openPool()
  obj.name=obj.name.trim();obj.host=obj.host.trim();obj.cluster=obj.cluster||''
  if(obj.nodeType)obj.nodeNumber=Number(obj.nodeNumber)
  post('save',{...obj,id:edit?.id||uuid(),star:edit?.star||false})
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
function roleLabel(h){return h.nodeType?h.nodeType+h.nodeNumber:h.role||'Diğer'}
function render(){
  const clients=[...catalog.clients].sort((a,b)=>a.localeCompare(b,'tr'))
  if(!clients.includes(client))client=''
  $('tabs').replaceChildren(...['',...clients].map(c=>btn(c||'Tümü',()=>{
    client=c;$('search').value='';disarm();render()
  },client===c?'active':'')))
  $('tabs').querySelector('.active')?.scrollIntoView({block:'nearest',inline:'nearest'})
  const q=$('search').value.toLowerCase().trim()
  const list=hosts.filter(h=>(!client||h.client===client)&&
    [h.name,h.host,h.role,roleLabel(h),h.user,h.cluster,h.client].join(' ').toLowerCase().includes(q))
    .sort((a,b)=>b.star-a.star||a.name.localeCompare(b.name,'tr'))
  $('count').textContent=list.length
  const inv=$('inventory');inv.replaceChildren()
  if(!list.length)inv.append(el('p',hosts.length?'Eşleşen makine yok.':'Önce müşteri ve kimlik bilgisi ekleyin.'))
  const groups=new Map()
  for(const h of list){
    const key=JSON.stringify([h.client,h.cluster,h.cluster?'':roleLabel(h)])
    if(!groups.has(key))groups.set(key,[])
    groups.get(key).push(h)
  }
  for(const group of groups.values()){
    const rank=h=>h.nodeType==='master'?0:h.nodeType==='worker'?1:2
    group.sort((a,b)=>rank(a)-rank(b)||(a.nodeNumber??0)-(b.nodeNumber??0))
    const h=group[0],title=(client?'':h.client+' / ')+(h.cluster||roleLabel(h))
    const box=el('details'),sum=el('summary',title)
    box.open=true
    sum.prepend(btn('▷ '+group.length,e=>{
      e.preventDefault()
      const ready=group.filter(x=>x.user)
      if(!ready.length)return toast('Önce makineleri düzenleyerek kimlik bilgisi seçin.')
      ask('Grubu aç?',group.map(x=>x.name+' · '+x.host+(x.user?'':' · Kimlik bilgisi yok, atlanacak')).join('\n'),'Bağlan',()=>ready.forEach(x=>start(x)))
    },'plain','Listelenen makineleri aç'))
    box.append(sum)
    for(const m of group){
      const row=el('div','','machine')
      const link=btn('',()=>start(m),'open plain',m.user+'@'+m.host+':'+m.port+' · '+m.role)
      const label=el('strong',roleLabel(m))
      label.append(el('span',m.name));link.title=m.name+' · '+link.title
      link.append(label,el('span',m.host+(m.user?'':' · Kimlik seç'),m.user?'meta':'meta missing'))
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
  if(list.length)list.slice(0,6).forEach(h=>card(h.star?'★':'›_',h.name,h.client+' / '+(h.cluster||roleLabel(h))+' · '+h.host,()=>start(h)))
  else {
    card('⌘ N','SSH bağlantısı','Müşteri ve rol seçerek kaydet.',()=>editor())
    card('⌘ T','Yerel terminal','Mac üzerinde zsh aç.',()=>start())
    card('◎','Ortak yazma','Üç yerel oturumla dene.',lab)
  }
}
function active(){return [...panes.values()].filter(p=>!p.ended&&p.check.checked)}
function selection(){
  const n=panes.size,count=[...panes.values()].filter(p=>p.check.checked).length
  $('total').textContent=n+' panel'+(count?' · '+count+' seçili':'')
  $('selectAll').hidden=$('closeSelected').hidden=!n
  $('selectAll').textContent=count===n?'Seçimi kaldır':'Tümünü seç'
  $('closeSelected').disabled=!count
}
$('selectAll').onclick=()=>{
  const value=[...panes.values()].some(p=>!p.check.checked)
  for(const p of panes.values())p.check.checked=value
  disarm()
}
$('closeSelected').onclick=()=>{
  disarm()
  const list=[...panes.values()].filter(p=>p.check.checked)
  if(list.length)ask(`${list.length} panel kapatılsın mı?`,list.map(p=>p.label).join('\n'),'Kapat',()=>{
    for(const p of list)if(panes.has(p.id))p.close()
  })
}
function disarm(){
  selection()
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
  selection()
  $('grid').style.gridTemplateColumns='repeat('+(side?n:n===1?1:n>4?3:2)+',minmax('+(side?'280px':'0')+',1fr))'
  for(const p of panes.values())p.box.style.gridColumn=''
  if(!side&&n===3)[...panes.values()][2].box.style.gridColumn='1/-1'
}
function passwordPrompt(term){
  const buffer=term.buffer.active
  let index=buffer.baseY+buffer.cursorY,line=buffer.getLine(index)
  let text=line?.translateToString(true)||''
  while(line?.isWrapped&&index>0&&text.length<512){
    line=buffer.getLine(--index);text=(line?.translateToString(true)||'')+text
  }
  return /(?:password|parola|şifre|passwort|contraseña|mot de passe|\[sudo\]).*[:：]\s*$/iu.test(text)
}
$('layout').onclick=()=>{side=!side;arrange()}
let seq=0
function start(h=null){
  if(h&&!h.user){editor(h);return toast('Bağlanmak için kimlik bilgisi seçip kaydedin.')}
  disarm()
  const id=uuid(),box=el('div','','pane'),bar=el('div','','bar'),area=el('div','','term')
  const label=h?h.client+' / '+h.name+' · '+h.user+'@'+h.host+':'+h.port:'Yerel · zsh '+(++seq)
  const check=el('input');check.type='checkbox';check.title='Ortak yazma hedefi';check.onchange=disarm
  const key=btn('Parola',()=>{
    if(live||p.ended)return
    if(!passwordPrompt(term))return toast('Bu panelde parola istemini bekleyin.')
    post('password',{id})
  },'plain','Parolayı yalnızca bu terminale gönder')
  key.hidden=!h?.saved
  const title=el('span',label);title.title=label
  const term=new Terminal({fontFamily:'Menlo, monospace',fontSize:13,lineHeight:1.16,cursorBlink:true,scrollback:5000,theme:{background:'#090e13',foreground:'#d7e5eb',cursor:'#51efbd',green:'#56e5ae',blue:'#71aef4',selectionBackground:'#265450'}})
  const fit=new FitAddon.FitAddon()
  const observer=new ResizeObserver(()=>{if(area.clientWidth>40&&area.clientHeight>40)fit.fit()})
  const p={id,box,check,term,label,key,title,close}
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
function lab(){for(let i=0;i<3;i++)start().check.checked=true;selection();toast('Üç yerel terminal seçildi. “Ortak yaz” ile yayını başlatın.')}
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
let wizard,activity=[]
$('export').onclick=()=>{
  wizard={step:0,all:true,credentials:new Set(),clients:new Set(),hosts:new Set()}
  $('exportMode').querySelector('input').checked=true
  showStep(0);$('wizard').showModal()
}
$('closeWizard').onclick=()=>$('wizard').close()
$('wizard').onclose=()=>{$('filePassword').value=$('fileRepeat').value='';wizard=null}
function selectedMachines(){
  return hosts.filter(h=>wizard.all||(wizard.clients.has(h.client)&&wizard.hosts.has(h.id)))
}
function showStep(step){
  wizard.step=step
  $('stepTitle').textContent=['Dışa aktar','1 / 3 · Kimlik bilgileri','2 / 3 · Müşteriler','3 / 3 · Makineler','Aktarım özeti'][step]
  $('exportMode').hidden=step!==0
  $('exportPick').hidden=step===0||step===4
  $('exportSummary').hidden=step!==4
  $('previous').hidden=!step
  $('next').textContent=step===4?'Dışa aktar':'İleri'
  $('pickSearch').value=''
  if(step>0&&step<4){renderChoices();$('pickRows').scrollTop=0}
  if(step===4){
    const machines=selectedMachines()
    const roles=wizard.all?catalog.roles.length:new Set(machines.map(h=>h.role).filter(Boolean)).size
    const clusters=wizard.all?Object.values(catalog.clusters).flat().length:new Set(machines.filter(h=>h.cluster).map(h=>JSON.stringify([h.client,h.cluster]))).size
    const missing=machines.filter(h=>wizard.all?!h.user:!wizard.credentials.has(h.credentialID)).length
    $('exportCounts').textContent=`${wizard.all?catalog.clients.length:wizard.clients.size} müşteri · ${clusters} cluster · ${roles} rol · ${wizard.all?credentials.length:wizard.credentials.size} kimlik bilgisi · ${machines.length} makine`
    $('unlinked').textContent=missing?`${missing} makine kimlik bilgisi olmadan aktarılacak.`:''
    $('filePassword').oninput()
  }
}
function renderChoices(){
  const step=wizard.step,rows=$('pickRows'),q=$('pickSearch').value.trim().toLowerCase()
  const selected=[null,wizard.credentials,wizard.clients,wizard.hosts][step]
  const items=step===1?credentials.map(c=>({id:c.id,label:`${c.name} · ${c.user}`})):
    step===2?catalog.clients.map(name=>({id:name,label:`${name} · ${hosts.filter(h=>h.client===name).length} makine`})):
    hosts.filter(h=>wizard.clients.has(h.client)).map(h=>({
      id:h.id,customer:h.client,group:h.cluster||roleLabel(h),
      label:`${roleLabel(h)} · ${h.name} · ${h.host}`+(wizard.credentials.has(h.credentialID)?'':' · Kimlik bilgisi yok')
    }))
  const visible=items.filter(i=>[i.label,i.customer,i.group].join(' ').toLowerCase().includes(q))
  const top=rows.scrollTop
  rows.replaceChildren()
  function choice(text,items,cls=''){
    const label=el('label',text,cls),check=el('input')
    check.type='checkbox'
    const count=items.filter(i=>selected.has(i.id)).length
    check.checked=count===items.length
    check.indeterminate=count>0&&count<items.length
    check.onchange=()=>{
      for(const i of items)check.checked?selected.add(i.id):selected.delete(i.id)
      renderChoices()
    }
    label.prepend(check);rows.append(label)
  }
  if(visible.length)choice(q?'Sonuçların tümünü seç':'Tümünü seç',visible,'group')
  else rows.append(el('p',step===3&&!wizard.clients.size?'Müşteri seçilmedi. Yalnızca seçili kimlik bilgileri aktarılacak.':'Eşleşen kayıt yok.'))
  if(step===3){
    for(const customer of new Set(visible.map(i=>i.customer))){
      const machines=visible.filter(i=>i.customer===customer)
      choice(customer,machines,'group')
      for(const group of new Set(machines.map(i=>i.group))){
        const members=machines.filter(i=>i.group===group)
        choice(group,members)
        for(const item of members)choice(item.label,[item],'child')
      }
    }
  }else for(const item of visible)choice(item.label,[item])
  $('pickCount').textContent=`${items.filter(i=>selected.has(i.id)).length} / ${items.length} seçili`
  rows.scrollTop=top
}
$('pickSearch').oninput=renderChoices
$('filePassword').oninput=()=>{
  const secrets=wizard.all?(credentials.length||hosts.some(h=>h.saved)):wizard.credentials.size
  $('exportNotice').textContent=$('filePassword').value?'Dosyayı açmak için bu parola gerekecek.':
    secrets?'Dosya şifrelenmeyecek. Dosyayı alan herkes içindeki parolaları okuyabilir.':'Dosya şifrelenmeden kaydedilecek.'
}
$('previous').onclick=()=>showStep(wizard.all?0:wizard.step-1)
$('next').onclick=()=>{
  if(!wizard.step){
    wizard.all=$('exportMode').querySelector(':checked').value==='all'
    return showStep(wizard.all?4:1)
  }
  if(wizard.step===2&&!wizard.clients.size&&!wizard.credentials.size)return toast('Bir müşteri veya kimlik bilgisi seçin.')
  if(wizard.step<4)return showStep(wizard.step+1)
  const password=$('filePassword').value
  if(password!==$('fileRepeat').value)return toast('Dosya parolaları eşleşmiyor.')
  post('export',{all:wizard.all,clients:[...wizard.clients],credentials:[...wizard.credentials],hosts:selectedMachines().map(h=>h.id),password})
}
$('import').onclick=()=>post('openImport')
$('closeReview').onclick=()=>$('importReview').close()
$('importReview').onclose=()=>post('cancelImport')
$('applyImport').onclick=()=>post('applyImport',{mode:$('conflict').value})
$('conflict').onchange=()=>{
  $('conflictHint').textContent={
    keep:'Eşleşen makineler atlanır. Aynı isimli kimlik bilgilerinin içeriği farklıysa yeni makineye kimlik bilgisi bağlanmaz.',
    update:'Eşleşen makineler ve ortak kimlik bilgileri dosyadakilerle değiştirilir.',
    copy:'Çakışan müşteriler ve kimlik bilgileri yeni adlarla eklenir.'
  }[$('conflict').value]
}
$('history').onclick=()=>post('history')
$('closeActivity').onclick=()=>$('activity').close()
$('activitySearch').oninput=()=>{
  const q=$('activitySearch').value.trim().toLowerCase(),rows=$('activityRows')
  rows.replaceChildren()
  for(const event of activity){
    const date=new Date(event.time*1000).toLocaleString('tr-TR')
    if(!(event.message+' '+date).toLowerCase().includes(q))continue
    const row=el('div',event.message)
    row.prepend(el('time',date));rows.append(row)
  }
  if(!rows.childElementCount)rows.append(el('p',q?'Eşleşen işlem yok.':'Henüz kayıtlı işlem yok.'))
}
window.receive=(type,data)=>{
  switch(type){
    case 'history':
      activity=data;$('activitySearch').value='';$('activitySearch').oninput()
      $('activity').showModal();break
    case 'exported':
      $('wizard').close();toast('Dışa aktarıldı: '+data);break
    case 'importPreview':
      $('reviewSummary').textContent=`${data.summary}. Mevcut kayıtlarla eşleşen: ${data.existing} makine ve ${data.credentials} kimlik bilgisi.`
      $('reviewHosts').replaceChildren(...data.machines.map(text=>el('div',text)))
      $('conflict').value='keep';$('conflict').onchange();$('importReview').showModal();break
    case 'imported':
      $('importReview').close();$('preferences').close()
      client='';$('search').value='';render();toast(data);break
    case 'catalog':catalog=data;break
    case 'catalogSaved':{
      $('entry').close()
      const {kind,name,old}=data
      if($('editor').open){
        if(kind==='client')options(fields.client,catalog.clients,name)
        dependentFields(kind==='cluster'?name:'')
      }else if($('preferences').open){
        options($('scope'),catalog.clients,kind==='client'?name:$('scope').value)
        renderSettings()
      }
      if(kind==='client'&&!$('editor').open&&(!old||!client)){client=name;render()}
      break
    }
    case 'revealed':
      if(data.token===revealToken&&$('credentialEditor').open&&document.hasFocus()){
        revealToken=null;revealed=true;$('secret').value=data.password;visibility(true)
      }
      break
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
      disarm();p.ended=true;p.key.hidden=true;p.retry.hidden=false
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
  const mock=text=>({buffer:{active:{baseY:0,cursorY:0,getLine:()=>({translateToString:()=>text})}}})
  if(!passwordPrompt(mock('[sudo] password for test: '))||passwordPrompt(mock('test@server:~$ ')))throw Error('password prompt')
  credentialEditor()
  $('secret').value='fixture';$('eye').click()
  if($('secret').type!=='text')throw Error('show password')
  hidePassword()
  if($('secret').type!=='password')throw Error('hide password')
  $('credentialEditor').close()
  const fixture={id:uuid(),name:'test',client:'Lab',cluster:'Demo',role:'web',host:'example.test',user:'test',port:'22',saved:true}
  catalog={clients:['Lab'],roles:[{name:'web',clustered:false},{name:kube,clustered:true}],clusters:{Lab:['Demo']}}
  hosts=[fixture];render()
  editor(fixture)
  if(!$('form').elements.host.value || !document.querySelector('.open'))throw Error('editor')
  credentials=[{id:uuid(),user:'admin',name:'Lab admin'}]
  $('choose').click();$('records').querySelector('button').click()
  if(selected!==credentials[0]||new FormData($('form')).has('password'))throw Error('selection')
  fields.role.value=kube;fields.role.onchange();fields.cluster.value='Demo'
  fields.nodeType.value='worker';suggestNumber()
  if(fields.nodeNumber.value!=='0'||fields.nodeNumber.disabled)throw Error('node')
  fields.role.value='web';fields.role.onchange()
  if(!fields.nodeNumber.disabled)throw Error('standalone')
  $('cancel').click()
  $('settings').click();$('export').click()
  $('next').click()
  if(wizard.step!==4||!wizard.all)throw Error('full export')
  $('previous').click();$('exportMode').querySelector('[value=custom]').click()
  $('next').click();$('next').click()
  $('pickRows').querySelector('input').click()
  $('next').click();$('pickRows').querySelector('input').click();$('next').click()
  if(wizard.step!==4||selectedMachines().length!==1||!$('unlinked').textContent)throw Error('custom export')
  $('closeWizard').click();$('closeSettings').click()
  credentials=[]
  hosts=[];render()
  lab()
  $('selectAll').click()
  if(active().length)throw Error('deselect')
  $('selectAll').click()
  if(active().length!==3)throw Error('select')
  $('cast').click();$('yes').click()
  const a=[...panes.values()]
  a[0].term.input("printf 'PULSE_%d\\n' 347\r")
  setInterval(()=>{
    if(a.every(p=>{
      const b=p.term.buffer.active
      for(let i=0;i<b.length;i++)if(b.getLine(i).translateToString(true).includes('PULSE_347'))return true
      return false
    })){
      $('closeSelected').click();$('yes').click()
      if(panes.size||live)throw Error('close selected')
      post('pass')
    }
  },250)
}
