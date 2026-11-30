// The page chat in the side panel: state and wiring. Markup is in ui/chat-view.ts, decisions in chat/route.ts.
import { ai } from "./firebase.ts";
import { modelState } from "./model/check.ts";
import { checkSentence } from "./model/shared.ts";
import { createPageChat, type PageChat } from "./chat/session.ts";
import { planTurn, chipStarter, voiceNote, type ChatMode } from "./chat/route.ts";
import { voiceRoute, getFrenchSpeech, startRecording, transcribeWithModel, recognizeLocally, readAloud, localFrenchVoice, voicesReady, type VoiceRoute } from "./chat/voice.ts";
import { PAGE_KEY, SCREEN_SETTING, isHandoff, readAndHandOff, type PageHandoff } from "./page/read.ts";
import { availabilityView, errorMessage, resultView } from "./ui/view.ts";
import { renderAvailability, renderResult } from "./ui/render.ts";
import { micLabel, patchLog, type MicState, renderModes, renderPageHeader, type ChatMessage } from "./ui/chat-view.ts";

/** Plain words for a chat turn that didn't finish. */
export function chatErrorMessage(error: string): string {
  if (/QuotaExceeded|too large|too long|exceed/i.test(error)) return "The page and this chat are too long for the on-device model. Select a shorter part of the page, then choose Talk about this page again.";
  return errorMessage(error);
}

