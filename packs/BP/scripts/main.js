// The Dog Man addon: Molly's psychokinesis and 80-HD's rider powers.
import { world, system, BlockPermutation } from "@minecraft/server";

const MOLLY = "dogman:molly";
const EIGHTY_HD = "dogman:eighty_hd";
const CARRY_KEY = "dogman:carry"; // player dynamic property: the block Molly is holding for them
const MOLLY_RANGE = 16;

// ------------------------------------------------------------------ Molly

// Blocks Molly will not move: things with inventories or special behaviour, unbreakable blocks,
// and blocks that are not a full 1x1x1 cube.
const BLOCKED = [
  "air", "water", "lava", "fire", "bedrock", "barrier", "command_block", "structure_", "jigsaw",
  "portal", "end_gateway", "reinforced_deepslate", "light_block", "allow", "deny", "border_block",
  "chest", "barrel", "shulker", "furnace", "smoker", "hopper", "dispenser", "dropper", "crafter",
  "spawner", "beacon", "lectern", "brewing_stand", "cauldron", "anvil", "table", "bed", "bell",
  "door", "gate", "button", "lever", "pressure_plate", "sign", "banner", "head", "skull", "pot",
  "slab", "stairs", "fence", "wall", "pane", "bars", "chain", "torch", "lantern", "candle", "rail",
  "ladder", "vine", "carpet", "snow_layer", "redstone", "repeater", "comparator", "daylight",
  "flower", "sapling", "short_grass", "tall_grass", "fern", "bush", "mushroom", "kelp", "seagrass",
  "coral", "wheat", "carrots", "potatoes", "beetroot", "melon_stem", "pumpkin_stem", "sugar_cane",
  "cactus", "bamboo", "scaffolding", "cake", "end_rod", "lightning_rod", "amethyst_cluster", "bud",
  "pointed_dripstone", "cobweb", "frame", "campfire", "grindstone", "stonecutter", "loom",
];

const REPLACEABLE = ["minecraft:air", "minecraft:water", "minecraft:lava", "minecraft:short_grass",
  "minecraft:tall_grass", "minecraft:fern", "minecraft:large_fern", "minecraft:snow_layer"];

const FACE_OFFSET = {
  Up: { x: 0, y: 1, z: 0 },
  Down: { x: 0, y: -1, z: 0 },
  North: { x: 0, y: 0, z: -1 },
  South: { x: 0, y: 0, z: 1 },
  East: { x: 1, y: 0, z: 0 },
  West: { x: -1, y: 0, z: 0 },
};

const lastTap = new Map(); // player id -> tick of the last handled tap

function canMove(block) {
  const id = block.typeId.replace("minecraft:", "");
  return !BLOCKED.some((word) => id.includes(word));
}

function prettyName(typeId) {
  return typeId.replace(/^[^:]+:/, "").replace(/_/g, " ");
}

function nearestTamedMolly(player) {
  let best;
  let bestDist = Infinity;
  for (const molly of player.dimension.getEntities({ type: MOLLY, location: player.location, maxDistance: MOLLY_RANGE })) {
    if (!molly.hasComponent("minecraft:is_tamed")) continue;
    const dx = molly.location.x - player.location.x;
    const dy = molly.location.y - player.location.y;
    const dz = molly.location.z - player.location.z;
    const d = dx * dx + dy * dy + dz * dz;
    if (d < bestDist) {
      bestDist = d;
      best = molly;
    }
  }
  return best;
}

function sparkle(dimension, location) {
  try {
    for (let i = 0; i < 6; i++) {
      dimension.spawnParticle("minecraft:endrod", {
        x: location.x + Math.random(),
        y: location.y + Math.random(),
        z: location.z + Math.random(),
      });
    }
  } catch {
    // Particles are only decoration.
  }
}

function say(player, text) {
  try {
    player.onScreenDisplay.setActionBar(text);
  } catch {
    player.sendMessage(text);
  }
}

function pickUp(player, location) {
  const block = player.dimension.getBlock(location);
  if (!block || !canMove(block)) return;
  const molly = nearestTamedMolly(player);
  if (!molly) return;
  const perm = block.permutation;
  const carried = { id: block.typeId, states: perm.getAllStates() };
  block.setPermutation(BlockPermutation.resolve("minecraft:air"));
  player.setDynamicProperty(CARRY_KEY, JSON.stringify(carried));
  sparkle(player.dimension, location);
  try {
    player.playSound("mob.shulker.shoot");
  } catch {}
  say(player, `§aMolly is holding the ${prettyName(carried.id)}! §fTap where it should go.`);
}

