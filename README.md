# NoSleep

A [Hammerspoon](https://www.hammerspoon.org) Spoon that adds a menu bar switch for three sleep modes:

- **Normal**: macOS sleeps as usual. Grey cup.
- **No sleep while lid open**: the Mac does not idle sleep, but sleeps when you close the lid. Purple cup.
- **No sleep**: the Mac stays awake even with the lid closed, without an external display. Red cup.

A click moves to the next mode. An option-click shows all modes.

In **No sleep** mode, NoSleep keeps the Mac safe:

- It locks the screen when you close the lid, unless an external screen is connected. It also locks when you unplug the last external screen with the lid closed. Virtual displays, such as BetterDisplay dummies, count as external.
- It turns lid sleep back on when the battery drops below 20 %.
- It turns lid sleep back on when the thermal state is critical. A closed lid blocks the keyboard vents.
- It turns lid sleep back on when Hammerspoon quits.

It also follows `pmset disablesleep` changes you make by hand.

## Install

1. Install Hammerspoon:

   ```sh
   brew install --cask hammerspoon
   ```

2. Clone the Spoon:

   ```sh
   git clone https://github.com/hedai7/hs-nosleep ~/.hammerspoon/Spoons/NoSleep.spoon
   ```

3. Let your user run `pmset disablesleep` without a password. macOS can only keep a Mac with a closed lid awake through this setting, and it needs root:

   ```sh
   rule="$(whoami) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"
   echo "$rule" > /tmp/pmset-disablesleep
   visudo -cf /tmp/pmset-disablesleep \
     && sudo install -m 440 -o root -g wheel /tmp/pmset-disablesleep /etc/sudoers.d/pmset-disablesleep
   rm /tmp/pmset-disablesleep
   ```

   The rule allows only these two commands. Without it, the first two modes still work.

4. Add this to `~/.hammerspoon/init.lua`:

   ```lua
   hs.loadSpoon("NoSleep"):start()
   ```

5. Reload the Hammerspoon config.

## Options

Set them before `start()`:

```lua
local noSleep = hs.loadSpoon("NoSleep")
noSleep.minBattery = 30 -- percent, default 20
noSleep.thermalCheckSeconds = 60 -- default 30
noSleep:start()
```

`noSleep:stop()` turns lid sleep back on and removes the menu bar item.

## Update

```sh
git -C ~/.hammerspoon/Spoons/NoSleep.spoon pull
```

Then reload the Hammerspoon config.

## Uninstall

```sh
rm -rf ~/.hammerspoon/Spoons/NoSleep.spoon
sudo rm /etc/sudoers.d/pmset-disablesleep
sudo pmset -a disablesleep 0
```

Then remove the `loadSpoon` line from `~/.hammerspoon/init.lua`.
