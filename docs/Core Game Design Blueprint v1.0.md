# Ocean County — Core Game Design Blueprint
**Version:** 1.0  
**Date:** December 20, 2026  
**Authority:** Owner-approved creative direction; supersedes conflicting design principles in older Ocean County documents.  
**Companion reference:** Ocean_County_Current_State_Report.md (December 20, 2026).

## Purpose and authority
This is the game-design source of truth: what Ocean County is, why its systems exist, and the experience they must create. It is not a detailed technical specification or a promise that every feature belongs in the first playable release.

Preserve working implementation where it serves this direction. Where existing code or prior plans conflict with this blueprint, record the conflict and reconcile it deliberately. Do not treat untested code as finished. Parameters described as provisional require balancing and validation; new mechanics with unresolved design choices should not be mistaken for final decisions.

## 1. Inspirations
The two principal inspirations are Berkeley County and Emergency Response: Liberty County (ER:LC).

- **Berkeley County:** authentic emergency-service atmosphere, agency identity, policing tools, vehicle customization, accessible entry into agencies, professional presentation.
- **ER:LC:** accessibility, immediate playability, open-world freedom, civilian and criminal activities.
- **Ocean County's differentiator:** a county life game with deep, interconnected employment, varied player-driven interactions, and a world that generates meaningful environmental situations.

Combine the authenticity associated with Berkeley County with ER:LC's accessibility, in an original game. Design original interfaces, assets, vehicles, locations, branding, and mechanics implementations. Inspirations identify desired qualities, not a mandate to reproduce either game's proprietary content or interface.

## 2. Fundamental identity
Ocean County is an original open-world, semi-serious county-life and emergency-services roleplay game set in a fictional southeastern American county.

Emergency services, legitimate civilian life, and crime are equally valid playstyles, not a hierarchy of primary and secondary gameplay. A player uninterested in policing or crime should still be able to find a worthwhile long-term experience. The game should be a functioning county, not a police-and-criminal arena.

## 3. Selective realism
Prioritize realism where it improves immersion, decisions, agency authenticity, vehicle behavior, economic relationships, or player interaction. Simplify where simulation would make ordinary gameplay inaccessible or excessively tedious.

Players should be able to join a role, learn controls, obtain standard equipment, and play without treating the game as a second job. No applications, interviews, mandatory scheduled training, or elaborate administration should be required for ordinary agency membership. Automated learning and qualification systems may support advancement rather than obstruct basic play.

## 4. Player autonomy and consequences
The game facilitates roleplay rather than dictating it.
- Manual lights, sirens, tones, and ordinary player interactions are freely controllable. Do not gate these controls on automated detection of a violation.
- Officers may initiate voluntary contacts; enforcement actions must have valid gameplay grounds. A civilian may refuse a voluntary ID request or contact without automatically becoming wanted.
- No globally visible overhead wanted indicators. Information is discovered through dispatch, records, observation, and evidence; the server protects hidden suspect state.
- Players can change roles without creating permanent characters or joining staff-managed organizations, subject to legitimate custody/role restrictions.
- Consequences for actions are meaningful; servers are authoritative over money, enforcement, access, rewards, and persistence.
- RDM, VDM, abuse, and exploitation are moderation concerns, not rewardable gameplay.

### Arrest evasion (strict requirement)
Use exactly two objective, server-verifiable disconnect conditions: **wanted** and **handcuffed**.
- If a wanted player disconnects, apply a severe, persistent evasion penalty.
- If a handcuffed player disconnects, apply a severe, persistent custody-evasion penalty.
- If neither condition applies, there is no arrest-evasion disconnect penalty.
- If both conditions apply, resolve them through an explicitly designed, deterministic policy; avoid accidental duplicate punishment.
- Disable character resetting while wanted or handcuffed, with server-side protection against bypasses.
- Leaving, resetting, or death must not erase outstanding legal consequences by itself. Genuine escape accomplished through gameplay remains legitimate.
- Do not infer pursuit, proximity, detention intent, or combat activity for disconnect penalties. Do not add a pursuit-detection system to decide evasion punishment.

The owner wants extremely harsh consequences for evading the arrest system. Exact penalties, overlap handling, transaction/idempotency rules, and how to restore them reliably when a player rejoins are not yet numerically specified. Propose them for owner approval before changing live punishment policy.

## 5. Living world
Ocean County is player-driven, not an artificial population simulator.

**Explicit exclusions:** no ambient NPC pedestrians, no ambient NPC traffic, no AI criminals. Crime is player-generated. Do not create a populated simulated civilian society.

