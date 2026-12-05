# Hide HUD

A mod for Home: Equestria 0.3.3.2. Press **Insert** to hide the HUD; press it again to bring it back.
Good for screenshots and for just enjoying the view.

## Install

Put `hide_hud.pck` in the game's `mods` folder (next to `bundled`, not inside it).

## What it hides

Everything on the screen layers in the world: the hotbar, interaction prompts, the minimap and its
"Saved games" card, the crosshair, the FPS counter, the mic icon, tutorial
hints and the throw meter. Things that appear while the HUD is hidden stay hidden too.

## What still works

- **Speech subtitles:** what ponies say still shows, and so does your own voice: "transcribing..." and then
  the words you said.
- **Menus:** pause (Esc), saves, settings and the rest open and close as normal.
- **The full map (M):** it opens and closes while the HUD is hidden; the minimap stays hidden.
- **Typing:** Insert does nothing while you type in a text field, so it never eats a key you meant to type.
- **The chat box, console, prompts, photo camera and telescope views** are never hidden.

Leaving the world or switching the mod off brings the HUD back.

## Notes

- **Desktop only:** in VR the HUD follows the headset; a controller toggle may come later.
- **The key** goes through the game's input router (`Mods.claim_input`, hook api 1). If another mod also
  claims Insert, the game's log says which one gets it.
- **Cost:** nothing runs per frame. The mod only works when you press the key, or when a new screen
  layer appears while the HUD is hidden.
- **Testing:** `mods/hide_hud_lab` is a local test pack, never released.
