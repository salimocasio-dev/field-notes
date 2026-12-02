/**
 * Coquí personal-use YouTube caption proxy (Cloudflare Worker, Workers Free $0).
 *
 * GET /?v=<11-char YouTube videoId>&lang=<BCP-47 language code, e.g. es>
 * Returns clean, non-overlapping WebVTT (`text/vtt; charset=utf-8`).
 *
 * Environment variables (optional):
 *   ALLOWED_ORIGINS - comma-separated list of allowed browser origins
 *                     (e.g. "https://salimocasio-dev.github.io,http://localhost:8080").
 *                     When set, unlisted web Origins receive 403.
 */

const VIDEO_ID_RE = /^[A-Za-z0-9_-]{11}$/;
const LANG_RE = /^[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})?$/;
const STAGE_ONLY_RE = /^(?:\[[^\]]*\]|\([^)]*\)|♪|♫|\s)+$/;
const IOS_UA =
  'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3 like Mac OS X)';

function corsHeaders(request, env) {
  const origin = request.headers.get('Origin');
  const rawAllowed = (env && env.ALLOWED_ORIGINS ? String(env.ALLOWED_ORIGINS) : '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);

  if (rawAllowed.length > 0) {
    if (origin && !rawAllowed.includes(origin)) {
      return { blocked: true, headers: {} };
    }
    return {
      blocked: false,
      headers: {
        'Access-Control-Allow-Origin': origin || rawAllowed[0],
        'Access-Control-Allow-Methods': 'GET, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type',
        Vary: 'Origin',
      },
    };
  }

  return {
    blocked: false,
    headers: {
      'Access-Control-Allow-Origin': origin || '*',
      'Access-Control-Allow-Methods': 'GET, OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type',
      Vary: 'Origin',
    },
  };
}

function decodeEntities(text) {
  return text
    .replace(/&nbsp;/g, ' ')
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&amp;/g, '&');
}

function cleanCueText(raw) {
  return decodeEntities(raw)
    .replace(/\r\n|\r|\n/g, ' ')
    .replace(/-->/g, '->')
    .replace(/\s+/g, ' ')
    .trim();
}

function formatTs(ms) {
  const clamped = Math.max(0, Math.round(ms));
  const hours = Math.floor(clamped / 3600000);
  const minutes = Math.floor((clamped % 3600000) / 60000);
  const seconds = Math.floor((clamped % 60000) / 1000);
  const millis = clamped % 1000;
  return (
    String(hours).padStart(2, '0') +
    ':' +
    String(minutes).padStart(2, '0') +
    ':' +
    String(seconds).padStart(2, '0') +
    '.' +
    String(millis).padStart(3, '0')
  );
}

function json3ToWebVtt(data) {
  if (!data || !Array.isArray(data.events)) return '';
  const rawCues = [];
  for (const ev of data.events) {
    if (!ev || typeof ev.tStartMs !== 'number' || !Array.isArray(ev.segs)) {
      continue;
    }
    const text = cleanCueText(
      ev.segs.map((s) => (s && typeof s.utf8 === 'string' ? s.utf8 : '')).join('')
    );
    if (!text || STAGE_ONLY_RE.test(text)) continue;
    const startMs = Math.max(0, Math.round(ev.tStartMs));
    const durMs =
      typeof ev.dDurationMs === 'number' && ev.dDurationMs > 0
        ? Math.round(ev.dDurationMs)
        : 2500;
    rawCues.push({ startMs, endMs: startMs + durMs, text });
  }
  if (rawCues.length === 0) return '';

  rawCues.sort((a, b) => a.startMs - b.startMs);
  const merged = [];
  for (const cue of rawCues) {
    const prev = merged[merged.length - 1];
    if (prev && prev.text === cue.text && cue.startMs - prev.endMs <= 300) {
      prev.endMs = Math.max(prev.endMs, cue.endMs);
    } else {
      merged.push({ ...cue });
    }
  }

  const lines = ['WEBVTT', ''];
  for (let i = 0; i < merged.length; i++) {
    const cue = merged[i];
    let endMs = cue.endMs;
    if (i + 1 < merged.length) {
      const nextStart = merged[i + 1].startMs;
      if (nextStart > cue.startMs && endMs > nextStart) {
        endMs = nextStart;
      }
    }
    if (endMs <= cue.startMs) endMs = cue.startMs + 250;
    lines.push(`${formatTs(cue.startMs)} --> ${formatTs(endMs)}`);
    lines.push(cue.text);
    lines.push('');
  }
  return lines.join('\n');
}