**Allowed NPCs:** incident-specific patients, collision victims or other rescue victims spawned for a particular generated event; limited service NPCs and fallback county services where necessary, e.g., to prevent an unavailable essential service from permanently blocking gameplay. Stationary service interactions such as a fleet officer fit this direction. Do not turn these into ambient population simulation.

Environmental systems create meaningful work:
- Buildings can randomly catch fire.
- Weather, power outages, road debris, snow, traffic-signal failures, and maintenance can create linked events.
- An incident may require multiple professions (e.g., fire/EMS/police/towing/Public Works).
- Give real players priority when they are available. Essential fallback services can resolve unavailable roles after a suitable delay.
- Every legitimate job should support independent play as much as practical, with cooperative opportunities. This does not mean inventing AI criminals or artificial criminal opponents. Player-driven police/criminal encounters necessarily depend on player participation.

Use a shared event director to manage generated work, avoid excess simultaneous events, prioritize player-made requests, and maintain appropriate low-population behavior. Do not make patrol dependent on constantly completing repetitive generated calls.

## 6. Emergency services
Agencies are accessible through the team menu, subject to any relevant gamepass access for particular content. No staff applications are required for ordinary entry. Each agency has a reason to exist beyond its outfit and fleet.

| Agency | Main responsibility and jurisdiction |
| --- | --- |
| Greenville Police Department (GPD) | Municipal patrol and policing within Greenville city limits |
| Ocean County Sheriff's Office (OCSO) | County policing with a focus on unincorporated areas; detention and prisoner transportation |
| Carolina State Highway Patrol (CSHP) | Statewide authority with a highway and major-road focus; traffic and collision response |
| State Bureau of Investigation (SBI) | Statewide investigative responsibilities and complex cases |
| Ocean County Fire Department (OCFD) | Fire suppression, rescue, and related emergency response |
| Ocean County EMS (OCEMS) | Emergency medical assessment, treatment, transportation, and handoff |

Jurisdictions must be **functional**, not merely descriptive. Normal patrol responsibilities, dispatch, and enforcement should reflect agency boundaries. Crossing a boundary should not physically block players, remove equipment, or prevent emergency assistance.

Design explicit mechanics for mutual aid, lawful cross-boundary pursuits, urgent assistance, joint operations, and prisoner transportation. The precise jurisdiction geometry, authority exceptions, and how assistance is recorded are future specification work.

Agency advancement and specialized qualifications may build on time served and training. Do not confuse eligibility with automatic supervisory authority. Specialized assignments are subdivisions/outfits and equipment within their parent agency, **not additional playable teams**. Their purpose is distinct responsibilities or tools rather than raw combat superiority.

## 7. Civilian life
Civilian employment is organized as directly joinable job teams/roles, parallel to emergency services. Examples include trucking, bus/taxi transportation, mechanics, towing, construction, Public Works, farming, logging, and retail work. Each should have a clear purpose, equipment and gameplay loop.

- No player-owned businesses or player-managed employees.
- No mandatory career ladders, individual job rank systems, or job-level grinding.
- Players can change employment and enjoy civilian life independently of police/crime interactions.
- Civilian progression is personal wealth, vehicles, property, customization, collections, and recreation.
- Services with real recipients (e.g., towing and repair) should support player cooperation; fallback mechanics prevent dependencies from stranding players.
- Develop recreational activities as the base game matures. Examples include fishing, boating and social/car-meet spaces; these are content directions, not first-release promises.

## 8. Crime
Criminal activity is an optional playstyle for ordinary civilians, not a separate team or permanent character class.
- Crime is player-driven; no NPC criminals.
- Broaden opportunities beyond store and bank robberies over time, without making violence a requirement.
- No criminal level, rank, reputation ladder, or progression-gated criminal unlocks.
- Progression is money and possessions, as with other civilians.
- Police discover criminal status through in-game information rather than overhead markers.
- Crime offers variable potential rewards against the risk of arrest, loss of possessions, and incarceration.
- Anti-evasion rules in Section 4 apply strictly.

Design the balancing of robbery availability and required police presence without compromising the prohibition on AI criminals. Do not promise that every form of criminal gameplay can function on an empty server.

## 9. Economy and progression
The economy must support durable long-term goals. Valuable vehicles, properties, and luxury possessions should require substantial effort. Affordable basics must remain obtainable so new players can participate.

- Emergency services use a regular duty-salary model, not reward incentives to maximize incidents or punishments.
- Legitimate civilian work earns payment for completed work and should generally be more profitable than emergency-service duty.
- Criminal payouts can be attractive but must carry risk and must not make ordinary employment obsolete.
- Fuel, repairs, fines, property expenses, customization, and other purchases create money sinks while preserving fair, enjoyable progression.
- Civilian progression is wealth and possessions; emergency-services progression can include qualifications, time served, and ranks.
- Separate cash from bank balances (Section 15).

