# Hearth

A cosy, moody Iris shader pack for Minecraft 26.3, made for the **Frostlands** world.

It draws the big ocean waves from the **Boats N Waves** mod, so the boats ride the same sea you see. It also tries to stay cool on a fanless MacBook Air.

## Install

**Easiest:** ask your AI agent (Claude Code, Cursor and so on) to *"follow INSTALL-FOR-AGENTS.md in https://github.com/abizarresid/Frostlands-Minecraft"*. It has every step, with download links and checks. [Read it here](INSTALL-FOR-AGENTS.md).

**By hand:**

1. **Fabric** for Minecraft 26.3: run the installer from https://fabricmc.net/use/installer/ (Loader 0.19.5 or newer).
2. **Mods** go in your `mods` folder:
   - **Fabric API**: https://modrinth.com/mod/fabric-api
   - **Sodium**: https://modrinth.com/mod/sodium. Use a release, not a beta.
   - **Iris**: https://modrinth.com/mod/iris
   - **Boats N Waves**, for the real ocean waves: https://www.curseforge.com/minecraft/mc-mods/boats-n-waves (Fabric 26.3 file `ships-n-waves-0.1.0.jar`).
   - **Frostlands world + Christmas mod**: `hearth-christmas-1.0.0.jar` from the latest [Release](../../releases/latest).
   - **Terralith**, the biomes the Frostlands world uses (needed to make a Frostlands world): https://modrinth.com/mod/terralith
   - **Lithostitched**, which Terralith needs: https://modrinth.com/mod/lithostitched
   - **Distant Horizons**, optional, for far views: https://modrinth.com/mod/distanthorizons
3. **Shader:** put **`Hearth.zip`** from the latest [Release](../../releases/latest) in your `shaderpacks` folder. Don't unzip it.
4. **In game:** Video Settings → Shader Packs → **Hearth**, then pick a profile at the top of Shader Options.
5. **After the first launch:** in `config/realwaves.properties`, set `vanillaWaves=false` (Hearth draws the waves).

### The Frostlands world

Create New World → More World Options → **World Type: Frostlands**. You wake up on the shipwreck beach of the starting island.

This is a **preview**:
- It has the full island world: eroded valleys and mountains, lakes and rivers, caves, Mount Ashen's crater, roads with timber bridges, and flat building sites for the villages.
- The villages and buildings themselves aren't built yet.
- Preview worlds won't update when the generator changes.

The real game will be one shared world everyone joins.

## Picking a profile

At the top of **Shader Options** there's a profile button:

| Profile | For |
|---|---|
| **Potato** | weak laptops: no shadows, sun rays, bloom or reflections |
| **Laptop** (default) | fanless MacBooks: light shadows, no sun rays |
| **Balanced** | mid-range PCs |
| **High** | gaming PCs |
| **Gaming PC** | RTX-class graphics cards: far shadows, smoother sun rays, best clouds and waves |

## Looks and moods

- **Look Style:** Hearth Classic, PNW Moody, Clear Winter or Dreamy.
- **Sunset, Night & Moon:** pick a mood for each part of the day: Sunrise, Morning, Midday, Afternoon, Sunset and Night. Each look has three choices per part of the day.
- **Old Halls Mood** (off / low / high, in Look & Mood): deep inside old stone rooms that the world marks for it, shadows turn deep and blue while lamps and fires stay warm, glowing blocks burn amber, pale shafts of light stand in the dark, low mist lies on floors and water, and still water mirrors the lights. Nothing changes anywhere else.
- **Golden Light** (off / no sunbeams / full, in Look & Mood): warm golden light in some places the world marks for it: a honey sun low in the morning and evening, sunbeams fanning out of it, thin golden haze, lush greens and dark water; white gold and lighter around noon, hardly anything at night or in rain. Nothing changes anywhere else.
- **Surface detail:** Texture Depth, Coated Textures and Block Outlines, for the crisp look.
- **Water:** Auto water colour. The sea and lowland lakes are dark forest-lake water; mountain lakes are glacial turquoise.
- **Waterfalls** (in Water): falls and stepped streams are drawn as one sheet of flowing water, curving over the lip, with white water streaming down (**Waterfall Sheet**, **Waterfall White Water**, **Waterfall Speed**). Where a fall or a step lands in water there's churned white water, spray and rings of ripples, and the fall runs into the pool with no cut line (**Waterfall Splash**). **Flowing Streams** draws streams and water running down steps as one moving current instead of faceted glass: streaks and chevrons running with the water, white water where it tumbles and along the banks, clearer and greener where it runs gently; steps are reshaped so the water rolls over them in a curve, and thin water spreading flat over a lake keeps the lake look. **Water Joins** smooths the edges where water meets water at an angle. **Waterfall Effects** (off / low / high) adds long white-blue streaks, a roll of foam at the lip and light shining through falling water (low), and drifting mist with rings spreading on the water where a fall of two blocks or more lands (high).
- **Underwater** (in Water): clear blue-green water you can see ~20 blocks through, soft light shafts from the surface, rippling light on the sea floor, the surface seen from below with refraction, and a gentle wobble. **Underwater Fog** sets how far you can see.
- **Winter:**
  - Northern lights: slow green and violet curtains low in the northern sky on clear nights in snowy biomes.
  - Light pillars: on clear, cold nights faint columns of light rise above far lamps and lanterns, so villages glow from a distance.
  - Snow cover: in snowy biomes snow settles on the tops of leaves, logs, fences, walls and roofs under the open sky. Patchy in clear weather, thicker after it has snowed a while.
  - Snowflakes drift in the air, fixed in the world so you walk through them: a few anywhere that isn't hot, many in snowy biomes, at night and when it snows.
  - Blizzards: when it snows in a snowy biome the wind drives the snow sideways, the air closes in and the sky goes white-grey.
  - Frosty breath: a soft puff at the bottom of the screen every few seconds in the cold, quicker when you sprint.
  - Frost creeps in at the screen edges in cold, dark places, strongest at night and in snowy biomes. It goes away in daylight and by a fire or torch.
  - Ice, packed ice and blue ice look glassy and frosty, with sparkles.
- **Fire and Lava** (its own menu): **Hot Lava** draws pools as a slow crust of dark plates with glowing seams and open melt, and falls as pouring threads; **Heat Shimmer** bends the air above lava and fire; **Embers** drift up from them; **Lava Light in the Air** adds warm light on what's near, a thin haze and light rising past ledges; **Warm Light Pools** gives torch-lit stone under ground warm pools with deep shadows between (**Light Pool Depth**).
- **Firelight Flicker** (in Lighting): torch, lantern and campfire light flickers gently and warms the colours nearby.
- **Twinkling Lights** (in Lighting): at night lanterns, sea lanterns, glowstone, lamps, candles, end rods and copper bulbs twinkle softly, each at its own pace, like Christmas lights.
  - Each one has its own switch, and Snow Amount and Frost Strength sliders.

## Credits

- `shaders/lib/realwaves.glsl` comes from the Realistic Waves mod (MIT licence; see `shaders/lib/LICENSE_realwaves.txt`).
- The Frostlands world uses biomes from **Terralith** by **Stardust Labs** (https://modrinth.com/mod/terralith). Terralith isn't
  included here: download it from its own page. It needs **Lithostitched** by Apollo (https://modrinth.com/mod/lithostitched).
- Everything else was written for Hearth.
