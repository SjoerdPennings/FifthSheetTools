// Checks an "Export for Foundry VTT" file against a local Foundry install:
// the core document schema (as the server checks it on import) and the
// dnd5e system's data models (as the client checks them).
//
//   node tool/foundry_validate.mjs <export.json>
//
// Paths can be overridden with FOUNDRY_APP and DND5E_MJS.
import fs from 'node:fs';
import os from 'node:os';

const app = process.env.FOUNDRY_APP ?? '/usr/bin/foundryvtt/resources/app';
const dnd5ePath = process.env.DND5E_MJS ?? `${os.homedir()}/.local/share/FoundryVTT/Data/systems/dnd5e/dnd5e.mjs`;
const common = await import(`${app}/common/server.mjs`);
const actor = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
let failed = false;

// --- Minimal stand-ins for the browser globals the code expects ---------------
function stub(name = 'stub') {
  const fn = function () { return stub(`${name}()`); };
  return new Proxy(fn, {
    get(t, p) {
      if (p === Symbol.hasInstance) return () => false;
      if (p === Symbol.toPrimitive) return () => name;
      if (p === Symbol.iterator) return function* () {};
      if (p === 'prototype') return t.prototype;
      if (p in t) return t[p];
      return (t[p] = stub(`${name}.${String(p)}`));
    },
    construct() { return stub(`new ${name}`); },
  });
}
function wrap(ns, name) {
  return new Proxy({ ...ns }, {
    get(t, p) {
      if (p in t) {
        const v = t[p];
        if (v && typeof v === 'object' && !Array.isArray(v) && Object.getPrototypeOf(v) === null) return (t[p] = wrap(v, `${name}.${String(p)}`));
        return v;
      }
      return (t[p] = stub(`${name}.${String(p)}`));
    },
  });
}
const auto = () => new Proxy({}, {
  get(t, p) {
    if (typeof p === 'symbol' || ['documentClass', 'movement', 'dataModels', 'typeLabels'].includes(p)) return t[p];
    return p in t ? t[p] : (t[p] = auto());
  },
});
const types = (list) => Object.fromEntries(list.map((k) => [k, {}]));
globalThis.foundry = common;
globalThis.CONST = common.CONST;
globalThis.CONFIG = auto();
globalThis.game = {
  release: { generation: 14 }, version: '14.371', system: { id: 'dnd5e' },
  i18n: { localize: (s) => s, format: (s) => s, has: () => false }, user: { id: 'x' },
  documentTypes: {
    Actor: ['base', 'character', 'npc', 'vehicle', 'group', 'encounter'],
    Item: ['base', 'background', 'class', 'consumable', 'container', 'equipment', 'facility', 'feat', 'loot', 'race', 'spell', 'subclass', 'tool', 'weapon'],
    ActiveEffect: ['base'], ActorDelta: ['base'],
  },
  model: {
    Actor: types(['base', 'character', 'npc', 'vehicle', 'group', 'encounter']),
    Item: types(['base', 'background', 'class', 'consumable', 'container', 'equipment', 'facility', 'feat', 'loot', 'race', 'spell', 'subclass', 'tool', 'weapon']),
    ActiveEffect: types(['base']), ActorDelta: types(['base']),
  },
};

// --- 1. Core document schema ---------------------------------------------------
try {
  new common.documents.BaseActor(structuredClone(actor), { strict: true });
  console.log('OK   core Actor document');
} catch (e) {
  failed = true;
  console.log('FAIL core Actor document\n', e.message);
}

// --- 2. dnd5e system data ------------------------------------------------------
// dnd5e's module also defines client-only classes, so give it stand-ins.
globalThis.foundry = wrap(common, 'foundry');
globalThis.window = globalThis;
for (const k of ['Hooks', 'ui', 'canvas', 'Handlebars', 'PIXI', 'Roll', 'ChatMessage', 'Item', 'Actor', 'TextEditor', 'Dialog',
  'Application', 'FormApplication', 'DocumentSheet', 'ActorSheet', 'ItemSheet', 'renderTemplate', 'loadTemplates', 'fromUuid',
  'fromUuidSync', 'getDocumentClass', '$', 'jQuery', 'Token', 'TokenDocument', 'ActiveEffect', 'HTMLElement', 'customElements',
  'document', 'CustomEvent', 'Event', 'EventTarget', 'DOMParser', 'navigator', 'localStorage', 'sessionStorage']) {
  if (!(k in globalThis)) globalThis[k] = stub(k);
}

const dnd5e = await import(dnd5ePath);
CONFIG.DND5E = dnd5e.DND5E;
game.settings = { get: () => 'modern' };
globalThis.dnd5e = { ...dnd5e, settings: { rulesVersion: 'modern' } };
const dm = dnd5e.dataModels;
const models = {
  class: dm.item.ClassData, subclass: dm.item.SubclassData, race: dm.item.RaceData, background: dm.item.BackgroundData,
  feat: dm.item.FeatData, spell: dm.item.SpellData, weapon: dm.item.WeaponData, equipment: dm.item.EquipmentData,
  loot: dm.item.LootData, tool: dm.item.ToolData, consumable: dm.item.ConsumableData,
};
function check(label, Cls, data) {
  try {
    new Cls(structuredClone(data), { strict: true });
  } catch (e) {
    failed = true;
    console.log(`FAIL ${label}\n`, e.message);
  }
}
check('dnd5e character data', dm.actor.CharacterData, actor.system);
for (const it of actor.items) check(`dnd5e ${it.type} "${it.name}"`, models[it.type], it.system);
console.log(failed ? 'Problems found.' : `OK   dnd5e data for the actor and ${actor.items.length} items`);
process.exit(failed ? 1 : 0);
