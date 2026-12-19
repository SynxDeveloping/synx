// SYNX — wysyłka powiadomień push na telefony i przeglądarki.
//
// Wywoływana przez bazę (wyzwalacz na tabeli notifications) z treścią {"id": "<uuid powiadomienia>"}.
// Funkcja sama pobiera powiadomienie kluczem serwisowym, oznacza je jako wysłane
// (każde wysyłane tylko raz i tylko świeże), a potem wysyła je na urządzenia odbiorcy:
//   * Android  → Firebase Cloud Messaging (sekret FCM_SERVICE_ACCOUNT)
//   * web      → Web Push / VAPID (sekrety VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_SUBJECT)
// Nieaktualne tokeny urządzeń są czyszczone.
//
// Wdrożenie: Supabase → Edge Functions → nazwa „synx-push”, wyłączona weryfikacja JWT.

import {
  encryptWebPush,
  importVapidKey,
  serviceAccountJwt,
  type ServiceAccount,
  vapidAuthorization,
  type WebPushSubscription,
} from './push_crypto.ts';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL') ?? '';
const SERVICE_KEY = serviceKey();

/** Klucz serwisowy: stary (service_role) albo nowy (sb_secret_…) — zależnie od projektu. */
function serviceKey(): string {
  const legacy = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (legacy) return legacy;
  const single = Deno.env.get('SUPABASE_SECRET_KEY');
  if (single) return single;
  try {
    const all = JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') ?? '{}') as Record<string, string>;
    return all.default ?? Object.values(all)[0] ?? '';
  } catch {
    return '';
  }
}
const VAPID_PUBLIC = Deno.env.get('VAPID_PUBLIC_KEY') ?? '';
const VAPID_PRIVATE = Deno.env.get('VAPID_PRIVATE_KEY') ?? '';
const VAPID_SUBJECT = Deno.env.get('VAPID_SUBJECT') ?? 'mailto:kontakt@synx.app';
const FCM_ACCOUNT = Deno.env.get('FCM_SERVICE_ACCOUNT') ?? '';

const MAX_AGE_MS = 10 * 60 * 1000;

function dbHeaders(extra: Record<string, string> = {}): Record<string, string> {
  const h: Record<string, string> = { apikey: SERVICE_KEY, 'Content-Type': 'application/json', ...extra };
  if (!SERVICE_KEY.startsWith('sb_')) h.Authorization = `Bearer ${SERVICE_KEY}`;
  return h;
}

async function db(path: string, init: RequestInit = {}): Promise<Response> {
  return fetch(`${SUPABASE_URL}/rest/v1/${path}`, { ...init, headers: dbHeaders(init.headers as Record<string, string>) });
}

interface Notification {
  id: string;
  user_id: string;
  title: string;
  body: string | null;
  type: string;
  entity_type: string | null;
  entity_id: string | null;
  created_at: string;
}

interface Device {
  id: string;
  platform: string;
  push_token: string;
}

// ---------------------------------------------------------------------
// FCM
// ---------------------------------------------------------------------

let fcmToken: { value: string; until: number } | null = null;

async function fcmAccessToken(sa: ServiceAccount): Promise<string> {
  if (fcmToken && fcmToken.until > Date.now()) return fcmToken.value;
  const res = await fetch(sa.token_uri ?? 'https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: await serviceAccountJwt(sa),
    }),
  });
  if (!res.ok) throw new Error(`OAuth ${res.status}: ${await res.text()}`);
  const json = await res.json();
  fcmToken = { value: json.access_token, until: Date.now() + (json.expires_in - 120) * 1000 };
  return fcmToken.value;
}

