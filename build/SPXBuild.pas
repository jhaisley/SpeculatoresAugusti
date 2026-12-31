{
  Speculatores Augusti build script (FNVEdit script mode).
  Creates SpeculatoresAugusti.esp from scratch. Copied into xEdit's Edit Scripts\ by build/build.ps1.
  Log:      D:\dev\fnv\SpeculatoresAugusti\build\out\build.log
  Manifest: D:\dev\fnv\SpeculatoresAugusti\build\out\records.tsv (EditorID, FormID, signature)

  Section order mirrors docs/plan.md build order. Each section is a procedure; a failed lookup
  is logged as ERROR and the build continues so one run reports every problem.
}
unit SPXBuild;

const
  PLUGIN = 'SpeculatoresAugusti.esp';
  PREVPLUGIN = 'SpeculatoresAugustiPrev.esp';
  IDFILE = 'D:\dev\fnv\SpeculatoresAugusti\build\formids.tsv';
  OUTDIR = 'D:\dev\fnv\SpeculatoresAugusti\build\out\';

var
  gFile: IInterface;
  gLog, gRecs, gTexMap, gCompile: TStringList;
  gErrors: integer;
  gPrev: IInterface;
  gIds: TStringList;
  gNextLow: Cardinal;
  gCarried: TStringList;
  gPlaced: TStringList;   // placed reference EditorID=load-order FormID (refs have no top group)

// ---------------------------------------------------------------- logging
procedure Log(s: string);
begin
  gLog.Add(s);
end;

procedure Err(s: string);
begin
  gLog.Add('ERROR ' + s);
  Inc(gErrors);
end;

// ---------------------------------------------------------------- lookup
function FindRec(sig, edid: string): IInterface;
var
  i: integer;
  r: IInterface;
begin
  Result := nil;
  for i := FileCount - 1 downto 0 do begin
    r := MainRecordByEditorID(GroupBySignature(FileByIndex(i), sig), edid);
    if Assigned(r) then begin
      Result := r;
      Exit;
    end;
  end;
  Err('not found ' + sig + ' ' + edid);
end;

function NormAV(s: string): string;
begin
  Result := LowerCase(StringReplace(s, ' ', '', [rfReplaceAll]));
end;

function AVMatch(have, want: string): boolean;
begin
  Result := (NormAV(have) <> '') and (Pos(NormAV(want), NormAV(have)) = 1);
end;

// first Value Modifier MGEF (FalloutNV.esm) affecting the actor value, preferring Increase*
// MGEF archetype: xEdit 4.1.5t renamed the field "Archtype" to "Archetype"
function ArchOf(r: IInterface): string;
begin
  Result := GetElementEditValues(r, 'DATA - Data\Archetype');
  if Result = '' then Result := GetElementEditValues(r, 'DATA - Data\Archtype');
end;

function FindAVEffect(av: string): IInterface;
var
  g, r, fallback: IInterface;
  i: integer;
begin
  Result := nil;
  fallback := nil;
  g := GroupBySignature(FileByIndex(0), 'MGEF');
  for i := 0 to ElementCount(g) - 1 do begin
    r := ElementByIndex(g, i);
    if ArchOf(r) <> 'Value Modifier' then Continue;
    if not AVMatch(GetElementEditValues(r, 'DATA - Data\Actor Value'), av) then Continue;
    if Pos('increase', LowerCase(EditorID(r))) = 1 then begin
      Result := r;
      Exit;
    end;
    if not Assigned(fallback) then fallback := r;
  end;
  Result := fallback;
  if not Assigned(Result) then Err('no Value Modifier MGEF for AV ' + av);
end;

function Hex(r: IInterface): string;
begin
  Result := IntToHex(GetLoadOrderFormID(r), 8);
end;

// ---------------------------------------------------------------- record creation
// Registry FormID for an EditorID: build/formids.tsv (EDID=hex low 24 bits), seeded from the previous
// plugin so IDs match what saves already reference. New EditorIDs get the next free number.
function RegistryLow(edid: string): Cardinal;
var
  v: string;
begin
  v := gIds.Values[edid];
  if v = '' then begin
    v := IntToHex(gNextLow, 6);
    Inc(gNextLow);
    gIds.Values[edid] := v;
  end;
  Result := StrToInt('$' + v);
end;

procedure TrackAs(r: IInterface; key: string);
var
  want: Cardinal;
  holder: IInterface;
