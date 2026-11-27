// Chrome can't show the microphone prompt in a side panel, so the first use opens this page in a tab (the
// usual Manifest V3 pattern). Once allowed here, the permission holds for the whole extension.
import "./ui/style.css";

const result = document.getElementById("mic-result")!;
document.getElementById("allow")!.addEventListener("click", async () => {
  try {
    const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
    stream.getTracks().forEach((t) => t.stop());
    result.textContent = "Done. Close this tab and press Speak in Carnet's side panel.";
  } catch (e) {
    result.textContent = `The microphone wasn't allowed (${e instanceof Error ? e.message : String(e)}). You can change it in Chrome's site settings for this extension.`;
  }
});
