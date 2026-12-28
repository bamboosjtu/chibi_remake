extends RefCounted
## One save generation for the envelope, rules and map fingerprints.
const VERSION := 1
const RULES_ABI := "battle-rules-v%d" % VERSION
const CONTENT_ABI := "battle-content-v%d" % VERSION
const OPTIONAL_WORLD_FIELDS := ["autoControl","entryOfficers","researchSites"]
const WORLD_FIELDS := ["rngState","encounterClock","contentRevision","rulesRevision","tick","accumulator","speedIndex","explored","projectiles","fireFields","decorResources","aiResources","groups","taskLatches","officerProgress","terrainChanges","taskEvents","objectiveDone","officerPool","playerTech","armyTech","researchJobs","ai","autoControl","entryOfficers","researchSites"]
