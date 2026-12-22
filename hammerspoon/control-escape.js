// Ported from ControlEscape.spoon by Jason Rudolph (MIT): https://github.com/jasonrudolph/ControlEscape.spoon

const cancelDelaySeconds = 0.2;
const capsLockToRightControl = {
  HIDKeyboardModifierMappingSrc: 0x700000039,
  HIDKeyboardModifierMappingDst: 0x7000000e4,
};
const capsLockFlag = 0x10000;

let sendEscape = false;
let ctrlDown = false;
let cancelTimer = null;
let controlTap = null;
let keyDownTap = null;

function stopCancelTimer() {
  if (cancelTimer) cancelTimer.stop();
  cancelTimer = null;
}

async function hidutil(...args) {
  const { stdout } = await hs.task.runAsync("/usr/bin/hidutil", args);
  return stdout;
}

function setMappings(mappings, ...matching) {
  const UserKeyMapping = [...mappings, capsLockToRightControl];
  return hidutil(
    "property",
    ...matching,
    "--set",
    JSON.stringify({ UserKeyMapping }),
  );
}

function parseOtherMappings(output) {
  const mappings = new Map();
  for (const [, id, body] of output.matchAll(
    /^([0-9a-f]+)\s+UserKeyMapping\s+\(\n([^)]*)\)/gm,
  )) {
    const others = (body.match(/\{[^}]*\}/g) || [])
      .map((block) => ({
        HIDKeyboardModifierMappingSrc: Number(
          block.match(/MappingSrc = (\d+)/)[1],
        ),
        HIDKeyboardModifierMappingDst: Number(
          block.match(/MappingDst = (\d+)/)[1],
        ),
      }))
      .filter(
        (m) =>
          m.HIDKeyboardModifierMappingSrc !==
          capsLockToRightControl.HIDKeyboardModifierMappingSrc,
      );
    if (others.length) mappings.set(parseInt(id, 16), others);
  }
  return mappings;
}

async function remapCapsLock() {
  try {
    const others = parseOtherMappings(
      await hidutil("property", "--get", "UserKeyMapping"),
    );
    const services = others.size ? await hidutil("list", "--ndjson") : "";
    await setMappings([]);
    for (const line of services.split("\n")) {
      if (!line.startsWith("{")) continue;
      const {
        type,
        IORegistryEntryID,
        VendorID,
        ProductID,
        Product,
        Transport,
        PrimaryUsagePage,
        PrimaryUsage,
      } = JSON.parse(line);
      if (type !== "service" || !others.has(IORegistryEntryID)) continue;
      const matching = {
        VendorID,
        ProductID,
        Product,
        Transport,
        PrimaryUsagePage,
        PrimaryUsage,
      };
      await setMappings(
        others.get(IORegistryEntryID),
        "--matching",
        JSON.stringify(matching),
      );
    }
  } catch (err) {
    console.error(err.message);
  }
}

function onFlagsChanged(event) {
  const isCtrlDown = event.flags.includes("ctrl");

  if (
    event.keyCode === hs.keycodes.map.capslock &&
    !(event.rawFlags & capsLockFlag)
  )
    remapCapsLock();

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
  remapCapsLock();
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
