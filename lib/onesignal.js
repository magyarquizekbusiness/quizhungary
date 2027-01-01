// Közös OneSignal-küldés (napi kvíz és közösségi push).

// Modern OneSignal API: `Authorization: Key <API kulcs>`. Ha a kulcs mégis régi
// típusú (401/403), tartalékként a régi `Basic` sémát próbáljuk.
export async function sendPush(payload) {
  const app_id = process.env.ONESIGNAL_APP_ID, key = process.env.ONESIGNAL_REST_API_KEY;
  if (!app_id || !key) throw new Error('ONESIGNAL_APP_ID / ONESIGNAL_REST_API_KEY nincs beállítva');
  const post = (scheme) => fetch('https://api.onesignal.com/notifications', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json; charset=utf-8', 'Authorization': `${scheme} ${key}` },
    body: JSON.stringify({ app_id, ...payload })
  });
  const resp = await post('Key');
  return resp.status === 401 || resp.status === 403 ? post('Basic') : resp;
}