Prior decisions and current code disagree on arrest bonuses: the state report says a flat $100 arrest payout was reinstated after an earlier duty-only policy. The current design establishes duty salary as the foundation, but the owner has not expressly reconciled that specific flat bonus in this blueprint discussion. Flag it for an explicit decision rather than silently changing it or treating it as newly approved.

All wages, prices, rates, penalties, and expected purchase times are balancing parameters, not final numbers. Use actual playtests to validate earning rates and progression.

## 10. Retention and content
Players should return because they enjoy Ocean County, not because a retention mechanic pressures them to log in.

Long-term value comes from personal wealth, collectibles, different vehicles, properties and neighborhoods, equipment, emergency-service advancement, events, social interaction, recreation, and ongoing map expansion.

Avoid compulsory daily tasks, login streak pressure, battle-pass grinding, and artificial progression resets. New content should extend the world and provide additional goals without invalidating investments players already made.

An extensive catalog is the long-term direction, not a prerequisite to a functional base game. Make a representative collection of vehicles and activities work reliably before expanding quantity.

## 11. Monetization
Free-to-play base gameplay with optional permanent, account-wide gamepass categories. Gamepasses grant access across applicable agencies, not one purchase per agency. Proposed content categories:
- **Special Teams**: eligible subdivisions/assignments, outfits and relevant loadouts across parent agencies (e.g., GPD SWAT, OCSO SERT, CSHP ERT).
- **Undercover**: undercover assignments (e.g., SBI), outfits and associated vehicles.
- **Special Equipment**: additional authorized specialized tools/equipment across applicable agencies.
- **Premium Vehicles**: exclusive civilian models or trims.
- **Premium Customization**: exclusive cosmetic items and vehicle options.
- Private server options.

Specialized assignments remain within their parent teams. Premium access does not independently grant supervisory rank, legal authority, freedom from enforcement, or immunity to consequences. Avoid monetizing objectively superior combat power. Ordinary duty should remain useful with its standard equipment. Apply agency permissions and qualification rules where relevant.

Exact access matrix, gameplay qualifications, prices, vehicle exclusivity and item allocation are not finalized. There is no approved premium vehicle storage concept. Do not introduce storage solely to monetize it. Obtain owner approval before creating products, setting Robux prices, enabling purchases or changing live commerce.

## 12. Vehicles
Vehicles are a central draw of the game, not merely transportation.
- Original fictional-brand vehicle designs grounded in real vehicle proportions, materials, handling, lighting, interiors, and audio.
- Extensive long-term range of model years, vehicle classes, prices, civilian trims and agency-specific fleets.
- Distinct acceleration, braking, handling, durability and appropriate vehicle design characteristics.
- Fuel, damage, repair, registration, ownership and records.
- Full manual control over emergency lighting, tones and sirens.

**Civilian customization:** colors, wheels, interior options, cosmetic accessories, plates, trims, and meaningful mechanical performance modifications (engine, transmission, suspension, brakes, tires, forced induction and exhaust). Upgrades have costs and vehicle-specific limits/trade-offs. Avoid making all cars equally capable or every law-enforcement vehicle inherently faster than civilian vehicles.

**Agency customization:** marked/unmarked packages, emergency lighting configuration, lightbar selection, push bumpers, unit markings and agency-approved equipment. Preserve agency branding and realistic fleet distinctions.

Vehicle storage is not approved by this blueprint. Maintain the existing no-put-away decision unless the owner specifically revisits it. Expand model quantity after a stable driving, lighting, seat, damage, spawn, ownership, and customization foundation is established.

## 13. Map and scale
Ocean County is a large, plausible southeastern coastal county. Greenville is loosely inspired by Greensboro, North Carolina, but is not a street-for-street reproduction.
- Believable urban core, suburban neighborhoods, commercial and industrial corridors, rural communities, farmland, forests, wetlands, rivers, coastal areas.
- Coherent road hierarchy, highway travel, interchanges, routes and bridges.
- Purposeful interiors and geographically appropriate employment and emergency-service locations.
- Meaningful travel distances and relatively undeveloped stretches are intentional.

Favor geographical believability over artificially keeping every player close together. Prior plans suggest 40 players, 8,000 x 8,000 studs initially and possible later expansion; these are unconfirmed targets, to be evaluated against real multi-player and mobile performance. The polished downtown is a starting area, not the final county. Make the base map functional before extending its entire footprint.

