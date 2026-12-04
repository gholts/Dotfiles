// Ported from ControlEscape.spoon by Jason Rudolph (MIT): https://github.com/jasonrudolph/ControlEscape.spoon

const cancelDelaySeconds = 0.2;

let sendEscape = false;
let ctrlDown = false;
let cancelTimer = null;
let controlTap = null;
let keyDownTap = null;

function stopCancelTimer() {
  if (cancelTimer) cancelTimer.stop();
  cancelTimer = null;
}

function onFlagsChanged(event) {
  const isCtrlDown = event.flags.includes("ctrl");

  if (event.keyCode !== hs.keycodes.map.rightctrl) {
    sendEscape = false;
    ctrlDown = isCtrlDown;
    return;
  }

  if (ctrlDown === isCtrlDown) return;

  ctrlDown = isCtrlDown;
  if (isCtrlDown) {
    sendEscape = true;
    stopCancelTimer();
    cancelTimer = hs.timer.doAfter(cancelDelaySeconds, () => {
      sendEscape = false;
    });
  } else {
    if (sendEscape) hs.eventtap.keyStroke([], "escape");
    stopCancelTimer();
  }
}

function start() {
  const types = hs.eventtap.eventTypes;
  controlTap = hs.eventtap
    .addWatcher([types.flagsChanged], onFlagsChanged, true)
    .start();
  keyDownTap = hs.eventtap
    .addWatcher(
      [types.keyDown],
      () => {
        sendEscape = false;
      },
      true,
    )
    .start();
}

function stop() {
  if (controlTap) hs.eventtap.removeWatcher(controlTap);
  if (keyDownTap) hs.eventtap.removeWatcher(keyDownTap);
  controlTap = keyDownTap = null;
  stopCancelTimer();
  sendEscape = false;
  ctrlDown = false;
}

module.exports = { start, stop };