begin
  want := (GetLoadOrderFormID(r) and $FF000000) or RegistryLow(key);
  if GetLoadOrderFormID(r) <> want then begin
    holder := RecordByFormID(gFile, LoadOrderFormIDtoFileFormID(gFile, want), True);
    if Assigned(holder) then
      Err('FormID ' + IntToHex(want, 8) + ' for ' + key + ' is held by ' + Signature(holder) + ' ' + EditorID(holder) + ' (' + Name(holder) + ')')
    else
      SetLoadOrderFormID(r, want);
  end;
  gRecs.Add(key + #9 + Hex(r) + #9 + Signature(r));
end;

procedure Track(r: IInterface);
begin
  TrackAs(r, EditorID(r));
end;

function Existing(sig, edid: string): IInterface;
begin
  Result := MainRecordByEditorID(GroupBySignature(gFile, sig), edid);
end;

// Fresh copy of a vanilla record under a new EditorID; Track gives it its registry FormID.
function StableCopy(base: IInterface; newEdid: string): IInterface;
begin
  Result := nil;
  if not Assigned(base) then Exit;
  AddRequiredElementMasters(base, gFile, False);
  Result := wbCopyElementToFile(base, gFile, True, True);
  SetElementEditValues(Result, 'EDID - Editor ID', newEdid);
  Track(Result);
end;

function NewCopy(sig, baseEdid, newEdid: string): IInterface;
var
  base: IInterface;
begin
  Result := nil;
  base := FindRec(sig, baseEdid);
  if not Assigned(base) then Exit;
  Result := StableCopy(base, newEdid);
  Log('copy ' + sig + ' ' + baseEdid + ' -> ' + newEdid + ' [' + Hex(Result) + ']');
end;

function NewRec(sig, edid: string): IInterface;
var
  g: IInterface;
begin
  g := GroupBySignature(gFile, sig);
  if not Assigned(g) then g := Add(gFile, sig, True);
  Result := Add(g, sig, True);
  SetElementEditValues(Result, 'EDID - Editor ID', edid);
  Track(Result);
  Log('new ' + sig + ' ' + edid + ' [' + Hex(Result) + ']');
end;

// Get the element at path, creating each missing step on the way. xEdit 4.1.5t refuses to write
// through a path whose member doesn't exist yet (the parent rstruct isn't editable), so members are
// created explicitly, by full name first and then by their 4-character signature.
function EnsureEl(r: IInterface; path: string): IInterface;
var
  cur, nxt: IInterface;
  rest, seg: string;
begin
  Result := ElementByPath(r, path);
  if Assigned(Result) then Exit;
  cur := r;
  rest := path;
  while rest <> '' do begin
    if Pos('\', rest) > 0 then begin
      seg := Copy(rest, 1, Pos('\', rest) - 1);
      rest := Copy(rest, Pos('\', rest) + 1, Length(rest));
    end else begin
      seg := rest;
      rest := '';
    end;
    nxt := ElementByPath(cur, seg);
    if not Assigned(nxt) then begin
      Add(cur, seg, True);
      nxt := ElementByPath(cur, seg);
    end;
    if (not Assigned(nxt)) and (Copy(seg, 1, 1) <> '[') then begin
      nxt := Add(cur, Copy(seg, 1, 4), True);
      if Assigned(ElementByPath(cur, seg)) then nxt := ElementByPath(cur, seg);
    end;
    if not Assigned(nxt) then Exit;
    cur := nxt;
  end;
  Result := cur;
end;

procedure SetV(r: IInterface; path, val: string);
var
  e: IInterface;
begin
  if not Assigned(r) then Exit;
  e := EnsureEl(r, path);
  if Assigned(e) then SetEditValue(e, val)
  else SetElementEditValues(r, path, val);
  if GetElementEditValues(r, path) = '' then
    if val <> '' then Err('set failed ' + EditorID(r) + ' ' + path + ' = ' + val);
end;

procedure SetRef(r: IInterface; path: string; target: IInterface);
var
  e: IInterface;
begin
  if not (Assigned(r) and Assigned(target)) then Exit;
  AddRequiredElementMasters(target, gFile, False);
  // a missing subrecord ("EITM - Object Effect") is created by EnsureEl, by signature if need be:
  // Add by the full name alone silently does nothing (the cowl lost its effects that way)
  e := EnsureEl(r, path);
  if Assigned(e) then SetEditValue(e, Hex(target))
  else SetElementEditValues(r, path, Hex(target));
  // a value that didn't take counts as a build error (AddMessage alone never reached build.log)
  if Pos(EditorID(target), GetElementEditValues(r, path)) = 0 then Err('could not set ' + path + ' on ' + EditorID(r));
end;

// A copy of a templated vanilla NPC keeps the template flags, and each set flag makes the game take that
// part from the template instead: Vesper showed as "NCR Veteran Ranger" (Use Base Data) without her coat,
// trophy or journal (Use Inventory). Clear the given bits: $04 Factions, $80 Base Data (name),
// $100 Inventory, $200 Script. Stats and AI packages still come from the template.
procedure ClearTemplateFlags(npc: IInterface; mask: integer);
var
  f: integer;
begin
  f := GetElementNativeValues(npc, 'ACBS - Configuration\Template Flags');
  SetElementNativeValues(npc, 'ACBS - Configuration\Template Flags', f and not mask);
  if (GetElementNativeValues(npc, 'ACBS - Configuration\Template Flags') and mask) <> 0 then
    Err('template flags not cleared on ' + EditorID(npc));
  Log(EditorID(npc) + ': template flags ' + IntToHex(f, 4) + ' -> ' +
    IntToHex(GetElementNativeValues(npc, 'ACBS - Configuration\Template Flags'), 4));
end;

procedure RemovePath(r: IInterface; path: string);
var
  e: IInterface;
begin
  e := ElementByPath(r, path);
  if Assigned(e) then RemoveElement(r, e);
end;

// ---------------------------------------------------------------- textures
function StripTex(p: string): string;
begin
  Result := p;
  if Pos('textures\', LowerCase(Result)) = 1 then Result := Copy(Result, 10, Length(Result));
end;

function NormalOf(diffuse: string): string;
var
  low: string;
begin
  low := LowerCase(diffuse);
  if Copy(low, Length(low) - 5, 6) = '_d.dds' then
    Result := Copy(diffuse, 1, Length(diffuse) - 6) + '_n.dds'
  else
    Result := Copy(diffuse, 1, Length(diffuse) - 4) + '_n.dds';
end;

// one TXST per recolor job; gTexMap maps lowercased vanilla diffuse -> TXST editor id
procedure Tex(key, srcDiffuse, newDiffuse: string);
var
  t: IInterface;
  edid: string;
begin
  edid := 'SPXTex' + key;
  t := NewRec('TXST', edid);
  SetV(t, 'Textures (RGB/A)\TX00 - Base Image / Transparency', StripTex(newDiffuse));
  SetV(t, 'Textures (RGB/A)\TX01 - Normal Map / Specular', NormalOf(StripTex(srcDiffuse)));
  gTexMap.Values[LowerCase(StripTex(srcDiffuse))] := edid;
end;

// a second recolor of a diffuse that already has one: the TXST only, no map entry (see the recon duster)
procedure TexVariant(key, srcDiffuse, newDiffuse: string);
var
  t: IInterface;
begin
  t := NewRec('TXST', 'SPXTex' + key);
  SetV(t, 'Textures (RGB/A)\TX00 - Base Image / Transparency', StripTex(newDiffuse));
  SetV(t, 'Textures (RGB/A)\TX01 - Normal Map / Specular', NormalOf(StripTex(srcDiffuse)));
end;

// The mesh the game actually loads: the highest-priority loose copy among the Speculatore profile's
// enabled MO2 mods (modlist.txt lists the highest priority first), else '' (vanilla archives).
// xEdit only sees the game's Data folder, and MO2 mesh replacers (e.g. Skinned Mesh Improvement Mod
// on the Courier duster) can change shape names and order, which alternate textures depend on.
const
  MO2MODS = 'C:\Modlists\VNV\mods\';
  MO2LIST = 'C:\Modlists\VNV\profiles\Speculatore\modlist.txt';
var
  gModList: TStringList;
  gModListLoaded: boolean;

function LooseMesh(nifPath: string): string;
var
  i: integer;
  m, f: string;
begin
  Result := '';
  if not gModListLoaded then begin
    gModList := TStringList.Create;
    if FileExists(MO2LIST) then gModList.LoadFromFile(MO2LIST);
    gModListLoaded := True;
  end;
  for i := 0 to gModList.Count - 1 do begin
    m := gModList[i];
    if Copy(m, 1, 1) <> '+' then Continue;
    f := MO2MODS + Copy(m, 2, Length(m)) + '\meshes\' + nifPath;
    if FileExists(f) then begin Result := f; Exit; end;
  end;
end;

// Fill an alternate-texture array for one model, using every NiTriShape/NiTriStrips whose
// diffuse texture is in gTexMap. 3D Index counts shapes in block order (xEdit convention).
procedure AltTex(r: IInterface; modelPath, altPath, nifPath: string);
var
  nif: TwbNifFile;
  b, prop, ts: TwbNifBlock;
  props, texs: TdfElement;
  arr, entry: IInterface;
  i, j, idx, n: integer;
  diffuse, txstEdid, loose: string;
begin
  if nifPath = '' then Exit;
  nif := TwbNifFile.Create;
  try
    try
      loose := LooseMesh(nifPath);
      if loose <> '' then begin
        nif.LoadFromFile(loose);
        Log('  mesh from MO2: ' + loose);
      end else
        nif.LoadFromResource(wbNormalizeResourceName(nifPath, resMesh));
    except
      Err('cannot load nif ' + nifPath);
      Exit;
    end;
    idx := -1;
    n := 0;
    arr := nil;
    for i := 0 to nif.BlocksCount - 1 do begin
      b := nif.Blocks[i];
      if (b.BlockType <> 'NiTriShape') and (b.BlockType <> 'NiTriStrips') then Continue;
      Inc(idx);
      diffuse := '';
      props := b.Elements['Properties'];
      if Assigned(props) then
        for j := 0 to props.Count - 1 do begin
          prop := TwbNifBlock(props[j].LinksTo);
          if not Assigned(prop) then Continue;
          if not Assigned(prop.Elements['Texture Set']) then Continue;
          ts := TwbNifBlock(prop.Elements['Texture Set'].LinksTo);
          if not Assigned(ts) then Continue;
          texs := ts.Elements['Textures'];
          if Assigned(texs) and (texs.Count > 0) then diffuse := texs[0].EditValue;
        end;
      txstEdid := gTexMap.Values[LowerCase(StripTex(diffuse))];
      if txstEdid = '' then Continue;
      if not Assigned(arr) then begin
        arr := ElementByPath(r, altPath);
        if not Assigned(arr) then arr := Add(ElementByPath(r, modelPath), Copy(altPath, LastDelimiter('\', altPath) + 1, 4), True);
        if not Assigned(arr) then begin
          Err('cannot add ' + altPath + ' on ' + EditorID(r));
          Exit;
        end;
        // a freshly added array may contain one blank entry; reuse it
        if ElementCount(arr) = 1 then
          if GetElementEditValues(ElementByIndex(arr, 0), '3D Name') = '' then
            RemoveElement(arr, ElementByIndex(arr, 0));
      end;
      entry := ElementAssign(arr, HighInteger, nil, False);
      SetElementEditValues(entry, '3D Name', b.EditValues['Name']);
      SetElementEditValues(entry, 'New Texture', Hex(MainRecordByEditorID(GroupBySignature(gFile, 'TXST'), txstEdid)));
      SetElementNativeValues(entry, '3D Index', idx);
      Inc(n);
    end;
    if n = 0 then Err('no recolorable shapes in ' + nifPath + ' for ' + EditorID(r))
    else Log('  alt textures ' + IntToStr(n) + ' on ' + EditorID(r) + ' ' + altPath + ' (' + nifPath + ')');
  finally
    nif.Free;
  end;
end;

// ---------------------------------------------------------------- effects
procedure ClearEffects(r: IInterface);
begin
  RemovePath(r, 'Effects');
end;

procedure AddAVEffect(r: IInterface; av: string; mag: integer);
var
  effs, e, m: IInterface;
begin
  m := FindAVEffect(av);
  if not Assigned(m) then Exit;
  effs := ElementByPath(r, 'Effects');
  if not Assigned(effs) then begin
    effs := Add(r, 'Effects', True);
    e := ElementByIndex(effs, 0);
  end else
    e := ElementAssign(effs, HighInteger, nil, False);
  SetElementEditValues(e, 'EFID - Base Effect', Hex(m));
  SetElementNativeValues(e, 'EFIT - EFIT\Magnitude', mag);
  SetElementEditValues(e, 'EFIT - EFIT\Type', 'Self');
  SetElementEditValues(e, 'EFIT - EFIT\Actor Value', av);
end;

// a named effect that does nothing, so a scripted feature shows as a line in the Pip-Boy's EFF tab.
// Copy of a vanilla script-archetype effect with no script; flags Self + Display Name Only (0x2010),
// as on the Riot Gear helmet's "Sneak Sight". The earlier 0x390 (No Duration/Magnitude/Area) kept
// the lines out of EFF.
procedure AddNamedEffect(ench: IInterface; edid, name: string);
var
  m, effs, e: IInterface;
begin
  m := NewCopy('MGEF', 'MS14SuitEffect', edid);
  if not Assigned(m) then Exit;
  SetV(m, 'FULL - Name', name);
  RemovePath(m, 'DESC - Description');
  SetElementNativeValues(m, 'DATA - Data\Flags', $2010);
  effs := ElementByPath(ench, 'Effects');
  if not Assigned(effs) then begin
    effs := Add(ench, 'Effects', True);
    e := ElementByIndex(effs, 0);
  end else
    e := ElementAssign(effs, HighInteger, nil, False);
  SetElementEditValues(e, 'EFID - Base Effect', Hex(m));
  SetElementNativeValues(e, 'EFIT - EFIT\Magnitude', 0);
  SetElementEditValues(e, 'EFIT - EFIT\Type', 'Self');
end;

// Stealth Field as Advanced Recon does it: Stealth Boy invisibility (Chameleon 75) only while
// sneaking and standing still, with the weapon holstered or a melee weapon in hand (conditions on the
// effect, run on the wearer)
procedure AddStealthField(ench: IInterface);
var
  effs, e, conds, c: IInterface;
begin
  AddEffect(ench, FindRec('MGEF', 'StealthBoyInvis'), 'Chameleon', 75, 0);
  effs := ElementByPath(ench, 'Effects');
  e := ElementByIndex(effs, ElementCount(effs) - 1);
  conds := Add(e, 'Conditions', True);
  c := ElementByIndex(conds, 0);
  SetCtda(c, 'IsSneaking', nil, '', 1);
  c := ElementAssign(conds, HighInteger, nil, False);
  SetCtda(c, 'IsMoving', nil, '', 0);
  // weapon holstered OR a blade in hand (the OR flag joins it to the next). IsWeaponSkillType never
  // came true on the wearer in game, so the blades are a list (SPXBladeList, filled by FillBladeList)
  c := ElementAssign(conds, HighInteger, nil, False);
  SetCtda(c, 'IsWeaponOut', nil, '', 0);
  SetElementNativeValues(c, 'Type', (GetElementNativeValues(c, 'Type') and $E0) or 1);
  if not Assigned(Existing('FLST', 'SPXBladeList')) then NewRec('FLST', 'SPXBladeList');
  c := ElementAssign(conds, HighInteger, nil, False);
  SetCtda(c, 'GetEquipped', Mine('FLST', 'SPXBladeList'), '', 1);
  if ElementCount(conds) <> 4 then Err('stealth field conditions on ' + EditorID(ench));
  if GetElementEditValues(c, 'Function') <> 'GetEquipped' then Err('GetEquipped not set on ' + EditorID(ench));
  Log(EditorID(ench) + ' stealth field: ' + GetElementEditValues(ElementByIndex(conds, 0), 'Function') + ', ' +
    GetElementEditValues(ElementByIndex(conds, 1), 'Function') + ', ' + GetElementEditValues(ElementByIndex(conds, 2), 'Function') +
    ' [' + GetElementEditValues(ElementByIndex(conds, 2), 'Type') + '] ' + GetElementEditValues(c, 'Function') + ' ' +
    GetElementEditValues(c, 'Parameter #1'));
end;

// SPXBladeList: our Pugio and Venenum, plus every master one- or two-hand melee or thrown weapon whose
// name says it's a blade (knife, machete, sword, axe...), every placed explosive (animation types 11
// land mine and 12 mine drop: mines, C-4, Time Bomb, satchel and demolition charges) and every
// detonator. The recon duster's stealth field stays on with one of these drawn. Grenades are left out.
// append one form to a FLST's FormIDs (creating the array for the first)
procedure ListAppend(l, w: IInterface);
var
  arr: IInterface;
begin
  if not Assigned(w) then Exit;
  AddRequiredElementMasters(w, gFile, False);
  arr := ElementByPath(l, 'FormIDs');
  if not Assigned(arr) then begin
    arr := Add(l, 'FormIDs', True);
    SetEditValue(ElementByIndex(arr, 0), Hex(w));
  end else
    SetEditValue(ElementAssign(arr, HighInteger, nil, False), Hex(w));
end;

procedure FillBladeList;
const
  BLADEWORDS = 'knife,machete,blade,sword,cleaver,razor,katana,gladius,hatchet,axe,spear,bayonet,dagger,saber';
var
  l, rec, g: IInterface;
  i, j, k, anim, nExpl: integer;
  name: string;
  words: TStringList;
  hit: boolean;
begin
  nExpl := 0;
  l := Mine('FLST', 'SPXBladeList');
  ListAppend(l, Mine('WEAP', 'SPXWeapPugio'));
  ListAppend(l, Mine('WEAP', 'SPXWeapVenenum'));
  words := TStringList.Create;
  try
    words.CommaText := BLADEWORDS;
    for i := 0 to FileCount - 1 do begin
      if GetFileName(FileByIndex(i)) = GetFileName(gFile) then Continue;
      if SameText(GetFileName(FileByIndex(i)), PREVPLUGIN) then Continue;   // our own last build
      g := GroupBySignature(FileByIndex(i), 'WEAP');
      if not Assigned(g) then Continue;
      for j := 0 to ElementCount(g) - 1 do begin
        rec := ElementByIndex(g, j);
        if not IsMaster(rec) then Continue;
        anim := GetElementNativeValues(rec, 'DNAM - DNAM\Animation Type');
        name := LowerCase(GetElementEditValues(rec, 'FULL - Name'));
        if (name <> '') and ((anim = 11) or (anim = 12) or (Pos('detonator', name) > 0)) then begin
          ListAppend(l, rec);
          Inc(nExpl);
          Continue;
        end;
        if (anim <> 1) and (anim <> 2) and (anim <> 13) then Continue;
        if (name = '') or (Pos('lance', name) > 0) or (Pos('gauntlet', name) > 0) then Continue;
        hit := False;
        for k := 0 to words.Count - 1 do
          if Pos(words[k], name) > 0 then hit := True;
        if hit then ListAppend(l, rec);
      end;
    end;
  finally
    words.Free;
  end;
  Log('SPXBladeList: ' + IntToStr(ElementCount(ElementByPath(l, 'FormIDs'))) + ' entries, ' + IntToStr(nExpl) + ' explosives/detonators');
  if nExpl < 10 then Err('SPXBladeList has too few explosives');
  if ElementCount(ElementByPath(l, 'FormIDs')) < 10 then Err('SPXBladeList is too short');
end;

// form list of two of our items (scripts check either the original or its recon variant)
procedure PairList(edid: string; a, b: IInterface);
var
  l, arr: IInterface;
begin
  l := NewRec('FLST', edid);
  arr := Add(l, 'FormIDs', True);
  SetEditValue(ElementByIndex(arr, 0), Hex(a));
  SetEditValue(ElementAssign(arr, HighInteger, nil, False), Hex(b));
end;

function ApparelEnch(edid, name: string): IInterface;
begin
  Result := NewCopy('ENCH', 'NVDLC04ArmorDusterCourierOE', edid);
  SetV(Result, 'FULL - Name', name);
  ClearEffects(Result);
end;

// ---------------------------------------------------------------- recipes
procedure Recipe(edid, name, baseRecipe: string; skillLevel: integer; ins, outs: string);
// ins/outs: "SIG:EDID=qty;SIG:EDID=qty"
var
  r, arr, e, it: IInterface;
  parts: TStringList;
  i, p: integer;
  spec, sig, ed: string;
  pass: integer;
  listPath, itemPath, s: string;
begin
  r := NewCopy('RCPE', baseRecipe, edid);
  if not Assigned(r) then Exit;
  SetV(r, 'FULL - Name', name);
  SetElementNativeValues(r, 'DATA - Data\Level', skillLevel);
  parts := TStringList.Create;
  try
    for pass := 0 to 1 do begin
      if pass = 0 then begin s := ins; listPath := 'Ingredients'; itemPath := 'RCIL - Item'; end
      else begin s := outs; listPath := 'Outputs'; itemPath := 'RCOD - Item'; end;
      parts.Delimiter := ';';
      parts.StrictDelimiter := True;
      parts.DelimitedText := s;
      arr := ElementByPath(r, listPath);
      // trim the copied list to one entry, then reuse/extend
      while ElementCount(arr) > 1 do RemoveElement(arr, ElementByIndex(arr, ElementCount(arr) - 1));
      for i := 0 to parts.Count - 1 do begin
        spec := parts[i];
        p := Pos(':', spec);
        sig := Copy(spec, 1, p - 1);
        ed := Copy(spec, p + 1, Pos('=', spec) - p - 1);
        if i = 0 then e := ElementByIndex(arr, 0) else e := ElementAssign(arr, HighInteger, nil, False);
        it := MainRecordByEditorID(GroupBySignature(gFile, sig), ed);
        if not Assigned(it) then it := FindRec(sig, ed);
        if Assigned(it) then begin
          AddRequiredElementMasters(it, gFile, False);
          SetElementEditValues(e, itemPath, Hex(it));
        end;
        SetElementEditValues(e, 'RCQY - Quantity', Copy(spec, Pos('=', spec) + 1, 10));
      end;
    end;
  finally
    parts.Free;
  end;
end;

// ---------------------------------------------------------------- STEP 3: items
procedure BuildTextures;
begin
  Tex('pugio',          'weapons\1handmelee\1stpersoncombatknife.dds',        'spx\weapons\pugio\pugio.dds');
  Tex('silentium',      'weapons\2handrifle\huntingrifle.dds',                'spx\weapons\silentium\silentium.dds');
  Tex('silentiummods',  'weapons\2handrifle\huntingriflemods.dds',            'spx\weapons\silentium\silentiummods.dds');
  Tex('silentiumscope', 'weapons\2handrifle\huntingriflescope.dds',           'spx\weapons\silentium\silentiumscope.dds');
  Tex('silentiumclip',  'weapons\2handrifle\huntingrifleclip.dds',            'spx\weapons\silentium\silentiumclip.dds');
  Tex('venenum',        'weapons\1handmelee\throwingknife_d.dds',             'spx\weapons\venenum\venenum_d.dds');
  Tex('cestus1st',      'weapons\hand2hand\1stpersonspikedknuckles.dds',      'spx\weapons\cestus\1stpersoncestus.dds');
  Tex('cestus',         'weapons\hand2hand\spikedknuckles.dds',               'spx\weapons\cestus\cestus.dds');
  Tex('cuirassbase',    'armor\legion\legionbase.dds',                        'spx\armor\cuirass\cuirassbase.dds');
  Tex('cuirassacc',     'armor\legion\legionacc.dds',                         'spx\armor\cuirass\cuirassacc.dds');
  Tex('cuirasscloak',   'armor\legion\lecloak.dds',                           'spx\armor\cuirass\cuirasscloak.dds');
  Tex('dusterjacket',   'nvdlc04\armor\ulysses\ujacketjacket21_d.dds',        'spx\armor\duster\dusterjacket_d.dds');
  Tex('dusteroutfit',   'nvdlc04\armor\ulysses\uoutfit_d.dds',                'spx\armor\duster\dusteroutfit_d.dds');
  TexVariant('dusterreconjacket', 'nvdlc04\armor\ulysses\ujacketjacket21_d.dds', 'spx\armor\dusterrecon\dusterreconjacket_d.dds');
  TexVariant('dusterreconoutfit', 'nvdlc04\armor\ulysses\uoutfit_d.dds',         'spx\armor\dusterrecon\dusterreconoutfit_d.dds');
  // both jackets: Ulysses' "21" taken out of the specular (textures/flatten_normal.py), or it glints
  SetV(Mine('TXST', 'SPXTexdusterjacket'), 'Textures (RGB/A)\TX01 - Normal Map / Specular', 'spx\armor\duster\dusterjacket_n.dds');
  SetV(Mine('TXST', 'SPXTexdusterreconjacket'), 'Textures (RGB/A)\TX01 - Normal Map / Specular', 'spx\armor\duster\dusterjacket_n.dds');
  Tex('tent',           'architecture\legion\nv_legiotent_d.dds',             'spx\architecture\tent\spxtent_d.dds');
  Tex('vespercoat',     'armor\combatranger\combatranger.dds',                'spx\armor\vesper\vespercoat.dds');
  Tex('vesperhelmet',   'armor\combatranger\crhelmet.dds',                    'spx\armor\vesper\vesperhelmet.dds');
  // the Ranger meshes also use an environment map and mask (and the helmet a glow map); a TXST
  // without them leaves those slots blank, and the helmet renders solid white
  SetV(Mine('TXST', 'SPXTexvespercoat'), 'Textures (RGB/A)\TX02 - Environment Map Mask / ?', 'armor\combatranger\combatranger_m.dds');
  SetV(Mine('TXST', 'SPXTexvespercoat'), 'Textures (RGB/A)\TX05 - Environment Map / Unused', 'effects\shinydull_e.dds');
  SetV(Mine('TXST', 'SPXTexvesperhelmet'), 'Textures (RGB/A)\TX02 - Environment Map Mask / ?', 'armor\combatranger\crhelmet_em.dds');
  SetV(Mine('TXST', 'SPXTexvesperhelmet'), 'Textures (RGB/A)\TX03 - Glow Map / Unused', 'armor\combatranger\crhelmet_g.dds');
  SetV(Mine('TXST', 'SPXTexvesperhelmet'), 'Textures (RGB/A)\TX05 - Environment Map / Unused', 'effects\shinydull_e.dds');
  // the Frumentarii drop locker: a galvanized NCR ordnance footlocker with Legion marks (textures/gen_ncrlocker.py)
  Tex('ncrlocker',      'architecture\paradisefalls\footlocker01.dds',      'spx\clutter\ncrlocker.dds');
end;

procedure ArmorAltTex(r: IInterface);
begin
  AltTex(r, 'Male\Biped Model', 'Male\Biped Model\MODS', GetElementEditValues(r, 'Male\Biped Model\MODL - Model Filename'));
  AltTex(r, 'Male\World Model', 'Male\World Model\MO2S', GetElementEditValues(r, 'Male\World Model\MOD2 - Model Filename'));
  AltTex(r, 'Female\Biped Model', 'Female\Biped Model\MO3S', GetElementEditValues(r, 'Female\Biped Model\MOD3 - Model Filename'));
  AltTex(r, 'Female\World Model', 'Female\World Model\MO4S', GetElementEditValues(r, 'Female\World Model\MOD4 - Model Filename'));
end;

procedure BuildArmor;
var
  r, e: IInterface;
begin
  // Speculator's Duster: Courier Duster mesh, gray recolor, light, 13 DT, +5 Sneak, +10 AP, no faction
  e := ApparelEnch('SPXEnchDuster', 'Speculator''s Duster');
  AddAVEffect(e, 'Sneak', 5);
  AddAVEffect(e, 'Action Points', 10);
  // the duster's scripted features (SPXDusterScript), named so they show in the Pip-Boy's EFF tab
  // short names: the EFF column wraps long ones over the row above and pushes the stat bonuses out
  AddNamedEffect(e, 'SPXEffGrayMan', 'Gray Man');
  AddNamedEffect(e, 'SPXEffConcealedCarry', 'Concealed Carry');
  r := NewCopy('ARMO', 'NVDLC04ArmorDusterCourier', 'SPXArmorDuster');
  SetV(r, 'FULL - Name', 'Speculator''s Duster');
  SetRef(r, 'EITM - Object Effect', e);
  SetElementNativeValues(r, 'DNAM - DNAM\DT', 13.0);
  SetElementNativeValues(r, 'DATA - Data\Value', 900);
  ArmorAltTex(r);

  // Scout's Stormchaser Hat: vanilla Stormchaser Hat mesh, 2 DT, +5 Sneak. Keeps the EditorID SPXArmorCowl
  // (it was the headwrap cowl) so saves that have it keep it.
  e := ApparelEnch('SPXEnchCowl', 'Scout''s Stormchaser Hat');
  AddAVEffect(e, 'Sneak', 5);
  r := NewCopy('ARMO', 'OutfitWastelandHat02', 'SPXArmorCowl');
  if Assigned(r) then begin
    SetV(r, 'FULL - Name', 'Scout''s Stormchaser Hat');
    SetRef(r, 'EITM - Object Effect', e);
    SetElementNativeValues(r, 'DNAM - DNAM\DT', 2.0);
  end;

  // Scout's Tinted Goggles: vanilla Biker Goggles mesh (eye slots, worn with the hat), +1 PER and
  // Hunter's Sight (SPXMainScript: night vision while crouched at night or indoors)
  e := ApparelEnch('SPXEnchGoggles', 'Scout''s Tinted Goggles');
  AddAVEffect(e, 'Perception', 1);
  AddNamedEffect(e, 'SPXEffHuntersSight', 'Hunter''s Sight');
  r := NewCopy('ARMO', 'OutfitWastelandHat03', 'SPXArmorGoggles');
  if Assigned(r) then begin
    SetV(r, 'FULL - Name', 'Scout''s Tinted Goggles');
    SetRef(r, 'EITM - Object Effect', e);
  end;

  // ---- recon variants (test kit only for now): Advanced Recon's stealth field on our own items
  // Speculator's Recon Duster: the same duster recolored dark grey/black, 17 DT, Gray Man, Concealed
  // Carry (SPXDusterScript) and the Stealth Field (blades allowed: SPXBladeList)
  e := ApparelEnch('SPXEnchDusterRecon', 'Speculator''s Recon Duster');
  AddAVEffect(e, 'Sneak', 5);
  AddAVEffect(e, 'Action Points', 10);
  AddEffect(e, Mine('MGEF', 'SPXEffGrayMan'), '', 0, 0);
  AddEffect(e, Mine('MGEF', 'SPXEffConcealedCarry'), '', 0, 0);
  AddStealthField(e);
  r := NewCopy('ARMO', 'NVDLC04ArmorDusterCourier', 'SPXArmorDusterRecon');
  SetV(r, 'FULL - Name', 'Speculator''s Recon Duster');
  SetRef(r, 'EITM - Object Effect', e);
  SetElementNativeValues(r, 'DNAM - DNAM\DT', 17.0);
  SetElementNativeValues(r, 'DATA - Data\Value', 2500);
  // the map sends the duster's diffuses to the gray recolor; point them at the dark one for this item
  gTexMap.Values['nvdlc04\armor\ulysses\ujacketjacket21_d.dds'] := 'SPXTexdusterreconjacket';
  gTexMap.Values['nvdlc04\armor\ulysses\uoutfit_d.dds'] := 'SPXTexdusterreconoutfit';
  ArmorAltTex(r);
  gTexMap.Values['nvdlc04\armor\ulysses\ujacketjacket21_d.dds'] := 'SPXTexdusterjacket';
  gTexMap.Values['nvdlc04\armor\ulysses\uoutfit_d.dds'] := 'SPXTexdusteroutfit';

  // Scout's Recon Goggles: the tinted goggles with +2 PER and Hunter's Sight; SPXMainScript also adds
  // them to Advanced Recon Tech's night-vision and thermal lists when that mod is loaded
  e := ApparelEnch('SPXEnchGogglesRecon', 'Scout''s Recon Goggles');
  AddAVEffect(e, 'Perception', 2);
  AddEffect(e, Mine('MGEF', 'SPXEffHuntersSight'), '', 0, 0);
  r := NewCopy('ARMO', 'OutfitWastelandHat03', 'SPXArmorGogglesRecon');
  if Assigned(r) then begin
    SetV(r, 'FULL - Name', 'Scout''s Recon Goggles');
    SetRef(r, 'EITM - Object Effect', e);
  end;

  // scripts check these lists, so the recon variants work wherever the originals do
  PairList('SPXDusterList', Mine('ARMO', 'SPXArmorDuster'), Mine('ARMO', 'SPXArmorDusterRecon'));
  PairList('SPXGogglesList', Mine('ARMO', 'SPXArmorGoggles'), Mine('ARMO', 'SPXArmorGogglesRecon'));

  // Praetorian Speculator Cuirass: praetorian mesh, black/crimson, medium, 21 DT, +1 AGI, +5 Melee/Unarmed,
  // keeps CaesarsLegionFactionOutfitWarningScript (faction armor).
  e := ApparelEnch('SPXEnchCuirass', 'Praetorian Speculator Cuirass');
  AddAVEffect(e, 'Agility', 1);
  AddAVEffect(e, 'Melee Weapons', 5);
  AddAVEffect(e, 'Unarmed', 5);
  r := NewCopy('ARMO', 'ArmorNVCLPraetorian', 'SPXArmorCuirass');
  SetV(r, 'FULL - Name', 'Praetorian Speculator Cuirass');
  SetRef(r, 'EITM - Object Effect', e);
  SetElementNativeValues(r, 'DNAM - DNAM\DT', 21.0);
  SetElementNativeValues(r, 'DATA - Data\Value', 1500);
  SetElementNativeValues(r, 'DATA - Data\Health', 600);
  SetV(r, 'TNAM - Animation Sounds Template', Hex(FindRec('ARMO', 'ArmorMediumAudioTemplate')));
  ArmorAltTex(r);

  // Signet Ring of Augustus: +5 Speech, +5 Barter. Base: a vanilla ring-slot item (resolved below).
  e := ApparelEnch('SPXEnchRing', 'Signet Ring of Augustus');
  AddAVEffect(e, 'Speech', 5);
  AddAVEffect(e, 'Barter', 5);
  // FNV has no ring slot: invisible apparel on Body AddOn 3 (bit 19), Legion Aureus coin as world model
  r := NewCopy('ARMO', 'HeadWrap01', 'SPXSignetRing');
  if Assigned(r) then begin
    SetV(r, 'FULL - Name', 'Signet Ring of Augustus');
    SetRef(r, 'EITM - Object Effect', e);
    SetElementNativeValues(r, 'BMDT - Biped Data\Biped Flags', 524288);
    SetElementNativeValues(r, 'DNAM - DNAM\DT', 0.0);
    SetElementNativeValues(r, 'DATA - Data\Value', 250);
    SetElementNativeValues(r, 'DATA - Data\Weight', 0.1);
    RemovePath(r, 'Male\Biped Model');
    RemovePath(r, 'Female\Biped Model');
    SetV(r, 'Male\World Model\MOD2 - Model Filename', 'clutter\Money\LegionMoney25.NIF');
    // Pip-Boy icon: our own (build/gen_ringicon.py), not the head wrap's bandana
    SetElementEditValues(r, 'Male\ICON', 'Interface\spx\signet_ring.dds');
    if GetElementEditValues(r, 'Male\ICON') <> 'Interface\spx\signet_ring.dds' then Err('ring icon not set');
    RemovePath(r, 'SCRI - Script');
  end;
end;

// hand-to-hand weapons draw their 1st-person look from a FLST of ARMO (BIPL). Copy list + armors, recolor.
procedure WeapBipedList(w: IInterface);
var
  lst, nlst, arr, it, na: IInterface;
  i: integer;
begin
  lst := LinksTo(ElementBySignature(w, 'BIPL'));
  if not Assigned(lst) then Exit;
  nlst := StableCopy(lst, 'SPXBipl' + Copy(EditorID(w), 4, 99));
  arr := ElementByPath(nlst, 'FormIDs');
  for i := 0 to ElementCount(arr) - 1 do begin
    it := LinksTo(ElementByIndex(arr, i));
    if not Assigned(it) then Continue;
    if (Signature(it) <> 'ARMO') and (Signature(it) <> 'ARMA') then Continue;
    na := StableCopy(it, 'SPXBipl' + Copy(EditorID(w), 4, 99) + IntToStr(i));
    ArmorAltTex(na);
    SetEditValue(ElementByIndex(arr, i), Hex(na));
  end;
  SetElementEditValues(w, 'BIPL - Biped Model List', Hex(nlst));
end;

procedure WeapAltTex(w: IInterface);
var
  i: integer;
  st, nst: IInterface;
  key: string;
begin
  AltTex(w, 'Model', 'Model\MODS', GetElementEditValues(w, 'Model\MODL - Model FileName'));
  AltTex(w, 'World Model', 'World Model\MO4S', GetElementEditValues(w, 'World Model\MOD4 - Model Filename'));
  WeapBipedList(w);
  // first-person STATs: copy each linked STAT as new, alt-texture it, relink
  for i := 0 to 7 do begin
    if i = 0 then key := 'WNAM - 1st Person Model' else key := 'WNM' + IntToStr(i) + ' - 1st Person Model';
    st := nil;
    if i = 0 then st := LinksTo(ElementByPath(w, 'WNAM - 1st Person Model'))
    else st := LinksTo(ElementBySignature(w, 'WNM' + IntToStr(i)));
    if not Assigned(st) then Continue;
    nst := StableCopy(st, 'SPX1st' + Copy(EditorID(w), 4, 99) + IntToStr(i));
    AltTex(nst, 'Model', 'Model\MODS', GetElementEditValues(nst, 'Model\MODL - Model FileName'));
    if i = 0 then SetElementEditValues(w, 'WNAM - 1st Person Model', Hex(nst))
    else SetEditValue(ElementBySignature(w, 'WNM' + IntToStr(i)), Hex(nst));   // an empty path does nothing
    if (i > 0) and (Pos(EditorID(nst), GetEditValue(ElementBySignature(w, 'WNM' + IntToStr(i)))) = 0) then
      Err('first-person model ' + IntToStr(i) + ' not relinked on ' + EditorID(w));
  end;
end;

// The Silentium's scope is standard (2.5x), not a mod: every model slot takes the scoped variant of
// its mod combination, "Scope from Mod" is cleared and the sight FOV is 30 (2.5x of the default 75).
// Weapon mod 2 (Long Scope) is then Increase Zoom on top. Run before WeapAltTex.
// slot i of a weapon's model set: 0 = no mods, else mod bits 1 (mod 1), 2 (mod 2), 4 (mod 3)
function WeapModelSlot(w: IInterface; firstPerson: boolean; i: integer): IInterface;
begin
  if firstPerson then begin
    if i = 0 then Result := ElementBySignature(w, 'WNAM')
    else Result := ElementBySignature(w, 'WNM' + IntToStr(i));
  end else begin
    if i = 0 then Result := ElementByPath(w, 'Model\MODL - Model FileName')
    else Result := ElementBySignature(w, 'MWD' + IntToStr(i));
  end;
end;

procedure SilentiumScope(w: IInterface);
var
  worldOld, firstOld: TStringList;
  i: integer;
begin
  worldOld := TStringList.Create;
  firstOld := TStringList.Create;
  for i := 0 to 7 do begin
    worldOld.Add(GetEditValue(WeapModelSlot(w, False, i)));
    firstOld.Add(IntToStr(GetNativeValue(WeapModelSlot(w, True, i))));
  end;
  // slot i takes the model of the same mod combination with the scope (mod 2, bit 2) added
  for i := 0 to 7 do begin
    SetEditValue(WeapModelSlot(w, False, i), worldOld[i or 2]);
    SetNativeValue(WeapModelSlot(w, True, i), StrToInt(firstOld[i or 2]));
  end;
  worldOld.Free;
  firstOld.Free;
  if Pos('Scope', GetElementEditValues(w, 'Model\MODL - Model FileName')) = 0 then
    Err('Silentium base model is not the scoped one');
  SetElementEditValues(w, 'DNAM - DNAM\Flags 2\Scope from Mod', '0');
  if GetElementEditValues(w, 'DNAM - DNAM\Flags 2\Scope from Mod') = '1' then
    Err('Silentium still has Scope from Mod');
  SetElementNativeValues(w, 'DNAM - DNAM\Sight FOV', 30.0);
end;

// The Silentium sounds and looks suppressed: the Sniper Rifle's suppressor-mod fire sounds (vanilla's
// suppressed .308) with no distant echo, and its own copy of the .308 projectile without the muzzle
// flash (flag, flash model and flash light).
procedure SilentiumQuiet(w: IInterface);
var
  p, snd, e: IInterface;
  flags: Cardinal;
begin
  snd := ElementByPath(w, 'Sound - Gun');
  if Assigned(snd) then begin
    while ElementCount(snd) > 1 do RemoveElement(snd, ElementByIndex(snd, ElementCount(snd) - 1));
    SetEditValue(ElementByIndex(snd, 0), Hex(FindRec('SOUN', 'WPNRifleSniperModFire3D')));
  end else
    Err('Silentium has no Sound - Gun');
  SetV(w, 'XNAM - Sound - Gun - Shoot 2D', Hex(FindRec('SOUN', 'WPNRifleSniperModFire2D')));
  if Pos('SniperModFire', GetElementEditValues(w, 'XNAM - Sound - Gun - Shoot 2D')) = 0 then
    Err('Silentium 2D fire sound not set');

  p := NewCopy('PROJ', '308BulletProjectile', 'SPXProj308Subsonic');
  SetV(p, 'FULL - Name', '.308 Subsonic Bullet');
  flags := GetElementNativeValues(p, 'DATA - Data\Flags');
  SetElementNativeValues(p, 'DATA - Data\Flags', flags and not $8);   // Muzzle Flash
  e := ElementBySignature(p, 'NAM1');
  if Assigned(e) then RemoveElement(p, e);                          // muzzle flash model
  e := ElementBySignature(p, 'NAM2');
  if Assigned(e) then RemoveElement(p, e);
  if Assigned(ElementByPath(p, 'DATA - Data\Muzzle Flash - Light')) then
    SetElementEditValues(p, 'DATA - Data\Muzzle Flash - Light', '00000000');
  if (GetElementNativeValues(p, 'DATA - Data\Flags') and $8) <> 0 then Err('muzzle flash flag still set on SPXProj308Subsonic');
  // subsonic: no Supersonic flag. Speed is left alone: the bullet is hitscan, so speed has no effect.
  SetElementNativeValues(p, 'DATA - Data\Flags', GetElementNativeValues(p, 'DATA - Data\Flags') and not $80);
  Log('SPXProj308Subsonic flags ' + GetElementEditValues(p, 'DATA - Data\Flags'));
  if (GetElementNativeValues(p, 'DATA - Data\Flags') and $80) <> 0 then Err('Supersonic flag still set on SPXProj308Subsonic');
  SetRef(w, 'DNAM - DNAM\Projectile', p);   // FNV keeps the projectile in DNAM, not DATA
end;

// AMEF: multiply one stat (Type is the AMEF enum name, e.g. 'Damage Mod')
function NewAmmoEffect(edid, name, typ: string; mult: double): IInterface;
var
  e: IInterface;
begin
  Result := NewRec('AMEF', edid);
  SetV(Result, 'FULL - Name', name);
  SetV(Result, 'DATA - Data\Type', typ);
  SetV(Result, 'DATA - Data\Operation', 'Multiply');
  e := EnsureEl(Result, 'DATA - Data\Value');
  if Assigned(e) then SetNativeValue(e, mult);
  if Abs(GetElementNativeValues(Result, 'DATA - Data\Value') - mult) > 0.001 then Err('AMEF value not set on ' + edid);
  Log('AMEF ' + edid + ': ' + GetElementEditValues(Result, 'DATA - Data\Type') + ' ' +
    GetElementEditValues(Result, 'DATA - Data\Operation') + ' ' + GetElementEditValues(Result, 'DATA - Data\Value'));
end;

// append an ammo effect to an AMMO's 'Ammo Effects' (RCIL) list, keeping any it already has
procedure AddAmmoEffect(ammo, eff: IInterface);
var
  lst, e: IInterface;
  i, before: integer;
begin
  if not (Assigned(ammo) and Assigned(eff)) then Exit;
  lst := ElementByPath(ammo, 'Ammo Effects');
  if not Assigned(lst) then begin
    lst := EnsureEl(ammo, 'Ammo Effects');
    e := ElementByIndex(lst, 0);           // a new list comes with one empty entry
  end else
    e := nil;
  before := ElementCount(lst);
  for i := 0 to ElementCount(lst) - 1 do
    if GetNativeValue(ElementByIndex(lst, i)) = 0 then e := ElementByIndex(lst, i);
  if not Assigned(e) then e := ElementAssign(lst, HighInteger, nil, False);
  SetEditValue(e, Hex(eff));
  if GetNativeValue(e) <> GetLoadOrderFormID(eff) then Err('could not add ' + EditorID(eff) + ' to ' + EditorID(ammo));
  Log('ammo effects on ' + EditorID(ammo) + ': ' + IntToStr(ElementCount(ElementByPath(ammo, 'Ammo Effects'))) +
    ' (was ' + IntToStr(before) + ')');
end;

procedure BuildWeapons;
var
  w, m, ammoList, a, ench, lst: IInterface;
begin
  // ---- ammo first (Silentium's list references it)
  a := NewCopy('AMMO', 'Ammo308', 'SPXAmmo308Subsonic');
  SetV(a, 'FULL - Name', '.308, Subsonic');
  // ammo effects: 0.9x damage, 0.85x condition decay (the vanilla Bulk/Special pattern). FNV ammo
  // effects have no crit or speed type: the crit bonus is a Silentium entry in SPXPerkWeaponBonuses
  // (the Silentium fires only this ammo) and the lower speed is on SPXProj308Subsonic.
  AddAmmoEffect(a, NewAmmoEffect('SPXAmmoEffectSubsonicDamage', 'Damage Reduction', 'Damage Mod', 0.9));
  AddAmmoEffect(a, NewAmmoEffect('SPXAmmoEffectSubsonicCondition', 'COND Decay Reduction', 'Weapon Condition Mod', 0.85));
  // the Silentium takes only subsonic .308: its list holds just that one ammo
  ammoList := NewCopy('FLST', 'AmmoList308', 'SPXAmmoList308');
  if Assigned(ammoList) then begin
    lst := ElementByPath(ammoList, 'FormIDs');
    while ElementCount(lst) > 1 do RemoveElement(lst, ElementByIndex(lst, ElementCount(lst) - 1));
    // SetElementEditValues with an empty path does nothing; set the entry itself
    SetEditValue(ElementByIndex(lst, 0), Hex(a));
    if GetNativeValue(ElementByIndex(lst, 0)) <> GetLoadOrderFormID(a) then
      Err('SPXAmmoList308 does not hold SPXAmmo308Subsonic');
  end;

  // ---- Silentium (Hunting Rifle base)
  w := NewCopy('WEAP', 'WeapHuntingRifle', 'SPXWeapSilentium');
  SetV(w, 'FULL - Name', 'Silentium');
  SetRef(w, 'NAM0 - Ammo', ammoList);
  SetElementNativeValues(w, 'DATA - DATA\Base Damage', 80);
  SetElementNativeValues(w, 'DATA - DATA\Clip Size', 10);
  SetElementNativeValues(w, 'DATA - DATA\Health', 600);
  SetElementNativeValues(w, 'DATA - DATA\Weight', 4.2);
  SetElementNativeValues(w, 'DATA - DATA\Value', 4000);
  SetElementNativeValues(w, 'DNAM - DNAM\Override - Action Points', 20.0);
  SetElementNativeValues(w, 'DNAM - DNAM\Strength Req', 3);
  SetElementNativeValues(w, 'DNAM - DNAM\Skill Req', 25);
  SetElementNativeValues(w, 'DNAM - DNAM\Value A - Mod 1', 10.0);  // ext mag: 10 -> 20
  SetElementNativeValues(w, 'DNAM - DNAM\Value A - Mod 2', 20.0);  // scope: +20 zoom
  SetV(w, 'DNAM - DNAM\Effect - Mod 3', 'Decrease Weight');
  SetElementNativeValues(w, 'DNAM - DNAM\Value A - Mod 3', 5.0);   // carbon fiber: -5 weight
  SetElementNativeValues(w, 'CRDT - Critical Data\Critical Damage', 80);
  SetElementNativeValues(w, 'CRDT - Critical Data\Crit % Mult', 3.0);
  SetV(w, 'VNAM - Sound Level', 'Silent');
  SilentiumQuiet(w);
  SilentiumScope(w);
  m := NewCopy('IMOD', 'ModNVHuntingRifleExtMag', 'SPXModSilentiumMag');
  SetV(m, 'FULL - Name', 'Silentium Extended Magazine');
  SetV(m, 'DESC - Description', 'Holds up to 20 rounds.');
  SetRef(w, 'WMI1 - Weapon Mod 1', m);
  m := NewCopy('IMOD', 'ModNVHuntingRifleScope', 'SPXModSilentiumScope');
  SetV(m, 'FULL - Name', 'Silentium Long Scope');
  SetV(m, 'DESC - Description', 'Adds +20 zoom.');
  SetRef(w, 'WMI2 - Weapon Mod 2', m);
  m := NewCopy('IMOD', 'ModNVHuntingRifleCustomAction', 'SPXModSilentiumCarbon');
  SetV(m, 'FULL - Name', 'Silentium Carbon Fiber Parts');
  SetV(m, 'DESC - Description', 'Reduces weight by 5.');
  SetRef(w, 'WMI3 - Weapon Mod 3', m);
  WeapAltTex(w);

  // ---- Pugio Augusti (combat knife): fast, 3.5x crit. Sneak-crit bonus lives in SPXPerkWeaponBonuses.
  w := NewCopy('WEAP', 'WeapKnifeCombat', 'SPXWeapPugio');
  SetV(w, 'FULL - Name', 'Pugio Augusti');
  SetElementNativeValues(w, 'DNAM - DNAM\Animation Multiplier', 1.6);
  SetElementNativeValues(w, 'DNAM - DNAM\Animation Attack Multiplier', 1.6);
  SetElementNativeValues(w, 'CRDT - Critical Data\Crit % Mult', 3.5);
  SetElementNativeValues(w, 'DATA - DATA\Value', 600);
  WeapAltTex(w);

  // ---- Venenum Throwing Blades (enchantment added in step 4 with the poison effects)
  w := NewCopy('WEAP', 'WeapNVThrowingKnife', 'SPXWeapVenenum');
  SetV(w, 'FULL - Name', 'Venenum Throwing Blades');
  WeapAltTex(w);

  // ---- Praetorian Weighted Cestus (spiked knuckles): fast, high limb damage
  w := NewCopy('WEAP', 'WeapSpikedKnuckles', 'SPXWeapCestus');
  SetV(w, 'FULL - Name', 'Praetorian Weighted Cestus');
  SetElementNativeValues(w, 'DNAM - DNAM\Animation Multiplier', 1.3);
  SetElementNativeValues(w, 'DNAM - DNAM\Animation Attack Multiplier', 1.3);
  SetElementNativeValues(w, 'DNAM - DNAM\Limb Dmg Mult', 1.5);
  WeapAltTex(w);
end;

procedure BuildRecipes;
begin
  Recipe('SPXRecipe308Subsonic', '.308, Subsonic', 'Recipe308', 25,
    'MISC:Case308=1;MISC:Lead=22;MISC:PowderRifle=3;MISC:PrimerLargeRifle=1',
    'AMMO:SPXAmmo308Subsonic=1');
  Recipe('SPXRecipe308SubsonicBatch', '.308, Subsonic (x10)', 'Recipe308HandLoad', 25,
    'MISC:Case308=10;MISC:Lead=198;MISC:PowderRifle=27;MISC:PrimerLargeRifle=10',
    'AMMO:SPXAmmo308Subsonic=10');
  // convert a regular .308: pull the bullet, seat a heavier one (+5 lead), drop powder (2 of 5 come back)
  Recipe('SPXRecipe308SubsonicConvert', '.308, Subsonic (from .308)', 'Recipe308', 25,
    'AMMO:Ammo308=1;MISC:Lead=5',
    'AMMO:SPXAmmo308Subsonic=1;MISC:PowderRifle=2');
  Recipe('SPXRecipe308SubsonicBreakdown', 'Breakdown .308, Subsonic', 'RecipeBreakdown308', 25,
    'AMMO:SPXAmmo308Subsonic=1',
    'MISC:Case308=1;MISC:Lead=19;MISC:PowderRifle=2;MISC:PrimerLargeRifle=1');
end;

// ---------------------------------------------------------------- STEP 4: scripts, effects, perks
const
  SCRIPTDIR = 'D:\dev\fnv\SpeculatoresAugusti\scripts\';

function Mine(sig, edid: string): IInterface;
begin
  Result := MainRecordByEditorID(GroupBySignature(gFile, sig), edid);
  if not Assigned(Result) then Err('own record missing ' + sig + ' ' + edid);
end;

// SCPT from scripts\<edid>.gek; type = Object | Quest | Effect. Compiled later by GECK Recompile All.
function NormSrc(t: string): string;
begin
  Result := Trim(StringReplace(t, #13#10, #10, [rfReplaceAll]));
end;

// point SCRO references that target the previous plugin at the same record in the new plugin
procedure RetargetScriptRefs(r: IInterface);
var
  i: integer;
  e, t: IInterface;
begin
  for i := 0 to ElementCount(r) - 1 do begin
    e := ElementByIndex(r, i);
    if ElementCount(e) > 0 then RetargetScriptRefs(e);
    if Signature(e) <> 'SCRO' then Continue;
    t := LinksTo(e);
    if not Assigned(t) then Continue;
    if not SameText(GetFileName(GetFile(t)), PREVPLUGIN) then Continue;
    SetEditValue(e, IntToHex((GetLoadOrderFormID(ContainingMainRecord(r)) and $FF000000) or (GetLoadOrderFormID(t) and $00FFFFFF), 8));
  end;
end;

function Script(edid, typ: string): IInterface;
var
  src: TStringList;
  want: string;
  prev: IInterface;
begin
  src := TStringList.Create;
  try
    src.LoadFromFile(SCRIPTDIR + edid + '.gek');
    want := src.Text;
  finally
    src.Free;
  end;
  prev := nil;
  if Assigned(gPrev) then prev := MainRecordByEditorID(GroupBySignature(gPrev, 'SCPT'), edid);
  if Assigned(prev) and Assigned(ElementBySignature(prev, 'SCDA')) and
     (NormSrc(GetElementEditValues(prev, 'SCTX - Script Source')) = NormSrc(want)) then begin
    AddRequiredElementMasters(prev, gFile, False);
    Result := wbCopyElementToFile(prev, gFile, True, True);
    Track(Result);
    gCarried.Add(edid);   // SCRO refs retargeted once every record exists
    Log('carried compiled SCPT ' + edid + ' [' + Hex(Result) + ']');
    Exit;
  end;
  Result := NewRec('SCPT', edid);
  SetV(Result, 'SCHR - Basic Script Data\Type', typ);
  if not Assigned(ElementBySignature(Result, 'SCTX')) then Add(Result, 'SCTX', True);
  SetElementEditValues(Result, 'SCTX - Script Source', want);
  if Length(GetElementEditValues(Result, 'SCTX - Script Source')) < 10 then
    Err('script source not stored for ' + edid);
  gCompile.Add(edid);
  Log('NEEDS COMPILE ' + edid);
end;

// Every reputation (REPU) in the loaded masters, for Gray Man's drift (SPXFnGrayDrift). Built from
// the data rather than a fixed list, so DLC or patch reputations are picked up too.
procedure BuildGrayManReps;
var
  l, arr, e, g, rec: IInterface;
  i, j, n: integer;
begin
  l := NewRec('FLST', 'SPXGrayManReps');
  n := 0;
  for i := 0 to FileCount - 1 do begin
    g := GroupBySignature(FileByIndex(i), 'REPU');
    if not Assigned(g) then Continue;
    for j := 0 to ElementCount(g) - 1 do begin
      rec := ElementByIndex(g, j);
      if not IsMaster(rec) then Continue;   // an override is the same reputation
      if n = 0 then begin
        arr := Add(l, 'FormIDs', True);
        e := ElementByIndex(arr, 0);
      end else
        e := ElementAssign(arr, HighInteger, nil, False);
      SetEditValue(e, Hex(rec));
      Inc(n);
    end;
  end;
  if n = 0 then Err('no REPU records for SPXGrayManReps')
  else Log('SPXGrayManReps: ' + IntToStr(n) + ' reputations');
end;

procedure BuildScripts;
begin
  BuildGrayManReps;
  Script('SPXMainScript', 'Quest');
  Script('SPXDusterQuestScript', 'Quest');
  Script('SPXDusterScript', 'Object');
  Script('SPXFnNonFactionGear', 'Object');
  Script('SPXFnMask', 'Object');
  Script('SPXFnDriftOne', 'Object');
  Script('SPXFnRepValue', 'Object');
  Script('SPXFnGrayDrift', 'Object');
  Script('SPXFnOnHit', 'Object');
  Script('SPXFnDogSynergy', 'Object');
  Script('SPXFnSignetTruce', 'Object');
  SetRef(Mine('ARMO', 'SPXArmorDuster'), 'SCRI - Script', Mine('SCPT', 'SPXDusterScript'));
  SetRef(Mine('ARMO', 'SPXArmorDusterRecon'), 'SCRI - Script', Mine('SCPT', 'SPXDusterScript'));
end;

// first Value Modifier MGEF for an actor value whose EditorID starts with prefix
function FindAVEffectPref(av, prefix: string): IInterface;
var
  g, r: IInterface;
  i: integer;
begin
  Result := nil;
  g := GroupBySignature(FileByIndex(0), 'MGEF');
  for i := 0 to ElementCount(g) - 1 do begin
    r := ElementByIndex(g, i);
    if ArchOf(r) <> 'Value Modifier' then Continue;
    if not AVMatch(GetElementEditValues(r, 'DATA - Data\Actor Value'), av) then Continue;
    if (Pos(LowerCase(prefix), LowerCase(EditorID(r))) = 1) or (Pos('damage', LowerCase(EditorID(r))) = 1) or (Pos('decrease', LowerCase(EditorID(r))) = 1) then begin
      Result := r;
      Log('  ' + av + ' effect -> ' + EditorID(r));
      Exit;
    end;
  end;
  Log('  no ' + prefix + '/Damage/Decrease MGEF for AV ' + av + ' (caller falls back to a negative Increase effect)');
end;

procedure AddEffect(r, mgef: IInterface; av: string; mag, dur: integer);
var
  effs, e: IInterface;
begin
  if not Assigned(mgef) then Exit;
  AddRequiredElementMasters(mgef, gFile, False);
  effs := ElementByPath(r, 'Effects');
  if not Assigned(effs) then begin
    effs := Add(r, 'Effects', True);
    e := ElementByIndex(effs, 0);
  end else
    e := ElementAssign(effs, HighInteger, nil, False);
  SetElementEditValues(e, 'EFID - Base Effect', Hex(mgef));
  SetElementNativeValues(e, 'EFIT - EFIT\Magnitude', mag);
  SetElementNativeValues(e, 'EFIT - EFIT\Duration', dur);
  SetElementEditValues(e, 'EFIT - EFIT\Type', 'Self');
  if av <> '' then begin
    // use the effect's own actor value spelling (xEdit's enum names differ from script names)
    if GetElementEditValues(mgef, 'DATA - Data\Actor Value') <> '' then
      SetElementEditValues(e, 'EFIT - EFIT\Actor Value', GetElementEditValues(mgef, 'DATA - Data\Actor Value'))
    else
      SetElementEditValues(e, 'EFIT - EFIT\Actor Value', av);
  end;
end;

function ActorSpell(edid, name: string): IInterface;
begin
  Result := NewCopy('SPEL', 'CazadorPoison', edid);
  SetV(Result, 'FULL - Name', name);
  SetV(Result, 'SPIT - SPIT\Type', 'Actor Effect');
  RemovePath(Result, 'Effects');
end;

procedure BuildEffects;
var
  m, s: IInterface;
begin
  // Marked: harmless marker effect (Sneak +0) the trait's crit entry point checks with HasMagicEffect
  m := NewCopy('MGEF', 'IncreaseSkillSneak', 'SPXMgefMarked');
  SetV(m, 'FULL - Name', 'Marked');
  SetV(m, 'DESC - Description', 'Observed by a Speculator.');
  s := ActorSpell('SPXSpellMarked', 'Marked');
  AddEffect(s, m, 'Sneak', 0, 30);

  // Venenum: 5 s paralysis + 10 dmg/s poison for 5 s (applied by SPXFnOnHit to unaware targets)
  s := ActorSpell('SPXSpellVenenum', 'Venenum');
  AddEffect(s, FindRec('MGEF', 'Paralysis'), '', 1, 5);
  AddEffect(s, FindRec('MGEF', 'Poison'), 'Health', 10, 5);

  // Neurotoxin Haze (Venomous Blade): -20% speed, -2 PER for 10 s
  s := ActorSpell('SPXSpellNeurotoxin', 'Neurotoxin Haze');
  // no detrimental Speed Mult effect in vanilla: copy the increase one and flag it Hostile + Detrimental
  m := NewCopy('MGEF', 'IncreaseSpeedMult', 'SPXMgefSlow');
  SetV(m, 'FULL - Name', 'Neurotoxin Haze');
  SetElementNativeValues(m, 'DATA - Data\Flags', GetElementNativeValues(m, 'DATA - Data\Flags') or 5);
  AddEffect(s, m, 'Speed Mult', 20, 10);
  m := FindAVEffectPref('Perception', 'Reduce');
  if Assigned(m) then AddEffect(s, m, 'Perception', 2, 10) else AddEffect(s, FindAVEffect('Perception'), 'Perception', -2, 10);

  // guard-dog HUD note
  m := NewCopy('MESG', 'VCGTutorialJump', 'SPXMsgGuardDog');
  SetV(m, 'FULL - Name', 'Shadow of Rome');
  SetV(m, 'DESC - Description', 'The guard dog sniffs your sleeve, lowers its ears, and steps aside.');
  SetElementNativeValues(m, 'TNAM - Display Time', 6);
end;

// ---- perk helpers
function FindEff(perkEdid, entryPoint: string): IInterface;
var
  p, effs, e: IInterface;
  i: integer;
begin
  Result := nil;
  p := FindRec('PERK', perkEdid);
  if not Assigned(p) then Exit;
  effs := ElementByPath(p, 'Effects');
  for i := 0 to ElementCount(effs) - 1 do begin
    e := ElementByIndex(effs, i);
    if SameText(GetElementEditValues(e, 'DATA - Effect Data\Entry Point\Entry Point'), entryPoint) then begin
      Result := e;
      Exit;
    end;
  end;
  Err('no ' + entryPoint + ' effect on ' + perkEdid);
end;

// copy a vanilla perk as a fresh shell: new name/desc, no effects yet (returns perk)
function PerkShell(base, edid, name, desc: string): IInterface;
begin
  Result := NewCopy('PERK', base, edid);
  SetV(Result, 'FULL - Name', name);
  SetV(Result, 'DESC - Description', desc);
end;

// append a copy of a vanilla effect; returns the new effect element
function AppendEff(p, srcEff: IInterface): IInterface;
var
  effs: IInterface;
begin
  Result := nil;
  if not Assigned(srcEff) then Exit;
  effs := ElementByPath(p, 'Effects');
  if not Assigned(effs) then effs := Add(p, 'Effects', True);
  Result := ElementAssign(effs, HighInteger, srcEff, False);
end;

// tag the template's own effects (priority 99) before appending, then drop exactly those
function MarkEffects(p: IInterface): integer;
var
  effs: IInterface;
  i, k, n: integer;
begin
  // marking changes priority, which can re-sort the array: mark one unmarked effect per pass
  effs := ElementByPath(p, 'Effects');
  n := ElementCount(effs);
  for k := 1 to n do
    for i := 0 to ElementCount(effs) - 1 do
      if GetElementNativeValues(ElementByIndex(effs, i), 'PRKE - Header\Priority') <> 99 then begin
        SetElementNativeValues(ElementByIndex(effs, i), 'PRKE - Header\Priority', 99);
        Break;
      end;
  Result := n;
end;

procedure DropFirstEffects(p: IInterface; n: integer);
var
  effs: IInterface;
  i: integer;
begin
  effs := ElementByPath(p, 'Effects');
  for i := ElementCount(effs) - 1 downto 0 do
    if GetElementNativeValues(ElementByIndex(effs, i), 'PRKE - Header\Priority') = 99 then
      RemoveElement(effs, ElementByIndex(effs, i));
end;

procedure SetEffFloat(e: IInterface; v: double);
begin
  SetElementNativeValues(e, 'Entry Point Function Parameters\EPFD - Data\Float', v);
end;

function PerkCond(e: IInterface; tab: integer): IInterface;
begin
  Result := ElementByIndex(ElementByPath(e, 'Perk Conditions'), tab);
end;

procedure SetCtda(c: IInterface; func: string; param: IInterface; paramText: string; value: double);
begin
  SetElementEditValues(c, 'Function', func);
  if Assigned(param) then begin
    AddRequiredElementMasters(param, gFile, False);
    SetElementEditValues(c, 'Parameter #1', Hex(param));
  end else if paramText <> '' then
    SetElementEditValues(c, 'Parameter #1', paramText);
  SetElementNativeValues(c, 'Comparison Value', value);
end;

// requirement conditions on a BetterCriticals copy: [skill >= value] and [HasPerk trait >= 1]
procedure Requirements(p: IInterface; skill: string; value: integer; minLevel: integer);
var
  conds: IInterface;
begin
  conds := ElementByPath(p, 'Conditions');
  SetCtda(ElementByIndex(conds, 0), 'GetPermanentActorValue', nil, skill, value);
  SetCtda(ElementByIndex(conds, 1), 'HasPerk', Mine('PERK', 'SPXTraitSpeculator'), '', 1);
  SetElementNativeValues(p, 'DATA - Data\Min Level', minLevel);
end;

procedure BuildPerks;
var
  p, e, pcs: IInterface;
  n: integer;
begin
  // ---- Trait: Speculator Augusti
  p := PerkShell('Kamikaze', 'SPXTraitSpeculator', 'Speculator Augusti',
    'You serve Caesar as one of his Speculatores. You move 15% faster while crouched and sneak better in ' +
    'non-faction clothing. Humans you have studied through binoculars or a scope for two seconds take 20% more ' +
    'critical damage from you. But you trust Legion remedies over profligate medicine: healing items restore 25% less.');
  n := MarkEffects(p);
  e := AppendEff(p, FindEff('Ninja', 'Calculate My Critical Hit Damage'));     // owner tab + weapon tab
  SetEffFloat(e, 1.2);
  pcs := ElementByPath(e, 'Perk Conditions');
  RemoveElement(pcs, ElementByIndex(pcs, 1));                                   // drop weapon tab
  SetElementEditValues(PerkCond(e, 0), 'PRKC - Run On', 'Target');
  SetCtda(ElementByIndex(ElementByPath(PerkCond(e, 0), 'Conditions'), 0), 'HasMagicEffect', Mine('MGEF', 'SPXMgefMarked'), '', 1);
  e := AppendEff(p, FindEff('BetterHealing', 'Modify Recovered Health'));
  SetEffFloat(e, 0.75);
  DropFirstEffects(p, n);

  // ---- hidden weapon bonuses: Pugio Augusti +35% sneak-attack critical damage
  p := PerkShell('Ninja', 'SPXPerkWeaponBonuses', 'Speculator Weapon Bonuses', '');
  SetV(p, 'DATA - Data\Playable', 'False');
  SetV(p, 'DATA - Data\Hidden', 'True');
  RemovePath(p, 'Conditions');
  n := MarkEffects(p);
  e := AppendEff(p, FindEff('Ninja', 'Calculate My Critical Hit Damage'));
  SetEffFloat(e, 1.35);
  pcs := ElementByPath(PerkCond(e, 1), 'Conditions');                          // weapon tab
  SetCtda(ElementByIndex(pcs, 0), 'GetIsID', Mine('WEAP', 'SPXWeapPugio'), '', 1);
  RemoveElement(pcs, ElementByIndex(pcs, 1));
  // subsonic .308 crit bonus: 1.15x critical chance with the Silentium (the only weapon that fires it),
  // the same Multiply Value entry vanilla Ninja uses; Ninja's copy has only the weapon tab (index 0)
  e := AppendEff(p, FindEff('Ninja', 'Calculate My Critical Hit Chance'));
  SetEffFloat(e, 1.15);
  pcs := ElementByPath(PerkCond(e, 0), 'Conditions');                          // weapon tab
  SetCtda(ElementByIndex(pcs, 0), 'GetIsID', Mine('WEAP', 'SPXWeapSilentium'), '', 1);
  while ElementCount(pcs) > 1 do RemoveElement(pcs, ElementByIndex(pcs, 1));
  Log('subsonic crit entry: ' + GetElementEditValues(e, 'DATA - Effect Data\Entry Point\Entry Point') + ' / ' +
    GetElementEditValues(e, 'DATA - Effect Data\Entry Point\Function') + ' ' +
    GetElementEditValues(e, 'Entry Point Function Parameters\EPFD - Data\Float') + ' if ' +
    GetElementEditValues(ElementByIndex(pcs, 0), 'Function') + ' ' + GetElementEditValues(ElementByIndex(pcs, 0), 'Parameter #1'));
  DropFirstEffects(p, n);

  // ---- Shadow of Rome (logic in SPXFnOnHit / SPXFnDogSynergy; this is the marker perk)
  p := PerkShell('BetterCriticals', 'SPXPerkShadowOfRome', 'Shadow of Rome',
    'Disguised as an ally, you get a moment of grace before officers and their dogs see through your cover, ' +
    'and the first blow you strike from inside that cover lands as a critical ambush. ' +
    'With Animal Friend, guard dogs never give you away.');
  Requirements(p, 'Sneak', 40, 6);
  RemovePath(p, 'Effects');

  // ---- Inquisitor's Gaze: See Enemy Health (Living Anatomy) + aim readout (script) + dialogue options
  p := PerkShell('BetterCriticals', 'SPXPerkInquisitorsGaze', 'Inquisitor''s Gaze',
    'Your cold, analytical stare unlocks intimidating interrogation options in dialogue. ' +
    'You see the health of your targets, and aiming at a human for a moment reveals their Damage Threshold and weapon.');
  Requirements(p, 'Speech', 40, 8);
  n := MarkEffects(p);
  AppendEff(p, FindEff('LivingAnatomy', 'See Enemy Health'));
  DropFirstEffects(p, n);

  // ---- Venomous Blade (logic in SPXFnOnHit)
  p := PerkShell('BetterCriticals', 'SPXPerkVenomousBlade', 'Venomous Blade',
    'Your poisoned blades bite deeper. Melee and thrown hits on humans inflict Neurotoxin Haze: ' +
    '-20% movement speed and -2 Perception for 10 seconds.');
  Requirements(p, 'Melee Weapons', 35, 4);
  RemovePath(p, 'Effects');

  // ---- Primus Speculator (reward; not playable)
  p := PerkShell('Ninja', 'SPXPerkPrimus', 'Primus Speculator',
    'You walked the entire Mojave in gray cloth, ended the Republic''s sharpest eyes without a trumpet sounded, ' +
    'and handed Caesar the Dam in silence. +25% critical damage from hiding, faster sneaking, and the Legion ' +
    'knows your ring on sight.');
  SetV(p, 'DATA - Data\Playable', 'False');
  RemovePath(p, 'Conditions');
  n := MarkEffects(p);
  e := AppendEff(p, FindEff('Ninja', 'Calculate My Critical Hit Damage'));
  SetEffFloat(e, 1.25);
  pcs := ElementByPath(e, 'Perk Conditions');
  RemoveElement(pcs, ElementByIndex(pcs, 1));                                   // any weapon
  DropFirstEffects(p, n);
end;

function Quest(edid, name, scriptEdid: string; startEnabled: boolean; delay: double): IInterface;
begin
  Result := NewCopy('QUST', 'VCG04', edid);
  SetV(Result, 'FULL - Name', name);
  if scriptEdid <> '' then SetRef(Result, 'SCRI - Script', Mine('SCPT', scriptEdid))
  else RemovePath(Result, 'SCRI - Script');
  if startEnabled then
    SetElementNativeValues(Result, 'DATA - General\Flags', 1)
  else
    SetElementNativeValues(Result, 'DATA - General\Flags', 0);
  SetElementNativeValues(Result, 'DATA - General\Quest Delay', delay);
  // dialogue priority above the vanilla quests our lines compete with: VCG04's 55 tied with
  // VFreeformGoodsprings, whose unconditioned greeting for Doc Mitchell then won. Our lines carry
  // their own conditions, so they only take over where they apply. (VCG01, Doc's intro, is 76.)
  SetElementNativeValues(Result, 'DATA - General\Priority', 80);
  RemovePath(Result, 'Stages');
  RemovePath(Result, 'Objectives');
end;

procedure BuildQuestsStep4;
begin
  Quest('SPXMain', 'Speculatores Augusti', 'SPXMainScript', True, 0.25);
  Quest('SPXDusterQuest', '', 'SPXDusterQuestScript', False, 0);
end;

// ---------------------------------------------------------------- STEP 5: notes, messages, Field Satchel
const
  TEXTFILE = 'D:\dev\fnv\SpeculatoresAugusti\build\out\text.tsv';

// n-th tab-separated field (0-based); text may contain quotes, so no TStringList parsing
function Field(s: string; n: integer): string;
var
  i, p: integer;
begin
  for i := 1 to n do begin
    p := Pos(#9, s);
    if p = 0 then begin Result := ''; Exit; end;
    s := Copy(s, p + 1, Length(s));
  end;
  p := Pos(#9, s);
  if p > 0 then Result := Copy(s, 1, p - 1) else Result := s;
end;

function Unesc(s: string): string;
begin
  Result := StringReplace(s, '\n', #13#10, [rfReplaceAll]);
end;

procedure SetNoteText(r: IInterface; txt: string);
var
  e: IInterface;
begin
  e := ElementBySignature(r, 'TNAM');
  if not Assigned(e) then e := Add(r, 'TNAM', True);
  if ElementCount(e) > 0 then e := ElementByIndex(e, 0);
  SetEditValue(e, txt);
  if Length(GetEditValue(e)) < Length(txt) div 2 then Err('note text not stored for ' + EditorID(r));
end;

procedure BuildNotes;
var
  sl: TStringList;
  i: integer;
  r, btns: IInterface;
  edid, name, body, button: string;
begin
  sl := TStringList.Create;
  try
    sl.LoadFromFile(TEXTFILE);
    for i := 0 to sl.Count - 1 do begin
      if Trim(sl[i]) = '' then Continue;
      edid := Field(sl[i], 0);
      name := Field(sl[i], 1);
      body := Unesc(Field(sl[i], 2));
      button := Field(sl[i], 3);
      if Copy(edid, 1, 7) = 'SPXTerm' then Continue;   // Proclamation Terminal entries (BuildBoS)
      if Copy(edid, 1, 6) = 'SPXMsg' then begin
        if Assigned(Existing('MESG', edid)) then Continue;   // built with its effect (guard dog)
        r := NewCopy('MESG', 'NVPoisonFailure', edid);
        SetV(r, 'FULL - Name', name);
        SetV(r, 'DESC - Description', body);
        if button <> '' then begin
          btns := ElementByPath(r, 'Menu Buttons');
          SetElementEditValues(ElementByIndex(btns, 0), 'ITXT - Button Text', button);
        end;
      end else begin
        r := NewCopy('NOTE', 'VCFHMandateNote', edid);   // paper note (Paper01.nif, note icon)
        RemovePath(r, 'Quests');
        SetV(r, 'FULL - Name', name);
        SetNoteText(r, body);
      end;
    end;
  finally
    sl.Free;
  end;
end;

// copy of a vanilla recipe filed under the satchel's category
procedure SatchelRecipe(edid, baseRecipe: string; cat: IInterface);
var
  r: IInterface;
begin
  r := NewCopy('RCPE', baseRecipe, edid);
  if not Assigned(r) then begin Err('missing recipe ' + baseRecipe); Exit; end;
  SetRef(r, 'DATA - Data\Category', cat);
end;

procedure BuildSatchel;
var
  cat, scr, m, a, effs: IInterface;
begin
  cat := NewCopy('RCCT', 'CampfireRecipes', 'SPXSatchelRecipes');
  SetV(cat, 'FULL - Name', 'Field Satchel');
  SatchelRecipe('SPXSatchelHealingPowder', 'RecipeHealingPowder', cat);
  SatchelRecipe('SPXSatchelAntivenom', 'RecipeAntivenom', cat);
  SatchelRecipe('SPXSatchelBleakVenom', 'RecipeBleakVenom', cat);
  SatchelRecipe('SPXSatchelSilverSting', 'RecipeSilverSting', cat);
  SatchelRecipe('SPXSatchelMotherDarkness', 'RecipeMotherDarkness', cat);
  SatchelRecipe('SPXSatchelTremble', 'RecipeTremble', cat);
  SatchelRecipe('SPXSatchelRepairKit', 'RecipeWeaponRepairKit', cat);

  a := NewCopy('ALCH', 'NVRepairKit', 'SPXFieldSatchel');
  scr := Script('SPXSatchelScript', 'Effect');
  m := NewCopy('MGEF', 'RepairKitEffect', 'SPXMgefSatchel');
  SetV(m, 'FULL - Name', 'Field Satchel');
  SetRef(m, 'DATA - Data\Assoc. Item', scr);
  if GetElementEditValues(m, 'DATA - Data\Assoc. Item') <> GetElementEditValues(scr, 'EDID - Editor ID') then
    if Pos('SPXSatchelScript', GetElementEditValues(m, 'DATA - Data\Assoc. Item')) = 0 then
      Err('satchel effect script not set');
  SetV(a, 'FULL - Name', 'Speculator''s Field Satchel');
  SetElementNativeValues(a, 'DATA - Weight', 1);
  SetElementNativeValues(a, 'ENIT - Effect Data\Value', 50);
  effs := ElementByPath(a, 'Effects');
  while ElementCount(effs) > 1 do RemoveElement(effs, ElementByIndex(effs, ElementCount(effs) - 1));
  SetElementEditValues(ElementByIndex(effs, 0), 'EFID - Base Effect', Hex(m));
end;

// ---------------------------------------------------------------- STEP 6: tent, grave, start quest
const
  WORLDPERSIST = $000846EA;   // WastelandNV persistent cell
  TENTCELL = $000DAEBD;       // WastelandNV -19,0: hollow behind the Goodsprings gas station, out of sight of the road

function VanillaFile: IInterface;
var
  i: integer;
begin
  Result := nil;
  for i := 0 to FileCount - 1 do
    if SameText(GetFileName(FileByIndex(i)), 'FalloutNV.esm') then Result := FileByIndex(i);
end;

// override of a vanilla CELL in our plugin so references can be added under it
function CellOverride(fid: Cardinal): IInterface;
var
  c: IInterface;
begin
  Result := nil;
  c := RecordByFormID(VanillaFile, fid, True);
  if not Assigned(c) then begin Err('cell not found ' + IntToHex(fid, 8)); Exit; end;
  AddRequiredElementMasters(c, gFile, False);
  Result := wbCopyElementToFile(c, gFile, False, True);
end;

// every placed reference gets an EditorID so it keeps a registry FormID across builds
function PlaceSig(cell, base: IInterface; sig, edid: string; x, y, z, rz: double; persist: boolean): IInterface;
begin
  Result := nil;
  if not (Assigned(cell) and Assigned(base)) then begin Err('cannot place ' + edid); Exit; end;
  AddRequiredElementMasters(base, gFile, False);
  Result := Add(cell, sig, True);
  Add(Result, 'EDID', True);
  SetElementEditValues(Result, 'EDID - Editor ID', edid);
  if EditorID(Result) <> edid then Err('reference EditorID not set: ' + edid);
  SetElementEditValues(Result, 'NAME - Base', Hex(base));
  SetElementNativeValues(Result, 'DATA - Position/Rotation\Position\X', x);
  SetElementNativeValues(Result, 'DATA - Position/Rotation\Position\Y', y);
  SetElementNativeValues(Result, 'DATA - Position/Rotation\Position\Z', z);
  // rz comes in radians; xEdit's Rotation fields take degrees (it stores radians itself). Passing
  // radians straight through had every placed object turned by a degree or two instead.
  SetElementNativeValues(Result, 'DATA - Position/Rotation\Rotation\Z', rz * 57.2957795);
  if persist then SetIsPersistent(Result, True);
  Track(Result);
  gPlaced.Values[edid] := Hex(Result);
  Log('placed ' + edid + ' [' + Hex(Result) + ']');
end;

function PlaceRef(cell, base: IInterface; edid: string; x, y, z, rz: double; persist: boolean): IInterface;
begin
  Result := PlaceSig(cell, base, 'REFR', edid, x, y, z, rz, persist);
end;

function PlaceActor(cell, base: IInterface; edid: string; x, y, z, rz: double; persist: boolean): IInterface;
begin
  Result := PlaceSig(cell, base, 'ACHR', edid, x, y, z, rz, persist);
end;

// container inventory from "SIG:EDID=qty;..."
procedure ContItems(r: IInterface; spec: string);
var
  parts: TStringList;
  items, e, it: IInterface;
  i, p: integer;
  sig, ed: string;
begin
  RemovePath(r, 'Items');
  parts := TStringList.Create;
  try
    parts.Delimiter := ';';
    parts.StrictDelimiter := True;
    parts.DelimitedText := spec;
    items := Add(r, 'Items', True);
    for i := 0 to parts.Count - 1 do begin
      p := Pos(':', parts[i]);
      sig := Copy(parts[i], 1, p - 1);
      ed := Copy(parts[i], p + 1, Pos('=', parts[i]) - p - 1);
      it := MainRecordByEditorID(GroupBySignature(gFile, sig), ed);
      if not Assigned(it) then it := FindRec(sig, ed);
      if not Assigned(it) then begin Err('container item missing ' + parts[i]); Continue; end;
      AddRequiredElementMasters(it, gFile, False);
      if i = 0 then e := ElementByIndex(items, 0) else e := ElementAssign(items, HighInteger, nil, False);
      SetElementEditValues(e, 'CNTO - Item\Item', Hex(it));
      SetElementEditValues(e, 'CNTO - Item\Count', Copy(parts[i], Pos('=', parts[i]) + 1, 10));
    end;
  finally
    parts.Free;
  end;
end;

// hide a vanilla placed reference (override, initially disabled)
procedure HideVanillaRef(fid: Cardinal);
var
  r: IInterface;
begin
  r := RecordByFormID(VanillaFile, fid, True);
  if not Assigned(r) then begin Err('ref not found ' + IntToHex(fid, 8)); Exit; end;
  r := wbCopyElementToFile(WinningOverride(r), gFile, False, True);
  SetIsInitiallyDisabled(r, True);
end;

// the 33 height deltas of row r of a VHGT "Rows" array (a row is either the column array itself or
// a struct holding it)
function LandRowCols(rows: IInterface; r: integer): IInterface;
begin
  Result := ElementByIndex(rows, r);
  if ElementCount(Result) <> 33 then Result := ElementByIndex(Result, 0);
end;

// VHGT's 33x33 deltas as xEdit shows them: mode 1 = 33 rows of 33 (or a Row struct wrapping its
// Columns), mode 2 = one flat array of 1089, mode 3 = a raw byte array (hex edit value).
function VhgtMode(rows: IInterface): integer;
begin
  Result := 0;
  if (ElementCount(rows) = 33) and (ElementCount(LandRowCols(rows, 0)) = 33) then Result := 1
  else if ElementCount(rows) = 1089 then Result := 2
  else if (ElementCount(rows) = 0) and (Length(Trim(GetEditValue(rows))) >= 1089 * 2) then Result := 3;
end;

procedure ReadDeltas(rows: IInterface; mode: integer; d: TStringList);
var
  i, v: integer;
  hx: string;
begin
  d.Clear;
  if mode = 3 then begin
    hx := StringReplace(GetEditValue(rows), ' ', '', [rfReplaceAll]);
    for i := 0 to 1088 do begin
      v := StrToInt('$' + Copy(hx, i * 2 + 1, 2));
      if v > 127 then v := v - 256;
      d.Add(IntToStr(v));
    end;
  end else
    for i := 0 to 1088 do
      if mode = 1 then d.Add(IntToStr(GetNativeValue(ElementByIndex(LandRowCols(rows, i div 33), i mod 33))))
      else d.Add(IntToStr(GetNativeValue(ElementByIndex(rows, i))));
end;

procedure WriteDeltas(rows: IInterface; mode: integer; d: TStringList);
var
  i: integer;
  hx: string;
begin
  if mode = 3 then begin
    hx := '';
    for i := 0 to 1088 do begin
      if i > 0 then hx := hx + ' ';
      hx := hx + IntToHex(StrToInt(d[i]) and $FF, 2);
    end;
    // keep whatever trails the 1089 bytes (the 3 unused bytes, if xEdit folds them in)
    SetEditValue(rows, hx + Copy(GetEditValue(rows), 1089 * 3, 999));
  end else
    for i := 0 to 1088 do
      if mode = 1 then SetNativeValue(ElementByIndex(LandRowCols(rows, i div 33), i mod 33), StrToInt(d[i]))
      else SetNativeValue(ElementByIndex(rows, i), StrToInt(d[i]));
end;

// Flatten the ground under the tent camp. Copies the winning LAND of cell -19,0 (Landscape Texture
// Improvements', textures all from FalloutNV.esm, so no new master) and rewrites its height grid
// (VHGT: offset + 33x33 signed byte deltas, each in units of 8 game units; the first column of a row
// is relative to the first column of the row before, every other point to its left neighbour).
// Points in rows r0..r1, columns c0..c1 go to height h; column c0-1 gets the average of h and its
// old height so the hillside to the west meets the flat ground less steeply.
procedure FlattenLand(landFid: Cardinal; r0, r1, c0, c1, h: integer);
var
  land, vhgt, rows: IInterface;
  hts, d: TStringList;
  off, r, c, v, rowStart, mode, i: integer;
begin
  land := RecordByFormID(VanillaFile, landFid, True);
  if not Assigned(land) then begin Err('LAND not found ' + IntToHex(landFid, 8)); Exit; end;
  land := wbCopyElementToFile(WinningOverride(land), gFile, False, True);
  vhgt := ElementBySignature(land, 'VHGT');
  rows := ElementByName(vhgt, 'Rows');
  if not Assigned(rows) then rows := ElementByIndex(vhgt, 1);
  mode := VhgtMode(rows);
  if mode = 0 then begin
    for i := 0 to ElementCount(vhgt) - 1 do
      AddMessage('VHGT child ' + IntToStr(i) + ' "' + Name(ElementByIndex(vhgt, i)) + '" count ' +
        IntToStr(ElementCount(ElementByIndex(vhgt, i))) + ' edit len ' + IntToStr(Length(GetEditValue(ElementByIndex(vhgt, i)))));
    Err('unexpected VHGT layout'); Exit;
  end;
  off := Round(GetNativeValue(ElementByIndex(vhgt, 0)));
  d := TStringList.Create;
  hts := TStringList.Create;
  ReadDeltas(rows, mode, d);
  // decode
  rowStart := off;
  for r := 0 to 32 do begin
    rowStart := rowStart + StrToInt(d[r * 33]);
    v := rowStart;
    hts.Add(IntToStr(v));
    for c := 1 to 32 do begin
      v := v + StrToInt(d[r * 33 + c]);
      hts.Add(IntToStr(v));
    end;
  end;
  // edit (heights in units of 8)
  for r := r0 to r1 do begin
    hts[r * 33 + c0 - 1] := IntToStr((StrToInt(hts[r * 33 + c0 - 1]) + h div 8) div 2);
    for c := c0 to c1 do hts[r * 33 + c] := IntToStr(h div 8);
  end;
  // encode
  for r := 0 to 32 do begin
    if r = 0 then d[0] := IntToStr(StrToInt(hts[0]) - off)
    else d[r * 33] := IntToStr(StrToInt(hts[r * 33]) - StrToInt(hts[(r - 1) * 33]));
    for c := 1 to 32 do
      d[r * 33 + c] := IntToStr(StrToInt(hts[r * 33 + c]) - StrToInt(hts[r * 33 + c - 1]));
  end;
  WriteDeltas(rows, mode, d);
  AddMessage('flattened LAND ' + IntToHex(landFid, 8) + ' (VHGT mode ' + IntToStr(mode) + ') rows ' +
    IntToStr(r0) + '-' + IntToStr(r1) + ' cols ' + IntToStr(c0) + '-' + IntToStr(c1) + ' to ' + IntToStr(h));
  d.Free; hts.Free;
end;

// every Frumentarii drop wears the same disguise: a galvanized NCR ordnance footlocker ("NCR ORD 214")
// whose scratches (LEG X, a bull, FRUM) only a Speculator reads; two aurei rivet the hasp
function DropLocker(edid: string): IInterface;
begin
  Result := NewCopy('CONT', 'VLootFootlocker01Gen25', edid);
  SetV(Result, 'FULL - Name', 'NCR Ordnance Locker');
  AltTex(Result, 'Model', 'Model\MODS', GetElementEditValues(Result, 'Model\MODL - Model FileName'));
end;

procedure BuildTent;
var
  tent, locker, grave, persist, cell: IInterface;
begin
  // recolored (sun-bleached) Legion soldier tent
  tent := NewCopy('STAT', 'CLSoldiersTent01', 'SPXTent');   // full-detail mesh (the 01Low variants are LOD)
  // our copy of the vanilla tent mesh with its baked dark-red vertex colors made gray (build/nif_vcol.py),
  // or they tint the sun-bleached recolor red
  SetV(tent, 'Model\MODL - Model FileName', 'spx\architecture\tent\spxtent.nif');
  AltTex(tent, 'Model', 'Model\MODS', GetElementEditValues(tent, 'Model\MODL - Model FileName'));

  locker := DropLocker('SPXCache1');
  ContItems(locker, 'NOTE:SPXNoteDrop1=1;AMMO:SPXAmmo308Subsonic=30;MISC:BoxPrimersLargeRifle=2;WEAP:SPXWeapVenenum=10;ARMO:SPXArmorCuirass=1');   // the cuirass waits here: a spy leaves Goodsprings in the duster. 2 primer boxes = 50 large rifle primers

  grave := NewCopy('CONT', 'VLootFootlocker01Gen25', 'SPXCourierGrave');
  SetV(grave, 'FULL - Name', 'Shallow Grave');
  SetV(grave, 'Model\MODL - Model FileName', GetElementEditValues(FindRec('STAT', 'dirtPile01NV'), 'Model\MODL - Model FileName'));
  ContItems(grave, 'NOTE:SPXNoteDeliveryOrder=1');

  cell := CellOverride(TENTCELL);
  persist := CellOverride(WORLDPERSIST);
  // tent long axis turned north-south (rz 90 deg), entrance to the south. Spot picked in game
  // (2026-12-27): a hollow behind the gas station. The rocks and shrub in the way are hidden; the
  // berm south of the entrance stays as cover. The ground there looked fine in game unflattened, so
  // FlattenLand isn't called (it would also need xEdit's simple-records mode off, see open-items).
  // If ever needed: FlattenLand($000DB00C, 13, 18, 9, 14, 8696) flattens rows 13-18 (y 1664-2304),
  // columns 9-14 (x -76672 to -76032) of cell -19,0 to the hollow floor.
  HideVanillaRef($0010A96C);   // rubble pile across the tent's west half
  HideVanillaRef($0010A968);   // canyon rock inside the tent
  HideVanillaRef($0010A961);   // canyon rock at the tent's east wall
  HideVanillaRef($0010A960);   // canyon rock left floating by the regraded slope
  HideVanillaRef($0010A971);   // shrub left floating by the regraded slope
  // tent unrotated: long axis east-west (x -76752 to -76136), open end to the east. From the mesh: the
  // ridge poles stand at y 2005 (local y +30) at x -76729, -76539, -76349 and -76159, and the canvas
  // meets the floor at y 1845 and 2165. The ground rises steeply to the west (about 8696 at the middle,
  // 8824 at x -76672), so the heights below come from the land grid.
  PlaceRef(cell, tent, 'SPXTentRef', -76444, 1975, 8696, 0, False);
  // bedroll (long axis y unrotated) turned to run along the tent, on the flat north side clear of the poles
  PlaceRef(cell, FindRec('FURN', 'NVBedrollR'), 'SPXTentBedrollRef', -76340, 2085, 8694, 1.5708, False);
  // brush screening the grave from the gas station side (east); ground 8688-8712, sunk a little
  PlaceRef(cell, FindRec('STAT', 'CreosoteBushLg'), 'SPXGraveBrush1', -75975, 3285, 8682, 0.6, False);
  PlaceRef(cell, FindRec('STAT', 'CreosoteBushSm'), 'SPXGraveBrush2', -75985, 3385, 8683, 2.4, False);
  PlaceRef(cell, FindRec('STAT', 'CreosoteBushSm'), 'SPXGraveBrush3', -75960, 3215, 8706, 4.1, False);
  PlaceRef(cell, FindRec('STAT', 'CreosoteBushLg'), 'SPXGraveBrush4', -76010, 3450, 8722, 5.3, False);
  // scripts refer to these, so they are persistent
  // footlocker west of the bedroll, same side, facing the aisle (south)
  PlaceRef(persist, locker, 'SPXCache1REF', -76480, 2095, 8700, 3.1416, True);
  PlaceRef(persist, grave, 'SPXCourierGraveREF', -76065, 3316, 8702, 2.158, True);   // spot picked in game
  // on the bedroll's east end facing east (out the entrance): the wake-up idle lays the body out
  // behind the marker, as vanilla's start marker does about 64 units from Doc's bed
  PlaceRef(persist, FindRec('STAT', 'XMarkerHeading'), 'SPXTentMarkerREF', -76276, 2085, 8698, 1.5708, True);

  Script('SPXStartScript', 'Quest');
  Quest('SPXStart', '', 'SPXStartScript', True, 0.1);
end;

// ---------------------------------------------------------------- STEP 7: dead-drops 2-4, Recall Dispatch
function Cache(edid, where, spec: string): IInterface;
begin
  Result := DropLocker(edid);   // where: documentation only, every drop shows the same name
  ContItems(Result, spec);
end;

procedure BuildDrops;
var
  persist, r: IInterface;
begin
  persist := CellOverride(WORLDPERSIST);
  // Novac: at the base of Dinky the dinosaur, by the shrub on its west side
  PlaceRef(persist, Cache('SPXCache2', 'Rusted Lockbox',
    'NOTE:SPXNoteDrop2=1;AMMO:SPXAmmo308Subsonic=15;MISC:Lead=20;MISC:PowderRifle=10;MISC:PrimerLargeRifle=5'),
    'SPXCache2REF', 24660, -32640, 7032, 0.8, True);
  // Mojave Outpost: off-road against the rocks north-east of the outpost
  PlaceRef(persist, Cache('SPXCache3', 'Buried Lockbox',
    'NOTE:SPXNoteDrop3=1;AMMO:SPXAmmo308Subsonic=12;ARMO:ArmorNVNCRTrooper=1;ALCH:NVHealingPowder=2'),
    'SPXCache3REF', -81300, -100120, 11008, 1.3, True);
  // Camp McCarran: by the drainage (sewer) lid outside the west gate
  PlaceRef(persist, Cache('SPXCache4', 'Drainage Pipe Box',
    'NOTE:SPXNoteDrop4=1;AMMO:SPXAmmo308Subsonic=25;MISC:CazadorPoisonGland=1;MISC:LegionMoney1=1'),
    'SPXCache4REF', -20760, 75700, 4336, 1.5708, True);
  // Quarry Junction: the recon gear, on the quarry floor at the foot of the conveyor support, between
  // the alpha deathclaw's spot and the crusher (ground 5696 from the support base and the alpha). Off
  // until the third clean contract delivers SPXNoteReconCache (SPXFnContractPay).
  r := DropLocker('SPXCacheRecon');
  ContItems(r, 'ARMO:SPXArmorDusterRecon=1;ARMO:SPXArmorGogglesRecon=1;ALCH:StealthBoy=2;AMMO:SPXAmmo308Subsonic=20');
  r := PlaceRef(persist, r, 'SPXCacheReconREF', -38180, 14140, 5696, 5.59, True);
  SetIsInitiallyDisabled(r, True);

  Script('SPXDropsScript', 'Quest');
  Quest('SPXDrops', '', 'SPXDropsScript', True, 5);
end;

// ---------------------------------------------------------------- STEP 8: contracts
procedure Trophy(edid, name, base: string);
var
  r: IInterface;
begin
  r := NewCopy('MISC', base, edid);
  SetV(r, 'FULL - Name', name);
  RemovePath(r, 'SCRI - Script');
  SetElementNativeValues(r, 'DATA - Data\Value', 0);
end;

// log element names under e (debug aid for unfamiliar record layouts)
procedure LogNames(e: IInterface; indent: string; depth: integer);
var
  i: integer;
begin
  for i := 0 to ElementCount(e) - 1 do begin
    Log(indent + Name(ElementByIndex(e, i)) + ' = ' + GetEditValue(ElementByIndex(e, i)));
    if depth > 0 then LogNames(ElementByIndex(e, i), indent + '  ', depth - 1);
  end;
end;

// one journal objective, copied from a vanilla objective that has a target so the Targets
// structure comes with it; then index, text and target are replaced and conditions dropped
procedure Objective(q: IInterface; idx: integer; text: string; targetFid: Cardinal);
var
  objs, o, tgs, t, target, tmpl: IInterface;
begin
  tmpl := ElementByIndex(ElementByPath(FindRec('QUST', 'VMQ01'), 'Objectives'), 0);
  objs := ElementByPath(q, 'Objectives');
  if not Assigned(objs) then begin
    objs := Add(q, 'Objectives', True);
    RemoveElement(objs, ElementByIndex(objs, 0));
  end;
  o := ElementAssign(objs, HighInteger, tmpl, False);
  SetElementNativeValues(o, 'QOBJ - Objective Index', idx);
  SetElementEditValues(o, 'NNAM - Description', text);
  if GetElementEditValues(o, 'NNAM - Description') <> text then Err('objective text not set ' + IntToStr(idx));
  tgs := ElementByPath(o, 'Targets');
  if targetFid = 0 then begin
    RemoveElement(o, tgs);
    Exit;
  end;
  if not Assigned(tgs) then begin
    Err('template objective has no targets');
    LogNames(o, '    ', 3);
    Exit;
  end;
  while ElementCount(tgs) > 1 do RemoveElement(tgs, ElementByIndex(tgs, ElementCount(tgs) - 1));
  t := ElementByIndex(tgs, 0);
  RemovePath(t, 'Conditions');
  target := RecordByFormID(VanillaFile, targetFid, True);
  if not Assigned(target) then begin Err('objective target missing ' + IntToHex(targetFid, 8)); Exit; end;
  SetElementEditValues(t, 'QSTA - Target\Target', Hex(target));
  if Pos(Hex(target), GetElementEditValues(t, 'QSTA - Target\Target')) = 0 then begin
    Err('objective target not set ' + IntToStr(idx));
    LogNames(t, '    ', 3);
  end;
end;

procedure BuildContracts;
var
  q: IInterface;
begin
  Trophy('SPXTrophyGhost', 'Ghost''s Smoked Binoculars', 'NCRDogtag');
  Trophy('SPXTrophyHayes', 'NCR Officer''s Brass Whistle', 'NCRDogtag');
  Trophy('SPXTrophyHaggerty', 'HELIOS Shift Roster', 'Clipboard02');
  Trophy('SPXTrophyAndy', 'Retired Ranger Badge', 'SSHQDeputyBadge');
  Trophy('SPXTrophyGorobets', '1st Recon Beret (Blood-Stained)', 'NCRDogtag');
  Trophy('SPXTrophyPolatli', 'Polatli''s Command Orders', 'Clipboard02');
  Trophy('SPXTrophyKimball', 'Presidential Seal Pin', 'SSHQDeputyBadge');
  Trophy('SPXTrophyBoyd', 'Boyd''s Case File', 'Clipboard02');
  Trophy('SPXTrophyHsu', 'Colonel''s Eagle Insignia', 'NCRDogtag');
  Trophy('SPXTrophyHanlon', 'Hanlon''s True Reports', 'Clipboard02');
  Trophy('SPXTrophyOliver', 'General''s Stars', 'NCRDogtag');
  Trophy('SPXTrophyMoore', 'Moore''s Sealed Orders', 'Clipboard02');
  Trophy('SPXTrophyGraham', 'Presidential Security Roster', 'Clipboard02');

  // shared state first, then the functions, then the driver (GECK compile order)
  Script('SPXContractsDataScript', 'Quest');
  Quest('SPXContractsData', '', 'SPXContractsDataScript', True, 5);
  Script('SPXFnContractObjective', 'Object');
  Script('SPXFnContractOffer', 'Object');
  Script('SPXFnContractResolved', 'Object');
  Script('SPXFnContractPay', 'Object');
  Script('SPXFnContractTick', 'Object');
  Script('SPXContractsScript', 'Quest');
  q := Quest('SPXContracts', 'Speculator''s Contracts', 'SPXContractsScript', True, 0.5);
  Objective(q, 10, 'Eliminate Ghost on the ridge above the Mojave Outpost.', $00140DAC);
  Objective(q, 20, 'Eliminate Lieutenant Hayes at the Primm overpass camp.', $00099CFE);
  Objective(q, 30, 'Eliminate Lieutenant Haggerty at HELIOS One.', $000E07DB);
  Objective(q, 40, 'Eliminate Ranger Andy in Novac.', $0008F0B8);
  Objective(q, 50, 'Eliminate Lieutenant Gorobets at Camp McCarran.', $000F5711);
  Objective(q, 60, 'Eliminate Major Polatli at Camp Forlorn Hope.', $00120DD7);
  // no map marker: she rotates between the stations, and finding her is the job
  Objective(q, 70, 'Eliminate Vesper on the Ranger station circuit (Bravo, Delta, Echo).', 0);
  // the finale: marker on Cato Hostilius (VHDCatoHostiliusREF), who has the schedule
  Objective(q, 80, 'Meet Cato Hostilius northwest of Ranger Station Delta and eliminate President Kimball at Hoover Dam.', $0013F372);
  Objective(q, 90, 'Eliminate Lieutenant Boyd at Camp McCarran.', $000F0678);
  Objective(q, 100, 'Eliminate Colonel Hsu at Camp McCarran.', $000EEA78);
  Objective(q, 110, 'Eliminate Chief Hanlon at Camp Golf.', $00106D79);
  // battle contract: his command post only opens during the Legion's assault on the Dam
  Objective(q, 120, 'During the assault on Hoover Dam, eliminate General Oliver before he can retreat.', $00134DB4);
  Objective(q, 130, 'Eliminate Colonel Moore at the NCR Embassy on the Strip (or at the Dam during the President''s visit).', $001206FE);
  Objective(q, 140, 'Eliminate Captain Graham, head of the President''s security at Hoover Dam.', $0013721F);
end;

// ---------------------------------------------------------------- VOX IN FERRO (Hidden Valley)
const
  HVBUNKER4 = $000E508A;   // Hidden Valley Bunker 4 interior: the Elder's command bunker
  HVEXT     = $000DACBF;   // WastelandNV -4,0: the clearing outside Bunker 4's door (ground z 6368)
  HVL2      = $000D7505;   // Hidden Valley Bunker L2

// one row of build/out/text.tsv by EditorID: field 1 name, 2 body (with real line breaks)
function TextOf(edid: string; n: integer): string;
var
  sl: TStringList;
  i: integer;
begin
  Result := '';
  sl := TStringList.Create;
  try
    sl.LoadFromFile(TEXTFILE);
    for i := 0 to sl.Count - 1 do
      if Field(sl[i], 0) = edid then begin
        Result := Field(sl[i], n);
        if n = 2 then Result := Unesc(Result);
        Exit;
      end;
  finally
    sl.Free;
  end;
  Err('text not found ' + edid);
end;

function Glob(edid, typ: string; value: double): IInterface;
begin
  Result := NewRec('GLOB', edid);
  SetV(Result, 'FNAM - Type', typ);
  SetElementNativeValues(Result, 'FLTV - Value', value);
end;

function Prop(edid, name, base: string): IInterface;
begin
  Result := NewCopy('MISC', base, edid);
  SetV(Result, 'FULL - Name', name);
  RemovePath(Result, 'SCRI - Script');
end;

// one quest stage, copied from a vanilla stage and stripped of its script; logText is the journal entry
procedure Stage(q: IInterface; idx: integer; logText: string);
var
  stages, st, les, le, tmpl: IInterface;
begin
  tmpl := ElementByIndex(ElementByPath(FindRec('QUST', 'VMQ01'), 'Stages'), 0);
  stages := ElementByPath(q, 'Stages');
  if not Assigned(stages) then begin
    stages := Add(q, 'Stages', True);
    RemoveElement(stages, ElementByIndex(stages, 0));
  end;
  st := ElementAssign(stages, HighInteger, tmpl, False);
  SetElementNativeValues(st, 'INDX - Stage Index', idx);
  les := ElementByPath(st, 'Log Entries');
  while ElementCount(les) > 1 do RemoveElement(les, ElementByIndex(les, ElementCount(les) - 1));
  le := ElementByIndex(les, 0);
  RemovePath(le, 'Embedded Script');
  RemovePath(le, 'Conditions');
  RemovePath(le, 'NAM0 - Next Quest');
  SetElementNativeValues(le, 'QSDT - Stage Flags', 0);
  if logText <> '' then SetV(le, 'CNAM - Log Entry', logText) else RemovePath(le, 'CNAM - Log Entry');
  if GetElementNativeValues(st, 'INDX - Stage Index') <> idx then Err('stage index not set ' + IntToStr(idx));
end;

// CTDA Type: the comparison operator lives in the top three bits; low bits are flags (OR etc.)
function OpCode(op: string): integer;
begin
  if op = 'Equal to' then Result := 0
  else if op = 'Not equal to' then Result := $20
  else if op = 'Greater than' then Result := $40
  else if op = 'Greater than or equal to' then Result := $60
  else if op = 'Less than' then Result := $80
  else if op = 'Less than or equal to' then Result := $A0
  else begin Err('unknown comparison ' + op); Result := 0; end;
end;

// add a condition to rec (a record or a sub-element that can hold Conditions):
// function, optional parameter record, comparison operator text, value
procedure CondEx(rec: IInterface; func: string; param: IInterface; paramText, op: string; value: double; runOn: string);
var
  conds, c: IInterface;
begin
  conds := ElementByPath(rec, 'Conditions');
  if not Assigned(conds) then begin
    Add(rec, 'CTDA', True);
    conds := ElementByPath(rec, 'Conditions');
    c := ElementByIndex(conds, 0);
  end else
    c := ElementAssign(conds, HighInteger, nil, False);
  if not Assigned(c) then begin Err('cannot add condition ' + func + ' on ' + Path(rec)); Exit; end;
  if Signature(c) <> 'CTDA' then c := ElementBySignature(c, 'CTDA');
  SetCtda(c, func, param, paramText, value);
  SetElementNativeValues(c, 'Type', OpCode(op));
  if runOn <> '' then SetElementEditValues(c, 'Run On', runOn);
end;

procedure Cond(rec: IInterface; func: string; param: IInterface; op: string; value: double);
begin
  CondEx(rec, func, param, '', op, value, '');
end;

procedure BoSArmor(edid, name, base: string);
var
  a: IInterface;
begin
  a := NewCopy('ARMO', base, edid);
  SetV(a, 'FULL - Name', name);
  RemovePath(a, 'Male\Biped Model\MODS');
  RemovePath(a, 'Male\World Model\MO2S');
  RemovePath(a, 'Female\Biped Model\MO3S');
  RemovePath(a, 'Female\World Model\MO4S');
  ArmorAltTex(a);
end;

// a Hidden Valley paladin with explicit gear and no packages or script (stands where placed)
// add one item at level 1, count 1, to a leveled list (chance none 0, no flags: one entry is picked)
procedure LvlAdd(l, it: IInterface);
var
  lst, ent, lvlo: IInterface;
  i: integer;
begin
  if not (Assigned(l) and Assigned(it)) then begin Err('LvlAdd: missing list or item'); Exit; end;
  AddRequiredElementMasters(it, gFile, False);
  lst := ElementByPath(l, 'Leveled List Entries');
  if not Assigned(lst) then begin
    lst := EnsureEl(l, 'Leveled List Entries');
    ent := ElementByIndex(lst, 0);
  end else
    ent := ElementAssign(lst, HighInteger, nil, False);
  lvlo := ElementBySignature(ent, 'LVLO');
  if not Assigned(lvlo) then lvlo := Add(ent, 'LVLO', True);
  for i := 0 to ElementCount(lvlo) - 1 do begin
    if SameText(Name(ElementByIndex(lvlo, i)), 'Level') then SetNativeValue(ElementByIndex(lvlo, i), 1);
    if SameText(Name(ElementByIndex(lvlo, i)), 'Count') then SetNativeValue(ElementByIndex(lvlo, i), 1);
    // "Reference" in xEdit 4.1.5o, "Item" in 4.1.5t
    if SameText(Name(ElementByIndex(lvlo, i)), 'Reference') or SameText(Name(ElementByIndex(lvlo, i)), 'Item') then
      SetEditValue(ElementByIndex(lvlo, i), Hex(it));
  end;
  if Pos(EditorID(it), GetEditValue(lvlo) + ' ' + GetElementEditValues(lvlo, 'Item') + GetElementEditValues(lvlo, 'Reference')) = 0 then
    Err('LvlAdd: ' + EditorID(it) + ' not set in ' + EditorID(l));
  Log('LVLI ' + EditorID(l) + ' entry: ' + GetEditValue(lvlo) + ' (' + IntToStr(ElementCount(lst)) + ' entries)');
end;

function BoSNpc(edid, name, armor, helmet: string): IInterface;
begin
  Result := NewCopy('NPC_', 'HVBrotherhoodOfSteelPaladinTemplate', edid);
  SetV(Result, 'FULL - Name', name);
  RemovePath(Result, 'SCRI - Script');
  RemovePath(Result, 'Packages');
  ContItems(Result, 'ARMO:' + armor + '=1;ARMO:' + helmet + '=1;WEAP:WeapLaserRifle=1;AMMO:AmmoMicroFusionCell=60');
end;

procedure SetEnableParent(r, parent: IInterface);
begin
  if not Assigned(r) then Exit;
  Add(r, 'XESP', True);
  SetElementEditValues(r, 'XESP - Enable Parent\Reference', Hex(parent));
  if Pos(EditorID(parent), GetElementEditValues(r, 'XESP - Enable Parent\Reference')) = 0 then
    Err('enable parent not set on ' + EditorID(r));
end;

procedure BuildBoS;
var
  q, term, items, it, conds, ext, persist, b4, l2, ph1, ph2, desk, deskTerm, pkg, r, cont: IInterface;
  i: integer;
  deskTop: double;
  ids, titles: TStringList;
begin
  // ---- globals (spec names, with the SPX prefix the FormID registry requires)
  Glob('SPXBoSBuildCompleteDay', 'Float', 0);
  Glob('SPXBoSLeadersTurned', 'Short', 0);
  Glob('SPXBoSGuardSwapped', 'Short', 0);
  Glob('SPXBoSRamosState', 'Short', 0);
  Glob('SPXBoSSchulerState', 'Short', 0);
  Glob('SPXBoSLorenzoState', 'Short', 0);
  Glob('SPXBoSIbsenState', 'Short', 0);
  Glob('SPXBoSRamosPlanted', 'Short', 0);
  Glob('SPXBoSLorenzoPlanted', 'Short', 0);
  Glob('SPXBoSIbsenPlanted', 'Short', 0);

  // ---- plantable evidence and props (notes can't be put in containers, so the planted copies are items)
  Prop('SPXPropPoisonVial', 'Unlabeled Amber Vial (Empty)', 'SodaBottleEmpty01');
  Prop('SPXEvidenceSchuler', 'Torn Note: "L.S. / Audit"', 'DogTagNoteMisc');
  Prop('SPXEvidenceRamos', 'Bundle of Letters: "For the Paladin"', 'DogTagNoteMisc');
  Prop('SPXEvidenceLorenzo', 'Altered Requisition Log', 'Clipboard02');
  Prop('SPXEvidenceIbsen', 'Holotape: Unauthorized Relay Log', 'MS03LibraryArchivesHolotape');
  Prop('SPXPrewarParts', 'Crate of Pre-War Parts', 'SensorModule');

  // ---- Mourning Steel (two texture sets on the same vanilla textures: map, build, remap, build)
  Tex('bosguardbody', 'armor\powerarmor\powerarmorbody.dds', 'spx\bos\guardbody.dds');
  Tex('bosguardhelmet', 'armor\headgear\powerarmorhelmet.dds', 'spx\bos\guardhelmet.dds');
  BoSArmor('SPXHonorGuardArmor', 'Mourning Steel Power Armor', 'ArmorPowerBrotherhoodOfSteelT45D');
  BoSArmor('SPXHonorGuardHelmet', 'Mourning Steel Power Helmet', 'ArmorPowerT45dHelmet');
  Tex('boselderbody', 'armor\powerarmor\powerarmorbody.dds', 'spx\bos\elderbody.dds');
  Tex('boselderhelmet', 'armor\headgear\powerarmorhelmet.dds', 'spx\bos\elderhelmet.dds');
  BoSArmor('SPXElderHardinArmor', 'Elder''s Mourning Steel Armor', 'ArmorPowerBrotherhoodOfSteelT45D');
  BoSArmor('SPXElderHardinHelmet', 'Elder''s Mourning Steel Helmet', 'ArmorPowerT45dHelmet');

  // ---- people
  BoSNpc('SPXHonorGuard', 'Elder''s Honor Guard', 'ArmorPowerBrotherhoodOfSteelT45D', 'ArmorPowerT45dHelmet');
  // the Honor Guard fights up close: each guard rolls a Protonic Inversal Axe (Old World Blues) or a
  // Thermic Lance, through a leveled list, instead of the template's laser rifle
  r := NewRec('LVLI', 'SPXLvlHonorGuardWeapon');
  LvlAdd(r, FindRec('WEAP', 'NVDLC03WeapProtonAxeInversal'));
  LvlAdd(r, FindRec('WEAP', 'WeapThermicLance'));
  ContItems(Mine('NPC_', 'SPXHonorGuard'), 'ARMO:ArmorPowerBrotherhoodOfSteelT45D=1;ARMO:ArmorPowerT45dHelmet=1;LVLI:SPXLvlHonorGuardWeapon=1');
  BoSNpc('SPXBoSBuilder', 'Brotherhood Paladin', 'ArmorPowerBrotherhoodOfSteelT45D', 'ArmorPowerT45dHelmet');
  r := NewCopy('NPC_', 'EdgarHardin', 'SPXHardinImpostor');   // Decanus Verus, never seen without the helmet
  SetV(r, 'FULL - Name', 'Elder Hardin');
  RemovePath(r, 'SCRI - Script');
  RemovePath(r, 'Packages');
  ContItems(r, 'ARMO:SPXElderHardinArmor=1;ARMO:SPXElderHardinHelmet=1;WEAP:WeapLaserRifle=1;AMMO:AmmoMicroFusionCell=60');

  // sandbox around the Elder's desk, given to the real Hardin by script when he moves in
  pkg := NewCopy('PACK', 'DefaultSandboxLinkedMarker512NoSleepNoWanderNoChat', 'SPXBoSHardinBunkerPackage');

  // ---- Bunker 4: the Elder's office in the back room (floor z 11680)
  b4 := CellOverride(HVBUNKER4);
  PlaceRef(b4, FindRec('STAT', 'VRmOverseerDeskV34'), 'SPXBoSDeskRef', 6920, 8500, 11680, 4.7124, False);
  PlaceRef(b4, FindRec('FURN', 'OfficeChairRuined01TableL'), 'SPXBoSChairRef', 7040, 8500, 11680, 4.7124, False);
  PlaceRef(b4, FindRec('STAT', 'XMarkerHeading'), 'SPXBoSDeskMarkerREF', 7000, 8500, 11682, 4.7124, True);
  cont := NewCopy('CONT', 'VLootFootlocker01Gen25', 'SPXBoSFootlocker');
  SetV(cont, 'FULL - Name', 'Command Footlocker');
  RemovePath(cont, 'Items');
  PlaceRef(b4, cont, 'SPXBoSFootlockerREF', 7150, 8820, 11680, 0, True);
  r := PlaceActor(b4, Mine('NPC_', 'SPXHardinImpostor'), 'SPXHardinImpostorREF', 7000, 8500, 11682, 4.7124, True);
  SetIsInitiallyDisabled(r, True);
  // package location: near the desk marker
  SetElementEditValues(pkg, 'Locations\PLDT - Location 1\Type', 'Near reference');
  SetElementEditValues(pkg, 'Locations\PLDT - Location 1\Location', gPlaced.Values['SPXBoSDeskMarkerREF']);
  SetElementNativeValues(pkg, 'Locations\PLDT - Location 1\Radius', 400);
  if Pos('SPXBoSDeskMarkerREF', GetElementEditValues(pkg, 'Locations\PLDT - Location 1\Location')) = 0 then
    Err('package location not set');

  // ---- Ibsen's plant spot: a footlocker beside his post in L2
  cont := NewCopy('CONT', 'VLootFootlocker01Gen25', 'SPXIbsenFootlocker');
  SetV(cont, 'FULL - Name', 'Scribe''s Footlocker');
  RemovePath(cont, 'Items');
  l2 := CellOverride(HVL2);
  PlaceRef(l2, cont, 'SPXIbsenFootlockerREF', 4450, -1500, 15544, 1.5708, True);

  // ---- outside Bunker 4: build phases (door at -16001, 3245, facing south-west)
  ext := CellOverride(HVEXT);
  persist := CellOverride(WORLDPERSIST);
  ph1 := PlaceRef(persist, FindRec('STAT', 'XMarker'), 'SPXBoSBuildPhase1', -16300, 3000, 6368, 0, True);
  SetIsInitiallyDisabled(ph1, True);
  ph2 := PlaceRef(persist, FindRec('STAT', 'XMarker'), 'SPXBoSBuildPhase2', -16300, 3020, 6368, 0, True);
  SetIsInitiallyDisabled(ph2, True);

  SetEnableParent(PlaceRef(ext, FindRec('STAT', 'JerseyBarricade01'), 'SPXBoSBarricade01', -16250, 2950, 6368, 0.70, False), ph1);
  SetEnableParent(PlaceRef(ext, FindRec('STAT', 'JerseyBarricade02'), 'SPXBoSBarricade02', -16140, 3060, 6368, 0.70, False), ph1);
  SetEnableParent(PlaceRef(ext, FindRec('STAT', 'NVHooverDamSecurityCheckpointSandbagBench'), 'SPXBoSSandbags01', -16330, 3110, 6372, 0.70, False), ph1);
  SetEnableParent(PlaceRef(ext, FindRec('SOUN', 'OBJGeneratorLP'), 'SPXBoSGeneratorSound', -16200, 3000, 6400, 0, False), ph1);
  SetEnableParent(PlaceRef(ext, FindRec('LIGH', 'OVSewerFloodLightKickerCool'), 'SPXBoSWorkLight', -16180, 3080, 6520, 0, False), ph1);
  SetEnableParent(PlaceActor(ext, Mine('NPC_', 'SPXBoSBuilder'), 'SPXBoSBuilderRef01', -16150, 3120, 6368, 3.84, False), ph1);
  SetEnableParent(PlaceActor(ext, Mine('NPC_', 'SPXBoSBuilder'), 'SPXBoSBuilderRef02', -16070, 3170, 6368, 3.84, False), ph1);

  // phase 2: the Proclamation Terminal on a desk beside the hatch, and the Honor Guard
  term := NewCopy('TERM', 'DefaultDeskTerminalUnlocked', 'SPXBoSProcTerm');
  SetV(term, 'FULL - Name', 'Proclamation Terminal');
  RemovePath(term, 'SCRI - Script');
  SetV(term, 'DESC - Description', 'HIDDEN VALLEY COMMAND BUNKER // PROCLAMATION TERMINAL');
  q := Quest('SPXBoSTurn', 'Vox in Ferro', '', False, 1);
  items := ElementByPath(term, 'Menu Items');
  if not Assigned(items) then items := Add(term, 'Menu Items', True);
  while ElementCount(items) > 1 do RemoveElement(items, ElementByIndex(items, ElementCount(items) - 1));
  ids := TStringList.Create;
  ids.CommaText := 'SPXTermDecree01,SPXTermDecree02,SPXTermDecree03,SPXTermDecree04';
  for i := 0 to ids.Count - 1 do begin
    if i = 0 then it := ElementByIndex(items, 0) else it := ElementAssign(items, HighInteger, nil, False);
    SetElementEditValues(it, 'ITXT - Item Text', TextOf(ids[i], 1));
    SetElementEditValues(it, 'RNAM - Result Text', TextOf(ids[i], 2));
    RemovePath(it, 'Embedded Script');
    RemovePath(it, 'Conditions');
    if i = 0 then Cond(it, 'GetStage', q, 'Greater than or equal to', 60)
    else if i = 1 then Cond(it, 'GetGlobalValue', Mine('GLOB', 'SPXBoSGuardSwapped'), 'Equal to', 1)
    else if i = 2 then Cond(it, 'GetStage', q, 'Greater than or equal to', 70)
    else Cond(it, 'GetStage', q, 'Greater than or equal to', 100);
  end;
  ids.Free;
  desk := FindRec('STAT', 'NVULDesk01');
  // xEdit 4.1.5t: "Max\Z"; 4.1.5o: "Z2"
  if Assigned(ElementByPath(desk, 'OBND - Object Bounds\Max\Z')) then
    deskTop := GetElementNativeValues(desk, 'OBND - Object Bounds\Max\Z')
  else
    deskTop := GetElementNativeValues(desk, 'OBND - Object Bounds\Z2');
  if deskTop = 0 then Err('desk height not found for SPXBoSProcTermRef');
  SetEnableParent(PlaceRef(ext, desk, 'SPXBoSTermDeskRef', -16110, 3190, 6368, 0.70, False), ph2);
  SetEnableParent(PlaceRef(ext, term, 'SPXBoSProcTermRef', -16110, 3190, 6368 + deskTop, 3.84, False), ph2);
  SetEnableParent(PlaceActor(ext, Mine('NPC_', 'SPXHonorGuard'), 'SPXHonorGuard01', -16160, 3100, 6368, 3.84, True), ph2);
  SetEnableParent(PlaceActor(ext, Mine('NPC_', 'SPXHonorGuard'), 'SPXHonorGuard02', -16060, 3150, 6368, 3.84, True), ph2);
  SetEnableParent(PlaceActor(ext, Mine('NPC_', 'SPXHonorGuard'), 'SPXHonorGuard03', -16260, 3040, 6368, 3.84, True), ph2);

  // ---- quest: stages and journal objectives
  Stage(q, 10, 'A coded dispatch from Vox: kill Head Scribe Taggart without a witness, pin it on Senior Scribe Schuler, and frighten Elder Hardin into sealing himself away.');
  Stage(q, 20, 'Taggart is dead and no alarm was raised.');
  Stage(q, 30, 'The torn note and the empty vial are in Schuler''s desk.');
  Stage(q, 35, 'Hardin took the bait. He will seal himself into the north surface bunker.');
  Stage(q, 40, 'The knights are fortifying the north bunker. It will take four days.');
  Stage(q, 50, 'The command bunker is sealed and guarded.');
  Stage(q, 60, 'Hardin is dead. Decanus Verus now speaks as the Elder, from behind a helmet that never comes off.');
  Stage(q, 65, 'The Honor Guard now wears Mourning Steel.');
  Stage(q, 70, 'The bunker''s officers remain: Ramos, Schuler, Lorenzo and Ibsen.');
  Stage(q, 100, 'Hidden Valley obeys a voice in iron. The Brotherhood will not march for the NCR.');
  Objective(q, 10, 'Eliminate Head Scribe Lars Taggart cleanly inside Hidden Valley L2.', $000E2F89);
  Objective(q, 20, 'Plant the forged note and empty vial in Senior Scribe Linda Schuler''s med-bay desk.', $000E2808);   // target Schuler: her desk isn't a persistent reference
  Objective(q, 30, 'Speak to Elder Hardin about the threat inside L2.', $000E2F88);
  Objective(q, 40, 'Return to Hidden Valley once the Elder''s command bunker is complete (4 days).', $000AD6BB);
  Objective(q, 50, 'Enter the Elder''s command bunker and eliminate Elder Hardin cleanly.', $000E2F88);
  Objective(q, 70, 'Turn at least three of the bunker''s senior officers (kill, frame or compromise): Ramos, Schuler, Lorenzo, Ibsen.', 0);
end;

// ---------------------------------------------------------------- Vesper (contract 7, step 9)
const
  RSDELTACELL = $000DDE4D;   // WastelandNV 15,0: Ranger Station Delta

// ---------------------------------------------------------------- test kit (testing only)
// (Test Kit): an aid item (like the Field Satchel) whose effect script opens a terminal: a hidden
// persistent terminal (SPXTKTermREF) that SPXTestKitMenuScript brings under the player and activates.
// Each page is a TERM; buttons act through their result scripts (embedded scripts, compiled by
// geckcmp --embedded). Page bodies are live readouts written by SPXFnTestKitText when the kit opens
// and after any button that changes something. Nothing in play hands it out: player.additem SPXTestKit 1.
var
  gTKItems: IInterface;
  gTKFirst: boolean;

function TKPage(edid, title: string): IInterface;
begin
  Result := NewCopy('TERM', 'P04CompanionFireTerminal', edid);
  SetV(Result, 'FULL - Name', '(Test Kit)');
  RemovePath(Result, 'SCRI - Script');
  SetV(Result, 'DESC - Description', title);
end;

procedure TKBegin(page: IInterface);
begin
  gTKItems := ElementByPath(page, 'Menu Items');
  if not Assigned(gTKItems) then gTKItems := Add(page, 'Menu Items', True);
  while ElementCount(gTKItems) > 1 do RemoveElement(gTKItems, ElementByIndex(gTKItems, ElementCount(gTKItems) - 1));
  gTKFirst := True;
end;

// a menu item: its text, the result text shown when picked, a submenu page (nil: none) and its
// result script ('|' separates lines; '' for none)
procedure TKItem(txt, res: string; sub: IInterface; src: string);
var
  it: IInterface;
begin
  if gTKFirst then it := ElementByIndex(gTKItems, 0) else it := ElementAssign(gTKItems, HighInteger, nil, False);
  gTKFirst := False;
  SetElementEditValues(it, 'ITXT - Item Text', txt);
  SetElementEditValues(it, 'RNAM - Result Text', res);
  RemovePath(it, 'TNAM - Sub Menu');
  RemovePath(it, 'Conditions');
  RemovePath(it, 'Embedded Script');
  SetElementNativeValues(it, 'ANAM - Flags', 0);
  if Assigned(sub) then begin
    SetRef(it, 'TNAM - Sub Menu', sub);
    SetElementNativeValues(it, 'ANAM - Flags', 1);   // Force Redraw, as vanilla submenu items have
  end;
  Add(it, 'Embedded Script', True);
  SetElementNativeValues(it, 'Embedded Script\SCHR - Basic Script Data\Flags', 1);
  if src <> '' then
    SetV(it, 'Embedded Script\SCTX - Embedded Script Source', StringReplace(src, '|', #13#10, [rfReplaceAll]));
end;

const
  TKR = '|call SPXFnTestKitText|RefreshTerminalMenu';   // show what a button changed
  TKCL = '|ForceTerminalBack|ForceTerminalBack';        // close the kit from a page under the main one
  TKBACK = 'ForceTerminalBack';

procedure BuildTestKit;
var
  a, m, scr, effs, s, main, kills, scen, vesp, cons, gear, world, plyr, pat: IInterface;
  names: TStringList;
  i: integer;
begin
  Glob('SPXTestKitOpen', 'Short', 0);
  Script('SPXFnTestKitText', 'Object');
  Script('SPXFnTestKitOffer', 'Object');
  Script('SPXTestKitMenuScript', 'Quest');
  Quest('SPXTestMenu', '', 'SPXTestKitMenuScript', True, 0.1);
  scr := Script('SPXTestKitScript', 'Effect');
  // held Turbo for testing (the kit recasts it every 25 s)
  s := ActorSpell('SPXSpellTestTurbo', 'Test Turbo');
  AddEffect(s, FindRec('MGEF', 'TurboEffect'), '', 1, 30);
  m := NewCopy('MGEF', 'RepairKitEffect', 'SPXMgefTestKit');
  SetV(m, 'FULL - Name', '(Test Kit)');
  SetRef(m, 'DATA - Data\Assoc. Item', scr);
  a := NewCopy('ALCH', 'NVRepairKit', 'SPXTestKit');
  SetV(a, 'FULL - Name', '(Test Kit)');
  SetElementNativeValues(a, 'DATA - Weight', 0);
  SetElementNativeValues(a, 'ENIT - Effect Data\Value', 0);
  effs := ElementByPath(a, 'Effects');
  while ElementCount(effs) > 1 do RemoveElement(effs, ElementByIndex(effs, ElementCount(effs) - 1));
  SetElementEditValues(ElementByIndex(effs, 0), 'EFID - Base Effect', Hex(m));
  if Pos('SPXMgefTestKit', GetElementEditValues(ElementByIndex(effs, 0), 'EFID - Base Effect')) = 0 then
    Err('test kit effect not set');

  // the pages (body text: a placeholder until SPXFnTestKitText fills it in)
  main := TKPage('SPXTKMain', 'Status');
  kills := TKPage('SPXTKKills', 'Clean kills');
  scen := TKPage('SPXTKScenarios', 'Scenarios: each sets things up and takes you there.');
  vesp := TKPage('SPXTKVesper', 'Vesper');
  cons := TKPage('SPXTKContracts', 'Contracts');
  gear := TKPage('SPXTKGear', 'Gear: added to your inventory.');
  world := TKPage('SPXTKWorld', 'World');
  plyr := TKPage('SPXTKPlayer', 'Player');
  pat := TKPage('SPXTKPatrols', 'NCR patrols');

  TKBegin(main);
  TKItem('Clean kills', '', kills, '');
  TKItem('Scenarios', '', scen, '');
  TKItem('Vesper', '', vesp, '');
  TKItem('Contracts', '', cons, '');
  TKItem('Gear', '', gear, '');
  TKItem('World', '', world, '');
  TKItem('Player', '', plyr, '');
  TKItem('NCR patrols', '', pat, '');
  TKItem('Close', '', nil, TKBACK);

  TKBegin(kills);
  TKItem('Back', '', nil, TKBACK);

  TKBegin(scen);
  TKItem('Vesper asleep at Echo', '', nil, 'if SPXVesperActive == 0|set SPXVesperActive to 1|endif|set SPXTestMenu.iPend to 3|' +
    'set GameHour to 1.9|player.MoveTo SPXVesperEchoREF|' +
    'MessageEx "Echo, 1:54 am. She lies down at 2; step back so she doesn''t call you out first."' + TKCL);
  TKItem('Vesper''s standoff at Bravo', '', nil, 'if SPXVesperActive == 0|set SPXVesperActive to 1|endif|set SPXTestMenu.iPend to 1|' +
    'set SPXVesperQuest.bStandoff to 0|set SPXVesperQuest.iHops to 0|set SPXVesperQuest.bClose to 0|set GameHour to 12|player.MoveTo SPXVesperBravoREF|' +
    'MessageEx "Bravo, noon. Let her see you within about 20 m."' + TKCL);
  TKItem('Vesper''s mines at Delta', '', nil, 'if SPXVesperActive == 0|set SPXVesperActive to 1|endif|set SPXTestMenu.iPend to 2|' +
    'set GameHour to 12|player.MoveTo SPXVesperDeltaREF|' +
    'MessageEx "Delta, noon. The mines are on the cinder blocks behind the shack."' + TKCL);
  TKItem('Hayes contract in Primm', '', nil, 'call SPXFnTestKitOffer 1|player.MoveTo PrimmHayesREF|' +
    'MessageEx "Hayes is close. Check Clean kills after the kill."' + TKCL);
  TKItem('Primm summary justice', '', nil, 'set SPXPrimmSpawnChance to 100|player.MoveTo SPXPrimmCenterREF|' +
    'MessageEx "Primm, drifter roll at 100%%. Wait an hour outdoors. (Reset: set SPXPrimmSpawnChance to 25.)"' + TKCL);
  TKItem('Friendly Honor Guard', 'The Brotherhood is friendly; one Honor Guard placed.', nil,
    'SetAlly BrotherhoodSteelFaction PlayerFaction|player.PlaceAtMe SPXHonorGuard 1');
  TKItem('Recon cache at Quarry Junction', '', nil, 'if SPXCacheReconREF.GetDisabled|SPXCacheReconREF.Enable|' +
    'AddNote SPXNoteReconCache|endif|player.MoveTo SPXCacheReconREF|' +
    'MessageEx "Quarry Junction, by the recon footlocker. Deathclaws: god mode is on the Player page."' + TKCL);
  TKItem('Back', '', nil, TKBACK);

  TKBegin(vesp);
  TKItem('Activate her at Echo', '', nil, 'if SPXVesperActive|MessageEx "Vesper is already active."|else|' +
    'set SPXVesperActive to 1|set SPXTestMenu.iPend to 3|' +
    'MessageEx "Vesper activated; she''ll be moved to Echo once you close the kit."|endif' + TKR);
  TKItem('Go to her', '', nil, 'if SPXVesperActive|player.MoveTo SPXVesperREF|ForceTerminalBack|ForceTerminalBack|' +
    'else|MessageEx "Vesper isn''t active yet."|endif');
  TKItem('Move her to Bravo', '', nil, 'if SPXVesperActive|set SPXTestMenu.iPend to 1|else|MessageEx "Vesper isn''t active yet."|endif');
  TKItem('Move her to Delta', '', nil, 'if SPXVesperActive|set SPXTestMenu.iPend to 2|else|MessageEx "Vesper isn''t active yet."|endif');
  TKItem('Move her to Echo', '', nil, 'if SPXVesperActive|set SPXTestMenu.iPend to 3|else|MessageEx "Vesper isn''t active yet."|endif');
  TKItem('Go to her last sniping spot', '', nil, 'player.MoveTo SPXVesperSpotREF' + TKCL);
  TKItem('Set the time to 1:54 am', 'It''s 1:54 am.', nil, 'set GameHour to 1.9' + TKR);
  TKItem('Back', '', nil, TKBACK);

  TKBegin(cons);
  names := TStringList.Create;
  names.CommaText := 'Ghost,Hayes,Haggerty,Andy,Gorobets,Polatli,Vesper,Kimball,Boyd,Hsu,Hanlon,Oliver,Moore,Graham';
  for i := 0 to names.Count - 1 do
    TKItem('Offer: ' + names[i], '', nil, 'call SPXFnTestKitOffer ' + IntToStr(i) + '' + TKR);
  names.Free;
  TKItem('Back', '', nil, TKBACK);

  TKBegin(gear);
  TKItem('Silentium and 30 subsonic rounds', 'Added.', nil, 'player.AddItem SPXWeapSilentium 1|player.AddItem SPXAmmo308Subsonic 30');
  TKItem('Pugio and Venenum', 'Added.', nil, 'player.AddItem SPXWeapPugio 1|player.AddItem SPXWeapVenenum 1');
  TKItem('Cestus', 'Added.', nil, 'player.AddItem SPXWeapCestus 1');
  TKItem('Signet ring', 'Added.', nil, 'player.AddItem SPXSignetRing 1');
  TKItem('Duster, hat and goggles', 'Added.', nil, 'player.AddItem SPXArmorDuster 1|player.AddItem SPXArmorCowl 1|player.AddItem SPXArmorGoggles 1');
  TKItem('Recon duster and goggles', 'Added.', nil, 'player.AddItem SPXArmorDusterRecon 1|player.AddItem SPXArmorGogglesRecon 1');
  TKItem('Praetorian cuirass', 'Added.', nil, 'player.AddItem SPXArmorCuirass 1');
  TKItem('Field satchel', 'Added.', nil, 'player.AddItem SPXFieldSatchel 1');
  TKItem('5 Stealth Boys', 'Added.', nil, 'player.AddItem StealthBoy 5');
  TKItem('Back', '', nil, TKBACK);

  TKBegin(world);
  TKItem('Make the Brotherhood friendly', 'The Brotherhood is friendly.', nil, 'SetAlly BrotherhoodSteelFaction PlayerFaction');
  TKItem('Spawn an Honor Guard', 'Placed beside you.', nil, 'player.PlaceAtMe SPXHonorGuard 1');
  TKItem('Spawn a Primm drifter', 'Placed beside you.', nil, 'player.PlaceAtMe SPXPrimmThug 1');
  TKItem('Spawn a Primm trader', 'Placed beside you.', nil, 'player.PlaceAtMe SPXPrimmTrader 1');
  TKItem('Clear NCR infamy', 'NCR infamy cleared.', nil, 'SetReputation RepNVNCR 0 0' + TKR);
  // Sheriff Slim's badge is attached by SPXReactScript (JIP AttachModel); the game once crashed
  // loading Slim with it on. This turns the Iron Tin on (so the badge goes on) and takes you to him.
  TKItem('Go to Sheriff Slim (badge on)', '', nil, 'set SPXIronTin to 1|SPXIronTinREF.Enable|player.MoveTo PrimmSlimREF' + TKCL);
  TKItem('Back', '', nil, TKBACK);

  TKBegin(plyr);
  TKItem('God mode on or off', '', nil, 'Console "tgm"|set SPXTestMenu.bGodOn to 1 - SPXTestMenu.bGodOn' + TKR);
  TKItem('Combat AI on or off', '', nil, 'Console "tcai"|set SPXTestMenu.bCombatAIOff to 1 - SPXTestMenu.bCombatAIOff' + TKR);
  TKItem('Detection on or off', '', nil, 'Console "tdetect"|set SPXTestMenu.bDetectOff to 1 - SPXTestMenu.bDetectOff' + TKR);
  TKItem('Turbo on or off', '', nil, 'if SPXTestMenu.bTurbo|set SPXTestMenu.bTurbo to 0|player.Dispel SPXSpellTestTurbo|' +
    'else|set SPXTestMenu.bTurbo to 1|set SPXTestMenu.fTurboTimer to 0|endif' + TKR);
  TKItem('Run x1', '', nil, 'set SPXTestMenu.fRunMult to 1' + TKR);
  TKItem('Run x1.5', '', nil, 'set SPXTestMenu.fRunMult to 1.5' + TKR);
  TKItem('Run x2', '', nil, 'set SPXTestMenu.fRunMult to 2' + TKR);
  TKItem('Run x3', '', nil, 'set SPXTestMenu.fRunMult to 3' + TKR);
  TKItem('Sneak x1', '', nil, 'set SPXTestMenu.fSneakMult to 1' + TKR);
  TKItem('Sneak x2', '', nil, 'set SPXTestMenu.fSneakMult to 2' + TKR);
  TKItem('Sneak x3', '', nil, 'set SPXTestMenu.fSneakMult to 3' + TKR);
  TKItem('Full heal', 'Healed.', nil, 'player.ResetHealth|player.RestoreAV Health 9999');
  TKItem('Back', '', nil, TKBACK);

  // heat N: the contracts' share stays, SPXNCRHeatExtra makes up the difference
  TKBegin(pat);
  TKItem('Heat 0', '', nil, 'set SPXNCRHeatExtra to 0 - (SPXContractsData.iBotched * 2 + SPXContractsData.iClean)' + TKR);
  TKItem('Heat 5', '', nil, 'set SPXNCRHeatExtra to 5 - (SPXContractsData.iBotched * 2 + SPXContractsData.iClean)' + TKR);
  TKItem('Heat 10', '', nil, 'set SPXNCRHeatExtra to 10 - (SPXContractsData.iBotched * 2 + SPXContractsData.iClean)' + TKR);
  TKItem('Heat 20', '', nil, 'set SPXNCRHeatExtra to 20 - (SPXContractsData.iBotched * 2 + SPXContractsData.iClean)' + TKR);
  TKItem('Contract heat only', '', nil, 'set SPXNCRHeatExtra to 0' + TKR);
  TKItem('Force a patrol now (closes the kit)', '', nil, 'set SPXNCRPatrolForce to 1' + TKCL);
  TKItem('Vesper hostile on or off', '', nil, 'set SPXVesperHostile to 1 - SPXVesperHostile' + TKR);
  TKItem('Back', '', nil, TKBACK);

  // the hidden terminal the kit opens, parked under the map until it is used
  PlaceRef(CellOverride(WORLDPERSIST), main, 'SPXTKTermREF', 0, 0, -30000, 0, True);
end;

procedure CstyNum(r: IInterface; path: string; v: double);
begin
  SetElementNativeValues(r, path, v);
  if Abs(GetElementNativeValues(r, path) - v) > 0.001 then Err('CSTY value not set: ' + path);
end;

// Vesper's own stats (template flag Use Stats cleared): level 1.3x the player's (25 to 50), base
// health 750, SPECIAL S6 P10 E9 C5 I7 A10 L8, Guns, Sneak and Unarmed 100 (kept from the copy),
// Medicine and Survival 75. Compare Ulysses: 1.2x (20-50), 740, all 10s. build.log lists the result.
procedure VesperStats(npc: IInterface);
var
  data, attrs, skills: IInterface;
  i: integer;
  s: string;
begin
  // PC Level Mult on, Auto-calc stats (0x10) off: with it on, the game works her SPECIAL out from
  // her class and ignores these (suite run 2, 2026-12-31: PER 6)
  SetElementNativeValues(npc, 'ACBS - Configuration\Flags', (GetElementNativeValues(npc, 'ACBS - Configuration\Flags') or $80) and not $10);
  SetElementNativeValues(npc, 'ACBS - Configuration\Level', 1300);   // PC Level Mult: thousandths
  SetElementNativeValues(npc, 'ACBS - Configuration\Calc min', 25);
  SetElementNativeValues(npc, 'ACBS - Configuration\Calc max', 50);
  data := ElementBySignature(npc, 'DATA');
  if not Assigned(data) then Err('SPXVesper has no DATA');
  SetElementNativeValues(data, 'Base Health', 750);
  attrs := ElementByName(data, 'Attributes');
  SetNativeValue(ElementByIndex(attrs, 0), 6);    // S
  SetNativeValue(ElementByIndex(attrs, 1), 10);   // P
  SetNativeValue(ElementByIndex(attrs, 2), 9);    // E
  SetNativeValue(ElementByIndex(attrs, 3), 5);    // C
  SetNativeValue(ElementByIndex(attrs, 4), 7);    // I
  SetNativeValue(ElementByIndex(attrs, 5), 10);   // A
  SetNativeValue(ElementByIndex(attrs, 6), 8);    // L
  skills := ElementByName(ElementBySignature(npc, 'DNAM'), 'Skill Values');
  if not Assigned(skills) then Err('SPXVesper has no skill values');
  SetNativeValue(ElementByIndex(skills, 5), 75);    // Medicine: her stimpaks heal more
  SetNativeValue(ElementByIndex(skills, 12), 75);   // Survival
  s := 'SPXVesper stats: flags ' + IntToHex(GetElementNativeValues(npc, 'ACBS - Configuration\Flags'), 8) +
    ', level ' + GetElementEditValues(npc, 'ACBS - Configuration\Level') +
    ' (' + GetElementEditValues(npc, 'ACBS - Configuration\Calc min') + '-' +
    GetElementEditValues(npc, 'ACBS - Configuration\Calc max') + '), health ' +
    GetElementEditValues(data, 'Base Health') + ', SPECIAL';
  for i := 0 to 6 do s := s + ' ' + IntToStr(GetNativeValue(ElementByIndex(attrs, i)));
  s := s + ', skills';
  for i := 0 to 13 do s := s + ' ' + IntToStr(GetNativeValue(ElementByIndex(skills, i)));
  Log(s);
  if GetElementNativeValues(data, 'Base Health') <> 750 then Err('SPXVesper health not set');
end;

procedure BuildVesper;
var
  it, npc, pkg, persist, delta, mines, r, bed, fact, lst: IInterface;
begin
  // her kit: Ranger combat armor in charcoal (TXSTs vespercoat/vesperhelmet), the tag, the journal
  it := NewCopy('ARMO', 'ArmorNVNCRRangerCombat', 'SPXArmorVesperCoat');
  SetV(it, 'FULL - Name', 'Vesper''s Coat');
  ArmorAltTex(it);
  it := NewCopy('ARMO', 'HelmetNVNCRRangerCombat', 'SPXArmorVesperHelmet');
  SetV(it, 'FULL - Name', 'Vesper''s Helmet');
  ArmorAltTex(it);
  Trophy('SPXTrophyVesper', 'Vesper''s Marked Dog Tag', 'NCRDogtag');
  Script('SPXVesperJournalScript', 'Object');
  it := Prop('SPXVesperJournalItem', 'Vesper''s Field Journal', 'Clipboard02');
  SetRef(it, 'SCRI - Script', Mine('SCPT', 'SPXVesperJournalScript'));

  // her own faction, beside the NCR ones: no relations at first; once she has turned on the player
  // (SPXVesperHostile) SPXNCRPatrolScript makes it the player's enemy and gives it to half the patrols
  fact := NewCopy('FACT', 'PrimmResidentsFaction', 'SPXVesperFaction');
  SetV(fact, 'FULL - Name', 'Vesper''s Rangers');
  RemovePath(fact, 'Relations');
  RemovePath(fact, 'Ranks');
  RemovePath(fact, 'SCRI - Script');
  Glob('SPXVesperHostile', 'Short', 0);
  Glob('SPXNCRVesperChance', 'Short', 50);   // % of patrols that are hers once she's hostile

  // Veteran Ranger Vesper (Clara Hale): the hardest kill in the game, at Ulysses' tier
  npc := NewCopy('NPC_', 'NCRRangerVeteranCF', 'SPXVesper');
  SetV(npc, 'FULL - Name', 'Vesper');
  // her own name, gear, (no) script, factions, AI packages and stats. With the template's packages
  // left on, her scripted sleep package never ran (SPXVesperSuite test 8, 2026-12-31); her own list
  // is just her sandbox, set below. Her stats were an ordinary Veteran Ranger's (100 health).
  ClearTemplateFlags(npc, $3A6);
  VesperStats(npc);
  // the NCR factions she had from the template (the copy carries the same list), plus hers
  lst := ElementByPath(npc, 'Factions');
  if not Assigned(lst) then Err('SPXVesper has no faction list to add to');
  it := ElementAssign(lst, HighInteger, nil, False);
  SetElementEditValues(it, 'Faction', Hex(fact));
  SetElementNativeValues(it, 'Rank', 0);
  Log('SPXVesper factions: ' + IntToStr(ElementCount(lst)));
  if Pos('SPXVesperFaction', GetElementEditValues(it, 'Faction')) = 0 then Err('SPXVesperFaction not set on Vesper');
  RemovePath(npc, 'SCRI - Script');
  RemovePath(npc, 'Packages');
  ContItems(npc, 'ARMO:SPXArmorVesperCoat=1;ARMO:SPXArmorVesperHelmet=1;WEAP:WeapNVAntiMaterielRifle=1;' +
    'AMMO:Ammo50MGHandLoad=24;WEAP:WeapNVRangerSequoia=1;AMMO:Ammo4570=24;ALCH:Stimpak=5;' +
    'WEAP:NVDLC04WeapGrenadeFlashBang=4;MISC:SPXTrophyVesper=1;MISC:SPXVesperJournalItem=1');
  // sandbox around wherever the circuit script has just moved her
  pkg := NewCopy('PACK', 'DefaultSandboxCurrentLocation768NoSleepNoWander', 'SPXVesperSandbox');
  lst := Add(npc, 'Packages', True);
  SetEditValue(ElementByIndex(lst, 0), Hex(pkg));
  if Pos('SPXVesperSandbox', GetEditValue(ElementByIndex(lst, 0))) = 0 then Err('SPXVesperSandbox not set on Vesper');

  Glob('SPXVesperActive', 'Short', 0);
  Glob('SPXVesperFightPending', 'Short', 0);
  Glob('SPXVesperFightDelay', 'Float', 0);
  Glob('SPXVesperFlash', 'Short', 0);        // the standoff answer earned a flashbang with the smoke
  // her duel, tuned in one place (SPXVesperScript, SPXFnVesperPickSpot, SPXFnVesperBlastGuard)
  Glob('SPXVesperWoundPct', 'Float', 35);     // health % that makes her break contact and heal
  Glob('SPXVesperFarMin', 'Float', 5000);     // fall back at least this far (5,000: detection's limit)
  Glob('SPXVesperFarMax', 'Float', 9000);
  Glob('SPXVesperNearMin', 'Float', 3000);    // then snipe from this band
  Glob('SPXVesperNearMax', 'Float', 4500);
  Glob('SPXVesperSilentSecs', 'Float', 25);   // out of contact this long: find a new sniping spot
  Glob('SPXVesperBlastResist', 'Float', 95);  // % of explosive damage she ignores
  Glob('SPXVesperBlastPending', 'Float', 0);  // the ignored share waiting to be settled (a frame)

  // station spots (heights from vanilla refs beside each one) and her reference, off until offered
  persist := CellOverride(WORLDPERSIST);
  PlaceRef(persist, FindRec('STAT', 'XMarkerHeading'), 'SPXVesperBravoREF', 84150, 92350, 5064, 3.98, True);   // by the civilian ranger's spot
  PlaceRef(persist, FindRec('STAT', 'XMarkerHeading'), 'SPXVesperDeltaREF', 63930, 2960, 3650, 5.48, True);    // the shack door
  PlaceRef(persist, FindRec('STAT', 'XMarkerHeading'), 'SPXVesperEchoREF', 53780, -71000, 5652, 3.3, True);    // by the supply box
  r := PlaceActor(persist, npc, 'SPXVesperREF', 84150, 92350, 5064, 3.98, True);
  SetIsInitiallyDisabled(r, True);

  // her sniping spots come from a pool of high ground across the Mojave (build/vesper_pool.py ->
  // config/SpeculatoresAugusti/vesper_perches.txt, read by SPXVesperScript); this one marker is moved
  // to whichever spot she picks, and she's sent there (MoveTo, or walking with SPXVesperTravel)
  r := PlaceRef(persist, FindRec('STAT', 'XMarkerHeading'), 'SPXVesperSpotREF', 84150, 92350, 5064, 0, True);
  pkg := NewCopy('PACK', 'VFactionSquadPackageNCRTravelLeaderToSpawnBox', 'SPXVesperTravel');
  RemovePath(pkg, 'Conditions');
  SetV(pkg, 'Locations\PLDT - Location 1\Type', 'Near reference');
  SetRef(pkg, 'Locations\PLDT - Location 1\Location', r);
  SetElementNativeValues(pkg, 'Locations\PLDT - Location 1\Radius', 128);
  if Pos('SPXVesperSpotREF', GetElementEditValues(pkg, 'Locations\PLDT - Location 1\Location')) = 0 then
    Err('SPXVesperTravel target not set');
  Log('SPXVesperTravel: ' + GetElementEditValues(pkg, 'PKDT - General\Type') + ' to ' +
    GetElementEditValues(pkg, 'Locations\PLDT - Location 1\Location'));

  // her combat style once she fights the player (SetCombatStyle, JIP): the vanilla sniper's, ranged
  // only, tuned to hold her distance (stay beyond half her weapon's range), favor cover, back off
  it := NewCopy('CSTY', 'DefaultSniperStyle', 'SPXCombatStyleVesper');
  CstyNum(it, 'CSSD - Simple\Ranged Weapon Range Mult (min)', 0.5);
  CstyNum(it, 'CSSD - Simple\Ranged Weapon Range Mult (max)', 1.0);
  CstyNum(it, 'CSSD - Simple\Take Cover Chance', 80);
  CstyNum(it, 'CSSD - Simple\Cover Search Radius', 1024);
  CstyNum(it, 'CSTD - Advanced - Standard\Maneuver Decision - Dodge % Chance', 50);
  CstyNum(it, 'CSAD - Advanced - Advanced\Dodge Back While Under Attack Mult', 2);
  CstyNum(it, 'CSAD - Advanced - Advanced\Dodge Back Not Under Attack Mult', 1.5);
  CstyNum(it, 'CSAD - Advanced - Advanced\Dodge Forward While Attacking Mult', 0.1);
  CstyNum(it, 'CSAD - Advanced - Advanced\Dodge Forward Not Attacking Mult', 0.1);
  CstyNum(it, 'CSTD - Advanced - Standard\Melee Decision - Power Attacks - Rushing Attack % Chance', 0);

  // Delta: two frag mines on the cinder-block patch behind the shack (north-east, away from the door
  // and from Cato Hostilius's spot far to the north-west); the script turns them on and off
  mines := PlaceRef(persist, FindRec('STAT', 'XMarker'), 'SPXVesperMinesREF', 64160, 3680, 3620, 0, True);
  SetIsInitiallyDisabled(mines, True);
  delta := CellOverride(RSDELTACELL);
  SetEnableParent(PlaceRef(delta, FindRec('WEAP', 'WeapMineFrag'), 'SPXVesperMine01', 64200, 3640, 3618, 0, False), mines);
  SetEnableParent(PlaceRef(delta, FindRec('WEAP', 'WeapMineFrag'), 'SPXVesperMine02', 64120, 3740, 3632, 1.2, False), mines);

  // Echo: a bedroll by the fire barrel (flat ground, clear of the junk wall and the Joshua tree) and a
  // sleep package on it; SPXVesperScript switches her to it from 2 to 5 am while she's at Echo
  bed := PlaceRef(persist, FindRec('FURN', 'NVBedrollR'), 'SPXVesperBedrollRef', 53920, -71420, 5648, 0.5, True);
  // hers: the station's own rangers sleep in any free bed, and one took this one
  SetRef(bed, 'Ownership\XOWN - Owner', npc);
  Log('SPXVesperBedrollRef owner: ' + GetElementEditValues(bed, 'Ownership\XOWN - Owner'));
  pkg := NewCopy('PACK', '188AlexanderSleepPackage', 'SPXVesperSleep');
  SetRef(pkg, 'Locations\PLDT - Location 1\Location', bed);
  SetElementNativeValues(pkg, 'PSDT - Schedule\Time', 2);
  SetElementNativeValues(pkg, 'PSDT - Schedule\Duration (Hours)', 3);
  if GetElementNativeValues(pkg, 'PSDT - Schedule\Time') <> 2 then Err('SPXVesperSleep schedule not set');
  Log('SPXVesperSleep: ' + GetElementEditValues(pkg, 'PKDT - General\Type') + ' at ' +
    GetElementEditValues(pkg, 'Locations\PLDT - Location 1\Location') + ', ' +
    GetElementEditValues(pkg, 'PSDT - Schedule\Time') + ':00 for ' + GetElementEditValues(pkg, 'PSDT - Schedule\Duration (Hours)') + ' h');

  // the dialogue handler and the duel's UDFs first (they only use globals and arguments), then the
  // quest that registers and calls them
  Script('SPXFnVesperDialogue', 'Object');
  Script('SPXFnVesperPickSpot', 'Object');
  Script('SPXFnVesperInExcluded', 'Object');
  Script('SPXFnVesperBlastSettle', 'Object');
  Script('SPXFnVesperBlastGuard', 'Object');
  Script('SPXVesperScript', 'Quest');
  Quest('SPXVesperQuest', '', 'SPXVesperScript', True, 1);
end;

// ---------------------------------------------------------------- step 10: vanilla NPC reactivity, Primm
// Dialogue conditions read globals only (SPXReactScript keeps them current); side effects go through
// SPXFnReactDialogue. Primm under the Law of the Iron Tin: one enable marker (SPXIronTinREF) for the
// caravan trader and the swept-ash pile, and SPXPrimmJustice for Sheriff Slim's encounters.
procedure SetNpcPackage(npc, pkg: IInterface);
var
  lst: IInterface;
begin
  RemovePath(npc, 'Packages');
  lst := Add(npc, 'Packages', True);
  SetEditValue(ElementByIndex(lst, 0), Hex(pkg));
  if Pos(EditorID(pkg), GetEditValue(ElementByIndex(lst, 0))) = 0 then Err('package not set on ' + EditorID(npc));
end;

procedure SetNpcFaction(npc, fact: IInterface);
var
  lst: IInterface;
begin
  RemovePath(npc, 'Factions');
  lst := Add(npc, 'Factions', True);
  SetElementEditValues(ElementByIndex(lst, 0), 'Faction', Hex(fact));
  SetElementNativeValues(ElementByIndex(lst, 0), 'Rank', 0);
  if Pos(EditorID(fact), GetElementEditValues(ElementByIndex(lst, 0), 'Faction')) = 0 then
    Err('faction not set on ' + EditorID(npc));
end;

procedure BuildReact;
var
  i: integer;
  globs: TStringList;
  fact, rel, npc, persist, tin, r: IInterface;
begin
  globs := TStringList.Create;
  globs.CommaText := 'SPXSpeculator,SPXNonFactionGear,SPXIsNight,SPXCleanCount,SPXSloppyCount,SPXHayesClean,' +
    'SPXGorobetsActive,SPXVesperDead,SPXCarriesChems,SPXIronTin,SPXMonorailLegion,SPXCurtisInTower,' +
    'SPXCurtisCovered,SPXCurtisCrowd,SPXBennyStage,SPXBennyAtFort,SPXCaesarIntroDone,SPXCaesarVaultPending,' +
    'SPXKimballDead,SPXDocState,SPXSunnyState,SPXMetAurelius,SPXMetLucius,SPXMetCaesar,SPXMetCato,' +
    'SPXMetNash,SPXMetRuby,SPXMetBeagle,SPXCatoArmorGiven,SPXCurtisRevealed,SPXBennyRattled,SPXBennyIntel';
  for i := 0 to globs.Count - 1 do Glob(globs[i], 'Short', 0);
  globs.Free;
  Glob('SPXPrimmSpawnChance', 'Short', 25);     // % per in-game hour while you're in Primm
  Glob('SPXPrimmSpawnCooldown', 'Short', 24);   // in-game hours between encounters

  // ---- the lawless drifters: hostile only to robots (Slim), not to you, the town or the NCR
  fact := NewCopy('FACT', 'PrimmResidentsFaction', 'SPXPrimmLawlessFaction');
  SetV(fact, 'FULL - Name', 'Lawless Drifters');
  RemovePath(fact, 'Relations');
  RemovePath(fact, 'Ranks');
  RemovePath(fact, 'SCRI - Script');
  rel := Add(fact, 'Relations', True);
  SetElementEditValues(ElementByIndex(rel, 0), 'Faction', Hex(FindRec('FACT', 'RobotFaction')));
  SetElementNativeValues(ElementByIndex(rel, 0), 'Modifier', -100);
  SetElementEditValues(ElementByIndex(rel, 0), 'Group Combat Reaction', 'Enemy');
  if Pos('RobotFaction', GetElementEditValues(ElementByIndex(rel, 0), 'Faction')) = 0 then Err('lawless faction relation not set');
  npc := NewCopy('NPC_', 'PowderGangerGunCM2', 'SPXPrimmThug');
  SetV(npc, 'FULL - Name', 'Lawless Drifter');
  ClearTemplateFlags(npc, $284);   // his own name, faction and (no) script
  RemovePath(npc, 'SCRI - Script');
  SetNpcFaction(npc, fact);

  // ---- the caravan trader who only comes through once the road is safe
  npc := NewCopy('NPC_', 'NVMerchantMaleA', 'SPXPrimmTrader');
  SetV(npc, 'FULL - Name', 'Caravan Trader');
  ClearTemplateFlags(npc, $200);   // no template script
  RemovePath(npc, 'SCRI - Script');
  SetNpcPackage(npc, FindRec('PACK', 'DefaultSandboxEditorLocation512NoSleepOrWander'));

  // ---- Primm (town center from VEFRCenterOfPrimmMarker; the spawn point on the west edge of town)
  persist := CellOverride(WORLDPERSIST);
  PlaceRef(persist, FindRec('STAT', 'XMarker'), 'SPXPrimmCenterREF', -54705, -54356, 5788, 0, True);
  PlaceRef(persist, FindRec('STAT', 'XMarkerHeading'), 'SPXPrimmSpawnREF', -57136, -53008, 5808, 1.57, True);
  tin := PlaceRef(persist, FindRec('STAT', 'XMarker'), 'SPXIronTinREF', -54705, -54356, 5800, 0, True);
  SetIsInitiallyDisabled(tin, True);
  r := PlaceActor(persist, Mine('NPC_', 'SPXPrimmTrader'), 'SPXPrimmTraderREF', -54620, -54260, 5790, 3.14, True);
  SetEnableParent(r, tin);
  SetEnableParent(PlaceRef(persist, FindRec('ACTI', 'DefaultAshPile1'), 'SPXPrimmSweptAshREF', -54800, -54440, 5788, 0.6, True), tin);

  // ---- scripts: the handler and its registration, the vanilla mirror, then the quest drivers
  Script('SPXFnReactDialogue', 'Object');
  Script('SPXFnReactRegister', 'Object');
  Script('SPXFnReactVanilla', 'Object');
  Script('SPXReactScript', 'Quest');
  Quest('SPXReact', '', 'SPXReactScript', True, 1);
  Script('SPXPrimmJusticeScript', 'Quest');
  Quest('SPXPrimmJustice', '', 'SPXPrimmJusticeScript', True, 2);
end;

// ---------------------------------------------------------------- NCR road patrols (data/ncr_patrols.tsv)
// SPXNCRPatrolScript sends NCR squads along the roads, more often and stronger as contract heat rises.
// Posts: a marker and a travel package each (two parallel FormLists); spawns: roadside markers, one
// FormList. Positions come from build/gen_patrols.py.
const
  PATROLFILE = 'D:\dev\fnv\SpeculatoresAugusti\data\ncr_patrols.tsv';

procedure BuildPatrols;
var
  i, nSpawn: integer;
  lines: TStringList;
  s, name: string;
  persist, posts, pkgs, spawns, mk, pkg: IInterface;
begin
  Glob('SPXNCRHeat', 'Short', 0);             // 2 per botched contract + 1 per clean one (mirrored by the script)
  Glob('SPXNCRHeatExtra', 'Short', 0);        // added to the heat: for testing, or to turn patrols up or down
  Glob('SPXNCRPatrolChance', 'Short', 5);     // % per heat point, rolled each in-game hour (capped at 60%)
  Glob('SPXNCRPatrolCooldown', 'Short', 6);   // in-game hours between new patrols
  Glob('SPXNCRPatrolForce', 'Short', 0);      // test kit: 1 starts a patrol at once (the script clears it)
  Glob('SPXNCRSquads', 'Short', 0);           // squads out now (mirrored by the script, for the test kit)
  posts := NewRec('FLST', 'SPXNCRPatrolPosts');
  pkgs := NewRec('FLST', 'SPXNCRPatrolPkgs');
  spawns := NewRec('FLST', 'SPXNCRPatrolSpawns');
  persist := CellOverride(WORLDPERSIST);
  lines := TStringList.Create;
  try
    lines.LoadFromFile(PATROLFILE);
    nSpawn := 0;
    for i := 0 to lines.Count - 1 do begin
      s := lines[i];
      if Field(s, 0) = 'post' then begin
        name := Field(s, 1);
        mk := PlaceRef(persist, FindRec('STAT', 'XMarker'), 'SPXNCRPost' + name + 'REF',
          StrToFloat(Field(s, 2)), StrToFloat(Field(s, 3)), StrToFloat(Field(s, 4)), 0, True);
        pkg := NewCopy('PACK', 'VFactionSquadPackageNCRTravelLeaderToSpawnBox', 'SPXNCRPatrolTo' + name);
        RemovePath(pkg, 'Conditions');
        SetV(pkg, 'Locations\PLDT - Location 1\Type', 'Near reference');
        SetRef(pkg, 'Locations\PLDT - Location 1\Location', mk);
        SetElementNativeValues(pkg, 'Locations\PLDT - Location 1\Radius', 1024);
        if Pos('SPXNCRPost' + name, GetElementEditValues(pkg, 'Locations\PLDT - Location 1\Location')) = 0 then
          Err('patrol package target not set: ' + EditorID(pkg));
        ListAppend(posts, mk);
        ListAppend(pkgs, pkg);
        Log(EditorID(pkg) + ': ' + GetElementEditValues(pkg, 'PKDT - General\Type') + ' to ' +
          GetElementEditValues(pkg, 'Locations\PLDT - Location 1\Location') + ' r ' +
          GetElementEditValues(pkg, 'Locations\PLDT - Location 1\Radius'));
      end else if Field(s, 0) = 'spawn' then begin
        Inc(nSpawn);
        mk := PlaceRef(persist, FindRec('STAT', 'XMarkerHeading'), Format('SPXNCRPatrolSpawn%.3dREF', [nSpawn]),
          StrToFloat(Field(s, 1)), StrToFloat(Field(s, 2)), StrToFloat(Field(s, 3)), 0, True);
        ListAppend(spawns, mk);
      end;
    end;
  finally
    lines.Free;
  end;
  Log(Format('NCR patrols: %d posts, %d spawn spots', [
    ElementCount(ElementByPath(posts, 'FormIDs')), ElementCount(ElementByPath(spawns, 'FormIDs'))]));
  if ElementCount(ElementByPath(posts, 'FormIDs')) <> ElementCount(ElementByPath(pkgs, 'FormIDs')) then
    Err('NCR patrol post and package lists differ in length');
  // once at a post they idle there (the packages above end when they arrive)
  NewCopy('PACK', 'DefaultSandboxCurrentLocation768NoSleepNoWander', 'SPXNCRPatrolRest');
  Script('SPXNCRPatrolScript', 'Quest');
  Quest('SPXNCRPatrol', '', 'SPXNCRPatrolScript', True, 2);
end;

// ---------------------------------------------------------------- dialogue (build/out/dialogue.tsv)
const
  DLGFILE = 'D:\dev\fnv\SpeculatoresAugusti\build\out\dialogue.tsv';

function Split(s, sep: string): TStringList;
begin
  Result := TStringList.Create;
  Result.Delimiter := sep;
  Result.StrictDelimiter := True;
  if s <> '' then Result.DelimitedText := s;
end;

// "SIG:EDID" -> our record if we have it, else the vanilla one
function ParamRec(spec: string): IInterface;
var
  sig, ed: string;
begin
  sig := Copy(spec, 1, Pos(':', spec) - 1);
  ed := Copy(spec, Pos(':', spec) + 1, Length(spec));
  Result := MainRecordByEditorID(GroupBySignature(gFile, sig), ed);
  if not Assigned(Result) then Result := FindRec(sig, ed);
  if not Assigned(Result) then Err('condition parameter missing ' + spec);
end;

function OpName(op: string): string;
begin
  if op = '==' then Result := 'Equal to'
  else if op = '!=' then Result := 'Not equal to'
  else if op = '>' then Result := 'Greater than'
  else if op = '>=' then Result := 'Greater than or equal to'
  else if op = '<' then Result := 'Less than'
  else Result := 'Less than or equal to';
end;

// vanilla (or other master) record by EditorID, without logging a miss
function MasterRec(sig, edid: string): IInterface;
var
  i: integer;
begin
  Result := nil;
  for i := 0 to FileCount - 1 do begin
    if Equals(FileByIndex(i), gFile) then Continue;
    if SameText(GetFileName(FileByIndex(i)), PREVPLUGIN) then Continue;
    if Assigned(MainRecordByEditorID(GroupBySignature(FileByIndex(i), sig), edid)) then
      Result := MainRecordByEditorID(GroupBySignature(FileByIndex(i), sig), edid);
  end;
end;

// add a quest to a topic's "Added Quests" list
procedure TopicQuest(d, q: IInterface);
var
  qs, e: IInterface;
  i: integer;
begin
  if not Assigned(d) then Exit;
  qs := ElementByPath(d, 'Added Quests');
  for i := 0 to ElementCount(qs) - 1 do
    if Pos(EditorID(q), GetElementEditValues(ElementByIndex(qs, i), 'QSTI - Quest')) > 0 then Exit;
  e := nil;
  if Assigned(qs) then
    if ElementCount(qs) = 1 then
      if Pos('NULL', GetElementEditValues(ElementByIndex(qs, 0), 'QSTI - Quest')) > 0 then e := ElementByIndex(qs, 0);
  if not Assigned(e) then begin
    if not Assigned(qs) then begin
      Add(d, 'QSTI', True);
      qs := ElementByPath(d, 'Added Quests');
      e := ElementByIndex(qs, 0);
    end else
      e := ElementAssign(qs, HighInteger, nil, False);
  end;
  SetElementEditValues(e, 'QSTI - Quest', Hex(q));
  if Pos(EditorID(q), GetElementEditValues(e, 'QSTI - Quest')) = 0 then begin
    Err('topic quest not set on ' + EditorID(d));
    LogNames(d, '    ', 2);
  end;
end;

// our override must keep every master's quests on the topic (each DLC adds its own), or the
// DLC greetings that aren't in the last master's list would stop working
procedure MergeTopicQuests(ours, anyVersion: IInterface);
var
  m, v, qs, qr: IInterface;
  i, j: integer;
begin
  m := MasterOrSelf(anyVersion);
  for i := -1 to OverrideCount(m) - 1 do begin
    if i = -1 then v := m else v := OverrideByIndex(m, i);
    if Equals(GetFile(v), gFile) then Continue;
    if SameText(GetFileName(GetFile(v)), PREVPLUGIN) then Continue;
    qs := ElementByPath(v, 'Added Quests');
    for j := 0 to ElementCount(qs) - 1 do begin
      qr := LinksTo(ElementByPath(ElementByIndex(qs, j), 'QSTI - Quest'));
      if Assigned(qr) then begin
        AddRequiredElementMasters(qr, gFile, False);
        TopicQuest(ours, qr);
      end;
    end;
  end;
end;

function Topic(edid, prompt: string; topLevel: boolean; q: IInterface): IInterface;
var
  base: IInterface;
begin
  Result := MainRecordByEditorID(GroupBySignature(gFile, 'DIAL'), edid);
  if not Assigned(Result) then begin
    base := MasterRec('DIAL', edid);
    if Assigned(base) then begin
      AddRequiredElementMasters(base, gFile, False);
      Result := wbCopyElementToFile(base, gFile, False, True);   // override of a vanilla topic
      if not Assigned(Result) then Err('cannot override topic ' + edid)
      else MergeTopicQuests(Result, base);
    end else begin
      Result := NewRec('DIAL', edid);
      SetV(Result, 'FULL - Name', prompt);
      SetV(Result, 'DATA - DATA\Type', 'Topic');
      if topLevel then SetElementNativeValues(Result, 'DATA - DATA\Flags', 2)   // 1 = Rumors, 2 = Top-level
      else SetElementNativeValues(Result, 'DATA - DATA\Flags', 0);
    end;
  end;
  TopicQuest(Result, q);
end;

// the INFO's TCLT array: "Choices" in xEdit 4.1.5o, renamed "Link To" in 4.1.5t
function ChoiceList(info: IInterface): IInterface;
begin
  Result := ElementByPath(info, 'Link To');
  if not Assigned(Result) then Result := ElementByPath(info, 'Choices');
end;

// split on #31 by hand: TStringList.DelimitedText would treat the dialogue's double quotes as quoting
function SplitResponses(s: string): TStringList;
var
  p: integer;
begin
  Result := TStringList.Create;
  p := Pos(#31, s);
  while p > 0 do begin
    Result.Add(Copy(s, 1, p - 1));
    s := Copy(s, p + 1, Length(s));
    p := Pos(#31, s);
  end;
  Result.Add(s);
end;

// Primm Slim after the Iron Tin reboot: the spokesbot memory is purged, so his casino patter (the Vikki
// and Vance story, the Bison Steve, the NCR-prison quip) and the vanilla "make him sheriff" options
// disappear. Each vanilla line gets an "SPXIronTin == 0" condition. Checked against the VNV load order:
// no other plugin edits these lines (YUP edits his casino greeting, which is left alone; our day and
// night Iron Tin greetings outrank it instead). The gun quest topics stay.
procedure HideAfterIronTin;
const
  SLIMLINES = '000E287C,000BACDC,000BACBF,000BACD7,000E287A,000CDAFC,000EC078,000EC079,00173886,00173887';
var
  ids: TStringList;
  i: integer;
  base, info: IInterface;
begin
  ids := Split(SLIMLINES, ',');
  for i := 0 to ids.Count - 1 do begin
    base := RecordByFormID(VanillaFile, StrToInt('$' + ids[i]), True);
    if not Assigned(base) then begin Err('Slim line not found ' + ids[i]); Continue; end;
    AddRequiredElementMasters(base, gFile, False);
    info := wbCopyElementToFile(base, gFile, False, True);
    if not Assigned(info) then begin Err('cannot override Slim line ' + ids[i]); Continue; end;
    Cond(info, 'GetGlobalValue', Mine('GLOB', 'SPXIronTin'), 'Equal to', 0);
  end;
  Log('HideAfterIronTin: ' + IntToStr(ids.Count) + ' vanilla Primm Slim lines conditioned');
  ids.Free;
end;

procedure BuildDialogue;
var
  sl, conds, parts, choices, resp: TStringList;
  i, j: integer;
  row, id, flags: string;
  q, d, info, r, e: IInterface;
  first: boolean;
begin
  sl := TStringList.Create;
  sl.LoadFromFile(DLGFILE);
  first := True;
  // pass 1: topics and INFOs
  for i := 0 to sl.Count - 1 do begin
    row := sl[i];
    if Trim(row) = '' then Continue;
    id := Field(row, 0);
    q := Mine('QUST', Field(row, 1));
    d := Topic(Field(row, 2), Field(row, 4), Field(row, 3) = '1', q);
    info := Add(d, 'INFO', True);
    if not Assigned(info) then begin Err('cannot add INFO ' + id); Continue; end;
    TrackAs(info, id);
    gPlaced.Values[id] := Hex(info);
    SetElementEditValues(info, 'QSTI - Quest', Hex(q));
    if Field(row, 4) <> '' then SetV(info, 'RNAM - Prompt', Field(row, 4));
    Add(info, 'TRDT', True);
    // the text field holds one or more responses separated by #31 (gen_dialogue.py splits lines over
    // 150 characters: a single response over 255 crashes the game when spoken as a bark)
    resp := SplitResponses(Field(row, 7));
    SetElementEditValues(info, 'Responses\Response\NAM1 - Response Text', resp[0]);
    SetElementNativeValues(info, 'Responses\Response\TRDT - Response Data\Response number', 1);
    if GetElementEditValues(info, 'Responses\Response\NAM1 - Response Text') = '' then Err('response text not set ' + id);
    for j := 1 to resp.Count - 1 do begin
      r := ElementAssign(ElementByPath(info, 'Responses'), HighInteger, ElementByIndex(ElementByPath(info, 'Responses'), 0), False);
      SetElementEditValues(r, 'NAM1 - Response Text', resp[j]);
      SetElementNativeValues(r, 'TRDT - Response Data\Response number', j + 1);
      if GetElementEditValues(r, 'NAM1 - Response Text') <> resp[j] then Err('response ' + IntToStr(j + 1) + ' not set ' + id);
    end;
    resp.Free;
    flags := Field(row, 6);
    // by signature: the INFO subrecord is "DATA - Data"; the old "DATA - DATA" path never resolved,
    // so xEdit 4.1.5o silently dropped this flag (4.1.5t raises instead)
    if flags = 'SayOnce' then begin
      e := EnsureEl(info, 'DATA\Flags 1');
      if Assigned(e) then SetNativeValue(e, GetNativeValue(e) or 4)
      else Err('cannot set Say Once on ' + id);
    end;
    conds := Split(Field(row, 9), ';');
    for j := 0 to conds.Count - 1 do begin
      parts := Split(conds[j], '|');
      if Copy(parts[1], 1, 3) = 'AV:' then
        CondEx(info, parts[0], nil, Copy(parts[1], 4, 99), OpName(parts[2]), StrToFloat(parts[3]), parts[4])
      else
        CondEx(info, parts[0], ParamRec(parts[1]), '', OpName(parts[2]), StrToFloat(parts[3]), parts[4]);
      parts.Free;
    end;
    conds.Free;
    if first then begin
      Log('first INFO layout (' + id + '):');
      LogNames(info, '    ', 3);
      first := False;
    end;
  end;
  // pass 2: choices (every topic exists now)
  for i := 0 to sl.Count - 1 do begin
    row := sl[i];
    if Field(row, 8) = '' then Continue;
    info := RecordByFormID(gFile, LoadOrderFormIDtoFileFormID(gFile, StrToInt('$' + gPlaced.Values[Field(row, 0)])), True);
    choices := Split(Field(row, 8), ',');
    for j := 0 to choices.Count - 1 do begin
      r := Mine('DIAL', choices[j]);
      if j = 0 then begin
        Add(info, 'TCLT', True);
        e := ElementByIndex(ChoiceList(info), 0);
      end else
        e := ElementAssign(ChoiceList(info), HighInteger, nil, False);
      if not Assigned(e) then Err('cannot add choice ' + choices[j] + ' to ' + Field(row, 0));
      SetEditValue(e, Hex(r));
    end;
    choices.Free;
  end;
  sl.Free;
end;

// Vox in Ferro scripts, in GECK compile order: shared state, functions, then the driver
procedure BuildBoSScripts;
var
  q: IInterface;
begin
  Script('SPXBoSDataScript', 'Quest');
  Quest('SPXBoSData', '', 'SPXBoSDataScript', True, 5);
  Script('SPXFnBoSOfficer', 'Object');
  Script('SPXFnBoSJudge', 'Object');
  Script('SPXFnBoSRelocate', 'Object');
  Script('SPXFnBoSDialogue', 'Object');
  Script('SPXFnBoSSwapGuard', 'Object');
  Script('SPXBoSTurnScript', 'Quest');
  q := Mine('QUST', 'SPXBoSTurn');
  SetRef(q, 'SCRI - Script', Mine('SCPT', 'SPXBoSTurnScript'));
  SetElementNativeValues(q, 'DATA - General\Flags', 1);   // start game enabled; the script waits for its entry conditions
end;

// seed the registry from the previous plugin (first build after adopting the registry) and set gNextLow
procedure SeedRegistry;
var
  g, r: IInterface;
  i, j: integer;
  low, mx: Cardinal;
  ed: string;
begin
  if Assigned(gPrev) then
    for i := 0 to ElementCount(gPrev) - 1 do begin
      g := ElementByIndex(gPrev, i);
      if Signature(g) <> 'GRUP' then Continue;
      for j := 0 to ElementCount(g) - 1 do begin
        r := ElementByIndex(g, j);
        ed := EditorID(r);
        if Copy(ed, 1, 3) <> 'SPX' then Continue;   // only our own records (not vanilla overrides)
        if not IsMaster(r) then Continue;
        low := GetLoadOrderFormID(r) and $00FFFFFF;
        if low >= $F00000 then Continue;          // leftovers from the old in-place experiment
        if gIds.Values[ed] = '' then gIds.Values[ed] := IntToHex(low, 6);
      end;
    end;
  mx := $7FF;
  for i := 0 to gIds.Count - 1 do begin
    if Copy(gIds.Names[i], 1, 3) <> 'SPX' then Err('registry entry without the SPX prefix: ' + gIds[i]);
    low := StrToInt('$' + gIds.Values[gIds.Names[i]]);
    if low > mx then mx := low;
  end;
  gNextLow := mx + 1;
end;

// ---------------------------------------------------------------- self-check dump
procedure VTree(sl: TStringList; e: IInterface; indent: string; depth: integer);
var
  i: integer;
  v: string;
begin
  v := GetEditValue(e);
  v := StringReplace(StringReplace(v, #13#10, ' | ', [rfReplaceAll]), #10, ' | ', [rfReplaceAll]);
  if Length(v) > 160 then v := Copy(v, 1, 160) + '...';
  if (Pos('Record Header', Name(e)) = 0) then sl.Add(indent + Name(e) + ' = ' + v);
  if depth > 9 then Exit;
  if Pos('Record Header', Name(e)) > 0 then Exit;
  for i := 0 to ElementCount(e) - 1 do VTree(sl, ElementByIndex(e, i), indent + '  ', depth + 1);
end;

procedure VerifyDump;
var
  sl: TStringList;
  ids: TStringList;
  i: integer;
  r: IInterface;
  sig, ed: string;
begin
  sl := TStringList.Create;
  ids := TStringList.Create;
  ids.CommaText := 'PERK:SPXTraitSpeculator,PERK:SPXPerkWeaponBonuses,PERK:SPXPerkInquisitorsGaze,PERK:SPXPerkShadowOfRome,PERK:SPXPerkPrimus,' +
    'SPEL:SPXSpellVenenum,SPEL:SPXSpellNeurotoxin,SPEL:SPXSpellMarked,QUST:SPXMain,ARMO:SPXSignetRing,ARMO:SPXArmorDuster,' +
    'SCPT:SPXFnMask,WEAP:SPXWeapSilentium,RCPE:SPXRecipe308Subsonic,ENCH:SPXEnchDuster,TXST:SPXTexpugio,MESG:SPXMsgGuardDog,MESG:SPXMsgIntro,NOTE:SPXNoteSealedOrders,ALCH:SPXFieldSatchel,MGEF:SPXMgefSatchel,RCPE:SPXSatchelBleakVenom,STAT:SPXTent,CONT:SPXCache1,CONT:SPXCourierGrave,QUST:SPXStart,REFR:SPXCache1REF,REFR:SPXTentMarkerREF,REFR:SPXTentRef,CONT:SPXCache3,REFR:SPXCache4REF,QUST:SPXDrops,QUST:SPXContracts,MISC:SPXTrophyAndy,QUST:SPXBoSTurn,TERM:SPXBoSProcTerm,NPC_:SPXHardinImpostor,NPC_:SPXHonorGuard,ARMO:SPXElderHardinHelmet,PACK:SPXBoSHardinBunkerPackage,GLOB:SPXBoSBuildCompleteDay,REFR:SPXBoSProcTermRef,ACHR:SPXHonorGuard01,REFR:SPXBoSBarricade01,DIAL:SPXBoSTopicThreat,DIAL:GREETING';
  for i := 0 to ids.Count - 1 do begin
    sig := Copy(ids[i], 1, 4);
    ed := Copy(ids[i], 6, 99);
    if (sig = 'REFR') or (sig = 'ACHR') then begin
      r := nil;
      if gPlaced.Values[ed] <> '' then
        r := RecordByFormID(gFile, LoadOrderFormIDtoFileFormID(gFile, StrToInt('$' + gPlaced.Values[ed])), True);
    end else
      r := MainRecordByEditorID(GroupBySignature(gFile, sig), ed);
    sl.Add('==== ' + ids[i]);
    if Assigned(r) then VTree(sl, r, '', 0) else sl.Add('MISSING');
  end;
  sl.SaveToFile(OUTDIR + 'verify.txt');
  sl.Free;
  ids.Free;
end;

// ---------------------------------------------------------------- entry
function Initialize: integer;
var
  i: integer;
begin
  gLog := TStringList.Create;
  gRecs := TStringList.Create;
  gTexMap := TStringList.Create;
  gCompile := TStringList.Create;
  gErrors := 0;
  gIds := TStringList.Create;
  gCarried := TStringList.Create;
  gPlaced := TStringList.Create;
  if FileExists(IDFILE) then gIds.LoadFromFile(IDFILE);
  gPrev := nil;
  for i := 0 to FileCount - 1 do begin
    if SameText(GetFileName(FileByIndex(i)), PLUGIN) then begin
      gLog.Add('ERROR ' + PLUGIN + ' already loaded: the build must start from a fresh file');
      gLog.SaveToFile(OUTDIR + 'build.log');
      Result := 1;
      Exit;
    end;
    if SameText(GetFileName(FileByIndex(i)), PREVPLUGIN) then gPrev := FileByIndex(i);
  end;
  SeedRegistry;
  gFile := AddNewFileName(PLUGIN);
  if not Assigned(gFile) then begin
    gLog.Add('ERROR cannot create ' + PLUGIN + ' (a file with that name already exists in Data?)');
    gLog.SaveToFile(OUTDIR + 'build.log');
    Result := 1;
    Exit;
  end;
  // keep xEdit's automatic IDs far away from registry IDs so reassigning never collides
  SetElementNativeValues(ElementByIndex(gFile, 0), 'HEDR - Header\Next Object ID', $F00000);
  AddMasterIfMissing(gFile, 'FalloutNV.esm');
  AddMasterIfMissing(gFile, 'LonesomeRoad.esm');
  // vanilla topic overrides (GREETING, HELLO) carry every DLC's quests, so the DLCs become masters;
  // added up front because adding them mid-build asks for confirmation. CleanMasters drops unused ones.
  AddMasterIfMissing(gFile, 'DeadMoney.esm');
  AddMasterIfMissing(gFile, 'HonestHearts.esm');
  AddMasterIfMissing(gFile, 'OldWorldBlues.esm');
  AddMasterIfMissing(gFile, 'GunRunnersArsenal.esm');
  AddMasterIfMissing(gFile, 'ClassicPack.esm');
  AddMasterIfMissing(gFile, 'MercenaryPack.esm');
  AddMasterIfMissing(gFile, 'TribalPack.esm');
  AddMasterIfMissing(gFile, 'CaravanPack.esm');
  if Assigned(gPrev) then AddMasterIfMissing(gFile, PREVPLUGIN);   // temporary, removed by CleanMasters
  Log('build start, file ' + GetFileName(gFile));

  BuildTextures;
  BuildArmor;
  BuildWeapons;
  FillBladeList;
  BuildRecipes;
  BuildScripts;
  BuildEffects;
  BuildPerks;
  BuildQuestsStep4;
  BuildNotes;
  BuildSatchel;
  BuildTent;
  BuildDrops;
  BuildContracts;
  BuildBoS;
  BuildVesper;
  BuildReact;
  BuildPatrols;
  BuildDialogue;
  HideAfterIronTin;
  BuildBoSScripts;
  BuildTestKit;

  for i := 0 to gCarried.Count - 1 do
    RetargetScriptRefs(MainRecordByEditorID(GroupBySignature(gFile, 'SCPT'), gCarried[i]));
  CleanMasters(gFile);
  for i := 0 to MasterCount(gFile) - 1 do
    if SameText(GetFileName(MasterByIndex(gFile, i)), PREVPLUGIN) then
      Err('previous plugin still a master after retarget (a script references a record that no longer exists)');
  gIds.Sort;
  gIds.SaveToFile(IDFILE);
  VerifyDump;
  Log('build end, errors=' + IntToStr(gErrors));
  gLog.SaveToFile(OUTDIR + 'build.log');
  gRecs.SaveToFile(OUTDIR + 'records.tsv');
  gCompile.SaveToFile(OUTDIR + 'needs_compile.txt');
  gCompile.Free;
  gLog.Free;
  gRecs.Free;
  gTexMap.Free;
  Result := 0;
end;

end.