## 14. Combat, injury and death
Combat is consequential gameplay within a roleplay world, not the central game objective.
- Relatively low time-to-incapacitation, with meaningful protection rather than excessive health.
- Downed state and medical intervention; EMS should have useful rescue roles.
- Death causes loss of everything carried on the person: cash and physical carried inventory, including weapons and equipment.
- No loot from deceased players; possessions disappear. Do not create an economy that rewards killing other players for their inventory.
- Bank money, vehicle ownership and property ownership survive ordinary death.
- Standard issued emergency equipment can be reissued after respawning; loss of carried items is not necessarily loss of an account-level access entitlement.
- Death is not an automatic removal of wanted status, warrants or other outstanding legal consequences.

Precise downed, respawn, gear entitlement and medical parameters are future tuning decisions. Preserve server authority and distinguish death, departure, and ordinary reset behavior.

## 15. Banking and bank robberies
Maintain separate **carried cash** and **bank balance** ledgers.

- Death removes all on-person cash, not the bank balance.
- Depositing money protects against ordinary death, but banks have risk of successful robbery.
- A successful bank robbery deducts a portion of the bank balance of every player in the server except participating robbers.
- Robbers earn a separate predetermined payout. Their payout is independent of aggregate victim losses; do not transfer the sum of those losses to the robbers.
- Failed or abandoned robberies must not deduct bank funds.
- Deduct once per successful robbery, only using server-verified completion and participant records. Do not trust clients to choose who is exempt.
- This is a server-local event; do not debit absent players or players in other servers as though the event happened globally.
- Notify affected players through an appropriate account/communication interface. Use bounded deductions and cooldowns to prevent repeated extreme losses. Specific percentage, loss cap, payout, cooldown, zero-balance handling and participant eligibility are not finalized.

This system makes bank security relevant to civilians and emergency services while avoiding payouts that scale with victims' accumulated wealth. Test abuse scenarios and economic effects before fixing the numbers.

## 16. Player-facing UI and UX
The owner considers the current player experience, particularly the collection of buttons along the bottom of the screen, unacceptable. Replace the ad hoc interface with a deliberate, cohesive **gameplay HUD and interaction system**. UI/UX quality is a requirement for the playable base game, not a post-release cosmetic task.

**Requirements**
- Prioritize the playable 3D world. Display only useful information and immediate actions in normal gameplay.
- Remove the permanent, undifferentiated strip of action buttons. Surface contextual actions only when they are relevant to the current role, vehicle, equipped tool, object, or nearby interaction.
- Provide a clear, consistent visual hierarchy: vital status and navigation, current objective or dispatch information when relevant, temporary interaction prompts, and deeper interfaces opened on demand.
- Separate persistent HUD, transient notifications, contextual prompts, and full-screen/panel workflows. Jobs/teams, civilian phone, MDT/dispatch, stores, lockers, vehicles, banking and settings should feel like parts of one game, not isolated developer utilities.
- Emergency light and siren controls remain freely accessible when operating an eligible vehicle; hiding irrelevant controls must not mean blocking legitimate manual actions.
- Keep shortcuts discoverable and readable. Support keyboard/mouse and touch using device-appropriate presentation; use controller-compatible navigation when that platform is supported. Mobile requires intentional sizing, safe-area placement, touch targets and contextual controls rather than shrinking the desktop interface.
- Use consistent spacing, typography, contrast, iconography, terminology, feedback and visual states. Keep essential status accessible without relying on color alone. Use simple animations and visual effects only when they clarify state.
- Avoid needless confirmation dialogs, redundant permanent labels, clutter, and controls for unavailable actions. Distinguish blocked/not available reasons from actionable controls where useful.
- Maintain server authority for gameplay decisions; UI simply displays authorized state and sends valid player inputs. Never expose private wanted or suspect state to unauthorized clients.
- Build an original visual identity appropriate to Ocean County; do not make an indistinguishable copy of either inspiration's interface.

**Recommended design approach (layout details not yet approved):** prototype a minimal exploration HUD, contextual interaction prompt, expandable role menu, driving HUD, and responder dispatch/MDT workflow. Review these in actual Studio gameplay at representative desktop and mobile resolutions before proliferating the component system. Preserve functional bindings and verify every button and shortcut. The interface should be attractive, legible, responsive and easy to learn without consulting a controls manual for ordinary actions.

Validate at least first spawn, civilian free roam, job selection/work, driving, patrol and emergency response, dispatch/MDT, purchase/ownership, bank/phone, detention/arrest/jail and downed/respawn screens. Evaluate overlapping prompts, notifications, small screens, text clipping, input focus, scrolling and accessibility. Record screenshots, runtime observations and remaining issues so the owner can review the actual experience.

