unit SPXRecon6;
var sl: TStringList;
procedure DumpScript(edid: string);
var i: integer; r: IInterface;
begin
  for i := FileCount - 1 downto 0 do begin
    r := MainRecordByEditorID(GroupBySignature(FileByIndex(i), 'SCPT'), edid);
    if Assigned(r) then begin
      sl.Add('==== SCPT ' + edid);
      sl.Add(GetElementEditValues(r, 'SCTX - Script Source'));
      Exit;
    end;
  end;
  sl.Add('==== NOT FOUND SCPT ' + edid);
end;
function Initialize: integer;
begin
  sl := TStringList.Create;
  DumpScript('DisguiseFactionPulseScript');
  DumpScript('DisguiseFactionQuestScript');
  DumpScript('NVCCLegionMongrelSnifferSCRIPT');
  DumpScript('CrHDDogNCRBuddyScript');
  DumpScript('VFactionSquadCodeHolderScript');
  sl.SaveToFile('D:\dev\fnv\SpeculatoresAugusti\build\recon\recon6.txt');
  sl.Free;
  Result := 0;
end;
end.
