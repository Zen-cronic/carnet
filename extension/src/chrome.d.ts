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
    const onClicked: { addListener(cb: (info: OnClickData, tab?: { id?: number; windowId: number; url?: string }) => void): void };
  }
  namespace sidePanel {
    function open(opts: { windowId?: number; tabId?: number }): Promise<void>;
    function setPanelBehavior(opts: { openPanelOnActionClick: boolean }): Promise<void>;
  }
  namespace windows {
    function getCurrent(): Promise<{ id?: number }>;
  }
  namespace storage {
    interface Change { oldValue?: unknown; newValue?: unknown }
    const session: {
      get(key: string): Promise<Record<string, unknown>>;
      set(items: Record<string, unknown>): Promise<void>;
      remove(key: string): Promise<void>;
    };
    const onChanged: { addListener(cb: (changes: Record<string, Change>, area: string) => void): void };
  }
}
