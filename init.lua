-- Menu bar switch between three sleep modes. A click moves to the next mode,
-- an option-click shows all modes.
local pmset = "sudo -n /usr/bin/pmset -a disablesleep "
-- With lid sleep off, a Mac in a bag would run until the battery is empty.
local minBattery = 20
-- A closed lid blocks the keyboard vents, so a Mac under load can overheat.
local thermalCheckSeconds = 30

local modes = {
  { title = "Normal" },
  { title = "No sleep while lid open", color = { red = 0.6, green = 0.3, blue = 0.95 } },
  { title = "No sleep", color = { red = 0.95, green = 0.2, blue = 0.2 }, lidClosed = true },
}

local bar = hs.menubar.new()
local current

local function icon(color)
  local canvas = hs.canvas.new({ x = 0, y = 0, w = 18, h = 18 })
  local paint = color or { white = 0 }
  canvas:appendElements(
    -- Cup handle, drawn first so the body covers its left half.
    {
      type = "circle",
      center = { x = 12.5, y = 10.5 },
      radius = 2.5,
      action = "stroke",
      strokeWidth = 1.5,
      strokeColor = paint,
    },
    {
      type = "rectangle",
      frame = { x = 2, y = 6, w = 10, h = 10 },
      roundedRectRadii = { xRadius = 2, yRadius = 2 },
      action = "fill",
      fillColor = paint,
    },
    -- Steam
    {
      type = "segments",
      coordinates = { { x = 5, y = 1 }, { x = 5, y = 4 } },
      action = "stroke",
      strokeWidth = 1.5,
      strokeColor = paint,
    },
    {
      type = "segments",
      coordinates = { { x = 9, y = 1 }, { x = 9, y = 4 } },
      action = "stroke",
      strokeWidth = 1.5,
      strokeColor = paint,
    }
  )
  local image = canvas:imageFromCanvas()
  canvas:delete()
  return image
end

-- Lid sleep can only be turned off with pmset, which needs the sudoers rule
-- that the playbook installs.
local function setLidSleep(disabled)
  local _, ok = hs.execute(pmset .. (disabled and "1" or "0"))
  return ok
end

local function lidSleepDisabled()
  return hs.execute("/usr/bin/pmset -g"):match("SleepDisabled%s+1") ~= nil
end

local function notify(text)
  hs.notify.new({ title = "Sleep mode", informativeText = text }):send()
end

-- macOS has no lid event, so poll the clamshell state while lid sleep is off.
-- ioreg takes about 10 ms.
local lidWasClosed = false

local function lidClosed()
  local output = hs.execute("/usr/sbin/ioreg -r -k AppleClamshellState -d 1")
  return output:find('"AppleClamshellState" = Yes') ~= nil
end

-- With lid sleep off, closing the lid leaves the session unlocked, so lock it.
local lidWatcher = hs.timer.new(2, function()
  local closed = lidClosed()
  if closed and not lidWasClosed then
    hs.caffeinate.lockScreen()
  end
  lidWasClosed = closed
end)

local function lowBattery()
  return hs.battery.powerSource() == "Battery Power" and hs.battery.percentage() < minBattery
end

local function overheated()
  return hs.host.thermalState() == "critical"
end

local function show(index)
  local mode = modes[index]
  -- Lid sleep off stops idle sleep too, so only the lid open mode needs this.
  hs.caffeinate.set("systemIdle", index == 2)
  if mode.lidClosed then
    lidWasClosed = lidClosed()
    lidWatcher:start()
  else
    lidWatcher:stop()
  end
  current = index
  -- A template image follows the light or dark menu bar, but ignores the color.
  -- setIcon makes every image a template unless told not to.
  bar:setIcon(icon(mode.color), mode.color == nil)
  bar:setTooltip(mode.title)
end

-- Returns false if the mode was refused.
local function setMode(index)
  local mode = modes[index]
  if mode.lidClosed and lowBattery() then
    notify("Battery below " .. minBattery .. "%, lid sleep stays on")
    return false
  end
  if mode.lidClosed and overheated() then
    notify("Thermal state critical, lid sleep stays on")
    return false
  end
  -- Only the lid closed mode needs pmset to work. A failed reset is harmless,
  -- as lid sleep can only be off if pmset worked before.
  if not setLidSleep(mode.lidClosed == true) and mode.lidClosed then
    notify("pmset failed, is the sudoers rule installed?")
    return false
  end
  show(index)
  return true
end

local function checkBattery()
  if modes[current].lidClosed and lowBattery() then
    setMode(1)
    notify("Battery below " .. minBattery .. "%, back to normal sleep")
  end
end

-- Follow lid sleep changes made with pmset by hand, so the icon and the
-- battery check match what the Mac does.
local function sync()
  local disabled = lidSleepDisabled()
  if disabled and not modes[current].lidClosed then
    show(3)
    checkBattery()
  elseif not disabled and modes[current].lidClosed then
    show(1)
  end
end

bar:setMenu(function()
  -- The modifiers hs.menubar passes come from the last event Hammerspoon saw,
  -- which on the first click is an older one, so read the keys directly.
  -- Returning an empty menu shows nothing, so a plain click only switches mode.
  sync()
  if not hs.eventtap.checkKeyboardModifiers().alt then
    -- Go on to Normal if the next mode is refused, so clicks never get stuck.
    if not setMode(current % #modes + 1) then
      setMode(1)
    end
    return {}
  end
  local items = {}
  for index, mode in ipairs(modes) do
    table.insert(items, {
      title = mode.title,
      checked = index == current,
      fn = function()
        setMode(index)
      end,
    })
  end
  return items
end)

-- Lid sleep stays off after a quit or crash, so reset it on both ends.
hs.shutdownCallback = function()
  setLidSleep(false)
end
setMode(1)

local batteryWatcher = hs.battery.watcher.new(checkBattery)
batteryWatcher:start()
local syncTimer = hs.timer.doEvery(5, sync)

-- Hammerspoon has no thermal state watcher, so poll.
local thermalWatcher = hs.timer.doEvery(thermalCheckSeconds, function()
  if modes[current].lidClosed and overheated() then
    setMode(1)
    notify("Thermal state critical, back to normal sleep")
  end
end)

-- Returned so the caller keeps a reference and nothing is garbage collected.
return {
  bar = bar,
  batteryWatcher = batteryWatcher,
  syncTimer = syncTimer,
  thermalWatcher = thermalWatcher,
  lidWatcher = lidWatcher,
}
