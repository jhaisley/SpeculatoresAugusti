{
  SPX recon 5: disguise scripts, perk/ench templates (read-only).
  Output: D:\dev\fnv\SpeculatoresAugusti\build\recon\recon5.txt
}
unit SPXRecon5;

var
  sl: TStringList;

procedure Tree(e: IInterface; indent: string; depth: integer);
var
  i: integer;
  v: string;
begin
  v := GetEditValue(e);
  v := StringReplace(StringReplace(v, #13#10, ' | ', [rfReplaceAll]), #10, ' | ', [rfReplaceAll]);
  if Length(v) > 200 then v := Copy(v, 1, 200) + '...';
  sl.Add(indent + Name(e) + ' = ' + v);
  if depth > 9 then Exit;
  for i := 0 to ElementCount(e) - 1 do
    Tree(ElementByIndex(e, i), indent + '  ', depth + 1);
end;

function Find(sig, edid: string): IInterface;
var
  i: integer;
begin
  Result := nil;
  for i := FileCount - 1 downto 0 do begin
    Result := MainRecordByEditorID(GroupBySignature(FileByIndex(i), sig), edid);
    if Assigned(Result) then Exit;
  end;
end;

procedure DumpRec(sig, edid: string);
var
  r: IInterface;
begin
  r := Find(sig, edid);
  if Assigned(r) then begin
    sl.Add('==== ' + sig + ' ' + edid);
    Tree(r, '', 0);
  end else
    sl.Add('==== NOT FOUND ' + sig + ' ' + edid);
end;

procedure DumpScript(edid: string);
var
  r: IInterface;
begin
  r := Find('SCPT', edid);
  if Assigned(r) then begin
    sl.Add('==== SCPT ' + edid);
    sl.Add(GetElementEditValues(r, 'SCTX - Script Source'));
  end else
    sl.Add('==== NOT FOUND SCPT ' + edid);
end;

// scripts whose source mentions a substring (first N)
procedure GrepScripts(sub: string; maxN: integer);
var
  g, r: IInterface;
  i, n: integer;
  src: string;
begin
  n := 0;
  g := GroupBySignature(FileByIndex(0), 'SCPT');
  for i := 0 to ElementCount(g) - 1 do begin
    r := ElementByIndex(g, i);
    src := GetElementEditValues(r, 'SCTX - Script Source');
    if Pos(LowerCase(sub), LowerCase(src)) > 0 then begin
      sl.Add('GREP ' + sub + #9 + EditorID(r));
      Inc(n);
      if n >= maxN then Exit;
    end;
  end;
end;

function Initialize: integer;
begin
  sl := TStringList.Create;
  DumpScript('CaesarsLegionFactionOutfitWarningScript');
  DumpScript('NCRFactionOutfitWarningScript');
  GrepScripts('disguise', 25);
  GrepScripts('FactionOutfit', 25);
  DumpRec('PERK', 'Kamikaze');
  DumpRec('PERK', 'BetterHealing');
  DumpRec('PERK', 'LivingAnatomy');
  DumpRec('PERK', 'CalmHeartPerk');
  DumpRec('ENCH', 'EnchDartGun');
  DumpRec('SPEL', 'CazadorPoison');
  DumpRec('QUST', 'VCG04');
  DumpRec('SCPT', 'VCG04Script');
  sl.SaveToFile('D:\dev\fnv\SpeculatoresAugusti\build\recon\recon5.txt');
  sl.Free;
  Result := 0;
end;

end.
