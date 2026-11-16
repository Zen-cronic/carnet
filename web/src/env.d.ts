interface ImportMetaEnv {
  readonly VITE_APPCHECK_DEBUG_TOKEN?: string;
  readonly VITE_RECAPTCHA_ENTERPRISE_SITE_KEY?: string;
}

interface ImportMeta {
  readonly env: ImportMetaEnv;
}

// Read by the Firebase App Check SDK to switch on the debug provider.
declare var FIREBASE_APPCHECK_DEBUG_TOKEN: string | boolean | undefined;
