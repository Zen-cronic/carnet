import { getGenerativeModel, InferenceMode, type LanguageModelCreateOptions } from "firebase/ai";
import { ai } from "../src/firebase";
import { describeError, type ErrorSummary } from "../src/describe-error";

const DEFAULT_CLOUD_MODEL = "gemini-3.8-flash";
const SENTENCE = "Hier, j'ai allé voir la problème avec mon propriétaire.";
const PROMPT =
  "You check French written by a learner. List every grammar error in the sentence below. " +
  "For each error give the exact wrong words (span), the kind of error (type) and the corrected words (correction). " +
  `Reply with JSON only.\n\nSentence: ${SENTENCE}`;

const ERROR_SCHEMA = {
  type: "object",
  properties: {
    errors: {
      type: "array",
      items: {
        type: "object",
        properties: {
          span: { type: "string" },
          type: { type: "string", enum: ["gender", "auxiliary", "agreement", "conjugation", "spelling", "other"] },
          correction: { type: "string" },
        },
        required: ["span", "type", "correction"],
        additionalProperties: false,
      },
    },
  },
  required: ["errors"],
  additionalProperties: false,
};

// Chrome's built-in model takes English instructions; the reply language is French.
const OPTION_SETS: Record<string, LanguageModelCreateOptions | undefined> = {
  frenchOutput: {
    expectedInputs: [{ type: "text", languages: ["en"] }],
    expectedOutputs: [{ type: "text", languages: ["fr"] }],
  },
  frenchInputOutput: {
    expectedInputs: [{ type: "text", languages: ["en", "fr"] }],
    expectedOutputs: [{ type: "text", languages: ["fr"] }],
  },
  default: undefined,
};

interface BuiltInModel {
  availability(options?: LanguageModelCreateOptions): Promise<string>;
}

interface RunResult {
  mode: string;
  ok: boolean;
  ms: number;
  skipped?: string;
  inferenceSource?: string;
  raw?: string;
  parsed?: unknown;
  matchesSchema?: boolean;
  error?: ErrorSummary;
}

const params = new URLSearchParams(location.search);
const CLOUD_MODEL = params.get("cloud") ?? DEFAULT_CLOUD_MODEL;
const out = document.querySelector<HTMLPreElement>("#out")!;

function show(value: unknown) {
  out.textContent = JSON.stringify(value, null, 2);
}

function matchesSchema(value: unknown): boolean {
  if (!value || typeof value !== "object" || !Array.isArray((value as { errors?: unknown }).errors)) return false;
  const allowed = ERROR_SCHEMA.properties.errors.items.properties.type.enum;
  return (value as { errors: unknown[] }).errors.every((item) => {
    if (!item || typeof item !== "object") return false;
    const e = item as Record<string, unknown>;
    return typeof e.span === "string" && typeof e.correction === "string" && allowed.includes(e.type as string);
  });
}

// Diagnostic only: reads whether Chrome's built-in model is ready. Inference itself goes through Firebase AI Logic.
async function readAvailability(): Promise<Record<string, unknown>> {
  const builtIn = (globalThis as { LanguageModel?: BuiltInModel }).LanguageModel;
  if (!builtIn) return { hasLanguageModel: false };
  const found: Record<string, unknown> = { hasLanguageModel: true };
  for (const [name, options] of Object.entries(OPTION_SETS)) {
    try {
      found[name] = await builtIn.availability(options);
    } catch (e) {
      found[name] = `error: ${describeError(e).message}`;
    }
  }
  return found;
}

async function runMode(mode: InferenceMode, createOptions: LanguageModelCreateOptions | undefined): Promise<RunResult> {
  const started = performance.now();
  try {
    const model = getGenerativeModel(ai, {
      mode,
      onDeviceParams: {
        createOptions,
        promptOptions: { responseConstraint: ERROR_SCHEMA },
      },
      inCloudParams: {
        model: CLOUD_MODEL,
        generationConfig: { responseMimeType: "application/json", responseJsonSchema: ERROR_SCHEMA },
      },
    });
    const result = await model.generateContent(PROMPT);
    const raw = result.response.text();
    let parsed: unknown;
    try {
      parsed = JSON.parse(raw);
    } catch {
      parsed = undefined;
    }
    return {
      mode,
      ok: true,
      ms: Math.round(performance.now() - started),
      inferenceSource: result.response.inferenceSource,
      raw,
      parsed,
      matchesSchema: matchesSchema(parsed),
    };
  } catch (e) {
    return { mode, ok: false, ms: Math.round(performance.now() - started), error: describeError(e) };
  }
}

async function run() {
  const report: Record<string, unknown> = {
    startedAt: new Date().toISOString(),
    userAgent: navigator.userAgent,
    sentence: SENTENCE,
    cloudModel: CLOUD_MODEL,
  };
  show({ status: "running" });
  const availability = await readAvailability();
  report.availability = availability;
  show(report);

  const chosen = Object.keys(OPTION_SETS).find((name) => availability[name] === "available");
  const createOptions = chosen ? OPTION_SETS[chosen] : OPTION_SETS.frenchOutput;
  report.createOptionsUsed = chosen ?? "frenchOutput";
  const ready = chosen !== undefined || params.get("force") === "1";

  // ONLY_ON_DEVICE would start a large model download when the model is only "downloadable",
  // so it runs only when the model is already on this machine.
  report.onlyOnDevice = ready
    ? await runMode(InferenceMode.ONLY_ON_DEVICE, createOptions)
    : { mode: InferenceMode.ONLY_ON_DEVICE, ok: false, ms: 0, skipped: `model not ready: ${JSON.stringify(availability)}` };
  show(report);

  if (params.get("prefer") !== "0") {
    report.preferOnDevice = await runMode(InferenceMode.PREFER_ON_DEVICE, createOptions);
  }
  report.finishedAt = new Date().toISOString();
  show(report);
  (window as unknown as { checkResult?: unknown }).checkResult = report;
}

document.querySelector<HTMLButtonElement>("#run")!.addEventListener("click", run);
