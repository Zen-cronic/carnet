// Security rules for the mistake notebook, run against the Firestore emulator:
//   npm run test:rules
import { after, before, beforeEach, describe, test } from "node:test";
import { readFileSync } from "node:fs";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from "@firebase/rules-unit-testing";
import { collection, deleteDoc, doc, getDoc, getDocs, setDoc, setLogLevel, Timestamp, updateDoc } from "firebase/firestore";

const OWNER = "anon-owner";
const OTHER = "anon-other";
const MISTAKE_ID = "w_0123456789abcdef";
const CHALLENGE_ID = "8F0E2B4C-1D3A-4E5F-9A8B-7C6D5E4F3A2B";
const WEEK_ID = "2026-W47";

let env: RulesTestEnvironment;

// Denied writes are the point of most tests; keep the SDK from logging each one.
setLogLevel("silent");

const now = () => Timestamp.fromMillis(Date.now() - 1000);

function mistake(overrides: Record<string, unknown> = {}) {
  const t = now();
  return {
    source: "write",
    wrong: "la bus",
    right: "le bus",
    rule: "gender",
    lemma: "bus",
    fact: "bus is masculine",
    sentence: "Je pense que tu as pris la bus ce matin.",
    createdAt: t,
    lastSeenAt: t,
    count: 1,
    seen: [t],
    overturned: false,
    ...overrides,
  };
}

function challenge(overrides: Record<string, unknown> = {}) {
  const t = now();
  return {
    sentence: "Le bus a arrivé à la gare à huit heures.",
    corrected: "Le bus est arrivé à la gare à huit heures.",
    wrong: "a arrivé",
    right: "est arrivé",
    reasons: "arriver takes être in the passé composé",
    explanation: "",
    mistakeId: MISTAKE_ID,
    status: "queued",
    outcome: "",
    settled: "",
    model: "",
    createdAt: t,
    updatedAt: t,
    ...overrides,
  };
}

function plan(overrides: Record<string, unknown> = {}) {
  return {
    model: "gemini-4-hydrogen",
    requestedModel: "gemini-4-hydrogen",
    usedFallback: false,
    mistakesRead: 25,
    days: 30,
    createdAt: now(),
    body: JSON.stringify({ weekId: WEEK_ID, focus: [{ ref: "R1", word: "ordinateur" }] }),
    ...overrides,
  };
}

const owner = () => env.authenticatedContext(OWNER).firestore();
const other = () => env.authenticatedContext(OTHER).firestore();
const nobody = () => env.unauthenticatedContext().firestore();
const mistakeRef = (db: ReturnType<typeof owner>, uid = OWNER, id = MISTAKE_ID) => doc(db, `users/${uid}/mistakes/${id}`);
const planRef = (db: ReturnType<typeof owner>, uid = OWNER, id = WEEK_ID) => doc(db, `users/${uid}/plans/${id}`);
const challengeRef = (db: ReturnType<typeof owner>, uid = OWNER, id = CHALLENGE_ID) => doc(db, `users/${uid}/challenges/${id}`);

before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-carnet",
    firestore: { rules: readFileSync(new URL("../firestore.rules", import.meta.url), "utf8") },
  });
});

after(async () => {
  await env?.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
});

async function seedMistake(data = mistake()) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), `users/${OWNER}/mistakes/${MISTAKE_ID}`), data);
  });
}

async function seedChallenge(data = challenge()) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), `users/${OWNER}/challenges/${CHALLENGE_ID}`), data);
  });
}

describe("who can reach a notebook", () => {
  test("the owner writes and reads their own mistake", async () => {
    await assertSucceeds(setDoc(mistakeRef(owner()), mistake()));
    await assertSucceeds(getDoc(mistakeRef(owner())));
    await assertSucceeds(getDocs(collection(owner(), `users/${OWNER}/mistakes`)));
  });

  test("another signed-in user can't read, list, write or delete it", async () => {
    await seedMistake();
    await assertFails(getDoc(mistakeRef(other())));
    await assertFails(getDocs(collection(other(), `users/${OWNER}/mistakes`)));
    await assertFails(setDoc(mistakeRef(other()), mistake()));
    await assertFails(deleteDoc(mistakeRef(other())));
  });

  test("a signed-out request can't read or write", async () => {
    await seedMistake();
    await assertFails(getDoc(mistakeRef(nobody())));
    await assertFails(setDoc(mistakeRef(nobody()), mistake()));
  });

  test("other paths are closed, even to a signed-in user", async () => {
    await assertFails(setDoc(doc(owner(), `users/${OWNER}`), { name: "x" }));
    await assertFails(setDoc(doc(owner(), `notes/${OWNER}`), { text: "x" }));
    await assertFails(setDoc(doc(owner(), `users/${OWNER}/profile/me`), { email: "a@b.c" }));
    await assertFails(getDocs(collection(owner(), "users")));
  });

  test("the owner can delete their own notes", async () => {
    await seedMistake();
    await assertSucceeds(deleteDoc(mistakeRef(owner())));
  });
});

