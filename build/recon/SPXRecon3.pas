{
  SPX recon 3: element trees for one vanilla example of each record type the build creates.
  Output: D:\dev\fnv\SpeculatoresAugusti\build\recon\recon3.txt
}
unit SPXRecon3;

var
  sl: TStringList;

procedure Tree(e: IInterface; indent: string; depth: integer);
var
  i: integer;
  v: string;
begin
  v := GetEditValue(e);
  v := StringReplace(StringReplace(v, #13#10, ' | ', [rfReplaceAll]), #10, ' | ', [rfReplaceAll]);
  if Length(v) > 300 then v := Copy(v, 1, 300) + '...';
  sl.Add(indent + Name(e) + ' = ' + v);
  if depth > 8 then Exit;
  for i := 0 to ElementCount(e) - 1 do
    Tree(ElementByIndex(e, i), indent + '  ', depth + 1);
end;

procedure DumpRec(sig, edid: string);
var
  i: integer;
  r: IInterface;
begin
  for i := 0 to FileCount - 1 do begin
    r := MainRecordByEditorID(GroupBySignature(FileByIndex(i), sig), edid);
    if Assigned(r) then begin
      sl.Add('==== ' + sig + ' ' + edid);
      Tree(r, '', 0);
      Exit;
    end;
  end;
  sl.Add('==== NOT FOUND ' + sig + ' ' + edid);
end;

// dump the first N records of a signature whose EDID contains a substring
procedure DumpMatching(sig, sub: string; maxN: integer);
var
  i, j, n: integer;
  g, r: IInterface;
begin
  n := 0;
  for i := 0 to FileCount - 1 do begin
    g := GroupBySignature(FileByIndex(i), sig);
    for j := 0 to ElementCount(g) - 1 do begin
      r := ElementByIndex(g, j);
      if Signature(r) <> sig then Continue;
      if (sub <> '') and (Pos(LowerCase(sub), LowerCase(EditorID(r))) = 0) then Continue;
      sl.Add('==== ' + sig + ' ' + EditorID(r));
      Tree(r, '', 0);
      Inc(n);
      if n >= maxN then Exit;
    end;
  end;
end;

// list editor IDs of a signature containing a substring
procedure ListIds(sig, sub: string);
var
  i, j: integer;
  g, r: IInterface;
begin
  for i := 0 to FileCount - 1 do begin
    g := GroupBySignature(FileByIndex(i), sig);
    for j := 0 to ElementCount(g) - 1 do begin
      r := ElementByIndex(g, j);
      if Signature(r) <> sig then Continue;
      if (sub = '') or (Pos(LowerCase(sub), LowerCase(EditorID(r))) > 0) then
        sl.Add('ID' + #9 + sig + #9 + IntToHex(GetLoadOrderFormID(r), 8) + #9 + EditorID(r) + #9 + GetElementEditValues(r, 'FULL - Name'));
    end;
  end;
end;

function Initialize: integer;
begin
  sl := TStringList.Create;
  // examples
  DumpRec('ENCH', 'NVDLC04ArmorDusterCourierOE');
  DumpMatching('RCPE', '308', 3);
  DumpMatching('IMOD', 'HuntingRifle', 3);
  DumpRec('WEAP', 'WeapHuntingRifle');
  DumpRec('WEAP', 'WeapKnifeCombat');
  DumpRec('WEAP', 'WeapNVThrowingKnife');
  DumpRec('PERK', 'BetterCriticals');
  DumpRec('PERK', 'NinjaPerk');
  DumpRec('PERK', 'TraitKamikaze');
  DumpMatching('NOTE', '', 2);
  DumpMatching('MESG', 'VCG', 2);
  DumpRec('QUST', 'VCG04');
  DumpMatching('INFO', '', 1);
  DumpMatching('TXST', '', 1);
  DumpMatching('MGEF', 'Sneak', 2);
  DumpMatching('LVLI', '', 1);
  DumpMatching('CONT', 'Footlocker', 1);
  // id lists
  ListIds('RCPE', '308');
  ListIds('RCPE', 'Powder');
  ListIds('IMOD', 'HuntingRifle');
  ListIds('MGEF', 'Skill');
  ListIds('MGEF', 'Fortify');
  ListIds('MGEF', 'Poison');
  ListIds('MGEF', 'Paraly');
  ListIds('PERK', 'Trait');
  ListIds('ENCH', 'Ench');
  ListIds('SPEL', 'Poison');
  ListIds('MISC', 'Lead');
  ListIds('MISC', 'Powder');
  ListIds('MISC', 'Primer');
  ListIds('MISC', 'Case');
  ListIds('MISC', 'Denari');
  ListIds('MISC', 'Aure');
  ListIds('ALCH', 'Healing');
  ListIds('ALCH', 'Bitter');
  ListIds('ALCH', 'Cazador');
  ListIds('ALCH', 'Stimpak');
  ListIds('ALCH', 'RadAway');
  ListIds('FLST', 'Holdout');
  ListIds('FLST', 'AmmoList308');
  ListIds('NOTE', 'VCG');
  ListIds('IMAD', 'Night');
  ListIds('FACT', 'Legion');
  ListIds('FACT', 'NCR');
  sl.SaveToFile('D:\dev\fnv\SpeculatoresAugusti\build\recon\recon3.txt');
  sl.Free;
  Result := 0;
end;

end.
