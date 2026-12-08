--- === NoSleep ===
---
--- Menu bar switch between three sleep modes. A click moves to the next mode,
--- an option-click shows all modes.
local obj = {}
obj.__index = obj

obj.name = "NoSleep"
obj.version = "1.0"
obj.author = "Ivan Héda"
obj.homepage = "https://github.com/hedai7/hs-nosleep"
obj.license = "MIT - https://opensource.org/licenses/MIT"

--- NoSleep.minBattery
--- Variable
--- Battery percentage below which lid sleep turns back on. With lid sleep off,
--- a Mac in a bag would run until the battery is empty.
obj.minBattery = 20

--- NoSleep.thermalCheckSeconds
--- Variable
--- How often to check the thermal state. A closed lid blocks the keyboard
--- vents, so a Mac under load can overheat.
obj.thermalCheckSeconds = 30

local pmset = "sudo -n /usr/bin/pmset -a disablesleep "

local modes = {
  { title = "Normal" },
  { title = "No sleep while lid open", color = { red = 0.6, green = 0.3, blue = 0.95 } },
  { title = "No sleep", color = { red = 0.95, green = 0.2, blue = 0.2 }, lidClosed = true },
}

local bar
local current
local lidWatcher
local batteryWatcher
local syncTimer
local thermalWatcher
local previousShutdownCallback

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
-- from the README.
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
local wasUnattended = false

local function lidClosed()
  local output = hs.execute("/usr/sbin/ioreg -r -k AppleClamshellState -d 1")
  return output:find('"AppleClamshellState" = Yes') ~= nil
end

-- Matches the English name of the built-in display. A screen with no name
-- counts as built-in, so a failed check still locks. A virtual display, such
-- as a BetterDisplay dummy, counts as external and stops the lock.
local function externalScreen()
  for _, screen in ipairs(hs.screen.allScreens()) do
    local name = screen:name()
    if name and not name:find("Built%-in") then
      return true
    end
  end
  return false
end

-- Lid closed and no external screen: nobody can see or use the session.
local function unattended()
  return lidClosed() and not externalScreen()
end

local function lowBattery()
  return hs.battery.powerSource() == "Battery Power" and hs.battery.percentage() < obj.minBattery
end

local function overheated()
  return hs.host.thermalState() == "critical"
end

local function show(index)
  local mode = modes[index]
  -- Lid sleep off stops idle sleep too, so only the lid open mode needs this.
  hs.caffeinate.set("systemIdle", index == 2)
  if mode.lidClosed then
    wasUnattended = unattended()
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
    notify("Battery below " .. obj.minBattery .. "%, lid sleep stays on")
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
    notify("Battery below " .. obj.minBattery .. "%, back to normal sleep")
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

local function menu()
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
end

--- NoSleep:start()
--- Method
--- Adds the menu bar switch in Normal mode.
function obj:start()
  if bar then
    return self
  end
  bar = hs.menubar.new()
  bar:setMenu(menu)

  -- With lid sleep off, closing the lid leaves the session unlocked, so lock it.
  -- Not with an external screen, which keeps the session in use. Unplugging
  -- that screen later with the lid closed locks too.
  lidWatcher = hs.timer.new(2, function()
    local now = unattended()
    if now and not wasUnattended then
      hs.caffeinate.lockScreen()
    end
    wasUnattended = now
  end)

  -- Lid sleep stays off after a quit or crash, so reset it on both ends.
  previousShutdownCallback = hs.shutdownCallback
  hs.shutdownCallback = function()
    setLidSleep(false)
    if previousShutdownCallback then
      previousShutdownCallback()
    end
  end
  setMode(1)

  batteryWatcher = hs.battery.watcher.new(checkBattery):start()
  syncTimer = hs.timer.doEvery(5, sync)
  -- Hammerspoon has no thermal state watcher, so poll.
  thermalWatcher = hs.timer.doEvery(self.thermalCheckSeconds, function()
    if modes[current].lidClosed and overheated() then
      setMode(1)
      notify("Thermal state critical, back to normal sleep")
    end
  end)
  return self
end

--- NoSleep:stop()
--- Method
--- Turns lid sleep back on and removes the menu bar switch.
function obj:stop()
  if not bar then
    return self
  end
  setLidSleep(false)
  hs.caffeinate.set("systemIdle", false)
  lidWatcher:stop()
  batteryWatcher:stop()
  syncTimer:stop()
  thermalWatcher:stop()
  hs.shutdownCallback = previousShutdownCallback
  bar:delete()
  bar = nil
  return self
end

return obj
