// Firebase AI Logic is the only way the extension reaches a model. No App Check: its web provider loads a
// reCAPTCHA script from Google, and a Manifest V3 extension may not run remote code. The on-device route
// never asks App Check for a token anyway; only cloud calls do, and this extension makes none.
import { initializeApp } from "firebase/app";
import { getAI, GoogleAIBackend } from "firebase/ai";
import { firebaseConfig } from "./firebase-config.local.ts";

export const app = initializeApp(firebaseConfig);
export const ai = getAI(app, { backend: new GoogleAIBackend() });