---

# Alignment with the existing project
The December 20 report is an audit of current implementation, not independently certified runtime behavior. Reinspect the repository and latest Obsidian notes before making edits. The following design conflicts or validation needs are especially relevant.

| Existing state as reported | Required direction |
| --- | --- |
| Single cash balance and existing phone bank view | Split carried cash and bank; migrate persistent balances safely after agreeing migration policy. |
| Robbery flat payouts without server-wide deductions | Server-local bank-balance deductions on successful bank robbery, exempt participants; independent fixed payout. |
| Wanted timer freezes offline; cuff-disconnect currently sends player to jail | Both wanted and cuffed disconnect conditions need severe persistent penalties; reset blocked for these two states; exact penalties remain undecided. |
| Criminal reputation and titles implemented | Remove progression significance and stop awarding reputation; preserve legacy profile compatibility. |
| Planned ambient NPC traffic, pedestrians, NPC criminal options | Remove from roadmap; only approved incident/fallback NPC roles. |
| NPC mechanic customers and generated tow props | Check whether each is a permitted incident/service interaction, not ambient population. |
| No geographic jurisdiction in code | Implement designed boundaries and assistance exceptions; preserve manual controls. |
| Team selection and SBI unlock behavior | Keep direct public team entry as general policy; reconcile any existing SBI unlock gates with the owner and the specific undercover gamepass. |
| Special outfits exist with arrest/hour gates | Preserve parent-agency structure; design distinct assignments and category gamepass entitlements; exact requirements need approval. |
| Older cosmetic-only monetization rule | Replace with approved category-based vehicle, cosmetic, special-team, undercover, and special-equipment access; retain fair base gameplay. |
| Only cosmetic vehicle changes | Build stable vehicle systems first; add bounded mechanical/performance upgrades as a later roadmapped layer. |
| Job proficiency/personal business concepts in older plans | No job-career grind or player-owned businesses; team-based jobs and personal possessions. |
| Flat arrest bonus currently present | Explicitly reconcile owner policy; salary remains foundational. |
| Polished downtown confined to Studio and placeholder live map | Prepare a coherent playable base map with essential facilities, validated gameplay tags and safe performance before expansion. |
| Several assets not uploaded; silent audio; limited uniforms | Complete the minimum functioning and coherent baseline using existing representative assets, then expand the collection. Upload/publish only with required permissions. |
| Cluttered bottom-screen button layout and inconsistent gameplay UI | Redesign the real gameplay HUD, contextual actions, panels and device-specific input; review in Studio as a base-game priority. |
| Nearly all new systems are static-only, multiplayer untested | Prioritize runtime, real two-player testing, low-population behavior, persistence, and performance over more systems or assets. |

# Release strategy
**Phase 1 — Make the base game work.** Establish a reliable, playable vertical slice: join roles, obtain vehicles and tools, drive, communicate, respond to a real or approved generated incident, work an available civilian job, complete an enforcement/custody flow, earn/spend money, persist state, and recover cleanly from disconnects. Use representative existing assets, a coherent playable map, and an intentional gameplay HUD with coherent desktop and mobile UX. Fix critical functional, exploit, accessibility, and test issues; do not add more vehicle variants while foundational systems remain broken.

**Phase 2 — Align fundamental systems.** Close confirmed design conflicts, including jurisdiction, economy/banking, custody evasion, job progression, and criminal progression. Build and test gamepass access architecture in a non-live/mock mode if product details are not authorized. Some of this work will overlap Phase 1 when required for the base loop.

**Phase 3 — Enrich and expand.** After foundational acceptance, extend the county, fleets, vehicle models and packages, properties, recreation, special assignments, performance customization, and other content. Grow through tested increments.

Release phases are a planning recommendation, not a fixed date or a claim of readiness. A base game is not complete merely because its code compiles.

# Decisions deliberately left open
1. Evasion penalty severity, overlap policy, and persistence details.
2. Arrest bonus retention/removal.
3. Bank deduction rate/cap, robbery payouts/cooldowns, and legacy money migration.
4. Jurisdiction boundaries and exact rules for mutual aid and cross-boundary interactions.
5. Exact rank/qualification gates, SBI baseline access, special-team content, and premium entitlement matrix/prices.
6. Real server population target and playable map bounds, validated by performance.
7. Numerical economy, vehicle performance, injury and gear tuning.
8. Asset upload permissions and release approval.
9. Final visual layout and styling of the gameplay UI, after the owner reviews functional HUD prototypes.

Record owner decisions as they are made; keep this blueprint authoritative, versioned, and separate from code-specific implementation specifications.
