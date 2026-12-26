// The Worker for https://test.simongriffiths.io, named road-kit-test. It gives road-kit's development app a web
// address of its own, and passes the app's requests to ORDS. The rules it follows are in
// spec/authentication-spec-v1.md section 11.5.3.
// Adapted from road-docs, cloudflare/write/worker.js.
// It holds no secret and no rule about who may see what: the database decides that. It stores nothing.
const ORDS = "https://geb0d0f36a9a4b0-roadkitdb.adb.uk-cardiff-1.oraclecloudapps.com";
const APP = "/ords/hello_api/ui/hello_world/";
const PASSED = [APP, "/ords/hello_api/api/v1/", "/ords/hello_api/jwt-auth/"];
// Where an agent exchanges its key. My agents tells people to use this address with road-cli, which needs it.
const PASSED_EXACTLY = ["/ords/hello_api/api-auth/tokens"];

// Short addresses. A setup link is https://test.simongriffiths.io/setup#value. The browser keeps the part after #
// to itself and puts it on the address it is sent to, so this Worker never sees the value.
const SHORT = { "/": APP, "/index.html": APP, "/setup": `${APP}setup` };

// An encoded slash, backslash, dot or percent sign, or a semicolon, could be read by ORDS as a way out of the
// paths above. The app uses none of them in a path. The URL parser has already resolved plain "..".
const UNSAFE = /%(2f|5c|2e|25)|;/i;

// What ORDS needs from the browser. Anything else stays here, such as an address the caller claims to have.
// The app uses no cookies. Origin is dealt with below.
const REQUEST_HEADERS = [
  "accept", "accept-language", "accept-version", "authorization", "content-type", "idempotency-key", "user-agent",
];

// How long the browser may keep an answer. ORDS sends no rule for the app's files, and without one the zone's own
// setting could keep an old app on a phone for hours. Files in assets/ have a hash in their name, so they never
// change. ORDS can answer a missing one with the app's page and 200, so the type is checked too.
function cacheRule(path, status, headers) {
  if (!path.startsWith(APP)) return headers.get("cache-control") ?? "no-store";
  const type = headers.get("content-type");
  const hashed = path.startsWith(`${APP}assets/`) && status === 200 && type && !/^\s*text\/html/i.test(type);
  return hashed ? "public, max-age=31536000, immutable" : "no-cache"; // no-cache: keep it, but ask before using it
}

function own(status, text, headers = {}) {
  return new Response(text, {
    status,
    headers: { "content-type": "text/plain; charset=utf-8", "cache-control": "no-store", "x-robots-tag": "noindex", ...headers },
  });
}

export default {
  async fetch(request) {
    const url = new URL(request.url);
    if (url.protocol === "http:") {
      url.protocol = "https:";
      return own(301, null, { location: url.href });
    }
    if (Object.hasOwn(SHORT, url.pathname)) return own(302, null, { location: SHORT[url.pathname] });
    const passed = PASSED.some((p) => url.pathname.startsWith(p)) || PASSED_EXACTLY.includes(url.pathname);
    if (!passed || UNSAFE.test(url.pathname)) return own(404, "Not found\n");

    const sent = new Headers();
    for (const name of REQUEST_HEADERS) if (request.headers.has(name)) sent.set(name, request.headers.get(name));
    // ORDS refuses an Origin it does not know, and it knows only its own address. A page of this address is the same
    // app, so it goes on as ORDS's own. Any other site's Origin goes on unchanged, and ORDS refuses it.
    const origin = request.headers.get("origin");
    if (origin !== null) sent.set("origin", origin === url.origin ? ORDS : origin);

    let answer;
    try {
      answer = await fetch(`${ORDS}${url.pathname}${url.search}`, {
        method: request.method,
        headers: sent,
        body: request.method === "GET" || request.method === "HEAD" ? undefined : await request.arrayBuffer(),
        redirect: "manual", // a redirect goes back to the browser
        cache: "no-store", // Cloudflare neither keeps a copy nor answers from one
      });
    } catch {
      return own(502, "The app is not available. Try again in a minute.\n");
    }

    const headers = new Headers(answer.headers);
    headers.set("x-robots-tag", "noindex");
    headers.set("cache-control", cacheRule(url.pathname, answer.status, headers));
    const location = headers.get("location");
    if (location && URL.canParse(location)) {
      const to = new URL(location);
      if (to.origin === ORDS) headers.set("location", to.pathname + to.search + to.hash);
    }
    return new Response(answer.body, { status: answer.status, statusText: answer.statusText, headers });
  },
};
