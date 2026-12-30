# Dialogue data format (data/dialogue/*.yaml)

Each file is a list of entries. One entry = one INFO record (plus its DIAL topic if new).

```yaml
- id: SPXDocGreetSuspicious       # EditorID stem for the INFO (unique)
  speaker: DocMitchell            # vanilla NPC EditorID (verified in xEdit during build)
  topic: GREETING                 # GREETING | a vanilla topic EditorID | a new topic id (SPXTopic...)
  prompt: null                    # player's line (for a new topic / choice); null for greetings/barks
  type: dialogue                  # dialogue | bark (combat/idle/hello) | choice
  bark_kind: null                 # for barks: Hello | Idle | Attack | Hit | Death | Combat (vanilla subtype names)
  conditions: [IronTin, DusterWorn]   # symbolic, mapped to CTDA in build/conditions.yaml
  check: null                     # optional skill/perk check: {skill: Medicine, value: 35} or {perk: SPXInquisitorsGaze}
  text: "Line the NPC says."
  choices: [SPXDocChoiceMedicine, ...]  # follow-up player topics offered after this line
  result: null                    # optional result script snippet (GECK syntax), also mirrored to scripts/
  note: null                      # designer note, not shipped
```

Every `text` gets a silent voice file sized at max(2.0 s, 0.4 s per word) for the speaker's voice type.
Symbolic conditions are defined in `data/conditions.yaml`.