describe("mistake fields", () => {
  test("rejects an unknown field such as a name or an email", async () => {
    await assertFails(setDoc(mistakeRef(owner()), { ...mistake(), email: "a@b.c" }));
    await assertFails(setDoc(mistakeRef(owner()), { ...mistake(), name: "Sam" }));
  });

  test("rejects a missing field", async () => {
    const { fact: _fact, ...rest } = mistake();
    await assertFails(setDoc(mistakeRef(owner()), rest));
  });

  test("rejects values outside the lists", async () => {
    await assertFails(setDoc(mistakeRef(owner()), mistake({ source: "speak" })));
    await assertFails(setDoc(mistakeRef(owner()), mistake({ rule: "spelling" })));
  });

  test("rejects wrong types", async () => {
    await assertFails(setDoc(mistakeRef(owner()), mistake({ count: "1" })));
    await assertFails(setDoc(mistakeRef(owner()), mistake({ count: 1.5 })));
    await assertFails(setDoc(mistakeRef(owner()), mistake({ overturned: "no" })));
    await assertFails(setDoc(mistakeRef(owner()), mistake({ createdAt: "2026-11-20" })));
    await assertFails(setDoc(mistakeRef(owner()), mistake({ seen: "today" })));
  });

  test("rejects oversized text and lists", async () => {
    await assertFails(setDoc(mistakeRef(owner()), mistake({ sentence: "a".repeat(601) })));
    await assertFails(setDoc(mistakeRef(owner()), mistake({ wrong: "a".repeat(201) })));
    await assertFails(setDoc(mistakeRef(owner()), mistake({ lemma: "a".repeat(81) })));
    await assertFails(setDoc(mistakeRef(owner()), mistake({ seen: Array.from({ length: 31 }, () => now()) })));
    await assertSucceeds(setDoc(mistakeRef(owner()), mistake({ seen: Array.from({ length: 30 }, () => now()) })));
  });

  test("rejects a count below one and a time in the future", async () => {
    await assertFails(setDoc(mistakeRef(owner()), mistake({ count: 0 })));
    const later = Timestamp.fromMillis(Date.now() + 3 * 3600_000);
    await assertFails(setDoc(mistakeRef(owner()), mistake({ lastSeenAt: later })));
  });

  test("accepts a mistake noted offline days ago", async () => {
    const old = Timestamp.fromMillis(Date.now() - 6 * 86400_000);
    await assertSucceeds(setDoc(mistakeRef(owner()), mistake({ createdAt: old, lastSeenAt: old, seen: [old] })));
  });

  test("rejects a document id the app would not make", async () => {
    await assertFails(setDoc(mistakeRef(owner(), OWNER, "anything"), mistake()));
    await assertFails(setDoc(mistakeRef(owner(), OWNER, "w_0123456789ABCDEF"), mistake()));
  });
});

describe("updating a mistake", () => {
  test("seeing it again adds one to the count", async () => {
    const first = mistake();
    await seedMistake(first);
    const t = now();
    await assertSucceeds(setDoc(mistakeRef(owner()), { ...first, count: 2, lastSeenAt: t, seen: [...first.seen, t] }));
  });

  test("the first-noted time may come back a microsecond off, but no more than a second", async () => {
    const first = mistake();
    await seedMistake(first);
    const created = first.createdAt as Timestamp;
    const nudged = new Timestamp(created.seconds, Math.max(0, created.nanoseconds - 1000));
    await assertSucceeds(setDoc(mistakeRef(owner()), { ...first, createdAt: nudged, count: 2 }));
    const moved = new Timestamp(created.seconds - 5, created.nanoseconds);
    await assertFails(setDoc(mistakeRef(owner()), { ...first, createdAt: moved, count: 2 }));
  });

  test("an overturned review marks it", async () => {
    await seedMistake();
    await assertSucceeds(updateDoc(mistakeRef(owner()), { overturned: true }));
  });

  test("can't jump the count or rewrite when it was first noted", async () => {
    await seedMistake();
    await assertFails(updateDoc(mistakeRef(owner()), { count: 50 }));
    await assertFails(updateDoc(mistakeRef(owner()), { createdAt: Timestamp.fromMillis(Date.now() - 86400_000) }));
  });

  test("an update can't smuggle in invalid data", async () => {
    await seedMistake();
    await assertFails(updateDoc(mistakeRef(owner()), { rule: "spelling" }));
    await assertFails(updateDoc(mistakeRef(owner()), { sentence: "a".repeat(601) }));
    await assertFails(updateDoc(mistakeRef(owner()), { email: "a@b.c" }));
  });
});

