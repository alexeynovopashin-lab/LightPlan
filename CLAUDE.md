# native — Light Plan in Swift

**Reply to Alexey in Russian.** This file is English (tokens). Workspace rules
(`ws:CLAUDE.md`) apply; this file adds to them.

## Where things are

- **Read first, after `git log`:** `light_plan:Light_Plan/docs/NEXT_SESSION.md` —
  what runs now, what the roadmap chat decided for upcoming iterations, open
  threads. Short; the roadmap chat rewrites it after every iteration report.
- Architecture: `light_plan:Light_Plan/docs/17_NATIVE_ARCHITECTURE.md`.
  Plan by iterations: `light_plan:Light_Plan/SWIFT_MIGRATION_PLAN.md` — do only
  the iteration you were asked for; every iteration ends with a commit named in
  its «Checkpoint».
- Product decisions: `light_plan:Light_Plan/DECISIONS.md` (append-only; native
  decisions go there too). The web PWA in `light_plan:Light_Plan/` is the
  parity reference; don't edit it from here.
- Git: remote `origin` = `git@github.com:alexeynovopashin-lab/LightPlan.git`,
  **public**, created by Alexey 2026-09-20. It is a different repo from the
  web's `Light-Plan` — the two histories stay separate on purpose. Push after
  each iteration's checkpoint; no secrets in this tree, keep it that way.
- **Session size.** Every reply re-reads the whole context, so cost grows
  faster than length (19б: 650–670K, compact, +400K ≈ 25 % of the weekly
  limit). Near **300K** write an interim result into the plan («сделано /
  осталось / где остановился») and `SESSIONS_CHAT.md`, then tell Alexey to
  continue in a fresh chat — don't grow to 600K, don't re-compact. Compare
  shots by `make shots` numbers; put an image into context only where the
  numbers disagree. Measured iterations record the weekly % before/after and
  peak context (`get_usage`).
- **Hand over only committed work** (Alexey, 2026-09-24). An iteration works
  in its own worktree (`.claude/worktrees/<task>`, branch `wt/<task>`), never
  uncommitted in the main folder. Before handing over, commit the work in
  progress to that branch (`wip:` title, tests may be red — say so in the
  body); the next chat continues the branch. Merge into `main` at the
  checkpoint only. Two iterations in parallel each keep their own branch.

## Layout and rules

- `App-iOS/`, `App-macOS/` — thin targets, synchronized folders: a new file
  there needs no pbxproj edit. `Packages/LightPlan{Core,Domain,Timeline,Data,UI}`
  — SPM packages. `Config/*.xcconfig` — **all build settings live here**, not in
  the pbxproj or Xcode's settings UI. `Spikes/`, `Tools/`.
- Layers: `Core ← Domain ← Data`, `Core ← Timeline`, `UI` depends on all.
  Core/Domain/Timeline import only Foundation. SwiftPM enforces the direction
  between packages, but NOT system frameworks (`import SwiftUI` compiles in
  Core — measured). `Tools/check_boundaries.sh` enforces them; it runs as a
  build phase of both apps. Rules are in its two functions.
  Drawn glass shine (`glassShine`) is allowed outside `Timebar/` only in `Screens/Planner/PlannerMonthView.swift` (month plate; Alexey, DECISIONS 03.10), held by `Tools/check_glass.sh`.
- Shared functions (Alexey 06.11: «проекты должны знать, что у них есть свой "магазин функций"»): ready shared parts come from the core catalog `event_os:15_Core_Modules.md`; a new function other apps could use is proposed to the core through the hub (`platform_hub/hub.sh new lightplan eventos "…"`) before it is written inside Light Plan.
- Structure changes to `LightPlan.xcodeproj` (targets, phases, package refs):
  propose in text, Alexey does them in Xcode. Never read the pbxproj in full.
- Devices: first priority is regular iPhones, 14 through 17 Pro Max, portrait
  (`TARGETED_DEVICE_FAMILY = 1`). Landscape versions for iPadOS and iPhone Duo
  come later: Alexey has no real iPad or Duo and no mockups exist; his hint is
  the landscape iOS Calendar (day timeline left, event card right). Duo also
  waits for the next stable Xcode. Start neither, don't guess their sizes
  (Alexey, 2026-09-19; DECISIONS «Устройства…»).
- **Screen layers close by edge swipe (28з).** A new layer over the tabs (anything with a «Назад»/✕ that is not
  system navigation) needs one line: `.edgeBack(app, z: BackZ.<name>) { <plain state change, no animation> }`
  next to its `.zIndex` (heights live in `BackZ`, `App/EdgeBack.swift`). One `UIScreenEdgePanGestureRecognizer`
  on the window (`EdgeBackHost`) moves the top registered layer; sheets, alerts and full-screen photo viewers
  (`edgeBackBlocked`) refuse it. Settings' `NavigationStack` keeps the system gesture — don't register it.
  Measure with `-LPEdgeBackLog <file>` (Debug): begin / end dx v / closed / `gate no` lines, and per gesture one
  `meter` line (CADisplayLink frames missed / p95 + main-thread CPU ms per frame + `body` re-evaluations, `App/EdgeBackMeter.swift`).
  `node Tools/edge_back_bench.js --app <.app>` drives all 18 layer screens without a finger (table: frames, missed, p95, CPU);
  `--shade` compares a layer at rest with its first gesture frame pixel by pixel. **In the simulator trust CPU ms, not frame
  intervals**: ~60 % of a late frame there is the main thread sleeping on the sim's renderer (`wait_image_queue`).
  Layer shadow is a 20 pt gradient strip left of the edge (`EdgeShade`), never `.shadow` on the content (that shades every
  child). Only the visible tab moves under a layer (`.edgeBackBase(app, .tabs, shown:)`): moving all four cost ~9 ms/frame.
- **Who took a touch (29.4).** `-LPMapGestureLog <file>` (Debug, `App/TouchWitness.swift`): a passive recognizer on the
  window writes one line per touch — where the fingers landed (view), which recognizers began/ended, which stayed quiet,
  and the «Карта» state before/after (zoom, centre, bare, fold, name bar, rotor). Drive it with `touch_path` /
  `touch2_path` one call at a time (calls sent together overlap). Anything hit-testable drawn over the map canvas eats
  pan and pinch that start on it: taps on map things come from the canvas (`onTap`) and are hit-tested in code
  (`MapSpots.hit`, `MapInstrumentView.bodyAt`).
- **One sky time for AR (29.8в.21).** Every AR layer (Sun `SunTrack`, Moon `MoonTrack`/`MoonSample(time: .iau)`, planets, stars,
  constellations, Milky Way band/core/frame) goes through `SkyFrame` (`Sky/SiderealTime.swift`): IAU sidereal time, J2000 catalog
  points precessed to the date (`horizontal(j2000:)`), Sun/Moon/planets already of date (`horizontal(ofDate:)`). Sun and Moon use
  `Sky/SunMoonTheory.swift` (Meeus ch. 25 / 47), ≤ 0.02° vs Horizons. The AR Moon is topocentric (29.8в.23: `horizontal(ofDate:distanceKm:)`, Meeus ch. 40 parallax up to 0.95°, ≤ 0.013° vs Horizons topocentric); Sun and planets take no parallax (< 9″). `Sky.horizontal`, `SolarDay`, and `MoonSample`/`MilkyWay.corePosition`
  with the default `time: .web` keep the web's numbers for parity (Map instrument sky, dome constellations, Moon on the Light screen).
  A new AR layer must not call `Sky.horizontal`. Reference: `python3 Tools/sky_time_ref.py` → `Fixtures/sky_time_horizons.json`, read by `SkyTimeTests`.
- **Three modes (30г.3).** `AppMode` (`simple|pro|astro`, `LightPlanData/Settings/AppMode.swift`) is the one place that knows how the mode is stored and read; `AppSettings.mode` holds it,
  `AppSettings.pro` is read-only (`mode.webPro`, on in Pro and Astro) and is what the screens still read: Pro looks like Astro until 30г.5–7. File: key `appMode` + the web's flag `pro`, written together by `AppMode.write`.
  Read (`AppMode.read`): key → phone memory (`DeviceAppModeMemory`, UserDefaults) → flag (`pro` = Astro, none = Simple). The web drops the key on re-save (`saveAll` writes only its own keys), so memory keeps the choice; cost: a web-saved file on a new phone gives Astro. Memory is written on start too.
  Tests and shots use `InMemoryAppModeMemory` (the default of `AppModel.init`), only `live()` takes the device one, so a seed file decides the mode there. Sky only on tapping Astro. Words: `set.modePro` = «Про» via `lang_fixes.json`; `set.modeAstro`, `set.modeNote.<mode>` in `lang_native.json`. `make shots` modes `simple,pro,astro`; `mode.simple/pro/astro/note` are out of the web pair on purpose.
