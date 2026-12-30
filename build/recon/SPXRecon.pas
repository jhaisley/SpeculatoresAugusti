{
  SPX recon: dumps vanilla records the build needs (read-only).
  Output: D:\dev\fnv\SpeculatoresAugusti\build\recon\recon.tsv
}
unit SPXRecon;

var
  sl: TStringList;

function Fid(r: IInterface): string;
begin
  Result := IntToHex(GetLoadOrderFormID(r), 8);
end;

procedure DumpSig(f: IInterface; sig, modelPath: string);
var
  g, r: IInterface;
  i: integer;
  m: string;
begin
  g := GroupBySignature(f, sig);
  if not Assigned(g) then Exit;
  for i := 0 to ElementCount(g) - 1 do begin
    r := ElementByIndex(g, i);
    if Signature(r) <> sig then Continue;
    m := '';
    if modelPath <> '' then m := GetElementEditValues(r, modelPath);
    sl.Add(sig + #9 + GetFileName(f) + #9 + Fid(r) + #9 + EditorID(r) + #9 +
      GetElementEditValues(r, 'FULL - Name') + #9 + m);
  end;
end;

procedure DumpQuest(f: IInterface; edid: string);
var
  q, stages, st, logs: IInterface;
  i, j: integer;
begin
  q := MainRecordByEditorID(GroupBySignature(f, 'QUST'), edid);
  if not Assigned(q) then Exit;
  sl.Add('QUEST' + #9 + GetFileName(f) + #9 + Fid(q) + #9 + edid + #9 + GetElementEditValues(q, 'FULL - Name'));
  stages := ElementByName(q, 'Stages');
  for i := 0 to ElementCount(stages) - 1 do begin
    st := ElementByIndex(stages, i);
    logs := ElementByName(st, 'Log Entries');
    for j := 0 to ElementCount(logs) - 1 do
      sl.Add('STAGE' + #9 + edid + #9 + GetElementEditValues(st, 'INDX - Stage Index') + #9 +
        GetElementEditValues(ElementByIndex(logs, j), 'CNAM - Log Entry') + #9 +
        StringReplace(StringReplace(GetElementEditValues(ElementByIndex(logs, j), 'SCTX - Script Source'), #13#10, ' | ', [rfReplaceAll]), #10, ' | ', [rfReplaceAll]));
    if ElementCount(logs) = 0 then
      sl.Add('STAGE' + #9 + edid + #9 + GetElementEditValues(st, 'INDX - Stage Index'));
  end;
  sl.Add('QSCRIPT' + #9 + edid + #9 + GetElementEditValues(q, 'SCRI - Script'));
end;

function Initialize: integer;
var
  i: integer;
  f: IInterface;
begin
  sl := TStringList.Create;
  for i := 0 to FileCount - 1 do begin
    f := FileByIndex(i);
    DumpSig(f, 'ARMO', 'Male biped model\MODL - Model FileName');
    DumpSig(f, 'WEAP', 'Model\MODL - Model FileName');
    DumpSig(f, 'AMMO', 'Model\MODL - Model FileName');
    DumpSig(f, 'REPU', '');
    DumpSig(f, 'PERK', '');
    DumpSig(f, 'STAT', 'Model\MODL - Model FileName');
    DumpSig(f, 'FURN', 'Model\MODL - Model FileName');
    DumpSig(f, 'CONT', 'Model\MODL - Model FileName');
    DumpSig(f, 'RCCT', '');
    DumpSig(f, 'NPC_', '');
    DumpSig(f, 'MISC', 'Model\MODL - Model FileName');
    DumpQuest(f, 'VCG01');
    DumpQuest(f, 'VCG02');
    DumpQuest(f, 'VMQ01');
    DumpQuest(f, 'VMS38');
  end;
  sl.SaveToFile('D:\dev\fnv\SpeculatoresAugusti\build\recon\recon.tsv');
  sl.Free;
  Result := 0;
end;

end.
