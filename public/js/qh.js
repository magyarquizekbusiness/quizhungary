// QuizHungary — közös motor az alkategóriás oldalakhoz.
// Haladás: localStorage mindig; bejelentkezve Supabase `level_progress` táblával összefésülve.
(function(){
  const SURL='https://biooqabaubndamtnprha.supabase.co';
  const SKEY='eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImJpb29xYWJhdWJuZGFtdG5wcmhhIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODA4NTA5MzcsImV4cCI6MjA5NjQyNjkzN30.7yjkyPrOOo70ZkAUZkkvf0duTDe_y4zJj2x4r7pydzU';
  const sb=window.supabase?supabase.createClient(SURL,SKEY):null;

  const LS_KEY='qh_levels'; // { subId: legmagasabb teljesített szint }
  let user=null, profile=null, prog=readLocal();

  function readLocal(){
    try{return JSON.parse(localStorage.getItem(LS_KEY))||{};}catch(e){return {};}
  }
  function writeLocal(){localStorage.setItem(LS_KEY,JSON.stringify(prog));}
  function esc(s){return String(s==null?'':s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));}

  // A haladás/streak localStorage-ban él. Hogy egy böngészőn több fiók / vendég
  // ne örökölje egymás adatait, minden kulcshoz "tulajdonost" rendelünk; ha az
  // változik (másik fiók vagy vendég), a korábbi játékadatokat kitöröljük.
  function resetLocalPlayData(){
    ['qh_levels','qh_streak','qh_streak_date','qh_daily','qh_daily_state','qh_guest_plays']
      .forEach(k=>localStorage.removeItem(k));
    prog={};
  }
  function claimLocalDataFor(ownerId){
    const cur=localStorage.getItem('qh_owner');
    if(cur!==ownerId){resetLocalPlayData();localStorage.setItem('qh_owner',ownerId);}
  }

  async function init(){
    if(sb){
      try{
        const{data:{session}}=await sb.auth.getSession();
        if(session?.user){
          user=session.user;
          claimLocalDataFor(user.id);
          // A saját profil privát mezőit (admin, előfizetés) szerver függvény adja vissza.
          let{data,error}=await sb.rpc('get_my_profile').single();
          if(error)({data}=await sb.from('profiles').select('username,is_admin,is_premium,subscription_status,subscription_end').eq('id',user.id).single());
          profile=data;
          await syncFromServer();
        }else{
          claimLocalDataFor('guest');
        }
      }catch(e){console.warn('QH auth:',e.message);}
    }
    addCommunityLink();
    renderNav();
    addBell();
    buildMobileNav();
    return {user,profile};
  }

  // A közösségi kvízek linkje minden aloldal menüjébe (innen kerül a mobilmenübe is).
  function addCommunityLink(){
    const links=document.querySelector('.nav-links');
    if(!links||links.querySelector('a[href="kozossegi"]'))return;
    const a=document.createElement('a');a.href='kozossegi';a.textContent='Közösség';
    const kat=links.querySelector(':scope > a[href="kategoriak"]');
    kat?kat.after(a):links.prepend(a);
  }

  // Harang az olvasatlan értesítések számával, minden aloldalon.
  async function addBell(){
    const nav=document.querySelector('nav');
    if(!user||!nav)return;
    const a=document.createElement('a');
    a.className='nav-bell';a.href='ertesitesek';a.textContent='🔔';a.setAttribute('aria-label','Értesítések');
    document.querySelector('.nav-links').after(a);
    const{data}=await sb.rpc('unread_notifications');
    if(data>0&&!/ertesitesek/.test(location.pathname)){
      a.insertAdjacentHTML('beforeend','<b>'+(data>9?'9+':Number(data))+'</b>');
      a.setAttribute('aria-label',data+' új értesítés');
    }
  }

  // ── Mobil navigáció (hamburger + becsúszó drawer) ──────────────────────────
  // A meglévő .nav-links linkekből épít egy teljes értékű mobilmenüt, így minden
  // aloldal külön HTML-módosítás nélkül megkapja.
  function buildMobileNav(){
    const nav=document.querySelector('nav');
    const links=document.querySelector('.nav-links');
    if(!nav||!links||nav.dataset.qhMnav)return;
    nav.dataset.qhMnav='1';

    const burger=document.createElement('button');
    burger.className='nav-burger';burger.setAttribute('aria-label','Menü megnyitása');
    burger.innerHTML='<span></span><span></span><span></span>';
    nav.appendChild(burger);

    const backdrop=document.createElement('div');backdrop.className='nav-backdrop';
    const drawer=document.createElement('aside');drawer.className='mnav';

    // Fiók fejléc
    let acct;
    if(user){
      const n=profile?.username||user.email.split('@')[0];
      acct='<div class="mnav-acct"><div class="mnav-avatar">'+esc(n.slice(0,2).toUpperCase())+
        '</div><div class="mnav-uname">'+esc(n)+(isPremium()?' <span style="color:var(--gold)">✨</span>':'')+'</div></div>';
    }else{
      acct='<a class="mnav-login" href="/#login">Bejelentkezés</a>';
    }

    // Navigációs linkek a meglévő navből átemelve (az aktuális oldal kiemelve)
    let linksHtml='';
    links.querySelectorAll(':scope > a').forEach(a=>{
      const href=a.getAttribute('href')||'#';
      const active=/var\(--red\)/.test(a.getAttribute('style')||'')?' active':'';
      const target=a.getAttribute('target')?' target="'+a.getAttribute('target')+'"':'';
      linksHtml+='<a class="mnav-link'+active+'" href="'+href+'"'+target+'>'+esc(a.textContent.trim())+'</a>';
    });

    // Fiókműveletek (bejelentkezve) — a főoldal megfelelő nézeteit nyitják
    let actions='';
    if(user){
      actions='<div class="mnav-sep"></div>'+
        '<a class="mnav-link" href="/#profil">👤 Profilom</a>'+
        '<a class="mnav-link" href="keszito?id='+user.id+'">🧩 Nyilvános profilom</a>'+
        '<a class="mnav-link" href="ertesitesek">🔔 Értesítések</a>'+
        '<a class="mnav-link" href="/#premium">✨ Premium</a>'+
        '<a class="mnav-link" href="/#referral">🎁 Hívj meg barátokat</a>'+
        (profile?.is_admin===true?'<a class="mnav-link" href="/#admin">🔐 Admin</a>':'')+
        '<a class="mnav-link" href="/#rangsor">🏆 Ranglista</a>'+
        '<div class="mnav-sep"></div>'+
        '<button class="mnav-link danger" data-signout="1">Kijelentkezés</button>';
    }

    drawer.innerHTML=acct+'<div class="mnav-links">'+linksHtml+actions+'</div>';
    document.body.appendChild(backdrop);
    document.body.appendChild(drawer);

    const open=()=>{burger.classList.add('open');drawer.classList.add('show');backdrop.classList.add('show');document.body.style.overflow='hidden';};
    const close=()=>{burger.classList.remove('open');drawer.classList.remove('show');backdrop.classList.remove('show');document.body.style.overflow='';};
    burger.addEventListener('click',()=>drawer.classList.contains('show')?close():open());
    backdrop.addEventListener('click',close);
    drawer.querySelectorAll('a').forEach(a=>a.addEventListener('click',close));
    const so=drawer.querySelector('[data-signout]');
    if(so)so.addEventListener('click',async()=>{try{await sb.auth.signOut();}catch(e){}location.href='/';});
    document.addEventListener('keydown',e=>{if(e.key==='Escape')close();});
  }

  // Szerver + helyi haladás összefésülése (mindig a nagyobb szint nyer), majd visszaírás.
  async function syncFromServer(){
    const{data,error}=await sb.from('level_progress').select('sub_id,completed_level').eq('user_id',user.id);
    if(error){console.warn('QH progress load:',error.message);return;}
    const server={};(data||[]).forEach(r=>{server[r.sub_id]=r.completed_level;});
    const toUpload=[];
    const all=new Set([...Object.keys(server),...Object.keys(prog)]);
    all.forEach(id=>{
      const s=server[id]||0,l=prog[id]||0,m=Math.max(s,l);
      prog[id]=m;
      if(m>s)toUpload.push({user_id:user.id,sub_id:id,completed_level:m});
    });
    writeLocal();
    if(toUpload.length)await sb.from('level_progress').upsert(toUpload,{onConflict:'user_id,sub_id'});
  }

  function getLevel(subId){return prog[subId]||0;}

  // Szint teljesítve → haladás mentése (helyi + szerver) és pont jóváírása a meglévő scores táblába.
  async function completeLevel(subId,level,correct){
    let advanced=false;
    if(level>getLevel(subId)){prog[subId]=level;writeLocal();advanced=true;}
    // pont: szint × 20 alap + minden jó válasz 10 (első teljesítéskor teljes, ismétléskor fele)
    const base=level*20+correct*10;
    const pts=advanced?base:Math.round(base/2);
    let saved=false;
    if(user&&sb){
      try{
        if(advanced)await sb.from('level_progress').upsert({user_id:user.id,sub_id:subId,completed_level:prog[subId]},{onConflict:'user_id,sub_id'});
        const cat=qhFindCat(QH_SUB_TO_CAT[subId]);
        const sub=cat?.subs.find(s=>s.id===subId);
        await sb.from('scores').insert({user_id:user.id,topic:(cat?.name||'Kvíz')+' – '+(sub?.name||subId),points:pts});
        await sb.from('profiles').update({last_played_date:new Date().toISOString().split('T')[0]}).eq('id',user.id);
        saved=true;
      }catch(e){console.warn('QH save:',e.message);}
    }
    // saved: a pont ténylegesen jóváíródott-e a ranglistán (bejelentkezett felhasználónál)
    return {advanced,points:pts,saved};
  }

  // ── Feloldási szabályok ────────────────────────────────────────────────────
  function isSubUnlocked(cat,subIndex){
    if(subIndex===0)return true;
    // A prémium tartalom nincs a feloldási lánc mögött: aki fizet, azonnal elérje.
    if(cat.premium||cat.subs[subIndex]?.premium)return true;
    return getLevel(cat.subs[subIndex-1].id)>=QH_RULES.UNLOCK_AT_LEVEL;
  }
  function isLevelUnlocked(subId,level){return level<=getLevel(subId)+1;}
  // Prémium szint: prémium alkategória 2. szinttől. Az 1. szint ingyenes kóstoló.
  function isPremiumLevel(subId,level){return qhIsPremiumSub(subId)&&level>1;}
  // Elérheti-e a prémium szinteket (előfizető, meghívásért kapott prémium vagy admin).
  function hasPremiumAccess(){return isPremium()||profile?.is_admin===true;}
  function isPremiumLocked(subId,level){return isPremiumLevel(subId,level)&&!hasPremiumAccess();}

  function catProgress(cat){ // teljesített szintek / összes
    let done=0,total=0;cat.subs.forEach(s=>{const L=qhLevels(s.id);done+=Math.min(getLevel(s.id),L);total+=L;});
    return {done,total};
  }

  // ── Kérdésbetöltő (data/questions/<kat>.js fájlok on-demand) ───────────────
  const loadedCats={};
  function loadQuestions(catId){
    if(loadedCats[catId])return loadedCats[catId];
    loadedCats[catId]=new Promise((res,rej)=>{
      const s=document.createElement('script');
      s.src='data/questions/'+catId+'.js?v='+(window.QH_DATA_VERSION||'1');
      s.onload=()=>res();
      s.onerror=()=>rej(new Error('Nem sikerült betölteni: '+catId));
      document.head.appendChild(s);
    });
    return loadedCats[catId];
  }
  function loadAllQuestions(){return Promise.allSettled(QH_CATALOG.map(c=>loadQuestions(c.id)));}
  function getLevelQuestions(subId,level){
    const bank=(window.QH_QUESTIONS||{})[subId];
    if(!bank)return null;
    return bank[level-1]||null;
  }

  // Egy szint kérdései, bárhonnan: ingyenes → nyilvános fájl; prémium 1. szint →
  // nyilvános előnézet (premium-preview.js); prémium 2+. szint → védett szerver végpont.
  async function loadLevelQuestions(subId,level){
    if(!qhIsPremiumSub(subId)){
      await loadQuestions(QH_SUB_TO_CAT[subId]);
      return getLevelQuestions(subId,level);
    }
    if(level===1){
      await loadQuestions('premium-preview');
      return getLevelQuestions(subId,1);
    }
    const{data:{session}}=await sb.auth.getSession();
    if(!session?.access_token)throw new Error('Bejelentkezés szükséges');
    const r=await fetch('/api/premium-questions?sub='+encodeURIComponent(subId)+'&level='+level,{
      headers:{Authorization:'Bearer '+session.access_token}
    });
    if(!r.ok)throw new Error('premium '+r.status);
    const j=await r.json();
    return Array.isArray(j.questions)?j.questions:null;
  }

  // ── Prémium jelzés (korona, NEM lakat — a lakat a haladással feloldható tartalomé) ──
  function premiumBadge(){return '<span class="prem-badge">👑 Prémium</span>';}
  function premiumStatusText(){
    if(hasPremiumAccess())return 'Neked elérhető';
    return window.QH_PREMIUM_ENABLED?'1. szint ingyen':'1. szint ingyen · hamarosan';
  }

  // ── Szinttérkép egy kategóriaoldalon (a statikus sub-card-ok kitöltése) ──────
  function renderLevelMap(catId){
    const cat=qhFindCat(catId);if(!cat)return;
    const access=hasPremiumAccess();
    const banner=document.getElementById('prem-banner');
    if(banner&&!access)banner.style.display='block';
    cat.subs.forEach((s,idx)=>{
      const card=document.getElementById('subcard-'+s.id);
      const stat=document.getElementById('substat-'+s.id);
      const row=document.getElementById('sublvl-'+s.id);
      if(!card||!stat||!row)return;
      const unlocked=isSubUnlocked(cat,idx);
      const lvl=getLevel(s.id);
      const L=qhLevels(s.id);
      if(s.premium)card.classList.add('premium');
      if(!unlocked){
        card.classList.remove('unlocked');card.classList.add('locked');
        stat.innerHTML='🔒 Feloldás: „'+esc(cat.subs[idx-1].name)+'" '+QH_RULES.UNLOCK_AT_LEVEL+'. szint';
      }else if(lvl>=L){ stat.outerHTML='<div class="sub-done-badge">✓ Teljesítve</div>'; }
      else if(s.premium){
        stat.innerHTML=premiumBadge()+'<span>'+(access?lvl+' / '+L+' szint':premiumStatusText())+'</span>';
      }else{ stat.textContent=lvl+' / '+L+' szint'; stat.style.color='var(--text-muted)'; }
      let h='';
      for(let n=1;n<=L;n++){
        if(!unlocked){h+='<span class="lvl lock">🔒</span>';continue;}
        if(s.premium&&n>1&&!access){
          // Prémium szint: korona, és ha már megvásárolható, a prémium ajánlatra visz
          h+=window.QH_PREMIUM_ENABLED
            ?'<a class="lvl prem" href="/#premium" title="Prémium szint">'+n+'<span class="lico">👑</span></a>'
            :'<span class="lvl prem" title="Prémium szint — hamarosan">'+n+'<span class="lico">👑</span></span>';
          continue;
        }
        if(n<=lvl)h+='<a class="lvl done" href="kviz?sub='+s.id+'&szint='+n+'">'+n+'<span class="lico">✓</span></a>';
        else if(n===lvl+1)h+='<a class="lvl next" href="kviz?sub='+s.id+'&szint='+n+'">'+n+'</a>';
        else h+='<span class="lvl lock">'+n+'</span>';
      }
      row.innerHTML=h;
    });
  }

  // ── Nav / UI ───────────────────────────────────────────────────────────────
  function renderNav(){
    const g=document.getElementById('nav-guest'),u=document.getElementById('nav-user');
    if(!g||!u)return;
    if(user){
      g.style.display='none';u.style.display='flex';
      const n=profile?.username||user.email.split('@')[0];
      const a=document.getElementById('nava');if(a)a.textContent=n.slice(0,2).toUpperCase();
      const un=document.getElementById('navu');if(un)un.textContent=n;
      buildUserMenu(u,n);
    }else{g.style.display='flex';u.style.display='none';}
  }

  function isPremium(){
    if(profile?.is_premium!==true)return false;
    if((profile?.subscription_status==='referral_reward'||profile?.subscription_status==='gift')&&profile?.subscription_end){
      if(new Date(profile.subscription_end)<new Date())return false;
    }
    return true;
  }

  // Ugyanaz a felhasználói legördülő menü, mint a főoldalon. A menüpontok a
  // főoldal megfelelő nézetét nyitják meg (#hash), a kijelentkezés helyben történik.
  function buildUserMenu(u,name){
    if(u.dataset.qhMenu)return; // csak egyszer építjük fel
    u.dataset.qhMenu='1';
    u.classList.add('user-menu');
    // A meglévő avatar+név lesz a kattintható trigger.
    const trigger=document.createElement('div');
    trigger.className='user-trigger';
    while(u.firstChild)trigger.appendChild(u.firstChild);
    u.appendChild(trigger);

    const drop=document.createElement('div');
    drop.className='udrop';
    const label=isPremium()?esc(name)+' <span style="color:var(--gold)">✨ Premium</span>':esc(name);
    let html='<div class="udlabel">'+label+'</div><div class="uddiv"></div>';
    html+='<button class="udi" data-go="#profil">👤 Profilom</button>';
    html+='<button class="udi" data-go="keszito?id='+user.id+'">🧩 Nyilvános profilom</button>';
    html+='<button class="udi" data-go="#premium">✨ Premium</button>';
    html+='<button class="udi" data-go="#referral">🎁 Hívj meg barátokat</button>';
    if(profile?.is_admin===true)html+='<button class="udi" data-go="#admin">🔐 Admin</button>';
    html+='<button class="udi" data-go="#rangsor">🏆 Ranglista</button>';
    html+='<div class="uddiv"></div><button class="udi danger" data-signout="1">Kijelentkezés</button>';
    drop.innerHTML=html;
    u.appendChild(drop);

    trigger.addEventListener('click',e=>{e.stopPropagation();drop.classList.toggle('show');});
    drop.querySelectorAll('[data-go]').forEach(b=>{
      b.addEventListener('click',()=>{location.href='/'+b.getAttribute('data-go');});
    });
    const so=drop.querySelector('[data-signout]');
    if(so)so.addEventListener('click',async()=>{
      try{await sb.auth.signOut();}catch(e){}
      location.href='/';
    });
    document.addEventListener('click',e=>{if(!u.contains(e.target))drop.classList.remove('show');});
  }

  let tt=null;
  function toast(msg,type='ok'){
    const t=document.getElementById('tst');if(!t)return;
    t.textContent=msg;t.className='toast '+type+' show';
    clearTimeout(tt);tt=setTimeout(()=>t.className='toast',3500);
  }

  function qs(name){return new URLSearchParams(location.search).get(name);}

  // ── Napi sorozat (streak) ──────────────────────────────────────────────────
  // Ugyanazokat a localStorage kulcsokat használja, mint a főoldal. Bármely kvíz
  // (szint, IQ teszt stb.) teljesítésekor meghívható, hogy a sorozat a kvíz
  // típusától függetlenül nőjön — nem csak a napi kvíztől.
  function markStreak(){
    const today=new Date().toISOString().slice(0,10);
    const last=localStorage.getItem('qh_streak_date');
    if(last===today)return; // ma már számoltuk
    const yesterday=new Date(Date.now()-86400000).toISOString().slice(0,10);
    const cur=parseInt(localStorage.getItem('qh_streak')||'0');
    localStorage.setItem('qh_streak',(last===yesterday?cur+1:1).toString());
    localStorage.setItem('qh_streak_date',today);
  }

  window.QH={init,getLevel,completeLevel,isSubUnlocked,isLevelUnlocked,catProgress,
    loadQuestions,loadAllQuestions,getLevelQuestions,loadLevelQuestions,toast,qs,markStreak,
    isPremiumLevel,isPremiumLocked,hasPremiumAccess,premiumBadge,premiumStatusText,renderLevelMap,esc,
    get user(){return user;},get sb(){return sb;}};
})();
