# Reel a Monster (prototype)

A rough playable test of the new game idea: one haunted pond, cast, bite, the struggle,
jars and the Moon Tide. It is a **separate Roblox place**. Hunt a Monster is not changed.
It reuses the same monsters, sizes, variants, struggle rules and monster models from
`src/shared` and `src/server/MonsterModel.luau`.

## Open it in Studio

1. In a terminal, in the repo folder, run:
   `rojo serve places/reel/default.project.json`
   (Hunt a Monster uses `rojo serve` with no path. Only run one at a time.)
2. In Roblox Studio: **File > New**, pick **Baseplate**. Don't use your Hunt a Monster place.
3. Open the **Plugins** tab, click **Rojo**, then **Connect**. The scripts appear in
   ServerScriptService > Server and StarterPlayer > StarterPlayerScripts > Client.
4. Optional, so money and jars save in Studio: **File > Game Settings > Security**, turn on
   **Enable Studio Access to API Services**. You need to save the place to Roblox first
   (File > Save to Roblox As..., a new place). Without it you can still play; it just
   doesn't save.
5. Press **Play**. The baseplate is replaced by the pond when the game starts.

## How to play

- Walk onto the dock. Your rod is in slot 1 (press 1 if it's not in your hand).
- **Click / tap the water** to cast. Farther out = deeper = rarer. The Twig Rod reaches 32 studs.
- Wait for the **!**, then tap within 1.3 seconds to hook it.
- Tap when the needle is in the coloured zone. Rarer monsters need more taps, faster.
  Three slips and it gets away.
- The monster jumps out of the water and goes into your **Jars** (bottom right). Sell one or
  all from there, anywhere. No walking to a shop.
- **Rods** (button, or the Rod Shop booth on the shore): longer reach and more luck.
- **Moon Tide**: the first minute of every 5 minutes (same clock in every server). Rare
  bites x2.5 for everyone, any rod, and deep monsters can bite in the shallows.

## Knobs

All numbers are in `src/shared/Reel/Config.luau`: rings and depths, rods, bite and hook
timing, Moon Tide length and boost, variant chances, jar slots. The rules are in
`src/shared/Reel/Fishing.luau`; their tests run with `luau places/reel/tests/run.luau`.

## Networking

Every server/client message goes through one RemoteEvent, `ReplicatedStorage.ReelNet`, as
at most one batch per frame in each direction (`src/shared/Reel/Net.luau`). Payloads are
checked against Roblox's remote rules before sending (array or string-keyed dictionary,
no nil holes, no NaN, functions or metatables), and the server only accepts known messages
with the right type, at most 16 per batch and 40 per second per player.
