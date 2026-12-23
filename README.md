<p align="center"><img src="docs/images/race.jpg" alt="eGT3 Driver: a driver's HUD for Assetto Corsa"></p>

<h1 align="center">eGT3 Driver</h1>
<p align="center"><b><a href="#install">Install</a></b> · <a href="#use-it">Use it</a> · <a href="#whats-inside">What's inside</a> · <a href="#problems">Problems?</a> · <a href="#for-developers">For developers</a></p>

A HUD for the person behind the wheel in Assetto Corsa: delta, relative, fuel, tyres, radar, a spotter that talks, and a coach
that tells you where you lost time. The game draws all of it itself. No browser, no server, no `.exe`.

We built it for **eGT3, the Indian National Racing Championship** 🇮🇳. It's free, and the code is open. Streaming a race
instead? Use [eGT3 Broadcast](https://github.com/yogesshrl/egt3-broadcast).

> **Beta.** So far tested only in a simulated race. Try it in practice before you race with it, and tell us what breaks.

## Install

**You need:** Assetto Corsa on PC, [Content Manager](https://acstuff.club/app/) and
[Custom Shaders Patch](https://acstuff.club/patch/) (CSP). Developed against CSP 0.3.0; older versions haven't been tried.

1. **[Download the latest release](https://github.com/yogesshrl/egt3-driver/releases/latest).** Under *Assets*, take
   `EGT3_Driver_v….zip`, not "Source code". Don't unzip it.
2. **Close Assetto Corsa.**
3. **Drag the zip into Content Manager.** Open the menu (☰) at the top right and click **Install**.
4. **Start a session and drive.** The HUD appears by itself.

**To update,** do the same with the new zip. Your layouts and best laps are kept.

## Use it

Move the mouse to the right edge of the screen and open **eGT3 Driver**.

- **Move things:** press *Move widgets*, drag the orange boxes, press *Done moving*.
- **Turn things on or off, or resize them:** *Widgets* tab.
- **Layouts:** Race, Qualifying, Endurance and Minimal. The app picks Race or Qualifying by itself until you choose one.
- **Wheel buttons:** hide the HUD, next layout, and *put the fuel I need in the pit menu*. Set them under *Look and buttons*.
- **Race a friend's lap:** *Laps and fuel* → *Open my laps folder*. Your best lap for each track and car is a small file. Send
  it to a friend; they put it in `friends` and choose *A friend's lap*.

## What's inside

| | |
|---|---|
| **Dashboard** | Gear, speed, shift lights, TC, ABS, brake bias, ERS, DRS, fuel |
| **Delta bar** | Time against your best lap ever, this session's best, your last lap or a friend's lap, and the lap you're on course for |
| **Lap coach** | After each lap: the three corners that cost the most, and why ("braked 12 m early") |
| **Relative** | The cars around you on track, gaps in seconds, who is a lap up or down |
| **Standings** | Running order with gaps |
| **Fuel** | Real litres per lap, laps left, what to add, what to save to skip the stop, and where you'd come out if you pit now |
| **Tyres** | Inner, middle and outer temperature against the tyre's best temperature, pressure, tread left, brakes |
| **Radar + spotter** | Shows and says when a car is beside you: "Car left", "Three wide", "Clear" |
| **Race engineer** | Speaks up for flags, stopped cars ahead, fuel, penalties, tyres, damage and the last lap |
| **Lap times** | Sectors, last laps, and your best possible lap |
| **Pit stop** | Speed against the limit, stop time, fuel to add |
| **Also** | Track map, pedals with force feedback clipping, damage, session bar, messages, G-force |

![Three wide: the radar shows a car on each side](docs/images/three-wide.jpg)
![Qualifying: sectors, best possible lap and the lap coach](docs/images/qualifying.jpg)

*Pictures: the app's own drawing code, run in our test race and placed over a screenshot. The drivers are made up.*

## Problems?

- **Nothing on the screen:** the HUD hides in the pits menu and in replays. Then check *Show the HUD* under *Look and buttons*.
- **No delta:** drive one full, clean lap first. Laps that go through the pits or are cancelled don't count.
- **No lap times for the coach:** same reason. It compares your lap with the reference you chose.
- **No voice:** press *Radio check* in the *Sound* tab. It needs Windows Media Foundation, which "N" editions of Windows lack.
- **"Problem: …" at the bottom of the app window:** copy that line into a
  [new issue](https://github.com/yogesshrl/egt3-driver/issues).

## For developers

Plain Lua in `app/EGT3-Driver`. `EGT3-Driver.lua` reads the game, `widgets.lua` draws, and the maths (`laps`, `fuel`, `race`,
`spotter`, `engineer`, `layout`) makes no game calls. The tests run the real app on LuaJIT in a pretend race:

```
pip install lupa
python test/run.py
python build.py
```

MIT licence. Fonts, voice and marks: [THIRD_PARTY.md](THIRD_PARTY.md).
