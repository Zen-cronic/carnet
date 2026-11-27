// The few extension APIs Carnet uses, typed by hand.
declare namespace chrome {
  namespace runtime {
    const onInstalled: { addListener(cb: () => void): void };
    function getURL(path: string): string;
  }
  namespace contextMenus {
    interface OnClickData { menuItemId: string | number; selectionText?: string; pageUrl?: string }
    function create(props: { id: string; title: string; contexts: string[] }): void;
    function removeAll(cb?: () => void): void;
    const onClicked: { addListener(cb: (info: OnClickData, tab?: chrome.tabs.Tab) => void): void };
  }
  namespace sidePanel {
    function open(opts: { windowId?: number; tabId?: number }): Promise<void>;
    function setPanelBehavior(opts: { openPanelOnActionClick: boolean }): Promise<void>;
  }
  namespace windows {
    function getCurrent(): Promise<{ id?: number }>;
  }
  namespace tabs {
    interface Tab { id?: number; windowId: number; url?: string; title?: string; active: boolean }
    function query(q: { active?: boolean; lastFocusedWindow?: boolean; currentWindow?: boolean }): Promise<Tab[]>;
    function captureVisibleTab(windowId: number, opts: { format: "jpeg" | "png"; quality?: number }): Promise<string>;
    function create(props: { url: string }): Promise<Tab>;
  }
  namespace scripting {
    function executeScript<T>(inj: { target: { tabId: number }; func: () => T }): Promise<{ result: T }[]>;
  }
  namespace commands {
    const onCommand: { addListener(cb: (command: string, tab?: chrome.tabs.Tab) => void): void };
  }
  namespace storage {
    interface Change { oldValue?: unknown; newValue?: unknown }
    const session: {
      get(key: string): Promise<Record<string, unknown>>;
      set(items: Record<string, unknown>): Promise<void>;
      remove(key: string): Promise<void>;
    };
    const local: {
      get(key: string): Promise<Record<string, unknown>>;
      set(items: Record<string, unknown>): Promise<void>;
    };
    const onChanged: { addListener(cb: (changes: Record<string, Change>, area: string) => void): void };
  }
}
