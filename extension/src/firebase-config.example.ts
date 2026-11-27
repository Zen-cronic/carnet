import type { FirebaseOptions } from "firebase/app";

// Copy this file to firebase-config.local.ts (ignored by git) and paste the values from
// `npx firebase-tools apps:sdkconfig WEB <your web app id> --project <your project id>`.
// Firebase AI Logic needs apiKey, projectId and appId to be set. The extension only runs the model on this
// computer (ONLY_ON_DEVICE), so none of these values is ever sent in a request.
export const firebaseConfig: FirebaseOptions = {
  apiKey: "YOUR_API_KEY",
  authDomain: "YOUR_PROJECT_ID.firebaseapp.com",
  projectId: "YOUR_PROJECT_ID",
  storageBucket: "YOUR_PROJECT_ID.firebasestorage.app",
  messagingSenderId: "YOUR_SENDER_ID",
  appId: "YOUR_WEB_APP_ID",
};