describe("challenges", () => {
  test("the owner queues a challenge and the review records its outcome", async () => {
    await assertSucceeds(setDoc(challengeRef(owner()), challenge()));
    await assertSucceeds(updateDoc(challengeRef(owner()), { status: "decided", outcome: "stands", settled: "est arrivé", model: "gemini-4-hydrogen", updatedAt: now() }));
  });

  test("another user can't read or write it", async () => {
    await seedChallenge();
    await assertFails(getDoc(challengeRef(other())));
    await assertFails(setDoc(challengeRef(other()), challenge()));
    await assertSucceeds(setDoc(challengeRef(other(), OTHER), challenge()));
  });

  test("the challenged call can't be changed after it is sent", async () => {
    await seedChallenge();
    await assertFails(updateDoc(challengeRef(owner()), { right: "a arrivé" }));
    await assertFails(updateDoc(challengeRef(owner()), { sentence: "Autre chose." }));
  });

  test("a full rewrite with a microsecond-off createdAt still records the result", async () => {
    const sent = challenge();
    await seedChallenge(sent);
    const created = sent.createdAt as Timestamp;
    const nudged = new Timestamp(created.seconds, Math.max(0, created.nanoseconds - 1000));
    await assertSucceeds(setDoc(challengeRef(owner()), { ...sent, createdAt: nudged, status: "decided", outcome: "overturned", settled: "a arrivé", model: "gemini-4-hydrogen", updatedAt: now() }));
    await assertFails(setDoc(challengeRef(owner()), { ...sent, createdAt: new Timestamp(created.seconds - 10, 0), status: "decided" }));
  });

  test("rejects bad statuses, outcomes and sizes", async () => {
    await assertFails(setDoc(challengeRef(owner()), challenge({ status: "done" })));
    await assertFails(setDoc(challengeRef(owner()), challenge({ outcome: "won" })));
    await assertFails(setDoc(challengeRef(owner()), challenge({ reasons: "a".repeat(1001) })));
    await assertFails(setDoc(challengeRef(owner()), challenge({ mistakeId: "../other" })));
    await seedChallenge();
    await assertFails(updateDoc(challengeRef(owner()), { status: "hacked" }));
  });
});

describe("weekly plans", () => {
  test("the owner saves a plan, reads it back and plans again the same week", async () => {
    await assertSucceeds(setDoc(planRef(owner()), plan()));
    await assertSucceeds(getDoc(planRef(owner())));
    await assertSucceeds(getDocs(collection(owner(), `users/${OWNER}/plans`)));
    await assertSucceeds(setDoc(planRef(owner()), plan({ model: "gemini-3.5-flash-lite", usedFallback: true })));
    await assertSucceeds(deleteDoc(planRef(owner())));
  });

  test("another user or a signed-out request can't read or write it", async () => {
    await assertSucceeds(setDoc(planRef(owner()), plan()));
    await assertFails(getDoc(planRef(other())));
    await assertFails(getDocs(collection(other(), `users/${OWNER}/plans`)));
    await assertFails(setDoc(planRef(other()), plan()));
    await assertFails(getDoc(planRef(nobody())));
    await assertFails(setDoc(planRef(nobody()), plan()));
  });

  test("the id must be an ISO week", async () => {
    await assertFails(setDoc(planRef(owner(), OWNER, "this-week"), plan()));
    await assertFails(setDoc(planRef(owner(), OWNER, "2026-47"), plan()));
    await assertSucceeds(setDoc(planRef(owner(), OWNER, "2026-W01"), plan()));
  });

  test("rejects unknown or missing fields, wrong types and oversized plans", async () => {
    await assertFails(setDoc(planRef(owner()), { ...plan(), email: "a@b.c" }));
    const { body: _body, ...noBody } = plan();
    await assertFails(setDoc(planRef(owner()), noBody));
    await assertFails(setDoc(planRef(owner()), plan({ usedFallback: "no" })));
    await assertFails(setDoc(planRef(owner()), plan({ mistakesRead: 2.5 })));
    await assertFails(setDoc(planRef(owner()), plan({ mistakesRead: -1 })));
    await assertFails(setDoc(planRef(owner()), plan({ days: 0 })));
    await assertFails(setDoc(planRef(owner()), plan({ model: "m".repeat(61) })));
    await assertFails(setDoc(planRef(owner()), plan({ body: "x".repeat(30001) })));
    await assertFails(setDoc(planRef(owner()), plan({ createdAt: Timestamp.fromMillis(Date.now() + 3 * 3600_000) })));
    await assertSucceeds(setDoc(planRef(owner()), plan({ body: "x".repeat(30000) })));
  });
});
