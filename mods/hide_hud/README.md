# Hide HUD

A mod for Home: Equestria 0.3.3.2. Press **Insert** to hide the HUD; press it again to bring it back.
Good for screenshots and for just enjoying the view.

## Install

Put `hide_hud.pck` in the game's `mods` folder (next to `bundled`, not inside it).

## Settings

**Settings > Hide HUD** (in the sidebar under Updates, or the Settings button on the mod's row in the
Mod Manager):

- **Key:** press the key button, then the key you want. Esc cancels. If the game also uses that key,
  the row says what for.
- **Start with the HUD hidden:** off by default. When on, the HUD hides by itself as soon as a world
  has loaded; press the key to bring it back.
- **When the HUD is hidden, hide:** one switch per part. Changes show at once, also while the HUD is
  hidden.

| Part | Hidden by default |
|---|---|
| Hotbar | yes |
| Hotbar messages ("insufficient funds!" and other notes above it) | no |
| Minimap (the full map still opens with M) | yes |
| Crosshair | yes |
| Button prompts (the controls card in the bottom right) | yes |
| Wing stamina | yes |
| Throw meter | yes |
| Mic icon | yes |
| Tutorial hints (first-day tutorial, spa guide) | yes |
| FPS counter and debug tools | yes |
| Speech subtitles | no |
| Your voice text ("transcribing..." and what you said) | no |
| Overhead speech (the words above a pony's head) | no |
| Item highlight (the blue outline on usable things) | no |
| Other mods' HUD | no |

Settings are saved on this computer, for every world.

## Other mods

Hide HUD doesn't know other mods by name. Any screen layer the game didn't make is treated as a
mod's, wherever the mod put it, and goes with **Other mods' HUD** (off by default) unless it's a menu. A menu is
anything holding a button, a text field, a slider or a list. Menus are never hidden, and that
includes a menu opened while the HUD is hidden. A mod's labels or pictures placed straight on the
screen, outside any layer, are hidden too.

Not caught:
- mod overlays on screen layer 100 or higher, which are taken for menus
- overlays with a button in them, which count as menus
- words or pictures a mod draws in the 3D world rather than on the screen

## Never hidden

- Things you open: the full map (M), the inventory and briefcase, and the pause, save and settings menus.
- Things you use: the chat box, the console, the photo camera and telescope views, letter writing, the
  pony creator and the Who lives where window.
- Things the game asks: the quality and play mode prompts, the loading screen and the wake-up scene.

Leaving the world or switching the mod off brings the HUD back.

## Notes

- **Desktop only:** in VR the HUD follows the headset; a controller toggle may come later.
- **Everything still works while hidden:** hidden parts are only not drawn, so the hotbar keys,
  banana boxes, letters and the rest work as usual.
- **The key** goes through the game's input router (`Mods.claim_input`, hook api 1). It does nothing
  while you type in a text field. If another mod also claims the key, the game's log says which one
  gets it.
- **Cost:** nothing runs per frame, and nothing at all while the HUD is showing. Pressing the key
  looks through the scene once (about 25 ms, a one-frame hitch at the moment the HUD goes). Only
  while the HUD is hidden does the mod watch for new screen layers. Showing the HUD again is
  instant.
- **Testing:** `mods/hide_hud_lab` is a local test pack, never released.
