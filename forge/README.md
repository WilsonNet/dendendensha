# Forge

Model, texture, light and animate in plain Odin, without Blender or any asset file. Everything in the
simulator's rolling stock is made with it; the package itself knows nothing about trains.

| File | What it gives |
| --- | --- |
| `mesh.odin` | `Builder`, `pen` (material, colour, wear), `quad`, `box`, `tube`, `sphere`, transforms |
| `shape.odin` | `lathe`, `pipe`, `bend`, `coil`, `rbox`, `screw`, `loft`, `hull`; skins on any surface with exact cut-outs, trims, gaskets, panes, decals; `bake_all` for ambient occlusion |
| `coach.odin` | `coach`: a car body from its side, front and plan outlines, shrink-wrapped at any grid size, with glass, lamps and panel gaps cut in (`Cut`) |
| `paint.odin` | `Atlas` with named cells: `fill`, `disc`, `stroke`, `text`, `mottle`, `ghost` for lettering without a ground |
| `rig.odin` | `Rig`: parts with turn, slide and stretch joints driven by named inputs, springs, keyframe clips |
| `figure.odin` | People: a skeleton with free proportions (`Shape`), manner (`Style`), `Actor` motion from a wished velocity, gaze, gesture and seat, `figure_solve` for the bones, `bind` to tie clothes to them |

## A gauge, start to finish

```odin
import "forge"

// paint
forge.atlas_init(&art, 1024, 1024, #load("NotoSans.ttf"))
forge.cell(&art, "dial", 256, 256)
forge.disc(&art, 128, 128, 127, {.93, .91, .84})
forge.text(&art, "km/h", 128, 180, 24, {.05, .05, .05})

// model: a turned bezel around the picture; profile points are {radius, height}
b := forge.builder_make()
forge.pen(&b, .Brushed, {.86, .85, .82}, .1)
forge.lathe(&b, {0, 0, 0}, {0, 0, 1}, {{.11, 0}, {.11, .02}, {.10, .024}, {.097, .02}}, 48, true)

// light: marches rays through a voxel copy and stores the result per vertex
append(&forge.bake_list, forge.Bake{&b, 0, len(b.v), 0, len(b.i), .005, -1})
forge.bake_all()

// animate: a needle on a spring, moved by one number
n := forge.rig_part(&rig, "needle", needle_mesh, 1)
forge.rig_joint(&rig, n, .Turn, {0, 0, 1}, "speed", {0, 60}, {2.1, -2.1}, stiff = 160, damping = .55)
forge.rig_set(&rig, "speed", 32)
forge.rig_step(&rig, dt) // then draw each part with part.pose * part.fit
```

A skin is a function from (u, v) to a point and a normal, so windows, trims and lettering written for a
flat wall also fit a curved nose:

```odin
nose := forge.Smap{at = nose_at}
window := forge.RR{-.47, .47, 1.92, 2.80, .05}           // u0 u1 v0 v1 corner radius
forge.skin(&b, nose, -1.3, 1.3, {{.8, 1.8, green}, {1.8, 3.1, cream}}, {window}, 0, .Enamel, .5)
forge.reveal(&b, nose, window, 0, -.05)
forge.gasket(&b, nose, window, .002, .012)
```

Surface relief and wear (wrinkle paint, enamel, moquette, brushed metal, brake dust, floor boards) are
computed per pixel in `shaders/world.frag` from the material set by `pen`, so there are no image
textures to unwrap. Only lettering and pictures use the atlas.

## A person

```odin
a := forge.Actor{shape = forge.SHAPE, style = forge.STYLE, seed = 7}
a.shape.size, a.style.bounce = .92, 1.4
forge.actor_place(&a, {0, 0}, 0, 0)
a.want = {0, 1.3}                    // walk ahead; feet, hips, arms and hair follow
a.act = {.None, .Wave}               // left and right arm
a.look_at = {.6, 0}
forge.actor_step(&a, dt)
bones: [forge.BONES]forge.Bone_Mat
forge.figure_solve(a.shape, forge.actor_pose(&a), forge.actor_root(&a), &bones)
```

Bodies and clothes are modelled around the resting figure (`REST`, arms hanging, 1.72 m) and tied to it with `bind`.
Shapes scale bones, so one coat fits everybody.

## Always evolving

Forge is not set in stone. It grew out of what the game needed and should keep doing so: add a primitive when
a model asks for one, reshape an interface that gets in the way, and remove what has been replaced. Change the
callers and this page in the same commit, and keep `odin test forge` passing.
