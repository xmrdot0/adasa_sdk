// Checks firestore.rules and storage.rules on the emulators, with the same
// documents and files the SDK writes. Needs nothing but Node and the Firebase
// CLI: `npm test` in this folder. Nothing leaves the machine: `demo-` projects
// exist only in the emulators.
import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { before, describe, test } from 'node:test';

const project = 'demo-adasa';
const firestoreHost = process.env.FIRESTORE_EMULATOR_HOST ?? '127.0.0.1:8090';
const storageHost =
  process.env.FIREBASE_STORAGE_EMULATOR_HOST ?? '127.0.0.1:9190';
const docs = `projects/${project}/databases/(default)/documents`;
const firestore = `http://${firestoreHost}/v1/${docs}`;
const bucket = `${project}.appspot.com`;
const storage = `http://${storageHost}/v0/b/${bucket}/o`;

const hex = () => randomBytes(16).toString('hex');
const SERVER_TIME = Symbol('serverTime');
const union = (...values) => ({ $union: values });
const DAY = 24 * 60 * 60 * 1000;

// ---- Firestore over REST, as the SDK's set(merge: true) sends it

function value(x) {
  if (x === null) return { nullValue: null };
  if (Buffer.isBuffer(x)) return { bytesValue: x.toString('base64') };
  if (x instanceof Date) return { timestampValue: x.toISOString() };
  if (typeof x === 'string') return { stringValue: x };
  if (typeof x === 'boolean') return { booleanValue: x };
  if (Number.isInteger(x)) return { integerValue: String(x) };
  if (typeof x === 'number') return { doubleValue: x };
  if (Array.isArray(x)) return { arrayValue: { values: x.map(value) } };
  return { mapValue: { fields: Object.fromEntries(
    Object.entries(x).map(([k, v]) => [k, value(v)])) } };
}

const segment = (key) =>
  /^[A-Za-z_][A-Za-z_0-9]*$/.test(key) ? key : `\`${key}\``;

function isMap(x) {
  return x !== null && typeof x === 'object' && !(x instanceof Date)
    && !Buffer.isBuffer(x) && !Array.isArray(x) && !('$union' in x);
}

/** One merge write: each leaf in the mask, server values as transforms. */
function merge(path, data) {
  const mask = [];
  const transforms = [];
  function walk(object, prefix) {
    const fields = {};
    for (const [key, v] of Object.entries(object)) {
      const fieldPath = prefix ? `${prefix}.${segment(key)}` : segment(key);
      if (v === SERVER_TIME) {
        transforms.push({ fieldPath, setToServerValue: 'REQUEST_TIME' });
      } else if (v !== null && typeof v === 'object' && '$union' in v) {
        transforms.push({
          fieldPath,
          appendMissingElements: { values: v.$union.map(value) },
        });
      } else if (isMap(v) && Object.keys(v).length > 0) {
        fields[key] = { mapValue: { fields: walk(v, fieldPath) } };
      } else {
        fields[key] = value(v);
        mask.push(fieldPath);
      }
    }
    return fields;
  }
  const fields = walk(data, '');
  return {
    update: { name: `${docs}/${path}`, fields },
    updateMask: { fieldPaths: mask },
    updateTransforms: transforms,
  };
}

function headers(token, prefix = 'Bearer') {
  return token ? { Authorization: `${prefix} ${token}` } : {};
}

/** HTTP status: 200 allowed, 403 refused by the rules. */
async function commit(writes, token) {
  const response = await fetch(`${firestore}:commit`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...headers(token) },
    body: JSON.stringify({ writes: writes.map((w) => merge(w.path, w.data)) }),
  });
  if (response.status !== 200 && response.status !== 403) {
    throw new Error(`${response.status}: ${await response.text()}`);
  }
  await response.arrayBuffer();
  return response.status;
}

async function read(path, token) {
  const response = await fetch(`${firestore}/${path}`, {
    headers: headers(token),
  });
  await response.arrayBuffer();
  return response.status;
}

