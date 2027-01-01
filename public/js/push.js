// Böngésző-push (OneSignal). Két dologra használjuk: napi kvíz (címke alapján) és a
// követett készítők új kvízei (felhasználó alapján, a notification_settings szerint).
window.QH_ONESIGNAL_APP_ID = '0670be8e-9417-43e9-9cc1-d9b82b43e192';
(function(){
  window.OneSignalDeferred = window.OneSignalDeferred || [];
  OneSignalDeferred.push(os => os.init({ appId: QH_ONESIGNAL_APP_ID, allowLocalhostAsSecureOrigin: true }));
  const s = document.createElement('script');
  s.src = 'https://cdn.onesignal.com/sdks/web/v16/OneSignalSDK.page.js'; s.defer = true;
  document.head.appendChild(s);

  // Bárhonnan futtatható OneSignal-művelet (init után sül el).
  window.withOneSignal = fn => OneSignalDeferred.push(fn);
  // Ugyanez megvárható formában; ha a betöltést blokkolja valami, nem vár örökké.
  const run = fn => new Promise((ok, no) => {
    const t = setTimeout(() => no(new Error('A push szolgáltatás nem érhető el. Kapcsold ki a hirdetésblokkolót, és próbáld újra!')), 60000);
    withOneSignal(os => Promise.resolve(fn(os)).then(ok, no).finally(() => clearTimeout(t)));
  });
  const dailyOn = async os => { const t = (await os.User.getTags())?.daily_quiz; return !!os.User.PushSubscription.optedIn && t !== 'off'; };

  window.QHPush = {
    dailyOn: () => run(dailyOn),
    // Engedélykérés és feliratkozás ezen az eszközön.
    enable: (userId, daily) => run(async os => {
      await os.Notifications.requestPermission();
      if (os.Notifications.permission !== true) throw new Error('Az értesítést a böngészőben is engedélyezned kell.');
      const had = await dailyOn(os);
      await os.login(userId);
      await os.User.PushSubscription.optIn();
      os.User.addTag('daily_quiz', daily || had ? 'on' : 'off');
    }),
    disableDaily: keep => run(async os => {
      os.User.addTag('daily_quiz', 'off');
      if (!keep) await os.User.PushSubscription.optOut();
    }),
    // A követett-push kikapcsolása után csak akkor marad feliratkozás, ha a napi kvíz kell.
    release: () => run(async os => { if (!await dailyOn(os)) await os.User.PushSubscription.optOut(); })
  };
})();
