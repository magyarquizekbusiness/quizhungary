// QuizHungary — közösségi kvízek közös segédfüggvényei (qh.js után töltendő be).
(function(){
  const esc=QH.esc;
  const ERR={
    unauthorized:'Ehhez be kell jelentkezned.',
    invalid:'Hibás vagy túl hosszú adat. Nézd át, és próbáld újra!',
    locked:'Ez a kvíz most nem módosítható. Frissítsd az oldalt!',
    changed:'A kvíz közben megváltozott. Frissítsd az oldalt!',
    not_found:'Ez a kvíz nem található vagy már nem publikus.',
    too_many:'Elérted a 100 kvízes határt. Törölj egy régit!',
    user_limit:'Ma már 8 ellenőrzést kértél. Holnap újra beküldheted!',
    global_limit:'Ma nagyon sok kvíz érkezett. Kérjük, próbáld újra holnap!',
    final:'Erről a kvízről már ember döntött. Javítsd ki, és küldd be újra!',
    offensive:'Kérjük, fogalmazz illedelmesen!',
    link:'Linket nem lehet kommentbe írni.',
    reason:'Írd le röviden, mi a gond!',
    guest_limit:'Most sok a jelentés. Kérjük, írd meg az info@quizhungary.com címre!',
    rate:'Lassíts egy kicsit, és próbáld újra később!',
    forbidden:'Hozzáférés megtagadva.',
    incomplete:'Hiányzik még valami a kvízből. Nyisd meg szerkesztésre, és megmutatjuk!'
  };
  const errText=c=>ERR[c]||'Valami hiba történt, próbáld újra!';

  const STATUS={
    draft:['📝 Piszkozat','st-draft'],
    reviewing:['🤖 Ellenőrzés alatt','st-wait'],
    rejected:['✋ Elutasítva','st-bad'],
    appealed:['👤 Fellebbezés elbírálás alatt','st-wait'],
    published:['✓ Publikus','st-ok']
  };
  const statusBadge=s=>`<span class="qst ${STATUS[s][1]}">${STATUS[s][0]}</span>`;

  // Adatbázis-függvény hívása; hiba esetén magyar üzenettel dob.
  async function rpc(fn,args){
    const{data,error}=await QH.sb.rpc(fn,args);
    if(error)throw new Error(errText(error.code==='42501'?'unauthorized':''));
    if(data?.error)throw Object.assign(new Error(errText(data.error)),{code:data.error});
    return data;
  }
  // quiz-review edge function hívása.
  async function review(action,quizId,extra){
    const{data,error}=await QH.sb.functions.invoke('quiz-review',{body:{action,quiz_id:quizId,...extra}});
    if(!error)return data;
    let body=null;try{body=await error.context.json();}catch(e){}
    throw Object.assign(new Error(errText(body?.error)),{code:body?.error,issues:body?.issues});
  }

  // Publikus kvíz képe nyílt címen, a többié csak rövid életű aláírt linken érhető el.
  const publicUrl=path=>QH.sb.storage.from('quiz-images').getPublicUrl(path).data.publicUrl;
  async function signedUrls(paths){
    const list=[...new Set(paths.filter(Boolean))];
    if(!list.length)return {};
    const{data}=await QH.sb.storage.from('quiz-uploads').createSignedUrls(list,3600);
    return Object.fromEntries((data||[]).filter(d=>d.signedUrl).map(d=>[d.path,d.signedUrl]));
  }

  // Ugyanez a lista van az adatbázisban (user_quizzes.category) és a quiz-review/logic.ts-ben.
  const CATS={
    foldrajz:['🌍','Földrajz','#1f6f78'],tortenelem:['🏛️','Történelem','#7a5230'],tudomany:['🔬','Tudomány','#3a4fa0'],
    sport:['⚽','Sport','#2c7a3f'],film:['🎬','Film és TV','#7a2338'],zene:['🎵','Zene','#6a2d8f'],
    irodalom:['📚','Irodalom','#5b4a2a'],gasztro:['🍳','Gasztronómia','#a3541b'],termeszet:['🐾','Természet és állatok','#3f6b25'],
    technika:['💻','Technika','#2b4c6b'],gaming:['🎮','Gaming','#4b2fa3'],vicces:['😂','Személyiség és vicces','#a8761a'],
    iskola:['🎓','Iskola és tanulás','#28618f'],egyeb:['🧩','Egyéb','#4a4a55']
  };
  const cat=id=>CATS[id]||CATS.egyeb;

  const AUTHOR='author:profiles!user_quizzes_author_id_fkey(id,username,avatar_color,is_owner,is_official)';
  const authorName=a=>esc(a?.username||'Ismeretlen')+(a?.is_official?' <span class="off-badge" title="Hivatalos QuizHungary-profil">✓ Hivatalos</span>':a?.is_owner?' 👑':'');
  const authorLink=a=>a?.id?`<a class="a-link" href="keszito?id=${esc(a.id)}">${authorName(a)}</a>`:authorName(a);
  const color=c=>/^#[0-9a-f]{6}$/i.test(c||'')?c:'#e8192c';
  const avatar=(a,cls='')=>`<a class="cm-av ${cls}" style="background:${color(a?.avatar_color)}" href="keszito?id=${esc(a?.id)}" tabindex="-1" aria-hidden="true">${esc((a?.username||'?').slice(0,2).toUpperCase())}</a>`;
  // Borító: saját kép, vagy ha nincs, a kategória színe és ikonja.
  const coverHtml=q=>q.cover?`<img src="${esc(publicUrl(q.cover))}" alt="" loading="lazy">`
    :`<span class="cov-cat" style="--c:${cat(q.category)[2]}"><span>${cat(q.category)[0]}</span></span>`;

  function needLogin(what){
    if(QH.user)return false;
    QH.toast(what+' jelentkezz be!','err');setTimeout(()=>{location.href='/#login';},1200);return true;
  }

  // Megosztás: a /k/ cím előnézeti képpel és címmel jelenik meg Facebookon, Messengeren.
  async function share(q){
    const url=location.origin+'/k/'+q.id;
    if(navigator.share){try{await navigator.share({title:q.title,text:'Te hányat tudsz? '+q.title,url});}catch(e){}return;}
    try{await navigator.clipboard.writeText(url);QH.toast('Link a vágólapon!','ok');}catch(e){prompt('Másold ki a linket:',url);}
  }

  // ── Követés gomb (minden példány együtt frissül) ──
  const followBtn=(id,on,friend)=>QH.user?.id===id?'':`<button class="fol ${on?'on':''}" data-follow="${esc(id)}" aria-pressed="${!!on}">${on?(friend?'✓ Barátok':'✓ Követed'):'+ Követés'}</button>`;
  async function toggleFollow(btn){
    if(needLogin('A követéshez'))return null;
    const id=btn.dataset.follow,on=!btn.classList.contains('on');
    if(!on&&btn.textContent.includes('Barátok')&&!confirm('Ha kiköveted, a barátság is megszűnik, és nem tudtok egymásnak üzenni. Folytatod?'))return null;
    btn.disabled=true;
    try{
      const r=await rpc('set_follow',{p_user:id,p_follow:on});
      document.querySelectorAll('[data-follow="'+CSS.escape(id)+'"]').forEach(b=>b.outerHTML=followBtn(id,r.following,r.friend));
      QH.toast(r.friend?'Kölcsönösen követitek egymást: barátok lettetek! 🎉':on?'Követed! Szólunk, ha új kvízt készít. 🔔':'Már nem követed.','ok');
      return r;
    }catch(e){QH.toast(e.message,'err');btn.disabled=false;return null;}
  }

  // ── Hírfolyam ──
  const REASON={felkapott:'🔥 Most felkapott',tema:'Neked ajánljuk'};
  function post(q){
    const c=cat(q.category),n=Number;
    return `<article class="post" data-post="${esc(q.id)}">
      <header class="post-h">${avatar(q.author)}<div class="post-who"><strong>${authorLink(q.author)}</strong>
        <span>${ago(q.published_at)}${REASON[q.reason]?' · '+REASON[q.reason]:''}</span></div>${followBtn(q.author.id,q.followed)}</header>
      <a class="post-cov" href="kozossegi-kviz?id=${esc(q.id)}" aria-label="${esc(q.title)}">${coverHtml(q)}${q.best_score!=null?`<span class="post-done">✓ Legjobb: ${n(q.best_score)}/${n(q.question_count)}</span>`:''}</a>
      <div class="post-b"><button class="chip" data-cat="${esc(q.category)}">${c[0]} ${c[1]}</button>
        <h2><a href="kozossegi-kviz?id=${esc(q.id)}">${esc(q.title)}</a></h2>
        ${q.description?`<p>${esc(q.description)}</p>`:''}
        <div class="post-meta">❓ ${n(q.question_count)} kérdés · ▶ ${n(q.play_count)} játékos</div></div>
      <footer class="post-f">
        <button class="pa ${q.liked?'on':''}" data-like aria-pressed="${q.liked}" aria-label="Kedvelés">${q.liked?'❤️':'🤍'} <span>${n(q.like_count)}</span></button>
        <a class="pa" href="kozossegi-kviz?id=${esc(q.id)}#hozzaszolasok" aria-label="Hozzászólások">💬 <span>${n(q.comment_count)}</span></a>
        <button class="pa" data-share aria-label="Megosztás">↗️</button>
        <button class="pa sv ${q.saved?'on':''}" data-save aria-pressed="${q.saved}" aria-label="Mentés későbbre">🔖</button>
        <a class="btn-p sm post-play" href="kozossegi-kviz?id=${esc(q.id)}">${q.best_score!=null?'Újra':'Játék'} →</a>
      </footer></article>`;
  }
  async function like(id,btn){
    if(needLogin('A kedveléshez'))return null;
    btn.disabled=true;
    try{
      const r=await rpc('toggle_quiz_like',{p_quiz:id});
      btn.classList.toggle('on',r.liked);btn.setAttribute('aria-pressed',r.liked);
      btn.innerHTML=`${r.liked?'❤️':'🤍'} <span>${Number(r.count)}</span>`;
      if(r.points)QH.toast(`+${r.points} pont a ranglistádhoz! 🎉`,'ok');
      return r;
    }catch(e){QH.toast(e.message,'err');return null;}finally{btn.disabled=false;}
  }
  async function save(id,btn){
    if(needLogin('A mentéshez'))return;
    btn.disabled=true;
    try{
      const r=await rpc('toggle_quiz_save',{p_quiz:id});
      btn.classList.toggle('on',r.saved);btn.setAttribute('aria-pressed',r.saved);
      QH.toast(r.saved?'Elmentve! A Mentett fülön találod. 🔖':'Kikerült a mentettek közül.','ok');
    }catch(e){QH.toast(e.message,'err');}finally{btn.disabled=false;}
  }

  // Végtelen hírfolyam egy elembe. params() adja a quiz_feed szűrőit; a reset() újratölt.
  function feed(el,{params,empty,onCategory}){
    const PAGE=12;let items=new Map(),run=0,loading=false,done=false;
    const list=document.createElement('div'),foot=document.createElement('div');
    foot.className='feed-foot';el.replaceChildren(list,foot);
    // Ami legalább egy másodpercig képernyőn volt, azt láttuk: legközelebb hátrébb kerül.
    const seen=new Set(),pending=new Set(),timers=new Map();let flushT=null;
    const flush=()=>{flushT=null;const ids=[...pending].splice(0,50);ids.forEach(i=>pending.delete(i));if(ids.length)rpc('mark_quizzes_seen',{p_ids:ids}).catch(()=>{});};
    const eye=new IntersectionObserver(es=>es.forEach(e=>{
      const id=e.target.dataset.post;
      if(e.isIntersecting&&!seen.has(id))timers.set(id,setTimeout(()=>{seen.add(id);pending.add(id);eye.unobserve(e.target);if(!flushT)flushT=setTimeout(flush,3000);},1000));
      else{clearTimeout(timers.get(id));timers.delete(id);}
    }),{threshold:0.5});
    addEventListener('pagehide',()=>{if(pending.size&&QH.user)flush();});

    async function next(){
      if(loading||done)return;
      loading=true;const my=run;
      foot.innerHTML='<div class="spin" role="status" aria-label="Betöltés"></div>';
      const{data,error}=await QH.sb.rpc('quiz_feed',{...params(),p_exclude:[...items.keys()],p_limit:PAGE});
      if(my!==run)return; // közben más szűrőre váltott
      loading=false;
      if(error){foot.innerHTML='<div class="uq-empty">Nem sikerült betölteni a kvízeket.<br><button class="btn-o sm" data-retry>Újra</button></div>';return;}
      data.forEach(q=>items.set(q.id,q));
      list.insertAdjacentHTML('beforeend',data.map(post).join(''));
      if(QH.user)list.querySelectorAll('.post:not([data-eye])').forEach(p=>{p.dataset.eye='1';eye.observe(p);});
      done=data.length<PAGE;
      foot.innerHTML=!items.size?empty():done?'<p class="feed-end">Ennyi volt! 🎉</p>':'<button class="btn-o" data-retry>Továbbiak</button>';
      if(!done&&foot.getBoundingClientRect().top<innerHeight+600)next();
    }
    new IntersectionObserver(es=>{if(es[0].isIntersecting&&items.size)next();},{rootMargin:'600px'}).observe(foot);
    el.addEventListener('click',e=>{
      const t=e.target,p=t.closest('.post'),b=t.closest('button');
      if(!b)return;
      if(b.dataset.retry!==undefined)return next();
      if(b.dataset.follow)return toggleFollow(b);
      if(!p)return;
      const q=items.get(p.dataset.post);
      if(b.dataset.like!==undefined)like(q.id,b);
      else if(b.dataset.save!==undefined)save(q.id,b);
      else if(b.dataset.share!==undefined)share(q);
      else if(b.dataset.cat)onCategory?onCategory(b.dataset.cat):location.href='kozossegi?kat='+b.dataset.cat;
    });
    return{reset(){run++;loading=false;done=false;items=new Map();list.innerHTML='';next();}};
  }

  // Ajánlott készítők kártyái (üres „Követett” fül, oldalsáv).
  async function creators(el,limit){
    const{data}=await QH.sb.rpc('suggested_creators',{p_limit:limit});
    el.innerHTML=(data||[]).map(a=>`<div class="cr">${avatar(a)}<div class="cr-t"><strong>${authorLink(a)}</strong><span>${Number(a.quizzes)} kvíz · ${Number(a.followers)} követő</span></div>${followBtn(a.id,false)}</div>`).join('');
    return !!data?.length;
  }

  // Fellebbezés űrlapja és elküldése (a beküldés eredményénél és a „Saját kvízeim” fülön).
  function appealForm(id,cancel){
    return `<form data-appeal="${esc(id)}" style="width:100%;text-align:left">
      <label class="flbl" for="ap-${esc(id)}" style="margin-top:0">Miért gondolod, hogy rendben van a kvíz?</label>
      <textarea class="finp" id="ap-${esc(id)}" maxlength="500" placeholder="Írd le röviden (nem kötelező)"></textarea>
      <div class="my-acts"><button class="btn-p sm">⚖️ Fellebbezés elküldése</button>${cancel?'<button type="button" class="btn-o sm" data-act="cancel">Mégse</button>':''}</div></form>`;
  }
  async function sendAppeal(form){
    const b=form.querySelector('.btn-p');b.disabled=true;
    try{
      await rpc('appeal_quiz',{p_quiz:form.dataset.appeal,p_text:form.querySelector('textarea').value.trim()});
      QH.toast('Fellebbezés elküldve! Hamarosan átnézzük.','ok');return true;
    }catch(err){QH.toast(err.message,'err');b.disabled=false;return false;}
  }

  function issuesHtml(issues){
    if(!issues?.length)return '';
    return '<ul class="q-issues">'+issues.map(i=>`<li>${i.question>0?`<strong>${Number(i.question)}. kérdés:</strong> `:''}${esc(i.problem)}</li>`).join('')+'</ul>';
  }

  function card(q){
    return `<a class="uq-card" href="kozossegi-kviz?id=${esc(q.id)}">
      <span class="uq-cover">${coverHtml(q)}</span>
      <span class="uq-body">
        <span class="uq-title">${esc(q.title)}</span>
        <span class="uq-by">Készítette: ${authorName(q.author)}</span>
        <span class="uq-meta"><span>❓ ${Number(q.question_count)}</span><span>❤️ ${Number(q.like_count)}</span><span>💬 ${Number(q.comment_count)}</span><span>▶ ${Number(q.play_count)}</span></span>
      </span></a>`;
  }

  // Kép kicsinyítése és újrakódolása JPEG-be a böngészőben: kisebb fájl, és eltűnnek
  // belőle a rejtett adatok (pl. a fotó készítésének GPS helye).
  async function toJpeg(file){
    if(!/^image\//.test(file.type)||file.size>20*1024*1024)throw new Error('Képfájlt válassz, legfeljebb 20 MB méretben!');
    let bmp;
    try{bmp=await createImageBitmap(file);}catch(e){throw new Error('Ezt a képet nem sikerült megnyitni. Próbáld JPG vagy PNG formátumban!');}
    const k=Math.min(1,1280/Math.max(bmp.width,bmp.height));
    const c=document.createElement('canvas');
    c.width=Math.max(1,Math.round(bmp.width*k));c.height=Math.max(1,Math.round(bmp.height*k));
    const x=c.getContext('2d');x.fillStyle='#fff';x.fillRect(0,0,c.width,c.height);x.drawImage(bmp,0,0,c.width,c.height);
    const blob=await new Promise(r=>c.toBlob(r,'image/jpeg',0.82));
    if(!blob||blob.size>2*1024*1024)throw new Error('Ez a kép túl nagy, válassz kisebbet!');
    return blob;
  }
  async function uploadImage(file){
    const blob=await toJpeg(file);
    const path=QH.user.id+'/'+crypto.randomUUID()+'.jpg';
    const{error}=await QH.sb.storage.from('quiz-uploads').upload(path,blob,{contentType:'image/jpeg'});
    if(error)throw new Error('A kép feltöltése nem sikerült. Próbáld újra!');
    return {path,url:URL.createObjectURL(blob)};
  }

  function ago(ts){
    const s=(Date.now()-new Date(ts))/1000;
    if(s<60)return 'most';
    if(s<3600)return Math.floor(s/60)+' perce';
    if(s<86400)return Math.floor(s/3600)+' órája';
    if(s<604800)return Math.floor(s/86400)+' napja';
    return new Date(ts).toLocaleDateString('hu-HU');
  }

  window.QC={rpc,review,errText,statusBadge,publicUrl,signedUrls,AUTHOR,authorName,issuesHtml,card,uploadImage,ago,appealForm,sendAppeal,
    CATS,cat,authorLink,avatar,coverHtml,needLogin,share,followBtn,toggleFollow,like,save,feed,creators};
})();