export function mountChat(onShow: () => void) {
  const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;
  const el = {
    status: $("chat-status"), page: $("chat-page"), modes: $("chat-modes"), log: $("chat-log"), form: $<HTMLFormElement>("chat-form"),
    input: $<HTMLTextAreaElement>("chat-input"), send: $<HTMLButtonElement>("chat-send"), mic: $<HTMLButtonElement>("chat-mic"),
    voiceNote: $("chat-voice-note"), reread: $<HTMLButtonElement>("chat-reread"), screen: $<HTMLInputElement>("chat-screen"),
  };
  let handoff: PageHandoff | null = null;
  let mode: ChatMode = "ask";
  let chat: PageChat | null = null;
  let messages: ChatMessage[] = [];
  let busy = false;
  let ready = false;
  let voice: { route: VoiceRoute; detail: string } = { route: "none", detail: "" };
  let micState: MicState = "off";
  let localVoice = false;
  let stopRecording: (() => Promise<{ text: string; unclear: boolean }>) | null = null;
  /** The last transcript put in the box: a message sent unchanged from it is marked as said aloud. */
  let spokenDraft: string | null = null;

  const draw = () => {
    el.page.innerHTML = renderPageHeader(handoff?.context ?? null, handoff?.error ?? null, !!handoff?.image);
    el.modes.innerHTML = handoff?.context ? renderModes(mode) : "";
    patchLog(el.log, messages);
    el.send.disabled = busy || !ready || !handoff?.context || micState === "recording";
    el.mic.disabled = busy || !ready || !handoff?.context || micState === "off" || micState === "transcribing" || micState === "getting";
    el.input.readOnly = micState === "recording";
    el.mic.textContent = micLabel(micState);
    el.mic.setAttribute("aria-pressed", String(micState === "recording"));
    el.log.lastElementChild?.scrollIntoView({ block: "nearest", behavior: "smooth" });
  };

  /** Whether the current chat has been sent the screen picture (each new chat, after a mode change too, needs it once). */
  let imageSent = false;

  const freshChat = () => {
    chat = handoff?.context ? createPageChat(ai, handoff.context, mode, !!handoff.image) : null;
    imageSent = false;
  };

  async function run(text: string, spoken = false) {
    const t = text.trim();
    if (!t || busy || !chat) return;
    const plan = planTurn(t, mode);
    busy = true;
    // The chat this turn belongs to. If a new page arrives while the model works, this turn's results stay
    // with the old chat and are not shown in the new one.
    const log = messages;
    const current = () => log === messages;
    // A note can be added while the model works (the screen setting, Read aloud), so the placeholder is taken out
    // by identity, never by position.
    let placeholder: ChatMessage | null = null;
    const think = (text: string) => { placeholder = { kind: "thinking", text }; log.push(placeholder); draw(); };
    const unthink = () => {
      const i = placeholder ? log.lastIndexOf(placeholder) : -1;
      if (i >= 0) log.splice(i, 1);
      placeholder = null;
    };
    log.push({ kind: "user", text: t, spoken });
    try {
      if (plan.check) {
        think("Checking your French on this computer…");
        const r = await checkSentence(t);
        if (!current()) return;
        unthink();
        log.push(r.ok
          ? { kind: "check", html: renderResult(resultView(r.presentation, r.ms / 1000, r.retried)) }
          : { kind: "note", text: `The check didn't finish: ${errorMessage(r.error)}` });
      }
      think("Gemini Nano is reading the page on this computer…");
      // The screen picture goes with this chat's first turn that gets through; the chat keeps it in its history.
      const image = !imageSent && handoff?.image ? handoff.image : undefined;
      const reply = await chat.send(t, image);
      if (!current()) return;
      unthink();
      if (image) imageSent = true;
      if (reply.inferenceSource !== "on_device") throw new Error("not available");
      log.push({ kind: "reply", text: reply.text, seconds: reply.ms / 1000, withImage: !!image });
    } catch (e) {
      if (!current()) return;
      unthink();
      log.push({ kind: "note", text: chatErrorMessage(e instanceof Error ? `${e.name}: ${e.message}` : String(e)) });
    } finally {
      busy = false;
      draw();
    }
  }

  function load(h: PageHandoff) {
    // The same hand-off can arrive twice (the storage event and the start-up read); load it once.
    if (handoff && h.tabId === handoff.tabId && h.at === handoff.at) return;
    handoff = h;
    mode = "ask";
    messages = [];
    freshChat();
    onShow();
    draw();
    el.input.focus();
  }

  el.form.addEventListener("submit", (e) => {
    e.preventDefault();
    // While Speak is listening the box holds words still coming in; Stop first, check, then send.
    if (micState === "recording") return;
    const t = el.input.value;
    const spoken = spokenDraft !== null && t.trim() === spokenDraft;
    spokenDraft = null;
    el.input.value = "";
    void run(t, spoken);
  });
  el.input.addEventListener("keydown", (e) => {
    if (e.key === "Enter" && !e.shiftKey) { e.preventDefault(); el.form.requestSubmit(); }
  });
  el.modes.addEventListener("click", (e) => {
    const b = (e.target as HTMLElement).closest<HTMLButtonElement>("[data-mode]");
    if (!b || busy) return;
    const next = b.dataset.mode as ChatMode;
    // A new mode starts a new chat with that mode's instructions; the pressed button shows the mode.
    if (next !== mode) { mode = next; freshChat(); }
    // With an empty message box the button works like a suggestion chip and sends its starter now.
    if (!el.input.value.trim()) void run(chipStarter(mode));
    else { draw(); el.input.focus(); }
  });
  el.log.addEventListener("click", (e) => {
    const b = (e.target as HTMLElement).closest<HTMLButtonElement>("[data-read]");
    if (!b) return;
    const m = messages[Number(b.dataset.read)];
    if (m?.kind !== "reply") return;
    if (!readAloud(m.text)) {
      messages.push({ kind: "note", text: "No French voice is installed on this computer, so Carnet doesn't read aloud (it won't use a voice over the network)." });
      draw();
    }
  });
  el.reread.addEventListener("click", async () => {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    if (tab?.id === undefined) return;
    el.reread.disabled = true;
    const h = await readAndHandOff(tab.id, tab.windowId);
    el.reread.disabled = false;
    if (!h.context) { handoff = h; messages = []; chat = null; draw(); }
  });
  el.screen.addEventListener("change", () => {
    void chrome.storage.local.set({ [SCREEN_SETTING]: el.screen.checked });
    messages.push({ kind: "note", text: el.screen.checked
      ? "Next time Carnet reads the page, the model also gets a picture of what's on screen. It stays on this computer."
      : "Carnet will read the page's text only." });
    draw();
  });

  /** Sets Speak and its note from the voice route. */
  const showVoice = () => {
    micState = voice.route === "none" ? "off" : voice.route === "get-recognition" ? "get" : "idle";
    el.voiceNote.textContent = voiceNote(voice.route, voice.detail, localVoice);
    el.voiceNote.hidden = false;
  };

  // Voice: on-device only. Chrome's French speech recognition is downloaded once, on a click. A first use
  // opens a tab that asks for the microphone (Chrome can't ask from the side panel); after that the side
  // panel listens directly.
  el.mic.addEventListener("click", async () => {
    if (micState === "get") {
      micState = "getting";
      draw();
      const ok = await getFrenchSpeech().catch(() => false);
      voice = await voiceRoute();
      showVoice();
      messages.push({ kind: "note", text: ok
        ? "French speech is ready. Press Speak and talk; your words are written down on this computer."
        : "Chrome couldn't download its French speech recognition. Check the internet connection, then try again." });
      draw();
      return;
    }
    if (micState === "recording" && stopRecording) {
      micState = "transcribing";
      draw();
      try {
        const { text, unclear } = await stopRecording();
        stopRecording = null;
        micState = "idle";
        if (text) {
          // The transcript is rough: the learner corrects it in the box, then sends it.
          spokenDraft = text;
          el.input.value = text;
          el.input.focus();
          messages.push({ kind: "note", text: unclear
            ? "Carnet didn't catch that clearly. Check the words in the box, correct them, then press Send."
            : "Here is what Carnet heard. Correct it if needed, then press Send." });
        } else messages.push({ kind: "note", text: "Carnet didn't catch any words. Try again a little closer to the microphone." });
        draw();
      } catch (e) {
        stopRecording = null;
        micState = "idle";
        messages.push({ kind: "note", text: `Voice didn't work: ${e instanceof Error ? e.message : String(e)}` });
        draw();
      }
      return;
    }
    const perm = await navigator.permissions.query({ name: "microphone" as PermissionName }).catch(() => null);
    if (perm?.state !== "granted") {
      await chrome.tabs.create({ url: chrome.runtime.getURL("mic.html") });
      messages.push({ kind: "note", text: "Allow the microphone in the tab that just opened, then press Speak again. Your voice is turned into text on this computer." });
      draw();
      return;
    }
    try {
      if (voice.route === "model-audio") {
        const rec = await startRecording();
        stopRecording = async () => transcribeWithModel(await rec.stop());
      } else if (voice.route === "local-recognition") {
        // The words show in the message box as Chrome hears them; the box is read-only until Stop.
        const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
        const before = el.input.value;
        const r = recognizeLocally(stream.getAudioTracks()[0], (words) => { el.input.value = words; });
        stopRecording = async () => {
          r.stop();
          try {
            const text = await r.result;
            if (!text) el.input.value = before;
            return { text, unclear: false };
          } finally {
            stream.getTracks().forEach((t) => t.stop());
          }
        };
      }
      micState = "recording";
    } catch (e) {
      messages.push({ kind: "note", text: `The microphone didn't start: ${e instanceof Error ? e.message : String(e)}` });
    }
    draw();
  });

  // Start: model state, the screen setting, any page already handed over, then the voice route. The page comes
  // before voice, which can wait up to 3 s for the computer's voices. Each step ends with a draw: the page may
  // already have arrived through the storage event, and then load() skips it and draws nothing.
  void (async () => {
    const state = await modelState();
    ready = state === "available";
    const v = availabilityView(state);
    el.status.innerHTML = v ? renderAvailability(v) : "";
    el.status.hidden = !v;
    el.screen.checked = (await chrome.storage.local.get(SCREEN_SETTING))[SCREEN_SETTING] === true;
    const waiting = (await chrome.storage.session.get(PAGE_KEY))[PAGE_KEY];
    if (isHandoff(waiting)) load(waiting);
    draw();
    voice = await voiceRoute();
    localVoice = !!localFrenchVoice(await voicesReady());
    showVoice();
    draw();
  })();

  chrome.storage.onChanged.addListener((changes, area) => {
    const next = changes[PAGE_KEY]?.newValue;
    if (area === "session" && isHandoff(next)) load(next);
  });
}
