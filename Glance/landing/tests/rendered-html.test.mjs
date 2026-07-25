import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

async function render() {
  const workerUrl = new URL("../dist/server/index.js", import.meta.url);
  workerUrl.searchParams.set("test", `${process.pid}-${Date.now()}`);
  const { default: worker } = await import(workerUrl.href);

  return worker.fetch(
    new Request("https://glance.example/", {
      headers: { accept: "text/html", host: "glance.example" },
    }),
    {
      ASSETS: {
        fetch: async () => new Response("Not found", { status: 404 }),
      },
    },
    {
      waitUntil() {},
      passThroughOnException() {},
    },
  );
}

test("server-renders the complete Glance landing page", async () => {
  const response = await render();
  assert.equal(response.status, 200);
  assert.match(response.headers.get("content-type") ?? "", /^text\/html\b/i);

  const html = await response.text();
  assert.match(html, /<title>Glance — Ask what matters<\/title>/i);
  assert.match(html, /Ask what matters/);
  assert.match(html, /Not a describe-everything camera/);
  assert.match(html, /Gemma 3n runs fully on your iPhone/);
  assert.match(html, /No inference-time\s*internet/);
  assert.match(html, /Read a prescription label/);
  assert.match(html, /Identify an object or color/);
  assert.match(html, /manifest\.webmanifest/);
  assert.match(html, /og\.png/);
  assert.doesNotMatch(html, /codex-preview|react-loading-skeleton/i);
});

test("ships an installable, offline-aware shell", async () => {
  const [manifestSource, serviceWorkerSource] = await Promise.all([
    readFile(new URL("../public/manifest.webmanifest", import.meta.url), "utf8"),
    readFile(new URL("../public/sw.js", import.meta.url), "utf8"),
  ]);

  const manifest = JSON.parse(manifestSource);
  assert.equal(manifest.short_name, "Glance");
  assert.equal(manifest.display, "standalone");
  assert.equal(manifest.start_url, "/");
  assert.ok(manifest.icons.length > 0);

  assert.match(serviceWorkerSource, /caches\.open/);
  assert.match(serviceWorkerSource, /addEventListener\("fetch"/);
  assert.match(serviceWorkerSource, /manifest\.webmanifest/);
});
