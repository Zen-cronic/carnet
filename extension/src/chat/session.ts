// The page chat's model calls: Firebase AI Logic, InferenceMode.ONLY_ON_DEVICE, Chrome's built-in model, one
// multi-turn ChatSession per page and mode. Firebase AI Logic 13.4.0's on-device path takes text and
// JPEG/PNG images; each turn replays the chat history into a fresh on-device session, with the chat's
// instructions and the page text as its system prompt. No cloud route: if the model can't run, the turn fails.
import { getGenerativeModel, InferenceMode, type AI, type ChatSession, type LanguageModelCreateOptions, type Part } from "firebase/ai";
import type { PageContext } from "../page/extract.ts";
import { chatInstructions, cleanReply, HISTORY_TURNS, type ChatMode } from "./route.ts";

export interface PageChat {
  page: PageContext;
  mode: ChatMode;
  withImage: boolean;
  send(text: string, image?: { mimeType: "image/jpeg" | "image/png"; data: string }): Promise<{ text: string; inferenceSource: string | null; ms: number }>;
}

const TEXT_IN = { type: "text" as const, languages: ["en", "fr"] };
const TEXT_OUT = [{ type: "text" as const, languages: ["fr", "en"] }];

export function chatCreateOptions(page: PageContext, mode: ChatMode, withImage: boolean) {
  return {
    expectedInputs: withImage ? [TEXT_IN, { type: "image" as const }] : [TEXT_IN],
    expectedOutputs: TEXT_OUT,
    initialPrompts: [{ role: "system", content: [{ type: "text", value: chatInstructions(page, mode) }] }],
  };
}

export function createPageChat(ai: AI, page: PageContext, mode: ChatMode, withImage = false): PageChat {
  const model = getGenerativeModel(ai, {
    mode: InferenceMode.ONLY_ON_DEVICE,
    onDeviceParams: { createOptions: chatCreateOptions(page, mode, withImage) as unknown as LanguageModelCreateOptions },
  });
  let chat: ChatSession = model.startChat();
  return {
    page,
    mode,
    withImage,
    async send(text, image) {
      const t0 = performance.now();
      // Older turns go first: the page text is resent with every turn and the on-device context is small.
      const history = await chat.getHistory();
      if (history.length > HISTORY_TURNS * 2) chat = model.startChat({ history: history.slice(-HISTORY_TURNS * 2) });
      const parts: Part[] = [{ type: "text", text }];
      if (image) parts.push({ type: "inlineData", inlineData: { mimeType: image.mimeType, data: image.data } });
      const res = await chat.sendMessage(parts);
      return { text: cleanReply(res.response.text()), inferenceSource: res.response.inferenceSource ?? null, ms: Math.round(performance.now() - t0) };
    },
  };
}