/** true = token nieaktualny (do usunięcia). */
async function sendFcm(sa: ServiceAccount, token: string, n: Notification): Promise<boolean> {
  const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${await fcmAccessToken(sa)}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      message: {
        token,
        notification: { title: n.title, body: n.body ?? '' },
        data: { id: n.id, type: n.type, entity_type: n.entity_type ?? '', entity_id: n.entity_id ?? '' },
        android: { priority: 'HIGH', notification: { tag: n.id } },
      },
    }),
  });
  if (res.ok) return false;
  const text = await res.text();
  console.warn('FCM', res.status, text);
  return res.status === 404 || text.includes('UNREGISTERED') || (res.status === 400 && text.includes('registration token'));
}

// ---------------------------------------------------------------------
// Web Push
// ---------------------------------------------------------------------

let vapidKey: CryptoKey | null = null;

/** true = subskrypcja wygasła (do usunięcia). */
async function sendWebPush(sub: WebPushSubscription, n: Notification): Promise<boolean> {
  vapidKey ??= await importVapidKey(VAPID_PUBLIC, VAPID_PRIVATE);
  const payload = new TextEncoder().encode(
    JSON.stringify({ title: n.title, body: n.body ?? '', tag: n.id, type: n.type, entity_type: n.entity_type, entity_id: n.entity_id }),
  );
  const res = await fetch(sub.endpoint, {
    method: 'POST',
    headers: {
      Authorization: await vapidAuthorization(sub.endpoint, VAPID_PUBLIC, vapidKey, VAPID_SUBJECT),
      'Content-Encoding': 'aes128gcm',
      'Content-Type': 'application/octet-stream',
      TTL: '86400',
      Urgency: 'high',
    },
    body: await encryptWebPush(sub, payload),
  });
  if (res.ok) return false;
  console.warn('WebPush', res.status, await res.text());
  return res.status === 404 || res.status === 410;
}

// ---------------------------------------------------------------------

Deno.serve(async (req) => {
  if (req.method !== 'POST') return new Response('POST only', { status: 405 });
  let id: string | undefined;
  try {
    id = (await req.json())?.id;
  } catch {
    // brak treści
  }
  if (!id || !/^[0-9a-f-]{36}$/i.test(id)) return new Response('Bad request', { status: 400 });

  // Oznaczamy jako wysłane — tylko raz, tylko świeże
  const claim = await db(`notifications?id=eq.${id}&pushed_at=is.null&select=*`, {
    method: 'PATCH',
    headers: { Prefer: 'return=representation' },
    body: JSON.stringify({ pushed_at: new Date().toISOString() }),
  });
  if (!claim.ok) return new Response(`DB ${claim.status}`, { status: 500 });
  const rows = (await claim.json()) as Notification[];
  const n = rows[0];
  if (!n) return Response.json({ sent: 0, reason: 'already sent or missing' });
  if (Date.now() - Date.parse(n.created_at) > MAX_AGE_MS) return Response.json({ sent: 0, reason: 'too old' });

  const devRes = await db(`user_devices?user_id=eq.${n.user_id}&push_token=not.is.null&select=id,platform,push_token`);
  const devices = devRes.ok ? ((await devRes.json()) as Device[]) : [];

  const sa: ServiceAccount | null = FCM_ACCOUNT ? JSON.parse(FCM_ACCOUNT) : null;
  let sent = 0;
  for (const d of devices) {
    try {
      let gone = false;
      if (d.platform === 'web') {
        if (!VAPID_PUBLIC || !VAPID_PRIVATE) continue;
        gone = await sendWebPush(JSON.parse(d.push_token) as WebPushSubscription, n);
      } else if (d.platform === 'android' || d.platform === 'ios') {
        if (!sa) continue;
        gone = await sendFcm(sa, d.push_token, n);
      } else {
        continue;
      }
      if (gone) {
        await db(`user_devices?id=eq.${d.id}`, { method: 'PATCH', body: JSON.stringify({ push_token: null }) });
      } else {
        sent++;
      }
    } catch (e) {
      console.error('push', d.platform, e);
    }
  }
  return Response.json({ sent, devices: devices.length });
});
