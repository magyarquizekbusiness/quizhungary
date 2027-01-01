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
    rate:'Lassíts egy kicsit, és próbáld újra később!',
    forbidden:'Hozzáférés megtagadva.'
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

  const AUTHOR='author:profiles!user_quizzes_author_id_fkey(id,username,avatar_color,is_owner)';
  const authorName=a=>esc(a?.username||'Ismeretlen')+(a?.is_owner?' 👑':'');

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

  function card(q,imgUrl){
    return `<a class="uq-card" href="kozossegi-kviz?id=${esc(q.id)}">
      <span class="uq-cover">${imgUrl?`<img src="${esc(imgUrl)}" alt="" loading="lazy">`:'<span>🧩</span>'}</span>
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

  window.QC={rpc,review,errText,statusBadge,publicUrl,signedUrls,AUTHOR,authorName,issuesHtml,card,uploadImage,ago,appealForm,sendAppeal};
})();