/** A Firebase Auth ID token the emulators accept without a signature. */
function userToken(uid) {
  const encode = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  return `${encode({ alg: 'none', typ: 'JWT' })}.${encode({
    iss: `https://securetoken.google.com/${project}`,
    aud: project,
    iat: now,
    exp: now + 3600,
    auth_time: now,
    sub: uid,
    user_id: uid,
    firebase: { sign_in_provider: 'password', identities: {} },
  })}.`;
}

// ---- What the SDK writes (FirestoreBackend and FirebaseReplayStore)

const sdk = { name: 'flutter', v: '0.1.0' };
const device = (deviceId) => ({ id: deviceId, os: 'android', osv: '15' });

function eventWrites({ accountId, anonId, deviceId, identity, replayId }) {
  const profileId = identity
    ? `u_${accountId}:${encodeURIComponent(identity)}` : anonId;
  const ts = new Date();
  return [
    {
      path: `events/${hex()}`,
      data: {
        accountId, type: 'event', name: 'Added', ts,
        receivedAt: SERVER_TIME, expireAt: new Date(ts.getTime() + 90 * DAY),
        anonId, ...(identity ? { identity } : {}), profileId,
        props: { Item: 'Tea' }, device: device(deviceId),
        app: { v: '1.0.0' }, session: hex(),
        ...(replayId ? { replayId, replayMs: 1500 } : {}),
        sdk,
      },
    },
    {
      path: `profiles/${profileId}`,
      data: {
        accountId, ...(identity ? { identity } : {}),
        devices: { [deviceId]: { ...device(deviceId), app: { v: '1.0.0' },
          lastSeen: SERVER_TIME } },
        lastSeen: SERVER_TIME,
      },
    },
  ];
}

/** [chunks]: sizes of the pieces kept in Firestore. Without, a Storage path. */
function replayWrites({
  accountId, replayId, anonId, deviceId, sessionId, seq = 0, identity,
  startedAt, chunks,
  segmentAccount = accountId, expireDays = 30, extra = {}, segmentExtra = {},
}) {
  const start = startedAt;
  const t = (ms) => new Date(start.getTime() + ms);
  const day = start.toISOString().slice(0, 10).replaceAll('-', '/');
  const path = `replays/${segmentAccount}/${day}/${replayId}/${seq}.adz`;
  const expireAt = t(expireDays * DAY);
  return [
    {
      path: `replays/${replayId}`,
      data: {
        accountId, sessionId, anonId, deviceId,
        ...(identity ? { identity } : {}),
        startedAt: start, endedAt: t((seq + 1) * 30000),
        durationMs: (seq + 1) * 30000, lastSeq: seq, platform: 'android',
        osVersion: '15', model: 'Pixel 9', appVersion: '1.0.0',
        codec: 'webp', sdk, screens: union('/home'), expireAt,
        updatedAt: SERVER_TIME, ...extra,
      },
    },
    {
      path: `replays/${replayId}/segments/${seq}`,
      data: {
        accountId: segmentAccount, seq,
        ...(chunks ? { chunks: chunks.length } : { path }),
        bytes: chunks ? chunks.reduce((a, b) => a + b, 0) : 1200, frames: 3,
        startTs: t(seq * 30000), endTs: t((seq + 1) * 30000), codec: 'webp',
        w: 360, h: 780, expireAt, receivedAt: SERVER_TIME, ...segmentExtra,
      },
    },
    ...(chunks ?? []).map((size, i) => ({
      path: `replays/${replayId}/segments/${seq}/chunks/${i}`,
      data: { accountId: segmentAccount, data: Buffer.alloc(size, 7), expireAt },
    })),
  ];
}

function newPhone(accountId = 'acc-1') {
  return { accountId, anonId: `a-${hex()}`, deviceId: `d-${hex()}`,
    sessionId: hex(), replayId: `r-${hex()}`,
    startedAt: new Date(Date.now() - 60 * 1000) };
}

// ---- The tests

const ownerUid = `owner-${hex()}`;
const adminUid = `admin-${hex()}`;

before(async () => {
  assert.equal(await commit([
    { path: `admins/${ownerUid}`, data: { owner: true } },
    { path: `admins/${adminUid}`, data: { accounts: ['acc-1'] } },
  ], 'owner'), 200);
});

describe('events and profiles, as Nabd', () => {
  test('the SDK can write an event and its profile', async () => {
    assert.equal(await commit(eventWrites(newPhone())), 200);
  });

  test('an event can point at a recording', async () => {
    const phone = newPhone();
    assert.equal(await commit(eventWrites(phone)), 200);
    const writes = eventWrites({ ...phone, replayId: 'not-a-replay' });
    assert.equal(await commit(writes), 403);
  });

  test('a user ID names the account', async () => {
    const phone = newPhone();
    const [event, profile] = eventWrites({ ...phone, identity: '42' });
    assert.equal(await commit([event, profile]), 200);
    profile.path = 'profiles/u_other:42';
    assert.equal(await commit([profile]), 403);
  });

  test('the SDK cannot read what it wrote', async () => {
    const writes = eventWrites(newPhone());
    await commit(writes);
    assert.equal(await read(writes[0].path), 403);
    assert.equal(await read(writes[1].path), 403);
  });
});

describe('recordings', () => {
  test('the SDK can index a recording, segment by segment', async () => {
    const phone = newPhone();
    assert.equal(await commit(replayWrites(phone)), 200);
    assert.equal(await commit(replayWrites({ ...phone, seq: 1 })), 200);
    // Signing in during it adds the identity.
    assert.equal(
      await commit(replayWrites({ ...phone, seq: 2, identity: '42' })), 200);
  });

  test('a segment can be sent again', async () => {
    const phone = newPhone();
    assert.equal(await commit(replayWrites(phone)), 200);
    assert.equal(await commit(replayWrites(phone)), 200);
  });

  test('who a recording belongs to cannot change', async () => {
    const phone = newPhone();
    assert.equal(
      await commit(replayWrites({ ...phone, identity: '42' })), 200);
    assert.equal(await commit(replayWrites({
      ...phone, seq: 1, anonId: `a-${hex()}` })), 403);
    assert.equal(await commit(replayWrites({
      ...phone, seq: 1, sessionId: hex() })), 403);
    assert.equal(await commit(replayWrites({
      ...phone, seq: 1, identity: '43' })), 403);
  });

  test('a recording cannot go backwards', async () => {
    const phone = newPhone();
    assert.equal(await commit(replayWrites({ ...phone, seq: 3 })), 200);
    assert.equal(await commit(replayWrites({ ...phone, seq: 1 })), 403);
  });

  test('a recording keeps the phone, its gestures and its problems',
    async () => {
      const phone = newPhone();
      const tap = { t: 1200, k: 'tap', x: 120, y: 340, ms: 80 };
      assert.equal(await commit(replayWrites({
        ...phone,
        extra: {
          sessionNumber: 3, brand: 'Apple', language: 'ar-EG',
          appBuild: '183', buildMode: 'release', store: 'testflight',
          network: 'wifi', carrier: 'Vodafone EG', country: 'EG',
          timeZone: 'Africa/Cairo', friction: union('ui_freeze', 'rage_quit'),
        },
        segmentExtra: { gestures: [tap, { ...tap, k: 'swipe_left' }] },
      })), 200);
      // Later segments add to the tags, and may say nothing of the phone.
      assert.equal(await commit(replayWrites({
        ...phone, seq: 1, extra: { friction: union('dead_tap') },
        segmentExtra: { gestures: [] },
      })), 200);
    });

  test('what a recording says about the phone is checked', async () => {
    const bad = [
      { country: 'Egypt' }, { country: 'eg' }, { buildMode: 'beta' },
      { network: 'satellite' }, { friction: union('bored') },
      { sessionNumber: 0 }, { sessionNumber: '3' }, { appBuild: 'x'.repeat(65) },
      { timeZone: '' }, { carrier: 7 },
    ];
    for (const extra of bad) {
      assert.equal(
        await commit(replayWrites({ ...newPhone(), extra })), 403,
        JSON.stringify(extra));
    }
    const tap = { t: 1, k: 'tap', x: 1, y: 1, ms: 50 };
    assert.equal(await commit(replayWrites({
      ...newPhone(), segmentExtra: { gestures: Array(301).fill(tap) },
    })), 403);
    assert.equal(await commit(replayWrites({
      ...newPhone(), segmentExtra: { gestures: 'tap' },
    })), 403);
  });

  test('a segment belongs to its recording\'s account', async () => {
    const phone = newPhone();
    assert.equal(await commit(replayWrites({
      ...phone, segmentAccount: 'acc-2' })), 403);
  });

  test('a segment needs its recording', async () => {
    const [, segmentOnly] = replayWrites(newPhone());
    assert.equal(await commit([segmentOnly]), 403);
  });

  test('recordings are kept 30 days, and cannot be dated far back', async () => {
    assert.equal(
      await commit(replayWrites({ ...newPhone(), expireDays: 60 })), 403);
    const old = new Date(Date.now() - 9 * DAY);
    assert.equal(
      await commit(replayWrites({ ...newPhone(), startedAt: old })), 403);
  });

  test('only admins of the app can read recordings', async () => {
    const phone = newPhone('acc-1');
    const other = newPhone('acc-2');
    await commit(replayWrites(phone));
    await commit(replayWrites(other));
    const path = `replays/${phone.replayId}`;

    assert.equal(await read(path), 403);
    assert.equal(await read(path, userToken('stranger')), 403);
    assert.equal(await read(path, userToken(adminUid)), 200);
    assert.equal(await read(`${path}/segments/0`, userToken(adminUid)), 200);
    assert.equal(
      await read(`replays/${other.replayId}`, userToken(adminUid)), 403);
    assert.equal(
      await read(`replays/${other.replayId}`, userToken(ownerUid)), 200);
  });
});

describe('recordings kept in Firestore (free plan)', () => {
  const KiB = 1024;

  test('a segment file can be kept in pieces', async () => {
    const phone = newPhone();
    assert.equal(
      await commit(replayWrites({ ...phone, chunks: [800 * KiB, 300 * KiB] })),
      200);
    // Sent again after a lost answer.
    assert.equal(
      await commit(replayWrites({ ...phone, chunks: [800 * KiB, 300 * KiB] })),
      200);
    assert.equal(
      await commit(replayWrites({ ...phone, seq: 1, chunks: [20 * KiB] })),
      200);
  });

  test('a piece holds 800 KiB at most', async () => {
    assert.equal(await commit(replayWrites({
      ...newPhone(), chunks: [800 * KiB + 1] })), 403);
  });

  test('no more pieces than the segment says', async () => {
    const writes = replayWrites({ ...newPhone(), chunks: [100] });
    const extra = structuredClone(writes.at(-1));
    extra.path = extra.path.replace(/0$/, '1');
    extra.data.data = Buffer.alloc(100);
    extra.data.expireAt = writes.at(-1).data.expireAt;
    assert.equal(await commit([...writes, extra]), 403);
  });

  test('a piece belongs to its segment', async () => {
    const writes = replayWrites({ ...newPhone(), chunks: [100] });
    writes.at(-1).data.accountId = 'acc-2';
    assert.equal(await commit(writes), 403);
    const alone = replayWrites({ ...newPhone(), chunks: [100] }).at(-1);
    assert.equal(await commit([alone]), 403);
  });

  test('a file is in Storage or in pieces, not both', async () => {
    const writes = replayWrites({ ...newPhone(), chunks: [100] });
    writes[1].data.path = 'replays/acc-1/2026/01/01/x/0.adz';
    assert.equal(await commit(writes), 403);
  });

  test('only admins of the app can read the pieces', async () => {
    const phone = newPhone('acc-1');
    await commit(replayWrites({ ...phone, chunks: [100] }));
    const piece = `replays/${phone.replayId}/segments/0/chunks/0`;
    assert.equal(await read(piece), 403);
    assert.equal(await read(piece, userToken('stranger')), 403);
    assert.equal(await read(piece, userToken(adminUid)), 200);
  });
});

describe('settings', () => {
  const config = (replay) => ({
    path: 'config/acc-1',
    data: { accountId: 'acc-1', replay, updatedAt: SERVER_TIME },
  });

  test('admins set them, anyone reads them', async () => {
    assert.equal(await commit(
      [config({ sampleRate: 0.5, maskLevel: 'strict' })],
      userToken(adminUid)), 200);
    assert.equal(await read('config/acc-1'), 200);
  });

  test('the SDK cannot change them', async () => {
    assert.equal(await commit([config({ kill: false })]), 403);
  });

  test('only the keys the SDK knows', async () => {
    assert.equal(await commit([config({ secret: 'x' })],
      userToken(adminUid)), 403);
  });

  test('a company admin cannot set another app\'s', async () => {
    const other = config({ kill: true });
    other.path = 'config/acc-2';
    other.data.accountId = 'acc-2';
    assert.equal(await commit([other], userToken(adminUid)), 403);
  });
});

// ---- The dashboard's queries (FirestoreReplayRepository)

const equal = (fieldPath, x) =>
  ({ fieldFilter: { field: { fieldPath }, op: 'EQUAL', value: value(x) } });
const all = (...filters) =>
  ({ compositeFilter: { op: 'AND', filters } });
const newest = (fieldPath) =>
  [{ field: { fieldPath }, direction: 'DESCENDING' }];

/** Status and documents: 200 allowed, 403 refused by the rules. */
async function query(parent, structuredQuery, token) {
  const response = await fetch(
    `${firestore}${parent ? `/${parent}` : ''}:runQuery`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', ...headers(token) },
      body: JSON.stringify({ structuredQuery }),
    });
  const body = await response.json();
  if (response.status !== 200 && response.status !== 403) {
    throw new Error(`${response.status}: ${JSON.stringify(body)}`);
  }
  const found = Array.isArray(body) ? body.filter((r) => r.document) : [];
  return { status: response.status, ids: found.map((r) =>
    r.document.name.split('/').at(-1)) };
}

describe('the dashboard', () => {
  test('lists an app\'s recordings, with each filter', async () => {
    const phone = newPhone('acc-1');
    await commit(replayWrites({
      ...phone, identity: 'user-1', extra: { friction: union('ui_freeze') },
    }));
    const admin = userToken(adminUid);
    const recordings = (where) => ({
      from: [{ collectionId: 'replays' }], where,
      orderBy: newest('startedAt'), limit: 50,
    });
    const app = equal('accountId', 'acc-1');

    const listed = await query('', recordings(app), admin);
    assert.equal(listed.status, 200);
    assert.ok(listed.ids.includes(phone.replayId));
    for (const filter of [
      equal('hasError', true), equal('identity', 'user-1'),
      equal('anonId', phone.anonId),
      { fieldFilter: { field: { fieldPath: 'screens' },
        op: 'ARRAY_CONTAINS', value: value('/home') } },
    ]) {
      assert.equal(
        (await query('', recordings(all(app, filter)), admin)).status, 200);
    }
    const tagged = (tag) => recordings(all(app, { fieldFilter: {
      field: { fieldPath: 'friction' }, op: 'ARRAY_CONTAINS',
      value: value(tag) } }));
    const frozen = await query('', tagged('ui_freeze'), admin);
    assert.equal(frozen.status, 200);
    assert.ok(frozen.ids.includes(phone.replayId));
    assert.ok(!(await query('', tagged('dead_tap'), admin)).ids
      .includes(phone.replayId));
    const mine = await query('',
      recordings(all(app, equal('identity', 'user-1'))), admin);
    assert.deepEqual(mine.ids, [phone.replayId]);

    // Another app's, or every app's: the owner only.
    const other = recordings(equal('accountId', 'acc-2'));
    assert.equal((await query('', other, admin)).status, 403);
    const every = { from: [{ collectionId: 'replays' }],
      orderBy: newest('startedAt'), limit: 100 };
    assert.equal((await query('', every, admin)).status, 403);
    assert.equal(
      (await query('', every, userToken(ownerUid))).status, 200);
    assert.equal((await query('', recordings(app))).status, 403);
  });

  test('plays a recording: its segments, pieces and events', async () => {
    const phone = newPhone('acc-1');
    await commit(replayWrites({ ...phone, chunks: [100, 50] }));
    await commit(eventWrites(phone));
    const admin = userToken(adminUid);
    const segments = { from: [{ collectionId: 'segments' }],
      where: equal('accountId', 'acc-1') };
    const events = { from: [{ collectionId: 'events' }],
      where: all(equal('accountId', 'acc-1'),
        equal('replayId', phone.replayId)),
      orderBy: [{ field: { fieldPath: 'ts' }, direction: 'ASCENDING' }],
      limit: 1000 };
    const replay = `replays/${phone.replayId}`;

    assert.deepEqual(await query(replay, segments, admin),
      { status: 200, ids: ['0'] });
    for (const piece of ['0', '1']) {
      assert.equal(
        await read(`${replay}/segments/0/chunks/${piece}`, admin), 200);
    }
    const found = await query('', events, admin);
    assert.equal(found.status, 200);
    assert.equal(found.ids.length, 1);

    for (const token of [undefined, userToken('stranger')]) {
      assert.equal((await query(replay, segments, token)).status, 403);
      assert.equal((await query('', events, token)).status, 403);
    }
    // Naming another app is refused, even where it would find nothing.
    assert.equal((await query(replay, { ...segments,
      where: equal('accountId', 'acc-2') }, admin)).status, 403);
  });

  test('a user page reads their events', async () => {
    const phone = newPhone('acc-1');
    await commit(eventWrites({ ...phone, identity: 'user-9' }));
    const events = (accountId) => ({ from: [{ collectionId: 'events' }],
      where: all(equal('accountId', accountId),
        equal('profileId', `u_acc-1:user-9`)),
      orderBy: newest('ts'), limit: 100 });
    const found = await query('', events('acc-1'), userToken(adminUid));
    assert.deepEqual([found.status, found.ids.length], [200, 1]);
    assert.equal(
      (await query('', events('acc-2'), userToken(adminUid))).status, 403);
    // And their profile, by its ID: the app's admins only.
    const profile = 'profiles/u_acc-1:user-9';
    assert.equal(await read(profile, userToken(adminUid)), 200);
    assert.equal(await read(profile), 403);
  });

  test('the events page lists an app\'s events, by name too', async () => {
    const phone = newPhone('acc-1');
    await commit(eventWrites(phone));
    const latest = (where) => ({ from: [{ collectionId: 'events' }], where,
      orderBy: newest('ts'), limit: 100 });
    const app = equal('accountId', 'acc-1');
    const admin = userToken(adminUid);

    assert.equal((await query('', latest(app), admin)).status, 200);
    const named = await query('', latest(all(app, equal('name', 'Added'))),
      admin);
    assert.equal(named.status, 200);
    assert.ok(named.ids.length >= 1);
    assert.equal((await query('',
      latest(equal('accountId', 'acc-2')), admin)).status, 403);
    assert.equal((await query('', latest(app))).status, 403);
  });
});

// ---- AI summaries (FirestoreReplayRepository.saveSummary)

describe('AI summaries', () => {
  // acc-1 and acc-2 agreed to AI summaries, acc-3 did not.
  before(async () => {
    assert.equal(await commit([
      { path: 'projects/acc-1', data: { name: 'Shop', aiSummaries: true } },
      { path: 'projects/acc-2', data: { name: 'Food', aiSummaries: true } },
      { path: 'projects/acc-3', data: { name: 'Bank' } },
    ], 'owner'), 200);
  });

  async function recording(accountId) {
    const phone = newPhone(accountId);
    assert.equal(await commit(replayWrites(phone)), 200);
    return phone;
  }

  // As saveSummary sends it. replayWrites keeps a recording 30 days.
  const summary = (phone, uid, data = {}) => ({
    path: `summaries/${phone.replayId}`,
    data: {
      accountId: phone.accountId, text: 'They added tea, then hit an error.',
      model: 'claude-haiku-5-5', language: 'ar', createdAt: SERVER_TIME,
      createdBy: uid,
      expireAt: new Date(phone.startedAt.getTime() + 30 * DAY),
      ...data,
    },
  });

  test('an admin of the app saves one, and its admins read it', async () => {
    const phone = await recording('acc-1');
    const path = `summaries/${phone.replayId}`;
    const admin = userToken(adminUid);

    // Not written yet: missing, not refused.
    assert.equal(await read(path, admin), 404);
    assert.equal(await commit([summary(phone, adminUid)], admin), 200);
    assert.equal(await read(path, admin), 200);
    assert.equal(await read(path, userToken(ownerUid)), 200);
    // Asked for again, it is replaced.
    assert.equal(await commit([summary(phone, adminUid,
      { text: 'A newer one.', language: 'en' })], admin), 200);

    assert.equal(await read(path, userToken('stranger')), 403);
    assert.equal(await read(path), 403);
  });

  test('only for an app whose owner agreed', async () => {
    const phone = await recording('acc-3');
    assert.equal(await commit([summary(phone, ownerUid)],
      userToken(ownerUid)), 403);
    // Its admins could still read the recording, but nobody saves this.
    const other = await recording('acc-2');
    assert.equal(await commit([summary(other, ownerUid)],
      userToken(ownerUid)), 200);
  });

  test('only by an admin of that app, in their own name', async () => {
    const admin = userToken(adminUid);
    const theirs = await recording('acc-2');
    assert.equal(await commit([summary(theirs, adminUid)], admin), 403);

    const mine = await recording('acc-1');
    assert.equal(await commit([summary(mine, ownerUid)], admin), 403);
    // Filed under another app than the recording's.
    assert.equal(await commit([summary(mine, adminUid,
      { accountId: 'acc-2' })], userToken(ownerUid)), 403);
    // The SDK, which has no account.
    assert.equal(await commit([summary(mine, adminUid)]), 403);
  });

  test('its shape, and it goes when the recording goes', async () => {
    const phone = await recording('acc-1');
    const admin = userToken(adminUid);
    for (const data of [
      { language: 'fr' },
      { text: '' },
      { text: 'x'.repeat(4001) },
      { model: 7 },
      { createdAt: new Date(Date.now() - DAY) },
      { expireAt: new Date(phone.startedAt.getTime() + 60 * DAY) },
      { images: 'none' },
    ]) {
      assert.equal(await commit([summary(phone, adminUid, data)], admin), 403,
        JSON.stringify(data).slice(0, 80));
    }
    // A recording that does not exist.
    const ghost = { ...phone, replayId: `r-${hex()}` };
    assert.equal(await commit([summary(ghost, adminUid)], admin), 403);
  });
});

test('everything else is refused', async () => {
  assert.equal(await commit([{ path: 'other/x', data: { a: 1 } }]), 403);
  assert.equal(await commit([{
    path: `admins/${hex()}`, data: { owner: true } }]), 403);
});

// ---- Storage, as FirebaseReplayStore uploads

function objectPath({ accountId, replayId }, seq = 0) {
  const day = new Date().toISOString().slice(0, 10).replaceAll('-', '/');
  return `replays/${accountId}/${day}/${replayId}/${seq}.adz`;
}

async function upload(path, {
  bytes = Buffer.from('ADZ1....'), contentType = 'application/octet-stream',
  metadata, token,
} = {}) {
  const [, accountId, , , , replayId, file] = path.split('/');
  const custom = metadata ?? { accountId, replayId, seq: file.split('.')[0] };
  const boundary = hex();
  const body = Buffer.concat([
    Buffer.from(`--${boundary}\r\nContent-Type: application/json; ` +
      `charset=utf-8\r\n\r\n${JSON.stringify({
        name: path, contentType, metadata: custom })}\r\n` +
      `--${boundary}\r\nContent-Type: ${contentType}\r\n\r\n`),
    bytes,
    Buffer.from(`\r\n--${boundary}--`),
  ]);
  const response = await fetch(
    `${storage}?name=${encodeURIComponent(path)}`, {
      method: 'POST',
      headers: {
        'X-Goog-Upload-Protocol': 'multipart',
        'Content-Type': `multipart/related; boundary=${boundary}`,
        ...headers(token, 'Firebase'),
      },
      body,
    });
  await response.arrayBuffer();
  return response.status;
}

async function download(path, token) {
  const response = await fetch(
    `${storage}/${encodeURIComponent(path)}?alt=media`,
    { headers: headers(token, 'Firebase') });
  await response.arrayBuffer();
  return response.status;
}

async function remove(path) {
  const response = await fetch(`${storage}/${encodeURIComponent(path)}`,
    { method: 'DELETE' });
  await response.arrayBuffer();
  return response.status;
}

describe('segment files', () => {
  test('the SDK can upload a segment, and send it again soon after', async () => {
    const path = objectPath(newPhone());
    assert.equal(await upload(path), 200);
    assert.equal(await upload(path), 200);
  });

  test('its metadata must match where it goes', async () => {
    const phone = newPhone();
    const path = objectPath(phone);
    assert.equal(await upload(path, { metadata: {
      accountId: 'acc-2', replayId: phone.replayId, seq: '0' } }), 403);
    assert.equal(await upload(path, { metadata: {
      accountId: 'acc-1', replayId: phone.replayId, seq: '1' } }), 403);
  });

  test('only .adz segments of at most 2 MB', async () => {
    const phone = newPhone();
    assert.equal(await upload(objectPath(phone),
      { bytes: Buffer.alloc(2 * 1024 * 1024 + 1) }), 403);
    assert.equal(await upload(objectPath(phone),
      { contentType: 'image/png' }), 403);
    assert.equal(await upload(
      `replays/acc-1/2026/01/01/${phone.replayId}/0.png`), 403);
  });

  test('only admins of the app can download, and nobody deletes', async () => {
    const path = objectPath(newPhone('acc-1'));
    const other = objectPath(newPhone('acc-2'));
    assert.equal(await upload(path), 200);
    assert.equal(await upload(other), 200);

    assert.equal(await download(path), 403);
    assert.equal(await download(path, userToken('stranger')), 403);
    assert.equal(await download(path, userToken(adminUid)), 200);
    assert.equal(await download(other, userToken(adminUid)), 403);
    assert.equal(await download(other, userToken(ownerUid)), 200);
    assert.equal(await remove(path), 403);
  });
});