function pickTrack(tracks, lang) {
  if (!Array.isArray(tracks) || tracks.length === 0) return null;
  const target = (lang || 'es').toLowerCase();
  const baseLang = target.split('-')[0];
  const matches = (t, exact) => {
    const code = String(t.languageCode || '').toLowerCase();
    return exact ? code === target : code === baseLang || code.startsWith(`${baseLang}-`);
  };
  return (
    tracks.find((t) => matches(t, true) && t.kind !== 'asr') ||
    tracks.find((t) => matches(t, false) && t.kind !== 'asr') ||
    tracks.find((t) => matches(t, true) && t.kind === 'asr') ||
    tracks.find((t) => matches(t, false) && t.kind === 'asr') ||
    tracks.find((t) => t.kind !== 'asr') ||
    tracks[0]
  );
}

export default {
  async fetch(request, env, ctx) {
    const cors = corsHeaders(request, env);
    if (cors.blocked) {
      return new Response('Origin not allowed', { status: 403 });
    }
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: cors.headers });
    }
    if (request.method !== 'GET') {
      return new Response('Method not allowed', {
        status: 405,
        headers: cors.headers,
      });
    }

    const url = new URL(request.url);
    const videoId = (url.searchParams.get('v') || '').trim();
    const rawLang = (url.searchParams.get('lang') || 'es').trim();
    if (!VIDEO_ID_RE.test(videoId)) {
      return new Response('Invalid video id', {
        status: 400,
        headers: cors.headers,
      });
    }
    const lang = LANG_RE.test(rawLang) ? rawLang : 'es';

    const cacheKey = new Request(
      `https://coqui-caption-cache.internal/${encodeURIComponent(videoId)}/${encodeURIComponent(lang.toLowerCase())}`
    );
    const cache = caches.default;
    const cached = await cache.match(cacheKey);
    if (cached) {
      const headers = new Headers(cached.headers);
      for (const [k, v] of Object.entries(cors.headers)) headers.set(k, v);
      return new Response(cached.body, { status: cached.status, headers });
    }

    const playerResp = await fetch('https://www.youtube.com/youtubei/v1/player', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': IOS_UA,
      },
      body: JSON.stringify({
        context: {
          client: { clientName: 'IOS', clientVersion: '20.10.4' },
        },
        videoId,
      }),
    });
    if (!playerResp.ok) {
      return new Response('Upstream player lookup failed', {
        status: 502,
        headers: cors.headers,
      });
    }

    const playerJson = await playerResp.json();
    const tracks =
      playerJson?.captions?.playerCaptionsTracklistRenderer?.captionTracks || [];
    const track = pickTrack(tracks, lang);
    if (!track || !track.baseUrl) {
      return new Response('No captions available', {
        status: 404,
        headers: cors.headers,
      });
    }

    const captionUrl = new URL(track.baseUrl);
    captionUrl.searchParams.set('fmt', 'json3');
    const captionResp = await fetch(captionUrl.toString(), {
      headers: { 'User-Agent': IOS_UA },
    });
    if (!captionResp.ok) {
      return new Response('Upstream caption fetch failed', {
        status: 502,
        headers: cors.headers,
      });
    }

    const captionJson = await captionResp.json();
    const vtt = json3ToWebVtt(captionJson);
    if (!vtt) {
      return new Response('No timed captions found', {
        status: 404,
        headers: cors.headers,
      });
    }

    const cacheable = new Response(vtt, {
      status: 200,
      headers: {
        'Content-Type': 'text/vtt; charset=utf-8',
        'Cache-Control': 'public, max-age=86400',
      },
    });
    ctx.waitUntil(cache.put(cacheKey, cacheable.clone()));

    const outHeaders = new Headers(cacheable.headers);
    for (const [k, v] of Object.entries(cors.headers)) outHeaders.set(k, v);
    return new Response(vtt, { status: 200, headers: outHeaders });
  },
};
