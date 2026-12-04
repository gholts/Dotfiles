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

hs.hotkey.bind(
  hyper,
  ",",
  withFocusedWindow((win) => moveToUnit(win, win.screen, 0, 0, 0.5, 1)),
);
hs.hotkey.bind(
  hyper,
  ".",
  withFocusedWindow((win) => moveToUnit(win, win.screen, 0.5, 0, 0.5, 1)),
);
hs.hotkey.bind(
  hyper,
  "/",
  withFocusedWindow((win) => moveToUnit(win, win.screen, 0, 0, 1, 1)),
);
hs.hotkey.bind(
  hyper,
  "p",
  withFocusedWindow((win) => moveToUnit(win, win.screen.next(), 0, 0, 1, 1)),
);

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

const airpodsScript =
  hs.appinfo.configDir + "/scripts/airpods-mode.applescript";
let airpodsTask = null;

function airpodsMode(index) {
  return () => {
    if (airpodsTask && airpodsTask.isRunning) return;
    airpodsTask = hs.task
      .create("/usr/bin/osascript", [airpodsScript, String(index)])
      .start();
  };
}

hs.hotkey.bind(["shift"], "f10", airpodsMode(4));
hs.hotkey.bind(["shift"], "f11", airpodsMode(3));
hs.hotkey.bind(["shift"], "f12", airpodsMode(2));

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
