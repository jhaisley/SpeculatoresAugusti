{
  SPX recon 4: perk entry-point catalog + traits + a few perk trees (read-only).
  Output: D:\dev\fnv\SpeculatoresAugusti\build\recon\recon4.txt
}
unit SPXRecon4;

var
  sl, seen: TStringList;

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

function Initialize: integer;
var
  i, j, k: integer;
  g, r, effs, eff: IInterface;
  ep, key: string;
begin
  sl := TStringList.Create;
  seen := TStringList.Create;
  for i := 0 to FileCount - 1 do begin
    g := GroupBySignature(FileByIndex(i), 'PERK');
    for j := 0 to ElementCount(g) - 1 do begin
      r := ElementByIndex(g, j);
      if GetElementEditValues(r, 'DATA - Data\Trait') = 'True' then
        sl.Add('TRAIT' + #9 + IntToHex(GetLoadOrderFormID(r), 8) + #9 + EditorID(r) + #9 + GetElementEditValues(r, 'FULL - Name'));
      effs := ElementByPath(r, 'Effects');
      for k := 0 to ElementCount(effs) - 1 do begin
        eff := ElementByIndex(effs, k);
        ep := GetElementEditValues(eff, 'DATA - Effect Data\Entry Point\Entry Point');
        if ep = '' then ep := '[' + GetElementEditValues(eff, 'PRKE - Header\Type') + ']';
        key := ep + ' | ' + GetElementEditValues(eff, 'DATA - Effect Data\Entry Point\Function');
        if seen.IndexOf(key) < 0 then begin
          seen.Add(key);
          sl.Add('EP' + #9 + key + #9 + EditorID(r) + #9 + GetElementEditValues(eff, 'DATA - Effect Data\Entry Point\Perk Condition Tab Count'));
        end;
      end;
    end;
  end;
  DumpRec('PERK', 'Ninja');
  DumpRec('PERK', 'SilentRunning');
  DumpRec('PERK', 'NVTraitKamikaze');
  DumpRec('PERK', 'NVDLC03TraitHotBlooded');
  DumpRec('PERK', 'MisterSandman');
  sl.SaveToFile('D:\dev\fnv\SpeculatoresAugusti\build\recon\recon4.txt');
  sl.Free;
  seen.Free;
  Result := 0;
end;

end.
