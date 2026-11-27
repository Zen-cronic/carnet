// The sentence check's prompt, the same one the iPhone uses. Source: ios/Carnet/AI/SentenceChecker.swift
// (`instructionsWithoutTools`, the shipped path: no tools) and ios/Carnet/AI/CheckResult.swift
// (`@Generable CheckResult` and its `@Guide` descriptions). Changing anything here changes the measured numbers.

/** SentenceChecker.instructionsWithoutTools, word for word (Swift's line continuations joined). */
export const INSTRUCTIONS =
  "You correct French written by a learner. First write the corrected sentence, changing only words " +
  "that are wrong: noun gender (article or possessive), verb conjugation, past participle agreement, " +
  "or être/avoir in the passé composé. Keep the learner's tense and meaning. Most sentences have zero, " +
  "one or two mistakes. Then list each change you made and the grammar facts it relies on.";

/** SentenceChecker.respond: `session.respond(to: "Phrase : \(text)", generating: CheckResult.self, …)`. */
export const userPrompt = (text: string) => `Phrase : ${text}`;

/** `@Generable CheckResult` as a JSON schema, fields in declaration order, `@Guide` descriptions kept. */
export const CHECK_RESULT_SCHEMA = {
  type: "object",
  properties: {
    corrected: {
      type: "string",
      description: "The learner's sentence with only the wrong words fixed; identical to the input if it is correct",
    },
    mistakes: {
      type: "array",
      description: "One entry per word you changed in the corrected sentence; empty if you changed nothing",
      maxItems: 6,
      items: {
        type: "object",
        properties: {
          span: { type: "string", description: "The exact wrong words copied from the sentence" },
          type: { type: "string", description: "The kind of mistake", enum: ["gender", "agreement", "conjugation", "auxiliary", "other"] },
          facts: {
            type: "array",
            description: "The grammar facts this correction relies on",
            maxItems: 3,
            items: {
              type: "object",
              properties: {
                kind: { type: "string", description: "What kind of fact", enum: ["gender", "auxiliary", "form", "agreement"] },
                word: { type: "string", description: "The noun in the singular, or the infinitive of the verb being corrected (for example rester). Never the auxiliary itself" },
                value: { type: "string", description: "gender: masculin or féminin. auxiliary: être or avoir. form or agreement: the correct verb form" },
                tense: { type: "string", description: "For a verb form: present, imparfait, futur, conditionnel or subjonctif. Otherwise an empty string" },
                person: { type: "integer", description: "For a verb form: 1=je, 2=tu, 3=il/elle, 4=nous, 5=vous, 6=ils/elles. Otherwise 0" },
              },
              required: ["kind", "word", "value", "tense", "person"],
              additionalProperties: false,
            },
          },
          correction: { type: "string", description: "The corrected words that replace the span" },
          explanation: { type: "string", description: "One short sentence in English explaining the rule" },
        },
        required: ["span", "type", "facts", "correction", "explanation"],
        additionalProperties: false,
      },
    },
  },
  required: ["corrected", "mistakes"],
  additionalProperties: false,
} as const;

/** Chrome's createOptions. The instructions go in as the system prompt (the SDK drops systemInstruction
 * on device). French in and out, English for the explanations. */
export const LANGUAGES = {
  expectedInputs: [{ type: "text" as const, languages: ["en", "fr"] }],
  expectedOutputs: [{ type: "text" as const, languages: ["fr", "en"] }],
};
/** Fallback if Chrome reports the pair above as not available. */
export const LANGUAGES_FALLBACK = {
  expectedInputs: [{ type: "text" as const, languages: ["en", "fr"] }],
  expectedOutputs: [{ type: "text" as const, languages: ["fr"] }],
};
/** iOS decodes greedily; the nearest Chrome setting is topK 1. Used only if create() accepts it. */
export const GREEDY = { topK: 1, temperature: 0 };
