// Real round trip against the sync and lexical images of the same tag: create a
// document, then read, write, re-read and conflict on it through the worker.
import { createHmac, randomUUID } from 'node:crypto';
import { setTimeout as sleep } from 'node:timers/promises';

const { WORKER, SYNC, LEXICAL, SECRET } = process.env;
const id = randomUUID();

const b64 = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
const claims = {
  document_id: id,
  user_id: 'macro|smoke@example.com',
  actor: 'smoke',
  access_level: 'edit',
  exp: Math.floor(Date.now() / 1000) + 600,
};
const unsigned = `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64(claims)}`;
const token = `${unsigned}.${createHmac('sha256', SECRET).update(unsigned).digest('base64url')}`;

async function ready(url) {
  for (let i = 0; i < 60; i++) {
    try {
      await fetch(url, { signal: AbortSignal.timeout(5000) });
      return;
    } catch {
      await sleep(2000);
    }
  }
  throw new Error(`${url} did not start`);
}

async function expectStatus(name, response, status) {
  const body = Buffer.from(await response.arrayBuffer());
  if (response.status !== status)
    throw new Error(`${name}: ${response.status}, expected ${status}: ${body.toString().slice(0, 500)}`);
  console.log(`ok ${name} ${status}`);
  return body;
}

const markdown = (request) =>
  fetch(`${WORKER}/markdown`, {
    method: 'POST',
    // A browser sends the origin of the web app through the proxy.
    headers: { 'Content-Type': 'application/json', Origin: 'https://macro.example.com' },
    body: JSON.stringify({ documentId: id, documentToken: token, request }),
  });

function check(name, condition) {
  if (!condition) throw new Error(`${name}: unexpected content`);
  console.log(`ok ${name}`);
}

await Promise.all([WORKER, SYNC, LEXICAL].map(ready));

const snapshot = await expectStatus(
  'lexical snapshot',
  await fetch(`${LEXICAL}/snapshot/markdown`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-internal-auth-key': SECRET },
    body: JSON.stringify({ markdown: 'before the edit' }),
  }),
  200
);
// Bebop `InitializeFromSnapshotRequest { byte[] snapshot }`: u32 length + bytes.
const length = Buffer.alloc(4);
length.writeUInt32LE(snapshot.length);
await expectStatus(
  'sync initialize',
  await fetch(`${SYNC}/document/${id}/initialize`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/octet-stream' },
    body: Buffer.concat([length, snapshot]),
  }),
  200
);

const first = JSON.parse(await expectStatus('read', await markdown({ action: 'read' }), 200));
check('read returns the body and a revision', first.markdown.includes('before the edit') && first.revision);

const write = (text) =>
  markdown({ action: 'write', expectedRevision: first.revision, markdown: text });
await expectStatus('write', await write('after the edit'), 200);

const second = JSON.parse(await expectStatus('read again', await markdown({ action: 'read' }), 200));
check('the write is stored', second.markdown.includes('after the edit') && !second.markdown.includes('before'));
await expectStatus('write on the old revision', await write('lost update'), 409);