- **Five Astro switches (30г.4).** `AstroSwitches` (`LightPlanData/Settings/AstroSwitches.swift`: moon, stars, azimuths, terms, milkyWay) in `AppSettings.astro`, stored like the mode:
  file key `astroOff` (the switched-off names, always written) → `AppModeMemory.astro` (UserDefaults `lightplan.native.app.astroOff`) → all on. Nothing stored = all five on (first entry into
  Astro, old Astro data). **Screens ask `AppSettings.sees(.x)`** (Astro and switch on), never the switch alone. Rows `AstroSwitchRows` right under the mode choice, Astro only;
  only `.terms` works (`AstroSwitchRows.working`), the other four are disabled and the note `set.astro.waiting` says so — 30г.5–7 add them to `working`. Terms off (and in
  Simple/Pro): dome word `LightTelemetry.phaseKey` — astro twilight → `sun.deepDusk.label` (the web's «Глубокие сумерки»), astro night → `sun.night.label` «Ночь»
  (`lang_native.json`); «Сумерки» group of «Подробно», the map's `map.twilight` row and «Астрономическая ночь» in the Milky Way group are gone. Card «ниже −18°» got plain words in 30г.10.
  AR notes under the layers (30г.10, `SunARNoteLook` in `SunARSkyNotes.swift`, built in `SunARScreen` from `app.light`): no «Азимуты» → no sun degrees («днём не видно», «сумерки»), no «Термины» → the dome's plain word for that sun (`phaseKey(_:terms: false)`, −6…−18° = «глубокие сумерки»). The moon stays in the Milky Way notes (AR «Луна N % освещена», map `map.moonGlare`, `mpro.moonNow`) at any switch: there it is the reason (Alexey, DECISIONS 11.11). Tests `SunARNoteSwitchTests`. The card route's word needs nothing: `pointLightCode` names only «excellent» light (golden, dawn, sunset,
  blue), never astro twilight or night. Shots: `--modes astro~terms` = Astro with terms off.
- **Azimuths switch (30г.5).** `AstroSwitchRows.working` = azimuths + terms. Degrees of direction and altitude (sun, moon, core) only when `AppSettings.sees(.azimuths)`;
  AppModel copies it to `LightScreenModel.azimuths`, and «Карта» and AR read it from there. Off (Simple, Pro, Astro without it): «Свет» «Подробно» — no azimuth/altitude rows
  (sun and moon), rise/noon/set show time only, shadow length stays; «Карта» — no «Свет идёт с», «Высота солнца», «Тень» in the fold, moon row in its Simple form,
  «Подробно» keeps only shadow length of «Солнце в этот момент», no «Азимуты дня», no core azimuth/altitude; compass ring without 30°…330°, no chip on tap *and* on
  timebar drag (`MapInstrument.Input.azimuths`); AR — no heading chip, no «Азимут · Высота» line, edge pointers without the «N° · +M°» plate (the arrow stays; layout reserves
  only the circle), core rise/set «ядро восходит 22:40» (`ar.coreRisesAt/SetsAt`). Every AR degree caption comes from `SunARDegrees`. Kept: golden/blue hour side letters,
  lat/lon, core window altitudes (`mpro.maxDay`, `mpro.workAlt`) and «Луна сейчас» in the Milky Way group. Shots: `--modes astro~azimuths`; `Tools/shots/ar.js --mode pro|astro|astro~azimuths`
  (without it the seed is Simple: no degrees); `ar_contrast.py` shoots Astro so the heading chip is measured.
- **Moon switch (30г.6).** `AstroSwitchRows.working` = moon + azimuths + terms. The Moon is seen only when `AppSettings.sees(.moon)`; AppModel copies it to
  `LightScreenModel.moon`, the rest asks `AppModel+AstroSky.swift` (`seesMoon`, `mapLayersShown`, `mapLayerKeys`, `arSkyLayers`, `shownWishes`, `wishTiles`). Off (Simple, Pro,
  Astro without it): no «Солнце или луна» on the dome (`DomeView(swap:)`), dome/«Подробно»/ribbon stay on the sun (`moonMode` = person's pick × switch, the pick is kept);
  «Карта» — no moon layer drawn and no «Луна» in the layers menu, no `map.moon` row, no eclipse row / «Ближайшее затмение» group (`MapSummary.build(moon:)`); AR — moon layer
  not drawn, no row in «Слои», no dot, no edge arrow (`SunARModel.allowed`, `moonShown`; the «Слои» button needs one allowed layer — `layersButtonShown`); card — no moon lines,
  no «Ожидалась луна»; form — 8 wish tiles, no moon words in «замысел против прогноза», «Неважно» lit when no *shown* wish and it keeps the hidden «Луна».
  **Nothing is written:** the moon wish, the map layer key and the AR device flag stay as they were and come back with the switch. Not here (30г.7): moon rows inside the Milky Way
  group (`map.moonGlare`, `mpro.moonNow`), the AR Milky Way eye note. Shots: `--modes astro~moon`, `--dome-moon`, `--cards moon --rec-mode <m>`,
  `--forms portrait --rec-mode <m>`; `Tools/shots/ar.js --mode astro` (without it the seed is Simple: no moon).
- **Stars night after midnight (31.8, Alexey 19.11 «А, с подсветкой»).** Night D = evening D + morning D+1 (`StarNightHours`, 31.6в). When D's
  darkness starts only after midnight (Kyiv 23–28.05/15–22.07, Tomsk 27.04–2.05/10–16.08), `LightGoal.of(.stars, sun:, night:)` gives the window past 1440
  and the form's proposal moves to D+1 (`EventForm.moveStart` normalises minutes outside 0..<1440 into the date) with the date capsule lit (`dateShifted`);
  `nightOf` keeps the chosen date, `lightDay` is whose light/night the form follows (time facts, `wishSky` darkness/moon/clouds, draft key `night`).
  The person touching date or time clears it; dropping «Звёзды» returns to the chosen date. Card «Ожидались звёзды»: shoot hours off the darkness →
  `card.starsMissedShoot` «Прогноз на время съёмки». **Rule time is remembered (Alexey 19.11 «Б»):** a saved «Звёзды» shoot whose time the form's rule
  set carries `Session.ruleNight` (key `ruleNight` `{n,d,m}` = night, day, start); `nightByRule` is valid only while day and start are unchanged, and then
  the card and a reopened form judge that whole night (clouds, darkness, moon) like the form did. The person touching the time drops it (`setStart`);
  the web drops it on re-save → shoot hours again; a broken mark decodes as nil. Time ask past midnight names the date: `time.moveQDay`.
  Tests `StarsAfterMidnightTests` + `RuleNightRecordTests` (Domain), `StarsRest8Tests` (UI).
- **Form «Луна» by the shoot time (30г.12, Alexey 12.11 «А сейчас»).** `WishCheck` `.moon` reads `WishSky.shootMoon` (`ShootMoon`, Domain
  `Rules/FormRoute.swift`), built by `AppModel.shootMoon(_:)` from the card's own answer `moonAnswer` (`NightLight.moon`) on the unsaved
  form record: moon not up during the shoot → plate `wc.moonAwayT` + the card's words (`moonWords`: `light.missMoon` / `light.moonNone`);
  up → «почти новая» only at night (sun < −6° at that minute, `ShootMoon.nightBelow`) under 25 %, by day and in twilight only under 3 %
  (`unseenBelow`, executor's threshold); clouds after. No time → the web rule (phase at 22:00). Tests `ShootMoonTests`,
  `MoonSwitchTests.formSaysTheMoonIsNotUpDuringTheShoot` / `thinCrescentIsASubjectByDayAndAWarningAtNight`. Shots: `pair.js --screens planner --forms portrait
  --only-forms 1 --rec-mode astro --form-day 2027-06-18 --form-start 1260 --form-wish moon` (`--form-start` = minutes of the day).
- **Stars and Milky Way switches (30г.7).** `AstroSwitchRows.working` = all five; the note `set.astro.waiting` is gone (the inventory sketch has none: the
  chapters follow the five rows). Rule `AppModel+AstroSky.swift`: `seesStars`, `seesMilkyWay`; AR layers by `SunARSkyLayer.astroSwitch` (stars, constellations,
  planets → «Звёзды»; Milky Way → «Млечный Путь»), wishes by `AppModel.astroSwitch(of:)` (moon, stars). Off (Simple, Pro, Astro without it): **«Звёзды»** —
  no sky animation on tapping «Астро» and no stars on its button (`SettingsView`); the moon in that sky only with «Луна» (`AppModel.astroSkyScene`, 30г.10), no AR rows/drawing of stars, constellations, planets (`SunARModel.starsShown`
  …), card: no Milky Way window line incl. the white-night line «Млечного Пути не будет видно. Недостаточно темно.» (`light.starsNoDark`, Alexey's words 11.11, 30г.10; `cardStars`), no «Ожидались звёзды», form: no tile (7 of 9 in Simple/Pro), no
  «Звёзды днём» ask and no silent shift (`formTimeFacts` takes `shownWishes`), no star words in «замысел против прогноза»; **«Млечный Путь»** — no map layer, no
  layers-menu row, no night canvas, no fold rows and no «Подробно» group (with its core altitudes and moon rows; `MapScreenView.summary` reads
  `mapLayersShown.mw`), no AR band/core/«Как в тёмном месте». The AR «Слои» button exists while any of moon/stars/Milky Way is seen — none in Simple and Pro.
  Dome stars (№ 57) stay in every mode. **Nothing is written** on switching off or on entering Astro: the stars wish, `mapLayers.mw`, AR device flags stay.
  **Form plate = card line (30г.11, Alexey 12.11):** the «Звёзды» plate names every reason at once in the card's words — title `light.noStars.head`, text
  `light.noStars.why` (`AppModel.noStarsWords`; the card joins the same two by `light.noStars.line`); order lives only in `StarsBlock.ordered`. The form's own
  conditions (web `wishCheck`, app place): white night → `по прогнозу {sky}` (`.clouds`, not clear sky) → moon level 2 → city; it does not judge the core.
  `moonDim` (level 1) stays its own web plate, only when nothing else fired. Shots: `pair.js --forms portrait --rec-mode astro --form-wish stars --form-day <d>`.
- **Switch on → its layers on (30г.7а, Alexey's answer 4, 05.11).** Only an off→on flip of a switch (`AppModel.update` → `showLayers(turnedOn:)`,
  `AppModel+AstroSky.swift`) turns its layers on: «Луна» → map `moon` + AR moon; «Звёзды» → AR stars, constellations, planets; «Млечный Путь» →
  map `mw` + AR Milky Way (`mapLayerKeys(of:)`, `SunARSkyLayer.astroSwitch`). Off, entering Astro, «Термины»/«Азимуты» touch nothing; a layer
  removed in a menu stays removed until the next flip. «Как в тёмном месте» is a way of showing, not a layer — untouched. AR flags live in
  `AppModel.arBodies` (`DeviceBodiesSettings` in `live()`, `MemoryBodiesSettings` in tests, a copy of the launch-arg flags in shots); the AR
  screen takes them from there (`SunARScreen.model(app:target:source:)`). **First entry into Astro counts as turning on every switch that is on**
  (inventory, question 4, variant A: the AR sky is full at once): map moon + Milky Way, all five AR layers. Marker `AppModeMemory.astroEntered`
  (UserDefaults `lightplan.native.app.astroEntered`, phone only); set without touching layers at launch for anyone already in Astro (mode key, old
  `pro` flag, last launch's mode, any switch off) — they keep their layers. Re-entry from Pro/Simple touches nothing. Tests `AstroLayerOnTests`;
  shots `-LPShotAstroOn <switch>` (Debug: flips it off→on after launch), `-LPShotEnterAstro 1` (taps «Астро» after launch).
  Shots: `--cards stars --rec-mode <m>`, `--screens map --only-spoiler` (map «Подробно»), `--modes astro~stars,astro~milkyWay`; `Tools/shots/ar.js --mode
  astro|pro|astro~stars|astro~milkyWay` (nodes of a hidden layer and a «Слои» button without layers are violations).
- **Simple settings are one sheet (30г.8, Alexey's answer 5, 05.11).** `SettingsView.root(mode)`: Simple → `.sheet` (`SimpleSettingsSheet`,
  `Screens/Settings/SimpleSettingsSheet.swift`), Pro/Astro → `.chapters` (13 chapters as before; Astro adds `AstroSwitchRows`). Mode choice + note stay on top
  in every mode. Sheet = `SimpleSheet.items`, each with its inventory rows (`docs/30g2_modes_table.md` § A, column «Просто», branch `wt/30g-2-modes-recalc`):
  city, theme, reminder, Calendar mirror (+ «Куда класть», no «Другие календари»: `CalendarMirrorSection.Look.sheet`), units, currency in place; rows Клиенты,
  Контакты, Плейлисты (chapter), Корзина, О приложении (chapter). No plain notes under them, as on the sketch; a note that asks for an action (notification
  or calendar access) stays (`ShootReminderSection(quiet:)`, shared with «Оповещения»). **Values never depend on the mode (answer 2):** sheet and chapters
  bind the same fields (`SimpleSheet.binding`, `remind`), a value set in Pro keeps working in Simple and back. A new setting goes to Simple only if the
  inventory says so. Shots: `-LPShotChapter end` scrolls the root to its end; in `pair.js` the Simple root has no web pair (web has chapters).
- **Simple outside Settings (30г.9, Alexey's answers 2–3, 05.11).** One rule `ModeLook` (`LightPlanData/Settings/ModeLook.swift`, `AppSettings.look`; Light/Map read
  the copy `LightScreenModel.look`): dome sky in every mode (№ 55), no day ribbon in Simple (№ 68, 87), and Simple has no map layers button/menu (№ 71), no card
  «Настроить карточку» (№ 131–134; switching to Simple closes an open tuning), no form gear «Мои жанры» (№ 150–151; the genre row keeps its 37 pt), no
  «Самоочистка» row in a moodboard bin (№ 179). **Nothing is written or reset** (answer 2): card layout, genre list, bin term stay as stored and keep working.
  Only exception: in Simple the map's sun, compass and «Мои места» are always on (`alwaysOnMapLayers` → `mapLayersShown`), the stored choice is kept for Pro.
  Ghost calendars (№ 128) need nothing: their question comes only from the «Другие календари» toggle, which the Simple sheet has not. Tests `ModeLookTests`,
  `SimpleSubmenusTests`; the view `if`s are held by shots (the nodes `map.layersBtn`, `card.tune`… are absent in Simple).
- **Dawn equals sunset (31.5, Alexey 18.11 «закаты и рассветы равнозначны»).** `WeatherDay` carries the dawn pair: `sunrise` (score), `dawnLayers`,
  `dawnPrecip`, `dawnQuality` — the same formula and the same ±2 h windows (31.2/31.4) around the sunrise hour. One rule picks the event of a minute:
  `SkyEvent.at(t, sun:)` (Core `Light/SkyEvent.swift`) — dawn until the morning golden hour ends (`goldenA`; no +6° that day → solar noon), then the
  sunset of the same day; polar day/night → `nil`. «Свет»: score word at the active arc base (rise side is a button too, `jumpToSunrise`), row
  `tele.golden` = «Рассвет · ср 18 ноя  09:05 · золотой 08:38–10:12» (`goldenLabel`), dome palette `model.skyPalette`, «Подробно» has «Прогноз рассвета»
  and «Прогноз заката», the top one first. Form wish «Рассвет» = dawn score < 50 (`wc.dullSunrise*`) / dawn sky; card «Ожидался …» judges a shoot
  starting before the morning golden end by the dawn sky (`AppModel.shootsAtDawn`); widget dawn word reads `Rating.dawnQuality`.
  **31.5б (Alexey 18.11 «Да, все «б»»):** day sign/colour (Light ribbon/drum `TimebarState.weatherSignName`, planner week rows and month via
  `PlannerFacts.daySky`) = `SkyEvent.ofDay(nowMinute:)`: before 12:00 on the place's clock the dawn sky (`WeatherDay.quality(.dawn)`/`precip(.dawn)`),
  after it the sunset sky, all days at once; the month day line keeps the sunset score colour on the sunset time. «Прогноз сменился» (`cardSkySnap`):
  a dawn shoot snaps dawn sky + dawn score (same `wxSeen` format, `sc` = the shoot's event score; words `wxs.dawnScoreW/M`), one extra alert on
  the switch is accepted. Medium widget `BraunIdle.ratedEvent` picks dawn/sunset by `DayLight.event(at:)` = `SkyEvent.pick` (the Light rule on
  moments; no +6° → dawn until `DayLight.noon`, the timeline wakes at `morningEnd`); after sunset it still rates tomorrow's dawn (30.10, unlike Light).
  Large feet and small hills show both scores, no highlight. **31.5в (Alexey 18.11, variant «А»):** caption under each arc base — the side of
  `t.event` 12 pt, the other 10 pt (`LightScreenView.baseCaptionSize`, ratio 1.2; flat view: the word stands only on the main side, 11 pt);
  `fixedSize`, no `minimumScaleFactor` (inside the Button the old caption got 3 pt less height and shrank to 0.8: «рассвет» 117 px vs 143 px
  outside it); the line keeps the 12 pt height, size change animates 0.2 s. Nodes `edge.cap.rise|set`, `edge.word.rise|set`. Tests `DawnEqualCoreTests`, `DawnEqualTests`, `DawnEqualDomainTests`, `DawnDaySignTests`,
  `DawnWidgetNoonTests`, `DawnCaptionSizeTests`.
- **Dawn in widgets and planner (31.7, Alexey 19.11 «по твоим советам, но только в бету»: sketch `light_plan:Light_Plan/docs/dawn_31_7_sketch_2026-11-19.html`, А/А).**
  `DayLight.morningGolden` (= `blueA`, −4° rising; the morning golden hour is `morningGolden…goldenEnd`), `goldenStart(_:)`, `goldenNow(at:)` (= `SkyEvent.pick`).
  «Three days ahead» (`BraunIdle.sunsetRows`, `SunsetAhead.sunrise`, row `riseTime`/`riseScore`; sky word only when both scores are missing): medium = day · ↑ score · ↓ score
  (no times), big = day · ↑ time bar score · ↓ time bar score (sunset-hour clouds left the row; bars go first when 12-hour clocks do not fit 278 pt — `BraunSunsetRow.bars`),
  small window = three columns of 47 pt with «48 · 72» 11 pt (the ☀︎ cell is gone: the pair did not fit 38 pt); the red flag became the gold ↑/↓ sign 21 pt over the best of six inside the window (`SmallSky.Best`, tie → earlier; `Pairs.mark` keeps it 1.5 pt off the column line, the day word moves over the other number). «100 · 100» (49.2 pt at 11) is the only pair that does not fit: that column alone goes down to 10.5 → 10 pt (`Pairs.layout`, floor `minSize`; orchestrator 19.11, option 4), the others stay 11.
  One golden time: medium «◐» = `BraunIdle.golden` (after sunset tomorrow's morning, 30.10), big feet = `BigWidget.golden` (today's sunset after sunset — big stays on today),
  light drum has both golden hours by time. Lock circle = `WidgetFrame.nextGolden` (nearest morning/evening, minute entries all day). Shoots: `Shoot.wantsSunrise` (written only
  when true) → `ShootFrame.golden` morning (until sunrise; both wishes → by start, `goldenEvent`), Live Activity gold point for each wished golden inside the shoot.
  Planner: month row golden length by `SkyEvent.ofDay` (`goldenMinutes(_:_:)`), sunrise coloured by the dawn score (`scoreColor`), free day «золотой час 08:40–10:14 · 15:57–17:31»
  (`freeLine`); week busy «↑ 09:07 · ↓ 17:04», free «золотой час 08:40 · 15:57» (`freeGolden`), open day «Золотой час утром / вечером». No new words. Tests `DawnWidgetsTests`, `DawnWidgetsViewTests`.
- **Arc clock follows time (31.9, Alexey 19.11 «Да, 31.9»).** `TimebarState.isLive`: on only by `jumpToNow` (launch, «↺», return after a
  background longer than `TimebarState.staleAfterBackground` = 15 min), off by any move of time (slider, dome, ribbon/drum shift, sunrise/sunset tap,
  `show(day:minute:)`). Live → `followNow()` sets the place's current minute (new day at midnight), no animation/haptics; `nowButtonVisible` is never
  on while live. Tick = `LiveClockHost` in `RootView` (`Timebar/LiveClock.swift`): one `Task` sleeping to the minute boundary, only while the scene is
  active and «Свет»/«Карта» is the tab. AR (own `TimebarState`): live when opened at «now» (`SunARModel.opensLive`: entry moment ≤ 15 min old) or after its «↺» glide
  (`jump(..., live: true)`); its 10 s loop sleeps to the minute boundary and calls `tick()`; no threshold haptic while live; `scenePhase` in `SunARScreen`.
  Tests `TimebarLiveClockTests`, `SunARLiveClockTests`.
- **Exact Sun on every screen (29.8в.25).** `SolarDay(date:place:)` (and `MilkyWayWindow`/`MoonVsStars(date:place:)`, `WeatherDay.buildDays(time: .iau)`,
  `AstroNight(time: .iau)`) default to `.iau`: the AR Sun (`Solar/ExactSun.swift`: Meeus ch. 25 + IAU sidereal time, 3 theory evaluations per day,
  parabola in between), ≤ 0.01° and ≤ 0.12 min vs Horizons (Tromsø polar edge ≤ 0.54 min), 11 µs per day. The bench init
  `SolarDay(date:latitude:longitude:utcOffsetHours:)` stays `.web` (NOAA port, bit-for-bit; parity tolerances 1e-6 min / 1e-9°). **The screens now
  show a Sun more exact than the web's — by design they no longer equal it** (web: up to 0.55° / 5 min / 23 min at Tromsø). Reference:
  `python3 Tools/sun_horizons_ref.py` → `Fixtures/sun_horizons.json`, read by `SolarDayExactTests`; a web-parity test that feeds a screen
  component passes `time: .web` (e.g. `MapSceneParityTests`). Not yet moved: Moon and planets on Light/Map/dome (`.web` sidereal time).
- **Light theme = palette Д in tokens (28к.4, Alexey 13.11 «палитра Д, по образцу, как есть»; before it was variant Б, 28к.3).** The designer's sample is ported
  LITERALLY — nothing is darkened toward contrast, numbers are shown to Alexey, the decision stays his. `Palette` light values: page `#E6E6E7` (`surface`), block `#F3F3F5` (`sheet`…, 1.125:1 on the page — that is the design;
  white rim 1.5 pt, light shadows stay off since 30з.2), orange `#F29230` for fills/glyphs (`brass`, `glyph`, `brassSoft`) and `#F09329` for text and lines (`brassInk`, `brassSoftInk`, `brassDark`, `sunSign`);
  black button `PlateTokens.blackFill` `#010101` with a WHITE glyph (orange on black read red — no orange on black anywhere, incl. the seg «Астро» stars and today's digit on the selected day);
  ink `#000000`, second ink `#5C5C62` (`ink3`), `onBrass` black. Tokens the sample does not set (fields, press, rails, hairlines) were moved from Б by the same offset from the page; table «было → стало» and the list
  of small orange text places: `docs/light_palette_d_2026-11/`. **Sky:** `DomeSky.dayLight` `#86BAEC → #DCEBF9`, `DomeSky.nightLight` `#0E1A3A → #1E2B4A` (white stars); the light sky no longer fades into the page at astro night
  (`LightScreenView.skyPresence` = 1 in light — this was the «white night»). `.stars` condition words («Звёздная ночь») use `ink3` in light (`LightScreenTheme.toneColor`; `moon` #A8BDD8 is 1.7:1 on the block).
  Settings «Астро» tap: black stars, no 0.42 veil in light (`AstroSkyView`). Known and accepted numbers: orange text 2.1:1 on the block, arc orange on day sky 1.9 (horizon) / 1.15 (top); `ink5`/`ink6` 4.38:1 and weekend ink on `bg` 4.31:1 on the new page.
  `brassDeep` (#8A5A18: weekend, warnings) was left brown on purpose. Tests `LightTokensTests`, `DomeSkyTests` (night stays navy, `skyPresence`), `AstroSkyLightTests` (renders the layer to pixels). Shots: `node Tools/shots/palette_d.js` (34 native frames) +
  `Tools/shots/palette_d.py diff|px|col|max|ratio` — dark must be 0 px different before/after any palette work (mask the Dynamic Island band: the simulator draws it or not at random).
- **Glass never takes a rotation (28п).** `.glassEffect` under `rotationEffect` (or `scaleEffect`) swells into the
  bounding rectangle of the whole layer at angles that are not multiples of 90° (measured: three spot plates → one
  ≈ 420 × 415 pt slab). On «Карта» the rotor is two halves with the same angle (canvas, veil, road / instrument)
  and the spots layer (pins, name plates, route numbers) sits between them, **not rotated**: each mark is placed at
  `MapSpots.screenTip` and stays upright. A new glass element near the rotor goes outside both halves.
  `node Tools/rotor.js --spots --bare --angles 0,45,…,33 --motion 4` measures plate size and place per angle (red on a swell).
- **Calendar mirror (30.1–4).** Shoots, meetings and blocks → the iPhone Calendar; since 30.4 time/place and hand-made events come back (see the 30.4 paragraph below). 30.1–3: one way (`LightPlanData/Calendar/`:
  `CalendarPlan` records → events, `CalendarMirror` actor reconciles, `EventKitCalendarStore` is the only EventKit user,
  `InMemoryCalendarStore` is the fake for tests/shots; UI side `AppModel+CalendarMirror`, Settings «Съёмки» →
  `CalendarMirrorSection`). **Full Calendar access, not write-only** — measured on iOS 26.5 (`Tools/calendar_probe/README.md`):
  write-only gives one virtual calendar, no `saveCalendar`, and a saved event cannot be found again to update or delete.
  Link record↔event = `lightplan://shoot/<id>` inside the event (truth) + a device-local hint in `UserDefaults`
  (`CalendarMirrorRecord`), never in the snapshot. Real EventKit check: `python3 Tools/calendar_sim.py --app <.app>`
  (the app walks `-LPCalendarProbe <file>`; `--selftest` checks the checker).
- **Calendar both ways (30.4).** Alexey: the calendar is personal → client phones + shoot notes go into the event (`CalendarNotes`: international
  phones, no money/docs). Back from the Calendar: **time and place of a shoot/meeting** (`CalendarPlan.applying`; not titles/notes — those snap back) and
  **events made by hand in the «Light Plan» calendar → draft shoots** (`Session.fromCalendar`, key `calTitle`; draft = `fromCalendar` + no genre + no client;
  `kind == .shoot`; planner shows «Черновик» via `PlannerWords`). Who moved, decided by `CalendarMirrorRecord.facts` (device-local fingerprint of time/place at the last
  meeting of both sides): event off the fingerprint, record on it → event wins; both moved → later `mt` / `lastModifiedDate` wins; no fingerprint → record wins. The mirror
  only *reports* (`Report.incoming`); `AppModel.takeCalendarIncoming` applies, stamps `mt`, flushes to disk, and only then `adopt`s the event (links it to the new record).
  All-day-event drafts, recurring and >24 h events are left alone. **Busy-time blocks come back too** (`applying(_:to: Block)`; all-day compared by days). A move
  accepted from the Calendar sets the same «Время сдвинуто в календаре: было → стало» mark as a finger drag (`DayDrag.commit(day:)`, now also keeps the old day in
  `DayMoved.day`; card plate + ✕); blocks keep `Block.movedFrom` (key `mvd`), shown as the third line of the day row and a plate in the block sheet (`blockMovedText`).
  **No «Фотосъёмка» genre code in data** (the web would show the raw code: `genreName` falls back to the code, no icon, not in pickers): a shoot with `genre == nil`
  is *labelled* «Фотосъёмка» (`PlannerWords`, key `genre.photoshoot`), rules are the web's empty-genre ones (people group, 7 days); `EventForm.genreUnset` keeps nil on save. Zones: `learnCalendarZones` asks the geocoder for unknown 0.5° cells before a pass
  (≤ 6 per pass, once per launch each), so Tomsk is +7 not the longitude estimate +6 once online. `-LPCalendarProbe` drives the whole thing on real EventKit
  (`calendar_sim.py`: hand move / rename / hand-added draft / reinstall / draft event deleted).
- **Other calendars as ghosts (30.5).** Events of the phone's other calendars (work, kids, matches) show on the day strip and the week
  (not the month) as dashed ink-coloured read-only blocks; tap on the day lane → info-only `GhostSheet` (no action; «Занять» was removed in 30.5c on Alexey's word). Week: rows expand
  inline («Ещё N ⌄» / «Свернуть ⌃», per day, memory only), no sheet; a day with ghosts is not labelled «свободно». Code: `LightPlanData/Calendar/GhostCalendars.swift` (policy, reader actor with cache, `GhostDay`, `GhostOverlap`), UI `Screens/Planner/PlannerGhosts.swift` (`GhostRail`, `GhostBlock`, all-day band, week rows, sheet),
  `App/AppModel+Ghosts.swift`. **Default is one constant:** `GhostPolicy.ghostCalendarsDefault = .allPersonal | .none` (shipped
  `.allPersonal`); the person's own ticks live apart (`GhostRecord.picks`, UserDefaults, not in the mirror record — mirror-off wipes
  that one) and beat either default. Personal = EKCalendarType local/calDAV/exchange; subscription + birthday are listed but off
  by default; «Light Plan» (by mirror id and by title) never listed. Google-account holiday calendars arrive as ordinary calDAV —
  the person unticks them. Ghosts live in `AppModel.ghostList` only (memory): never in `snapshot`, never written to the Calendar.
  Privacy: only title, time, place, calendar name are read (`Ghost.make`); no notes/attendees/URLs; titles are never logged.
  Declined invites (the phone owner's own attendee status, `GhostEvent.declined`) and cancelled events are not ghosts (30.5b); tentative/pending/
  accepted/no-invite show. The simulator calendar cannot represent attendee status (EKParticipant is not creatable) — covered by the fake store only.
  All calendar settings live in the Settings chapter «Календарь» (`SettingsView.Chapter.calendar`, right after «Съёмки»; `Chapter.parts` states its
  content: `CalendarMirrorSection` + dimmed `.ics` import) — 30.5d; «Съёмки» and «Данные» no longer hold them.
  Reading needs full access: «Другие календари» switch asks with a plain explanation first (`ghostAsk`), then the system prompt;
  denied earlier → row leads to iPhone Settings. Strip layout: ghosts get their own right rail ≤ 40 % of the lane after the 70 pt
  hour column, columns ≥ 56 pt (`GhostRail.capacity`: 2 on 393 pt, 1 on 320 pt); shoots narrow by the rail width **only on days with
  ghosts**; a cluster with more columns than fit collapses into one «+N» block. Form: soft amber note between the clash and weather
  notes (`formGhostWarning`, compares moments, not wall clocks). Real EventKit check: `calendar_sim.py` stages `ghost-*`
  (second calendars «Сын»/«Работа», recurring, all-day, night, change notification).
- **Forecast changed (30.6).** One rule, two channels, one memory: `WeatherWatch.pass` (Domain; web `wxAnnounce`) over the shoots
  `AppModel.weatherWatched()` returns; banner on launch (1.5 s) and return (≥ 30 min between network passes) via `NoticeQueue` (cap 2,
  «И ещё N») and `NoticeBanner`; local notification from `BGAppRefreshTask` (`WeatherRefreshTask`, id in `Config/Info-iOS.plist`, mode
  `fetch` — no entitlement, signs on the free team), one per shoot, `wxTold` written only for what the system accepted (`WeatherMemory`).
  The BG handler uses the same model as the screens (`AppModel.sharedLive`) — a second writer would overwrite `wxTold`. Simulator never
  wakes the task (`submit` fails; lldb `_simulateLaunchForTaskWithIdentifier` runs but calls nothing): Debug `-LPWxBgRun 1` runs the handler
  on going home instead; `-LPWxLog <file>` logs each pass, schedule result and delivered notifications. Seed a change by editing `wxSeen`
  in the sim's `light-plan.json`.
- **Private clients (К1).** `Snapshot.clients` (`Client`, `LightPlanDomain/Records/Client.swift`: `id` `c…`, `kind` couple/family/person, `people[]`, `mt`) +
  `Session.clientId`, same `light-plan.json`, same `persist()`; web does not know the section and drops it on re-save (the pass below rebuilds it). Glue by
  phone number lives in `ClientBook.bind` (Domain, rules of `docs/clients_reference.md` § 3): called by `saveForm` before repeat copies are made
  (`AppModel.bindClient`); the one-time pass over saved shoots is `AppModel.assembleClients` (`live()` on start, `Snapshot.clientsAssembled`; a shoot whose
  `clientId` points at a missing client is bound again). A client without a number is created but never glued by name. Genre → kind table in `ClientBook.kind(for:)`;
  org-only shoots, meetings, landscape/street make no client. Own number never becomes a client (`myKeys`). The screen is the layer `ClientsScreen`
  (`Screens/Org/`, z `BackZ.orgList`): tabs «Частные | Компании», «Компании» = the old `OrgListScreen` unchanged (node `org.list` kept for the web pair);
  `openOrgs()` opens that layer on «Компании», `openClients()` on «Частные». Settings chapter `Chapter.clients` (`opensLayer`) stands after «Календарь»; «Организации» left
  «Хранилище» (`Chapter.parts`). Check: `node Tools/shots/clients.js`
  (native only: tabs vs «Назад», fields 24, row 64, kinds add up to «Все»; К2 adds the card shots below).
- **Client card (К2).** A row of «Частные» opens `ClientCardScreen` (`Screens/Org/`, layer z `BackZ.clientCard`, state in `OrgState.clientCardId`,
  `AppModel+ClientCard.swift`); edits write at once, like the org card. Kind segment, people (name, phone with a call button), own links + links
  of the client's shoots, shoots and sums — **computed** (`ClientBook.shoots`/`line`/`shootLinks`), never stored. Rules in `ClientCard.swift` (Domain):
  `merge` (the open card stays, the picked one is poured in: its live and trashed shoots move, same number = one person, filled fields win, kind
  of the target; graves the source), `delete` (shoots stay, `clientId` dropped, as `OrgBook.detach`), `twins` («номер есть у клиента …» plate, § 3.4),
  `keeps`/`isBlank` (a blank client without shoots is not kept; «+ Клиент» is a draft until a word is written, like «+ Организация»). A phone changed in
  the card goes to the client's `telLog` on «Назад»/background (`commitClientTels`); `bind` checks the client's own archived number **before** «номер
  сменился», so re-saving an old shoot never rolls the card's number back. **Check mark (Поле-1 п.6):** after the first real write (`editClient` that changed data or turned a draft into a client, a merge, a contact fill — `OrgState.clientEdited`, reset on open)
  a ✓ stands top right (`clc.done`); tap = `doneClientCard()` = «Назад» + a 1.4 s «Сохранено» sign (`SavedSign`, over the layers; Debug `-LPSavedSignHold`). Edits still write at once; an edit that
  changes nothing or a blank draft shows no ✓. Shots: `-LPShotSheet clientcard -LPShotWay couple+msg+edited[+sign]`.
  Not here: birthdays, anniversary, «Поздравлять» (К6), messengers and
  «Пишем» (К4), entries from a shoot (К3). Shots: `clients.js` cases `card-couple|family|person|twin|pick|new` (`-LPShotSheet clientcard -LPShotWay …`).
- **Entries from a shoot (К3).** Card head (`CardHead`): a shoot whose `clientId` is in `snapshot.clients` gets a tappable name with a
  hanging «›» (overlay, symmetric padding — the name stays where the web pair `card.name` has it) → `openShootClient` opens
  `ClientCardScreen` over the shoot card, «Назад» (`OrgState.clientBackKey`); a shoot tapped there replaces the open card. Room next
  to the call button stays for the messenger (К4). Form: plate under the name (under both people for a couple), computed per render
  from `EventForm.session` by `ClientBook.hint` (Domain `Rules/ClientHint.swift`), writes nothing — a cancelled form leaves no client.
  **Matching = two of three (Alexey 23.10, К3б)**: first name, last name, phone, per person. Phone (live or `telLog`) + a shared name
  word with **the owner of that phone** (archived: the name in `telLog`) → linked at once («По номеру — …», no buttons; `ClientBook.linkedHits`, used by `bind`, `hint`, `twins`); two
  shared name words (first + last, any order, case/ё/initials ignored; in 3+ words one patronymic drops by position — 2nd word, else last, if …вич/…вна/…чна; a «-вич» surname stays; 2-word names keep both — `nameFactors`), phone absent or different →
  «Это …? N» + «Да» / «Другой»; one factor only → new client, so one phone may live in two clients (`phoneOwners` keeps all).
  Diminutives («Оля»/«Ольга») and nameless clients are not matched. The client the shoot already has or «Да» picked → «Это … · N» +
  «Другой». The answer is `EventForm.clientChoice` (not in the draft), applied by `ClientBook.applying` in `saveForm` before `bind`;
  phone + name still beats it. `bind` fills an empty phone of the same-named person instead of appending a second one — after
  «номер сменился», so a namesake never takes a changed number. Shots: `clients.js` cases `head-*`, `form-*` (`-LPShotSheet clienthead|clientform`).
- **Messengers (К4).** Per person `msg[]` (one per kind: telegram/vk/instagram/whatsapp/max) + `pref` (★); rules in `ClientReach` (Domain,
  `Rules/ClientReach.swift`): `parse` pulls the handle out of a pasted profile link (`vk.com/id123` → `id123`, `wa.me/7916…` → `+7916…`;
  MAX and foreign text stay as typed), `url` builds § 7.1 universal links (`t.me`, `vk.me`, `ig.me/m`, `wa.me`; empty Telegram/WhatsApp
  field = by the person's phone; MAX = its own web link), `primary` = ★ → first messenger → `sms:`; `writer` = `main` if reachable, else the
  first reachable. UI: `ReachButton` (`Screens/Org/`, `Menu` + `primaryAction`: tap opens, long press lists call/SMS/each messenger, per
  person) in the shoot header next to the number (`CardHead.contactRow`, `AppModel.shootReach`: client's plan, else SMS to the header number)
  and in the client card's phone row (`personReach`); card rows + «+ мессенджер» + «Пишем» segment (`AppModel+ClientReach.swift`). **Button glyph (Поле-1 п.5, Alexey 25.10: «значок выбранного мессенджера»):** `ReachButton` shows the glyph of `plan.primary.messenger`
  (`ReachItem.messenger`, set only for a messenger way) — Telegram plane, WhatsApp bubble+handset, VK square+«VK», Instagram, MAX bubble+«M» — one colour like every
  card glyph, **not brand colours**; SMS keeps `chat`. Drawn by hand in `Icons/MessengerGlyph.swift` (same string format and 24×24 canvas as `IconLibrary`, drawn by
  `Icon(messenger:)`): **outside `IconLibrary.generated.swift`, so `make icons` never erases them** (`glyphsLiveOutsideTheGeneratedLibrary` holds it); the web has none (frozen).
  Same `ClientReach.primary` as the stars, so a star, a removal or «Пишем» changes the glyph at once. Shots `clients.js` `head-msg`, `card-msg`, SMS in `head-couple|person`.
- **Debts stack (К5, Wallet-like — Alexey 23.10: «подобно стопкам Wallet», «перспектива не нужна»).** Rule `Debts` (Domain): work
  kind, genre with delivery or none, phase `.after` by the card's clock (manual end respected), «сдана» not pressed; the deadline never
  changes it; order oldest first. A tap in the calendar (month row, week row, day lane → `PlanMotion.openFromCalendar` →
  `openCardFromCalendar`) on a debt opens view 1: `cardStackMode = .debts`, no edges above the sheet (`CardStack.edges`), the other
  debts as `DebtPile` pinned at the bottom (`safeAreaInset`; ≤ 3 same-width plates + «Ещё несданных: N»). Pile tap → view 2
  `DebtsListScreen` (own layer `BackZ.debtsList` over the card, edge-back/✕ return to the card): every debt as a band (`PeekLabel`,
  step 52 of 74), oldest on top, no cap; band tap → that debt as view 1. Anything else opens the day stack, unchanged. The mode is
  set on open, so a card marked «сдана» stays open and is gone from pile/list once you move on; `closeCard` resets both. Shots:
  `clients.js --cases debts,debts-list,debts-few,debts-done` (20 debts via `LPShotWay many`).
- **Greetings (К6).** Birthday per person (`bd`, `Birthday`: day+month, year optional → age), couple anniversary = earliest wedding
  unless hand-edited (`annivManual`; cleared by hand stays cleared), «Поздравлять» per card (`greet`, turns on by itself when a date
  is first written by hand — `Greetings.turnsGreetOn`; К6б, Alexey's option 3: a wedding turns it on only when «Сохранить» links it to the client for the first time — `AppModel.greetNewWedding` in `saveForm`, never the one-time `assemble` pass, so past couples stay off and nothing re-evaluates on reinstall/cloud; no system prompt there, the card offers «разрешите уведомления»; `greetHand` = the toggle was touched by hand → no auto-on ever again). Rules: `LightPlanDomain/Rules/Greetings.swift`
  (`days`: one `Day` per date with all occasions, 29 Feb → 28 Feb, nearest 40). One notification per day `lp.greet.<YYYY-MM-DD>` at 10:00
  **phone clock**: `ScheduledAlert(wall:)` → calendar trigger without zone/calendar. Tap → client card (all occasions of one client) or
  «Клиенты» (`NotificationPresenter.Tap`, `openGreetClient`). **The 64 pending slots are shared by one sync of all lanes**
  (`NotificationScheduler.lanes`: greet cap 40, studio = the rest ≥ 24; unknown foreign requests still count): `AppModel.syncAlerts`
  (was `syncStudioAlerts`) plans studio + greetings together on launch, return and every `persist()` — never sync one lane alone.
  Debug `-LPTravelTo <ISO>`: the app clock starts there and every request is moved by the same shift (`SystemNotificationCenter.debugShift`,
  interval trigger) — a «tomorrow 10:00» greeting is delivered a minute later on the simulator; log with `-LPAlertLog <file>`.
  Shots: `clients.js --cases card-greet,card-greet-person`.
- **iPhone Contacts (К7).** Each person of a client **with a number** = one contact (name split first/middle/last, one e164 mobile
  number, birthday, messengers as social profiles, couple anniversary in «Dates» of both); never Notes. Rules `ClientContacts` (Domain:
  `phoneKey` = `TelFormat.full` with extension cut — «8…» = «+7…»; `cards`, `plan`, `fill`). Number already in the book (not ours) → no
  contact, theirs untouched, only missing birthday/messengers read into the client. Edits go only to own contacts (link person key
  `clientId#i` → contact id + last written card, device-local `ContactsRecord` in UserDefaults, never the snapshot); own contact deleted by
  hand → `dropped`, never recreated; deleting a client leaves its contact. Data: `ContactsMirror` actor, `CNContactsStore` (only `Contacts`
  user, `unifyResults = false`), fake `InMemoryContactsStore`. App: `AppModel+ClientContacts.swift` (`AppModel+Contacts.swift` is the old
  «Контакты» number list of iteration 28 — different thing). **Three protections (Alexey 23.10):** (1) only `ClientContacts.mainBundleID`
  writes (same constant decides the seed) — slots «LP …» get no toggle, a note instead; (2) every client existing at the first K7 launch
  is `past`, written only after «Сохранить в Контакты N … из прошлых съёмок?» → «Да» (plate over the list; «Нет» → line under the toggle);
  (3) «Убрать из Контактов всё, что записало приложение» (confirm) deletes by link only, turns the toggle off and re-marks all clients past.
  Toggle default on; permission asked at the first «Клиенты» opening; limited/denied → shown off with a note, tap → iPhone Settings.
  «Из Контактов» = `CNContactPickerViewController` (no permission): form phone rows (extras land in the client on «Сохранить»,
  `takeFormPicked`) and card person rows. Real book check: `python3 Tools/contacts_sim.py --app <.app>` (`-LPContactsProbe`, `--selftest`).
  Shots: `clients.js --cases contacts-past,contacts-on,contacts-no,contacts-limited,contacts-denied,contacts-test` (`-LPShotContacts`); captions never name the screen's own controls (К7б), the shot checks it.
- **Widget of the day (30б.2).** `LightPlanWidget/` (extension, links Core + Domain only) shows `WidgetFeed.frame(at:)` (Domain `Rules/WidgetFrame.swift`,
  pure, tested): no shoots → next dawn, then sunset (3 days ahead, polar → a word); a shoot today/tomorrow by its own place's clock
  (`WidgetFrame.horizonDays`, Alexey's words 24.10 + orchestrator's variant) → genre (never the client name), start, place, golden hour if the
  shoot wishes `.sunset`; shoot running → studio-hour countdown (`Rent.deadline`, else to the end; none for a shoot closed by hand), next point,
  rest of the route. File `widget.json` (`Rules/WidgetFeed.swift`, built by `WidgetFeed.make` from sessions on every `persist()` / place change;
  `AppModel.publishWidget`, `WidgetShare`): place, shoots of 7 days (moments in ms, per-shoot zone `fixed:<s>`), words in the app's language
  (`AppModel.widgetWords` from the Lexicon), `lang`, `clock12`. Timeline = `feed.changes(from:)` (starts/ends, stops, deadline, sunrise/golden/sunset,
  midnights), 36 h, then `.after`; countdown seconds tick by themselves (`CountdownText`: range from the entry's `now`). Families: small, medium,
  `accessoryInline` («☀︎ 17:02 · съёмка 15:00»). Tap → `lightplan://shoot/<id>` or `lightplan://day/YYYY-MM-DD` (`AppModel.openDayLink`).
  Brass «α» on every build but `Novopashin.LightPlan` (`WidgetFeed.isMainApp`). **Views are tested from the app's UI suite**:
  `Packages/LightPlanUI/Tests/LightPlanUITests/WidgetViews` is a symlink to `LightPlanWidget/Views` (the extension is not importable) —
  `WidgetViewsTests` measures ideal height ≤ plate − 16 pt margins at 158/170 (small) and 338/364 (medium), three text sizes (the views cap Dynamic Type at
  `.xxxLarge`: a widget does not scroll). Pictures: make `/tmp/lp-widget-shots` and run the suite.
- **Widget sizes (30б.2в).** Six forms, one provider, one root: `WidgetRoot` (`LightPlanWidget/Views/`) picks the view by `WidgetShape`
  (Domain `WidgetFrame.swift`; the extension maps `WidgetFamily` in `DayEntry.shape`). Small/medium: shoot running → **ring**
  (`SmallLiveView`/`MediumLiveView`: two tick layers along the perimeter, whole shoot + current point; Alexey 26.10 chose it over
  «plain», which was removed), otherwise the 30б.2 light/next-shoot views with `WidgetRoot` giving them the 16 pt margin (the widget
  runs `.contentMarginsDisabled()` because the ticks live in the margin). Large: day timeline with a shoot, sun arc without
  (`LargeView`). Lock screen: `LockCircularView` (time to the golden hour, `4:10`), `LockRectangularView` (Calendar style; no shoot →
  next sunrise/sunset in the same drawing), inline unchanged; they paint with `Color.primary` (the system tints them), the container
  background is clear there. **Client names (`Shoot.names`, as the card head) only on Home** — lock views never read them
  (`WidgetLiveTests.clientNamesAreOnlyOnTheHomeScreen` compares pixels with and without names). The file also carries `Shoot.genre`
  (`wedding` → «до конца свадьбы», else «съёмки») and `Stop.sign` (the point sign name, `PointSign.name` computed by the app). **The
  extension has no `LightPlanUI`**: its signs are `WidgetIcons.generated.swift` (`python3 Tools/widget_icons.py`, part of `make icons`:
  the app's own icon lines, only those `PointSign` can name) drawn by `WidgetIcon.swift` (a copy of the `IconArt` parser; the
  `WidgetLiveTests` icon tests compare paths sign by sign — drift = red). New words are `widget.*` in `Tools/lang_native.json`
  (`{n}`/`{t}` templates, word order differs by language). **Feed:** `WidgetFeed.timeline(from:shape:)` adds a moment every minute
  while a shoot runs (small/medium), every minute to the golden hour (circular), every 10 minutes of daylight when the large view is
  the sun arc; the digits are static («62 мин» — system `Text(timerInterval:)` can only print «62:00»), so the feed changes them.
  `entryLimit = 180` entries per timeline, reload on the last shown moment when cut; WidgetKit names no entry cap, only the reload
  budget (40–70 a day per widget), so the cap is ours — a 12.5 h wedding with the ring is ~5 reloads. Views are `Shape`s, not `Canvas`.
  **The red Braun flag is the left edge of the shoot-time window, on every medium form** (`BraunNotchWindow`: V-notch 5 deep, 4 pt red band, window 9 pt wider; Alexey 30.10:
  «он должен быть краем окошка») — no chevron outside with a gap, no step at the top or bottom: in the dark theme the window's 0.5 pt ring is not visible, so the band is cut
  by it at the top (`BraunWindow.notchBandInsetTop`). The window's bevel runs over the band to its outer edge (Alexey 30.10: «продли блики/тень до краёв флажка»): top shadow, bottom rim and the dark ring, clipped to the chevron outline;
  on the red the shadow is ≤ 0.3 and the rim ≤ 0.25 (`BraunPalette.flagTopShadow/flagBottomRim` — the window's 0.7 / 0.8 blacken the top and whiten the bottom of the red). Held by `WidgetFlagFlushTests` (pixels: gap 0, top and bottom within 1 px, bevel visible on the red and not heavier than 35 % / +20 levels; 2×/3×/4×, both plates, both themes).
  Pictures: `docs/30b2v_sketches/built/` (`WidgetLiveTests.writesTheBuiltSheetsWhenAsked`, folder `/tmp/lp-built-out` must exist).
- **Small widget «sky window» (30и.15, sketch `docs/30i13_big_widget.html` § 12, variant Н2; Alexey 16.11: «мы делаем не часы, мы вдохновляемся
  этим дизайном… задача не показывать текущее время и дату… окошко календаря — взять»).** Small without a running shoot and with a place = `SmallSkyView`
  (`LightPlanWidget/Views/SmallSkyView.swift`, canvas 170 × 170 scaled to the plate); running → the ring as before; no place (`.blank`) → old `SmallView`.
  Rules `SmallSky` (Domain `Rules/WidgetSmallSky.swift`): sky by sun height (≥ 6° day, −6…6° twilight, below night); by day/twilight the Sun walks between
  the hills by time (0 = left crest at sunrise, 1 = right crest at sunset, ±0.3 behind them); at night the Moon stands **by age, like a moon-phase watch**
  (`BigWidget.Sky.moonCycle`: new moon hidden behind the left hill, full in the middle) — not by its place on the sky (that is the large dome's job); exact
  phase = «60 %» in a sky corner, «α» in the other. Hills: left = sunrise, right = sunset, time + score / 100 (today's; after today's sunset — tomorrow's).
  Window (Braun calendar window, red flag): nearest shoot of the week — date wheel (neighbour numbers cut by the window edge), «вс · 12:00», names + genre;
  empty week — sunsets of 3 days with scores, the flag over the best (tie → earlier, no scores → no flag). No ticks (ticks are only a timer).
  Timeline: small adds 10-minute entries from sunrise − 2 h to sunset + 2 h. Tests `WidgetSmallSkyTests`, `WidgetSmallSkyViewTests` (pixels, hill-crest
  geometry); sheet `docs/30b2v_sketches/built/small_sky.png` (`writesTheSheetWhenAsked`, folder `/tmp/lp-built-out`).
  Same step, big widget (Alexey 16.11 «Шкала неба»): its feet speak the medium's sky scale «тёплый · 62 / 100» (`BigWidget.scoreLine(kind, rating, words)`,
  word = `BraunIdle.quality` — the one rule of both; the Light screen's «красивый / с цветом / спокойный» are gone from widgets), and the countdown block draws no ring
  more than a day before the shoot (`BigWidget.showsRing`: it was an empty dotted circle round «39 ч»); genre sign and time stay.
- **Big widget, three views (30и.13–14, Alexey 16.11: «большой виджет с рисками-таймером»).** Braun plate and colours on every home widget (the view draws its own `BraunPalette.bg`:
  `containerBackground` is lightened by the system on Home). `LargeView` picks by `BigWidget.state(frame)` (Domain `Rules/WidgetBig.swift`): **idle** (no shoot running) `LargeIdleView` —
  Light-screen dome with Sun **and** Moon (`SunArc.skyNow`, ghosts by `BigWidget.ghostOpacity`), feet with sunrise/sunset scores, block `CountdownBlock` (week shoots: ring + rows; empty week:
  «до сб 31 съёмок нет», day length, sunsets of the next 3 days = `BraunIdle.sunsetRows`, the same rule as the medium); **photo** (running, no stops) `LargePhotoView` — notch window with the live
  timer, dome at 90 %, 60-dot ring over the whole shoot; **route** (running, stops) `LargeRouteView` — timeline of points (rail, current on the pill, «до 15:00», `BigWidget.routeWindow` keeps one past
  point above the current) and **150 ticks around the plate = the whole-shoot timer, the same `BraunTicksView` as the medium Braun**. **Ticks are a timer, never decoration** (Alexey 16.11: «риски для красоты
  не нужны, а в Брауне они являются таймером»): only Braun and the route view have them; text stays out of their 3…10.5 pt band (`WidgetLargeStatesTests` checks 11.5…15.5 is clean, both sizes, both
  themes). Feet scores shrink (≤ 0.7) instead of running under «золотой час» on 338 pt (`LargeFeet.sideWidth`). Forecast window `WidgetFeed.ratingDays` = today + `WidgetFrame.aheadDays` (4).
  `DayPlan.dialLeft/dialSign/waitingStop`: a shoot whose route lies outside its time window (Alexey's broken wedding 00:00–00:35) counts the whole shoot, never a blank Braun. Large pace = 5 minutes.
  Sheet pictures: `WidgetLargeStatesTests.writesTheStateSheetsWhenAsked` → `docs/30b2v_sketches/built/large_states_{pro,regular}.png`; sketch: `docs/30i13_big_widget.html` § 9.
- **Widgets after the phone check (30и.16, Alexey 16.11).** Big widget without a running shoot shows **the light now** by the Light screen's rules
  (`BigWidget.lightNow`, Domain `Rules/WidgetLightNow.swift`: `SolarDay.state(at:)` + day `poor` → «Небо закрыто», `nextLight(at:)`, `durS.*`; words
  `rec.*`, `next.*`, `durS.*` put into `widget.json` by `AppModel.widgetWords`): «▂▃▅▇ Мягкий свет» on the right of the header (`LightNowCondition`), «ДО ЗОЛОТОГО
  ЧАСА / 1 ч 13 м» under the phase word in the dome. Large pace is now **every minute** (≈ 8 reloads a day). **One sky** for small and big: `SkyInk.sky(SmallSky.look(f).sky)`
  (day / twilight / night by the sun height, both themes; dark ink on the day sky). Sunset rows of the big empty week: score bar in the gauge colours (`BraunGauge.scale`)
  + clouds of the sunset hour (`Rating.clouds` = `WeatherDay.layers.cloud`, `nil` = not in the forecast). Medium gauge runs 16…H−16 (no empty cell above it); its lens is a
  flat plate — `.glassEffect` is not drawn on the Home screen at all (neither plate nor number). Small: the window's sunset sign is 21 pt gold.
- **Activity screen (30б.3).** Live Activity on the lock screen and in Dynamic Island while a shoot runs (words of Alexey 25–26.10). Rules in Domain:
  `ActivityFrame` (the state the system keeps — ≤ 4 KB, ≤ 16 points, short coding keys; `ActivityFrame.make(feed:shoot:now:mode:words:reach:)` from the same
  `WidgetFeed` the widget reads) and `ActivityRules` (`wanted` = the widget's `.live` shoot, `decide` start / update / restart / end; a day > 8 h is restarted on every
  return to the app, not twice within 60 s). View = the card's day tile without the date column (`LightPlanWidget/Views/ActivityViews.swift`, also built by the UI
  suite through the `WidgetViews` link): status, range, lane (sign, rail, time, word). **Only two things move without the app:** `Text(timerInterval:)` («до <точки>»,
  exit from the hall) and one `ProgressView(timerInterval:)` per segment between two points; the highlighted point, the status line and the mode change when the
  app is open (no paid Push on the free team, cut 30б row 7/9) — a plate left alone shows `0:00` after its point until the next open. Extension `ShootActivity.swift`;
  attributes `ShootActivityAttributes.swift` are **one file** in `LightPlanWidget/`, symlinked into `LightPlanUI/Sources/LightPlanUI/Activity/` (no pbxproj edit; the system
  matches by type name). App: `AppModel+Activity.swift` — `syncActivity(.foreground|.change)` from RootView (scene active) and `persist()`, seam `ActivityHosting`
  (`ActivityKitHost` is the only ActivityKit user; fake in `ActivityAppTests`), a plate the person swiped away is not started again for that shoot (`activityDismissed` + `activityMarks` in UserDefaults, 3 days; a plate that vanished without our `end` within 8 h counts as swiped, after 8 h — as ended by the system), the studio mode is read back from the shown plate after a restart, a route over 16 points keeps the window around «now», names are clipped and the frame is trimmed to the 4 KB limit (`ActivityFrame.propertiesReserve`), `NSSupportsLiveActivities`
  in `Config/Info-iOS.plist`. Buttons are links `lightplan://activity/admin|playlist`: a Link on the plate opens the app itself (spike 30б.3а), so the app dials / opens
  the player (`openActivityLink`). Studio: notification stage 0 «Студийный час» at rent start (`StudioSchedule.starts`, id `lp.studio.<id>.<cell>.0`, studio lane); a tap
  (any `lp.studio.` notice) → `Tap.studio(sid)` → `switchActivityToStudio` — buttons appear only in this mode. Island: collapsed = `frame.island` (next point; within
  `goldenLead` = 1 h of the golden hour — the golden hour). **Plate height** (SwiftUI ideal height, same at 330 / 358 / 361 / 408 pt wide; the 160 pt cap is from
  documentation, **not measured on a real lock screen** — the simulator panel was not granted): wedding 143.3, with rent 143.3, studio 150.3 (labelled buttons «Позвонить админу» / «Плейлист», lane without words under points, no second line — Alexey 28.10;
  the full layout was 181.3, the icon-button variant 155.0, both removed). Debug: `-LPActivityDemo wedding|rent|studio|many` (result in `-LPActivityLog`).
  Not here: «+30 минут» (needs the BroniOS link), a Settings switch, push updates.
- **Music (step «Музыка», 25.10).** As in the web: default player (`Snapshot.musicApp`: `yandex|spotify|apple|off`, unknown string kept as written) and
  a shared library of ≤ 10 playlists (`Snapshot.playlists`, `{n,u}` as the web writes them) in Settings «Съёмки» (`SettingsMusic.swift`); a shoot remembers
  its playlist **by name** (`Session.playlist`, `EventForm.playlist`). Rules live in `Music` (Domain, `Rules/Music.swift`): `choice` (own playlist by exact name,
  else the player, else no button — a playlist named «Spotify» keeps its own link), `isOpen` (work only, on the shoot's own time scale from start to end − 5 min — past midnight too, Alexey 25.10; `doneAt`
  ends it earlier), `add/rename/setURL/remove` (empty name → service name «Spotify 2»; rename goes into shoots and the bin; empty/taken name refused; delete leaves
  shoots with a name nobody answers to). Names are compared exactly — «Ёлка»/«Елка», «Сборы»/«сборы» are different playlists (web parity). Card button = `AppModel.musicButton`
  by the **place's wall clock** (same as the phase), `CardScreen.musicPill`. Form row only while the library is non-empty; a form drops a playlist that left it on open
  (`refreshPlaylist`). Pairs: `make shots ARGS="--screens settings,card --chapters shoots --forms portrait+music --cards music,musicapp"` (the web tool `tools/shot.js` gained
  `form.music*`, `card.music`, `pl.*`; web «Календарь» sits first in its chapter, so native `sec.4/5` pair with a constant Δy ≈ −134).
- **Field-1 (25.10, first shoot in the field).** Guests: `Guests` (Domain `Rules/Guests.swift`) — «+» by 1 up to 10, then by 10, ceiling 2000; «−» by 1 from 10 to «—»,
  above 10 by 10 but never below 10; the number is a text field (digits 0–9 only, ≤ 4, as the web's `fGuestsVal`); the form calls `EventForm.moreGuests/fewerGuests/typeGuests`.
  Sub-genres the web lacks (`birthday` in «Семья», `bachelorette`, `bachelor` in «Праздник») are listed in `SubGenre.nativeAdditions`, stand last in their list,
  and their words live in `Tools/lang_native.json`; `DomainTablesTests.subGenres` compares the web table without them. Messenger stars (`ClientReach.starred`): only with
  two or more reachable ways, only on reachable rows. Settings chapter `Chapter.playlists` (player + library) sits between «Язык и регион» and «О приложении»; the web
  nodes `sec.4/5`, `seg.4`, `note.4/5`, `pl.*` are dropped from the «Съёмки» shot pair on purpose. Shots: `clients.js --cases card-msg,card-msg1`, form `-LPShotGuests <n>`.
- **Link to finished photos (31.15, Alexey 30.12.2026 «Делай»; contract with Otbor `platform_hub:CONTRACTS/otbor_exchange.md`).** `Session.deliveryLink` (`delvUrl`, native only; not copied to repeats).
  Link set and not delivered = «готова к сдаче» in the card's delivery block only; the deadline status itself is unchanged. `HandoverLink` (Domain): `parse` takes the first site
  link from pasted text, `chat` adds the ready message (Telegram, WhatsApp `?text=`, SMS `&body=`; Apple documents only the number, body works in the 26.5 simulator); other chats: text copied,
  note under the button. `AppModel+Handover`: same person as the head's «написать» (`shootReach`), nobody to write to → `ShareLink`. The app never sets «сдано» itself: chat opened →
  `handoverAsk` → «Отправили?». Row to paste is hidden before the shoot (`.ahead`). Shots: `-LPShotSheet card -LPShotHand link|ask|done`.
- **Exchange with Otbor (31.16, contract approved by Alexey 30.12.2026, `platform_hub:CONTRACTS/otbor_exchange.md`).** Through App Group `group.Novopashin.exchange`, **the main app only** (Alexey 31.12 «Да, включай»; until then test copies only): «LP …» copies have neither the right (`LP_RIGHTS` in `Config/iOS.xcconfig`, guarded by `Tools/check_widget_id.sh`) nor `OtborShare.allowed` — their invented shoots must not land in Otbor next to real ones.
  Rules `Rules/OtborExchange.swift`, disk + model `App/AppModel+Otbor.swift`, shared example `Fixtures/otbor_plan.json` (rewrite: `TEST_RUNNER_LP_WRITE_OTBOR=1`; copy lives in the hub, keep equal). `plan.json` is ours, `delivery.json` is Otbor's, nobody writes the other's file.
  Both files carry `ownerId` in the header; until the headers match only our header changes, no shoot is collected or written. `cancelled` comes from the bin only — a missing shoot proves nothing (reinstall). An unreadable `plan.json` is left alone (revisions would restart).
  Last seen delivery revision + the link Otbor set: `snapshot.extra["otborSeen"]`; a withdrawal removes only that link, not one pasted by hand. `state == culled` is read but shown nowhere yet. Not done: iCloud, the user's switch, `stageId`.
- **On the line through someone (Поле-2, Alexey 25.10).** `Session.via` (`ContactVia`: relation organizer/girlfriend/friend/relative + name + phone, key `via` `{r,n,tel}`;
  web does not know it and drops it on re-save — like К1) — form row «На связи через» (`EventForm.viaRelation/viaName/viaPhone`, `FormShape.showsVia`: the six genres with a private
  client; deliberately **not** a `FormField` case — that enum is compared with the web's table), collapsed while empty. In the dossier the person is a `ClientPerson` with
  `relation != nil` («На связи · подруга»), after the heroes; it takes no seat in the kind's capacity (`ClientBook.heroCount`), is not written to iPhone Contacts (К7 only if asked)
  and its `telLog` entries carry field `via`. **Gluing rules** (`ClientBook.via/viaHits/placeVia`): a friend's number never recognises a *hero* (`phoneOwners`, `linked`, `nameMatch` skip
  via persons), so «Алёна orders her own portrait» is a new client, not a guest in Olga's card; a shoot joins a client by the friend's number only together with a hero name word
  (`viaHits`) — one friend organising two birthdays gives two cards; a hero without a name never joins by the number alone. Same number on hero and friend → the number stays on the hero.
  Head of the card: call and «написать» go to the friend if she has a number (`PlannerWords.callPhone`, `AppModel.shootReach/shootVia`, messengers from her dossier row), line
  `card.via` «на связи: Алёна, подруга». Shots: `node Tools/shots/pole2.js` (form, collapsed form, dossier, head; numbers from node frames).
- **Studio tile (Поле-1 п.7–8).** `Screens/Card/CardStudio.swift`: the countdown colon is **lifted by font metrics** (`StudioColon.lift` — middle of the colon glyph to the middle of the digits, any size),
  measured on frames: colon centre − digit centre +2.67 pt (sat on the baseline) → 0.00 pt, digits did not move (`.padding(.top, -lift)` keeps the line height). The colon **blinks 0.5 s on / 0.5 s off**
  (Alexey 29.09; the web does not blink at all — `paintStudio` repaints every 20 s, per second only in the last 15 min), so a screenshot can catch it off: shoot several frames. The admin's number is no
  longer shown: a button «Позвонить админу» (`studio.callAdmin`, `Tools/lang_native.json`) dials the same number; no number — no button. Node `card.studioTel` is kept for the web pair (frame differs now).
- **Shoot reminder (Напоминание-1, decision 27.10).** N minutes before every shoot and meeting (`ReminderSchedule`, Data `Notify/`): Settings
  «Уведомления» → «Напоминать о съёмке», `notif.remind` (minutes, choices 0/5/10/15/30/60, default 15; the web drops the key on re-save → 15 again;
  independent of the web's master `notif.all` both ways: choosing never writes `all`, `all = false` does not silence it).
  Fire = start on the **place's** clock − N (a moment); none for calendar drafts (the Calendar reminds of its own events), `.event`, closed-by-hand,
  or a moment already past. One request per record `lp.remind.<id>`, text from `CardHeadText` (`ReminderAlertText`: «name · 12:00» / «genre · place»
  + the number the card head calls); tap → `.card(id)`. Lanes (`NotificationScheduler.lanes`): remind 16, greet 40, studio the rest (≥ 8), remind
  first so foreign requests squeeze greetings, not tomorrow's reminder. **Time Sensitive is refused by the free team** (measured 27.10: «Personal
  development teams … do not support the Time Sensitive Notifications capability») — the entitlement is NOT in `Config/`. `syncAlerts` asks
  `NotificationCentering.timeSensitiveAllowed()` and puts the granted level into the request (and its signature), so adding the entitlement on a
  paid team rewrites standing reminders on the next sync with no code change.
- **Week start (28.10, Alexey: «с какого дня начинается неделя»).** Domain `WeekStart` (`monday|sunday|saturday`, `Rules/WeekStart.swift`, pure): `start(of:)`, `week(of:)`,
  `grid(of:)`, `leadingBlanks`, `weekdayOrder`, week index for the flip track; `WeekStartChoice` (`mon|sun|sat|auto`, default `.mon` = the web's Monday; `auto` reads
  `Calendar.firstWeekday`, a phone with another first day gives Monday) lives in `AppSettings.weekStart`, Snapshot key `weekStart` (no key = Monday, so old files do not change; the web
  does not know it and drops it on re-save → Monday again). `AppModel.weekStart` is the one reader: month grid + header, week strip/rows, day strip, year strips, form/block date grid
  (`FormDateGrid(weekStart:)`), `DateText.weekdayRow(_:)` — every call takes the start explicitly, **never default to Monday in new code** (`PlannerState` no longer owns a week).
  Weekend = Saturday + Sunday always (`WeekStart.isWeekend`), amber `Palette.weekend` (= `brassDeep`, ≥ 4.5:1 on bg/sheet/plate in both themes; measured 6.0 dark / 5.8–5.9 light). Repeat «каждую
  неделю» is +7 days and ignores the start. Settings row: chapter «Язык и регион», chips (`chips.ws`, nodes `sec.ws/note.ws` are native-only, pair indexes unchanged). Proofs: `WeekStartTests`
  (Domain), `PlannerStateTests.weekAndGridFollowTheStartOfWeek`, Monday path = old numbers (`FormatParityTests` header row, `PlannerStateTests`, `MotionTests`).
- **Pinned form bar and the to-top button (28.10; floating-only 30.10).** Form ✕/✓ are a `safeAreaInset(.top)` of `FormScreen` (`barHeight` 94 = the old in-flow 46+40+8; resting layout pixel-identical to before),
  content scrolls under it and fades to the page colour over 14 pt. **One jump button for every long page:** `.scrollJump(app.lexicon, node: "sj.<screen>")` (`Screens/ScrollJump.swift`, the
  extracted Moodboard button: glass circle with a rotated chevron, shows when the scroll is ≥ 0.6 of the window — `Moodboard.jumpVisible` — and goes down from the top, up past the middle,
  `mb.jumpEnd/mb.jumpTop` words). A new long vertical `ScrollView` takes this one line; do not copy the button. `Look.folder` keeps the Moodboard folder's 38 pt / `ink3`. **Always floating (30.10, «удаляй черную плашку»):** no strip under the scroll; instead the scroll's bottom gets a constant reserve = button + its bottom gap (`ScrollJump.reserve`, 64 pt) as `safeAreaPadding`, so the last row (phone icon in «Контакты», chevrons in «Клиенты») ends above the button; only the two Moodboard screens pass `reserve: false` (pixel-identical). The simulator tool drops a repeated tap at identical coordinates — tap-test the button with slightly different points. Debug
  `-LPScrollJumpLog <file>` writes «node, scrollable, window, screens» on every metric change; `node Tools/audit_heights/run.js --sim "<sim>" --sjlog 1 …` collects it per scene.
- **Number for the planner (30ж.1, Alexey 05.11).** First launch asks only the city (`StartSheet`); «Свет», «Карта», «Настройки» work without a number. The planner's doors call
  `passPhoneGate(then:)` (`App/AppModel+PhoneGate.swift`): `openForm` (both), `openCard`, `openTab(.planner)` (the tab bar), `openDayLink`, `makeRouteShoot`, `receiveQuest` (the answer waits in the draft), and at the head of
  `openContact`/`openOrgShoot`/`openClientShoot` (they close their layers first, so the ✕ would land elsewhere). **A new way to a shoot goes through one of these doors; don't gate buttons.** Sheet = `PhoneSheet` (`SettingsPieces.swift`), field = `MyPhoneField` shared with the Profile,
  written as typed; «Готово» commits (`confirmPhoneAsk`), ✕ or a swipe restores the field and forgets the path (`phoneSheetGone`, also where the path continues: a form cannot present before the sheet has left).
  A number = `TelFormat.opensPlanner`: an app ID comes out of it (mobile, ≥ 5 digits); a landline is refused with «нужен мобильный». Records are never touched. Only `live()` sets `plannerNeedsPhone`: tests and `-LPShotSeed` runs have no gate, so they never stop at the sheet;
  a branch copy's `test_seed.json` goes through `live()` and has no number on purpose (season records without a number = rule 5 of the decision, the sheet shows once). Shots: `node Tools/shots/phone_sheet.js` (`-LPShotSheet phoneask`, `-LPShotWay part|mobile|landline`).
- **Every country's number (30ж.2, Alexey 06.11: «Любой мобильный номер должен учитываться»).** `TelCountry.all` = `web` (the web's 27 rows, untouched, first:
  `natIn` takes the first fit) + `google` (`Rules/TelCountries.generated.swift`, 217 countries from Google libphonenumber, tag in `Tools/tel_countries.py` / `TelCountry.googleTag`,
  Apache 2.0, line `set.creditPhone` in «О приложении»; `make telcountries [ARGS=--check|--diff27]`, the XML is not kept). Lengths: mobile ∪ landline; more than two → judged by
  the mobile pattern, `longest` caps typing. Fixed-or-mobile countries (US, CA, PR, GU, MP, VI) accept both. `countriesFitting`: with «+» all countries (codes are prefix-free,
  one answer per code), **without «+» only `web`** — ten digits are mobile in dozens of countries. Patterns compiled once (`RegexCache`). Zone guess unchanged; new countries come
  by region or by a pasted «+». Country sheet: system names in the app language, sorted by its alphabet, chosen first, search folds case/accents and matches English names and «+code».
- **Shared studio list (30е.1, Alexey 07.11 «Да, A везде»).** The Event OS served file, format 1 (`event_os:16_Place_Registry.md`), is read by
  `PlaceCatalogFile` (Data) through a `PlaceCatalogSource` — now `BundledPlaceCatalog` (`places_served.json` in the app), later the BroniOS server with
  the same bytes. The file is **never in git** (`.gitignore`): `Tools/places_served.sh` (called by `build_stamp.sh`) copies the newest
  `ws:20_shared/places_served_*.json` (`LP_PLACES_DIR`); no file or not format 1 → no copy, and the «Фотостудия» way of «Где снимаем» is exactly as before.
  Rules `StudioCatalog` (Domain): search from 2 letters in the same sheet (name, address, city, halls; shoot city first), closed and merged places hidden,
  a mark on every row («не проверена», «возможно, дубль — сверьте адрес»; only «проверена человеком» says «проверена»; the collector's `note` is never shown).
  A picked row becomes the photographer's **own** card: `catalogId` = `pl…`, `key` empty (no «Связать с бронью»), no phone; a place already in own
  studios selects that card; hand-made cards are never glued (hub Q-045 п. 4). On the map: the address is looked up (≤ 60 km from the city), else the
  city centre of `CatalogCities` (39 cities, checked against Apple's geocoder 07.11), zone from the file or the city into the zone cache.
  Tests/shots have no list unless `usePlaceCatalog` / `FixedPlaceCatalog`; the real file: `LP_PLACES_FILE=<file> swift test --filter realServedFileReadsWhole`.
  Shots: `node Tools/shots/studio_list.js` (Debug `-LPShotCatalog demo` = Tomson + invented places, never the real file;
  `-LPShotCatalogQuery <text>`, `-LPShotCatalogPick 1`; row nodes `loc.catalog.here|other.<i>` carry «name|mark[|выбрана]»).
- **Cloud: Yandex Disk (31.1).** Extra copy and export gateway, never the main storage (DECISIONS «Курс на серверы»). Data `Cloud/`: `CloudProvider`
  (`YandexDisk`; Google/Dropbox are `CloudKind.ready == false` → «скоро»), `CloudBackup` (copy `light-plan-iphone.json` = the web's envelope, images
  `iphone-images/<im>` — only missing/different-size go up, only missing come down; never touches the web's `light-plan.json`), `PKCE`, token in Keychain
  (`KeychainCloudTokenStore`, per bundle id, this-device-only), connection/last upload in UserDefaults (`CloudRecord`). Sign-in = authorization code + PKCE,
  **no client secret**, `ASWebAuthenticationSession` (`App/CloudSignIn.swift`) on scheme `lightplan-oauth` (not in Info.plist); redirect `lightplan-oauth://yandex`
  must sit in the web's Yandex registration below the web URL (Yandex silently falls back to the first URI = the web site). One registration serves main and
  all slots. ClientID from `~/.config/lightplan/yandex_client_id` → `yandex_disk.plist` (`Tools/yandex_key.sh`, build phase); none → «не настроен в этой сборке».
  Disconnect = forget locally (`/revoke_token` needs the secret). Restore writes the file via `Store.importArchive(data:)` (own copy to `backups/`), then
  `storeFrozen` stops every write and `after` callback, and a full-screen plate asks to reopen the app. UI `CloudSection` (chapter «Данные и облако», Pro/Astro
  only — Simple sheet has no data chapter). Tests `CloudYandexTests` (fake Disk: PKCE, `OAuth` header, 401/507, refresh), `CloudAppTests`; shots `-LPShotCloud off|on|pushing|pushed|error|ask|soon|restored` with `-LPShotChapter data`.
- **Damaged data file (31.11).** `Store.load` never lets a file that did not read be replaced silently. Absent file = first launch, `damage == nil`.
  Present but not decoded (not JSON, cut, no `sessions`, a section not an array) → original bytes copied next to it as `light-plan.broken-YYYY-MM-DD-HHmmss.json`
  (same bytes already copied → no new one; newest `Store.brokenKept` = 3 kept), `damage.kind = .damaged`, throws as before. Strict decode failed but
  `ImportedFile.salvage` (lossy `Snapshot.init`, only when `SnapshotSalvage` is in `userInfo`; a good file never takes this path) loses no whole section →
  the readable records are returned, `.salvaged(dropped:)`, copy as above. Bytes unreadable (no access) → `.unreadable`, no copy, and `write` refuses for
  the rest of the launch (`writesHeld`). Start writes live in `AppModel.settleStart`: skipped for damaged/unreadable (before 31.11 the genre-folder seed
  wrote the empty snapshot over the file at once), salvaged records written back at once. Last good file: `light-plan.prev.json`, a hard link made
  before the first write of a launch whose file read strictly. Alert `RootView` ← `AppModel.dataDamage` / `dataDamageWords` (`data.*` in
  `lang_native.json`; «Восстановить из облака» hint only with the Disk connected and not in Simple). Copies sit in the app's Application Support —
  not visible in Files. Tests `StoreBackupTests`, `DataDamageTests`.
- **Own avatar and «Удалить мои данные» (31.13, sketch `light_plan:Light_Plan/docs/avatar_31_13_sketch_2026-11-23.html`, Alexey 19–23.11).** Only the
  photographer's own photo. Profile top: `ProfileAvatarHeader` (`Screens/Settings/ProfileAvatar.swift`) — system Photos picker (no library permission) →
  `AvatarCropScreen` (always black, pan/pinch, circle shows the crop; geometry `AvatarCrop`) → `AvatarImage.square` = JPEG 512×512 ≤ 300 KB, no metadata copied
  (ImageIO writes only pixel size/colour space into EXIF). File `avatar.jpg` next to the snapshot (`AvatarStore`), never in `light-plan.json`; replace erases the old
  one at once. No photo → initials of the name; no name → the install's stub `AvatarStub` cat/dog/person (`cat`, `dog`, genre `portrait`), chosen at random once
  per install (`AvatarRecord` in UserDefaults), never sent anywhere. Bottom: «Мои данные» → «Удалить мои данные · телефон, фото» (always shown) → alert →
  `forgetMe`: photo erased on the phone too, then `DELETE /v1/me`; shoots, clients, number stay. **The word «ядро» never appears in the UI.**
  Core side (`LightPlanData/Core/`): `CoreClient` per `docs/core_requirements_2026-11-19.md` (`POST /v1/devices`, `PATCH /v1/devices/me`, `PUT/DELETE /v1/me/avatar`,
  `DELETE /v1/me`), `HTTPCoreClient` (home by number's country: +7 and CIS → ru, else world, `CoreHome`), pass in Keychain (`KeychainCorePassStore`). **31.14: `live()` wires
  `HTTPCoreClient(base: CoreAddress.live)` — only the ru home exists** (Yandex Cloud Function, `CoreAddress.ru`, public URL; Alexey 23.11 «Пока … только с РФ»): sections by query
  `?op=health|devices|devices/me|me/avatar|me` (the Yandex gateway drops any path after the function URL), pass only in `X-Core-Pass` (any `Authorization` → gateway 403);
  every call first asks `health` (good answer kept `HTTPCoreClient.healthTTL` = 10 min, a failed one never) and calls only sections in its `api` (`deleteMe` counts as
  `devices`); world numbers have no address → `.unavailable` with no request. Every failure waits in `CoreQueue` (avatar / forget) silently; `-LPShot…` runs (Debug) keep
  `AbsentCoreClient` (`AppModel.liveCoreClient`) so a seeded number never registers. Server contract: `Event_OS:server/core/routes.mjs`. `CoreSync.run` on change and on return
  to the app (`syncCore`). Registration only for a photo and only with a mobile number. Yandex Disk copy carries `iphone-avatar.jpg`; restore takes it only if the
  phone has none. Tests `CoreLinkTests` (Data), `AvatarTests` (UI). Shots: `-LPShotAvatar cat|dog|person|photo|crop|forget` with `-LPShotChapter profile`.
- Signing: team `4A3PUKS9R9`, bundle id `Novopashin.LightPlan`, free team. On it
  App Groups work; iCloud, Push, WeatherKit do not (measured 2026-09-19).

## Commands (output always filtered, see `light_plan:Light_Plan/.claude/rules/xcode.md`)

```
xcodebuild -project LightPlan.xcodeproj -scheme LightPlan-iOS \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build \
  > /tmp/cc-xcodebuild.log 2>&1; echo "exit=$?"
grep -nE 'error:|\*\* BUILD (SUCCEEDED|FAILED) \*\*' /tmp/cc-xcodebuild.log | head -40
```

`test` instead of `build` runs the tests of all five packages through either
scheme (`LightPlan-macOS` with `-destination 'platform=macOS'`). One package on
the Mac host: `swift test` inside `Packages/<name>`.

```
make parity     rebuild Fixtures/ from the live beta and prove the run repeats
make blocks     show what is cut out of the beta (cheap anchor check)
make lang       rebuild the string catalog and the text fixtures, prove they repeat
make icons      rebuild the Swift icon library from the web's beta/icons.js + the Chromium reference sheet
make domain     rebuild Fixtures/domain.json (shoot tables and rules, iteration 11) and prove the run repeats
make shots      web / native screenshot pairs of «Свет», «Карта», «Съёмки», «Настройки», compared by numbers
make mapstyle   rebuild the map canvas style (LightPlanMapCanvas/Resources) from the web's beta/mapstyle.js
make mapref     rebuild map_scene_ref.json (the web's #mapLight markup as numbers) for MapSceneParityTests
make tapspot    tap a pin on the live canvas (network), MapLibre and MapKit: the name bar must open and hold (20е)
make pinch      five pinches on the live MapLibre canvas: each zoom holds, the centre doesn't jump back (21б)
make rotor      «Карта» under a scripted compass, 8 headings: north on screen within 1°, no void wedge (21а)
make sims       this branch's simulator; ARGS=--prune deletes simulators of deleted branches
make shots ARGS="--screens ar"   AR with a synthetic camera (29.8в.4): day, night+moon, night+Milky Way, entry plate, checked by numbers; `Tools/ar_contrast.py` (29.8в.9б: icon contrast of every AR button on white sky / blue sky / asphalt / night sky, goal ≥ 3:1, plus «glass, not a black plate» = button luminance ≥ 0.2 of the backdrop; `--variants regular,clear.s,black70,…` picks the glass via `-LPSunARButtonGlass`, `--appearance`; red exit when a black tint comes back), `Tools/ar_disc_sat.py` (sun disc saturation on white/gray/black, 29.8в.6), `Tools/planets_ref.py` (29.8в.15: planet reference from JPL Horizons → `Fixtures/planets_horizons.json`, read by `PlanetEphemerisTests`; scenarios `planets_*`), `Tools/ar_lens_bench.py` (fps and CPU of the lens layer; `--planets` 29.8в.15: planets layer on vs off, three pairs; `--stars` 29.8в.13: night, star layers on vs off; `--milkyway` 29.8в.14: three runs with and without the Milky Way band, phone swept around the core), stars and constellations scenarios `night_stars*`, `dusk_stars`, `day_stars*` (29.8в.13, see `Tools/shots/README.md`), `Tools/ar_milkyway.py` (29.8в.14: the procedural band by simulator frames — centre line vs `MilkyWay.band` ≤ 0.5° on 5 moments, core vs `corePosition`, cross profile vs `MilkyWayLook.smooth`, empty by day, `--frames` night / city / twilight / day; debug args `-LPSunARMWParts smooth,texture,dust,label`, `-LPSunARGlow <ratio>`; south latitudes in `-LPSunARPhone` need a leading space; 29.8в.17б planning: the band is drawn at any visibility — day, city, glow 40 — with a dark edge outline for bright skies, `--contrast` measures band vs backdrop on white / blue sky / asphalt / night, `--lists` dumps the «Слоёв» rows per place and language; 29.8в.19 Gaia: `--contrast` adds city 12/27 and Moon 62 % scenes, `--scenes`, `--extra`; `Tools/mw_gaia_frames.py` shoots the Gaia layer (night, city, dusk, day, «Как в тёмном месте», core, Cygnus, Crux; `--sim` for SE 3); Debug `-LPSunARMWFloor` / `-LPSunARMWUnder` tune the planning floor and underlay, `-LPSunARMWSource formula` forces the fallback, `-LPSunARCycle N -LPSunARCycleLog <file>` closes and reopens AR N times and logs phys_footprint, Gaia loads and GPU builds; `Tools/mw_core_ref.py` = astropy reference of core rise/set → `Fixtures/mw_core_astropy.json`, read by `MilkyWayCoreTrackTests`; `-LPSunARMWParts` also takes `edge`), `Tools/ar_glass.py` (disc glass by pixels, 29.8в.9а: shadow ring outside the disc, highlight angle under roll ±20°, lower disc edge under the upper one, line bend under a disc placed by `-LPSunARMarkPos`). Disc glass: system `.glassEffect` by default, own (Metal + lens copy) behind the Debug flag `lightplan.native.sunar.glass own` / the «Стекло» button on the AR screen; the three ar_* tools take `--extra "<launch args>"`
make lightfit   «Подробно» on «Свет» (Astro), closed and open: MEASURES gap button↔bottom panel (not a pass/fail; `--min-gap` makes it one), open list starts at the button bottom, header not covered, button doesn't move; 7 models × 2 themes × 4 texts; ARGS="--app <.app> [--views closed,open] [--cases calm,wind,night,haze] [--ribbon lane] [--mode simple] [--min-gap 0]"; `node Tools/light_fit.js --selftest` checks the checker (29.2г, 29.2г-3); 29.8в.27: «Астро» adapts to the MEASURED height (`LightCollapsedList.plan`, no device models): header always compact (no «область» line; name / date / «сегодня» one per line; weather on two lines), «Тени», «Небо», «Ветер» return to the collapsed list in that order while the «Запланировать съёмку» button fits above the panel (gap 8; the rest lives in the expanded list), the arc strip grows 22 → 34 pt only if even the important set does not fit; «Просто» unchanged. lightfit columns «строки» (Т Н В), «шапка», «провал» (spare over the 8 pt) and «действие» (`timebar` top − `action` bottom); red if a hidden row would have fitted, the strip is raised needlessly, or «Просто» lost a row. Native adaptation, web unchanged
```

Build on Alexey's iPhone — for his word at the end of an iteration. Device: **iPhone ALno**
(15 Pro Max, `5A94DA8F-B9E0-5DB8-BECF-14F387CFE24F`). Never «iPhone Elena» — not his.
Free signing team until the Developer Program is paid: the build expires in 7 days, reinstall.

**Branches sit side by side on the phone (Alexey, 2026-09-28; pool since 2026-10-12).** One bundle id
for every branch meant each install replaced the previous one. So:
- `Novopashin.LightPlan` («Light Plan» on the home screen) = `main` only;
  reinstall it after a merge to `main`.
- A branch installs into one of **four permanent slots**, bundle ids `Novopashin.LightPlan.slotA` … `slotD`,
  home-screen name `LP <branch>` (`wt/24a` → «LP 24a»; the name comes from the record, not from the id).
  An id made from the branch name spent one of the free team's 10 new App IDs per 7 days on every step
  (limit hit 03.10 and 12.10); four fixed ids are all it ever registers.
- Slot choice (26.10): the branch's own slot → a free slot **already registered with Apple** → the oldest registered slot
  whose branch is merged into `main` (its app is replaced) → a free never-registered slot → a merged slot whose
  registration lapsed → otherwise the script stops and names the four branches and the `uninstall` to run. A first
  build under an id costs two of the 10 new App IDs per 7 days (app + `.Widget`), so unregistered goes last (26.10: slot C
  was picked, the limit was spent, A and B held merged branches). «Registered» = the record shows an install of that id
  within 7 days of the first install of its current registration (free-team registration lives 7 days and builds do not
  renew it — read off the record, not measured at Apple; `LP_PHONE_REG_DAYS`). The printed reason names the rule. If the
  build still hits the limit, the message lists the registered slots of merged branches: `uninstall slotX`, install again.
  Held by `make phoneslots` (shell only; `ARGS=<old phone.sh>` must fail).
  The record `slot → branch → sha → time` is `~/.light_plan_phone.tsv`.
- Each copy has its own data: seed it there if the check needs data.
- Branch merged or dropped → `uninstall` it (commands below); the slot frees up.
- Old per-branch ids (`Novopashin.LightPlan.wt…`) are not in the pool; `uninstall wt26` and `list` still work with them.
- Tell Alexey the icon name he is checking.
- **Icon (24.10):** only `Novopashin.LightPlan` gets the clean `AppIcon`; every other iOS bundle id gets `AppIconAlpha`
  (same icon + brass «α» badge, placed like the web beta's «B»). Chosen by id in `Config/iOS.xcconfig`; held by
  `Tools/check_app_icon.sh` (build phase: settings; `phone.sh`: the built .app before install; `--selftest`).
  Main icon changed → `make appicon` regenerates the α set (`ARGS=--check` only checks it).

One script does all of it — do not hand-build for the phone:

```
make phone ARGS="install"          # slot + name from the branch, build, install, launch
make phone ARGS="list"             # slot, «Сборка · branch · sha · DD.MM» (same line as at the bottom of its Settings), free slots
make phone ARGS="uninstall slotB" # a slot, or a branch standing in one (`wt/24a`); uninstall --main only from Alexey's word
make checkstep ARGS="wt/26 main --type код --tests --full"   # step check: five lines yes/no
make clocksweep ARGS="--targeted"  # date mines: tests on a faked «now» (Tools/clock_sweep.py); a test model reads the real clock unless built with `now:`
```

`Tools/phone.sh`: `main` → «Light Plan»; any other branch → `LP <rest>` in a pool slot (see above);
`--main` from a branch is refused (exit 2); the phone must be «available (paired)» (else exit 3 —
ask him to plug in and unlock); prints what stands and from which commit. Second barrier,
independent of the script: the build phase (`Tools/check_phone_id.sh` via `check_boundaries.sh`)
fails a device build (`PLATFORM_NAME=iphoneos`) with `Novopashin.LightPlan` from any branch but
`main`; simulator and Mac are not checked. Never pass the main id by hand from a branch.
`Tools/check_step.sh <branch> [<base>] [--type код|данные|документы] [--tests]`: commit ahead,
non-empty diff, GPT review of the last pushed commit present and not red (public GitHub API,
`curl`), new tests fail on the parent commit (`--tests` = a build; without it the line says
«не проверялась», exit 2), full set not redder than the base (`--full` = two `xcodebuild test` runs on
simulator `LP checkstep`; failed tests of the branch vs the merge-base by name — «нет» only for a test that is red
on the branch and green on the base; a test already red on the base is «да» with a note; without the flag
«не проверялась», exit 2). Any «нет» → exit 1. Run it before the report.

`launch` fails with «Locked» when the phone is locked — the app is installed anyway; tell him to
open it. Say which build it is (commit) and what to check, in product words.

Simulators: every branch gets its own, `LP <branch>` (iPhone 17 Pro Max model and iOS, created on
first run by `Tools/sim.js`); `shots`, `tapspot`, `pinch`, `rotor` use it, so parallel worktrees don't collide.
`LP_SIM=<name>` overrides. Tools leave the base iPhone 17 Pro Max alone — someone may be using it.

A screen iteration closes with `make shots` pairs (plan § 5.4): names in the web's
`tools/shot.js` `NODES`, `.shotNode("name")` on the Swift side. `Tools/shots/README.md`.
Pairs check frames on screen; what is drawn inside the map instrument is checked element by element
against the live beta's SVG (`MapSceneParityTests`). Map canvas: MapLibre on iOS, MapKit on the Mac,
only inside the `LightPlanMapCanvas` module (`check_boundaries.sh` holds it).

`LightPlanUI/Icons/IconLibrary.generated.swift` and `point_sign.json`, `icons_ref.*` beside the UI
tests are generated (`Tools/icons2assets.js`, `Tools/icons_ref.js`) — never hand-edit. Icons are
stored as vector paths, not as an asset catalog: the web sets line width per context and paints
weather parts separately, a catalog bakes both (from code, catalog not measured). Use
`Icon("name", size:, line:)`; colour comes from `.foregroundStyle`. The generator stops if the
copy of `icons.js` pasted into `beta/index.html` drifted from the file.

`LightPlanUI/Resources/Localizable.xcstrings` is generated from the web's
`beta/lang.js` (`Tools/lang2xcstrings.js`) — never hand-edit it; a word changes
on the web and comes here by `make lang`. Exception: a web word the web keeps but the app must
not show (Alexey 24.10, «правим только приложение») goes to `Tools/lang_fixes.json`
(`{lang: {key: {web, app, why}}}`); it applies only while the web still holds `web`, else the
generator stops. Only Xcode compiles a catalog: under
`swift test` on the host the catalog tests skip (with a note), so run
`xcodebuild test` before calling the strings verified. Scripts find the web
folder next to the repo; **from a worktree set `LIGHT_PLAN_WEB=<path to Light_Plan>`**.

Parity bench: `Tools/parity/README.md`. It cuts the math out of the web's
`beta/index.html` by anchor strings on every run — never copy that code into
the native tree, a copy drifts silently. Fixtures are regenerated, not
hand-edited; a parity failure is a porting bug until measured otherwise.