function place(player, clicked, face, carriedJson) {
  const off = FACE_OFFSET[face] ?? { x: 0, y: 1, z: 0 };
  const target = { x: clicked.x + off.x, y: clicked.y + off.y, z: clicked.z + off.z };
  const block = player.dimension.getBlock(target);
  if (!block || !REPLACEABLE.includes(block.typeId)) {
    say(player, "§eThat spot is taken. Tap another block!");
    return;
  }
  const feet = { x: Math.floor(player.location.x), y: Math.floor(player.location.y), z: Math.floor(player.location.z) };
  if (target.x === feet.x && target.z === feet.z && (target.y === feet.y || target.y === feet.y + 1)) {
    say(player, "§eMolly won't put a block on you! Tap another spot.");
    return;
  }
  let carried;
  try {
    carried = JSON.parse(carriedJson);
  } catch {
    player.setDynamicProperty(CARRY_KEY, undefined);
    return;
  }
  let perm;
  try {
    perm = BlockPermutation.resolve(carried.id, carried.states);
  } catch {
    perm = BlockPermutation.resolve(carried.id);
  }
  block.setPermutation(perm);
  player.setDynamicProperty(CARRY_KEY, undefined);
  sparkle(player.dimension, target);
  try {
    player.playSound("random.pop");
  } catch {}
  say(player, `§aMolly moved the ${prettyName(carried.id)}!`);
}

world.beforeEvents.playerInteractWithBlock.subscribe((ev) => {
  const { player, block, blockFace, itemStack } = ev;
  if (itemStack) return; // Psychokinesis works with an empty hand.

  const carrying = player.getDynamicProperty(CARRY_KEY);
  const isCarrying = typeof carrying === "string";
  if (!isCarrying) {
    if (!canMove(block)) return;
    if (!nearestTamedMolly(player)) return;
  }

  // From here on Molly handles the tap, so stop the normal interaction.
  ev.cancel = true;

  // One tap can fire this event several times: handle it only once.
  const now = system.currentTick;
  if (now - (lastTap.get(player.id) ?? -100) < 8) return;
  lastTap.set(player.id, now);

  const location = { x: block.location.x, y: block.location.y, z: block.location.z };
  system.run(() => {
    if (isCarrying) place(player, location, blockFace, carrying);
    else pickUp(player, location);
  });
});

// While Molly holds a block, it sparkles around her.
system.runInterval(() => {
  for (const player of world.getAllPlayers()) {
    if (typeof player.getDynamicProperty(CARRY_KEY) !== "string") continue;
    const molly = nearestTamedMolly(player);
    if (molly) {
      sparkle(molly.dimension, { x: molly.location.x - 0.5, y: molly.location.y + 0.8, z: molly.location.z - 0.5 });
    }
  }
}, 10);

// ------------------------------------------------------------------ 80-HD

const RIDER_EFFECTS = [
  { id: "speed", amplifier: 0 }, // Swiftness I
  { id: "jump_boost", amplifier: 1 }, // Jump Boost II
  { id: "regeneration", amplifier: 0 }, // Regeneration I
];
const ridingEightyHd = new Set();

function isRidingEightyHd(player) {
  try {
    const riding = player.getComponent("minecraft:riding");
    return riding?.entityRidden?.typeId === EIGHTY_HD;
  } catch {
    return false;
  }
}

system.runInterval(() => {
  for (const player of world.getAllPlayers()) {
    if (isRidingEightyHd(player)) {
      ridingEightyHd.add(player.id);
      for (const fx of RIDER_EFFECTS) {
        const current = player.getEffect(fx.id);
        if (!current || current.amplifier !== fx.amplifier || current.duration < 100) {
          player.addEffect(fx.id, 600, { amplifier: fx.amplifier, showParticles: false });
        }
      }
    } else if (ridingEightyHd.has(player.id)) {
      ridingEightyHd.delete(player.id);
      for (const fx of RIDER_EFFECTS) {
        try {
          player.removeEffect(fx.id);
        } catch {}
      }
    }
  }
}, 20);
