hs.ipc.start();

const hyper = ["ctrl", "alt", "cmd"];

function withFocusedWindow(fn) {
  return () => {
    const win = hs.window.focusedWindow();
    if (win) fn(win);
  };
}

function moveToUnit(win, screen, x, y, w, h) {
  const f = screen.frame;
  win.moveAndResize(new HSRect(f.x + f.w * x, f.y + f.h * y, f.w * w, f.h * h));
}

function tile(win, path, x, w) {
  const app = win.application;
  if (!app || !app.selectMenuItemByPath(["Window", ...path]))
    moveToUnit(win, win.screen, x, 0, w, 1);
}

const left = (win) => tile(win, ["Move & Resize", "Left"], 0, 0.5);
const right = (win) => tile(win, ["Move & Resize", "Right"], 0.5, 0.5);
const fill = (win) => tile(win, ["Fill"], 0, 1);

function fillOnNextScreen(win) {
  moveToUnit(win, win.screen.next(), 0, 0, 1, 1);
  hs.timer.doAfter(0.25, () => fill(win));
}

hs.hotkey.bind(hyper, ",", withFocusedWindow(left));
hs.hotkey.bind(hyper, ".", withFocusedWindow(right));
hs.hotkey.bind(hyper, "/", withFocusedWindow(fill));
hs.hotkey.bind(hyper, "p", withFocusedWindow(fillOnNextScreen));

function systemKey(key) {
  return () => hs.eventtap.systemKeyStroke(key);
}

hs.hotkey.bind(
  ["shift"],
  "f1",
  systemKey("ILLUMINATION_DOWN"),
  null,
  systemKey("ILLUMINATION_DOWN"),
);
hs.hotkey.bind(
  ["shift"],
  "f2",
  systemKey("ILLUMINATION_UP"),
  null,
  systemKey("ILLUMINATION_UP"),
);

hs.hotkey.bind(["cmd", "shift"], "f1", () => {
  hs.osascript.applescript(
    'tell application "System Events" to tell appearance preferences to set dark mode to not dark mode',
  );
});

const finderBundleID = "com.apple.finder";

async function finderCopyPath() {
  const r = await hs.osascript.applescript(
    'tell application "Finder" to return POSIX path of (target of window 1 as alias)',
  );
  if (!r.success || !r.result) return;
  hs.pasteboard.writeString(r.result);
  hs.ui.alert("Path copied!").duration(0.7).show();
}

const finderCopyPathHotkey = hs.hotkey.create(
  ["cmd", "shift"],
  "c",
  finderCopyPath,
);

function setFinderHotkeys(enabled) {
  enabled ? finderCopyPathHotkey.enable() : finderCopyPathHotkey.disable();
}

hs.application.on("didActivate", (app) =>
  setFinderHotkeys(!!app && app.bundleID === finderBundleID),
);

const front = hs.application.frontmost();
setFinderHotkeys(!!front && front.bundleID === finderBundleID);

require("./control-escape.js").start();
