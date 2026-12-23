# Third Person Equipment Redux
Update and partial rewrite of grasman's [Third Person Equipment Mod](https://github.com/Vermintide-Mod-Framework/Grasmann-Mods/tree/master/third_person_equipment) for Vermintide 2.

Description :
Shows your equipment on your character.
Melee- and ranged weapon as well as tomes, grims, potions, bombs, heal items and equipped trinket are visible on yourself, bots and teammates.
Display of Pick-up-items optional. Toggle anytime via mod-menu.


Original idea and code by grasmann, update, partial rewrite and new functionality by dalo_kraff and kunigundeh.

### To do:
- [x] More emotes mod (ScakicPL) -compatibility (filter for emote-name-string and set visibility false for wielded weapon accordingly) (Remember: remove 'emote' from special states-list for showcase/release/use, keep it in for placement-adjusting!!!)
- [x] Implement User-choice for showing pick-up items (filter for slots based on mod-menu-setting)
- [x] Implement exception for dual-shield-visibility (grailknight, warrior-priest)
- [x] Implement same weapon handling for slayer, grailknight, warrior-priest(?)
- [x] Implement handling for javelins (visible right-hand-/ammo-unit)
- [x] implement engi minigun
- [x] implement User-Presets
- [ ] implement double-shields equipped and general logic for equipping same melee weapon
- [ ] Implement support for Chaos Wastes-potions
- [ ] Do repass of previously completed for new skins

### Bug-Tracker:
- [x] Glowing illusions always showing standard blue when unwielded
- [x] Picking up a torch first only shows already shown weapon on back, on discarding the torch, it breaks 3rdp-display completely for other players in multiplayer. Self works fine again. Fix so both weapons are shown while weilding torch, fix breaking remote visibility.
- [ ] Bot-3rdp-inventory not spawning after player leaves and gets replaced by bot
- [x] Multiplayer-lobby: players see both other players' weapons permanently after first wielding-switch. Works fine upon joining or hero-change. (fixed in branch: [visibility_fixes_test](https://github.com/kunigundeh/3rd-p-Equipment/tree/visibility_fixes_test) by reworking so it computes visibility on every wield instead of saving and toggling, which could become stale.) ~~Still needs rework for armed emotes: currently showing correctly for other players, but shows all weapons permanently for self~~ (nvm I'm dumb and forgot to disable emote as special_state)



 
### Placements to do: (second pass needed once everything's done)

(new carneval-cosmetics not yet implemented)
- Saltzpyre
- [x] Witch Hunter Captain
- [x] Bounty Hunter
- [x] Zealot
- [ ] Warrior Priest - in progress (kunigundeh)
- Kruber
- [x] Mercenary 
- [x] Huntsman
- [x] Footknight
- [x] Grail Knight
- Bardin
- [x] Ranger Veteran
- [x] Ironbreaker
- [x] Slayer
- [x] Engineer
- Kerillian
- [x] Waystalker
- [ ] Handmaiden - in progress (kunigundeh)
- [ ] Shade
- [ ] Sister of the Thorns
- Sienna
- [x] Battle Wizard
- [ ] Pyromancer
- [ ] Unchained
- [ ] Necromancer (Hypetrain wooh, yeah...)   

- [ ] final second pass
