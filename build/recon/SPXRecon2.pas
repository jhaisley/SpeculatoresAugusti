{
  SPX recon 2: full element trees for sample records + script sources (read-only).
  Output: D:\dev\fnv\SpeculatoresAugusti\build\recon\recon2.txt
}
unit SPXRecon2;

var
  sl: TStringList;

procedure Tree(e: IInterface; indent: string);
var
  i: integer;
  v: string;
begin
  v := GetEditValue(e);
  v := StringReplace(StringReplace(v, #13#10, ' | ', [rfReplaceAll]), #10, ' | ', [rfReplaceAll]);
  sl.Add(indent + Name(e) + ' = ' + v);
  for i := 0 to ElementCount(e) - 1 do
    Tree(ElementByIndex(e, i), indent + '  ');
end;

procedure DumpRec(sig, edid: string);
var
  i: integer;
  r: IInterface;
begin
  for i := 0 to FileCount - 1 do begin
    r := MainRecordByEditorID(GroupBySignature(FileByIndex(i), sig), edid);
    if Assigned(r) then begin
      sl.Add('==== ' + sig + ' ' + edid + ' [' + IntToHex(GetLoadOrderFormID(r), 8) + '] in ' + GetFileName(FileByIndex(i)));
      Tree(r, '');
      Exit;
    end;
  end;
  sl.Add('==== NOT FOUND ' + sig + ' ' + edid);
end;

procedure DumpScript(edid: string);
var
  i: integer;
  r: IInterface;
begin
  for i := 0 to FileCount - 1 do begin
    r := MainRecordByEditorID(GroupBySignature(FileByIndex(i), 'SCPT'), edid);
    if Assigned(r) then begin
      sl.Add('==== SCPT ' + edid);
      sl.Add(GetElementEditValues(r, 'SCTX - Script Source'));
      Exit;
    end;
  end;
end;

function Initialize: integer;
begin
  sl := TStringList.Create;
  DumpRec('ARMO', 'ArmorNVCLPraetorian');
  DumpRec('ARMO', 'NVDLC04ArmorDusterCourier');
  DumpRec('ARMO', 'RegulatorDuster');
  DumpRec('WEAP', 'WeapNVCowboyRepeater');
  DumpRec('WEAP', 'WeapSpikedKnuckles');
  DumpRec('AMMO', 'Ammo308');
  DumpRec('RCPE', 'Ammo308Recipe');
  DumpRec('QUST', 'VCG01');
  DumpRec('PERK', 'AnimalFriend');
  DumpRec('REPU', 'RepNVCaesarsLegion');
  DumpScript('VCG01SCRIPT');
  DumpScript('VMQ01QuestScript');
  sl.SaveToFile('D:\dev\fnv\SpeculatoresAugusti\build\recon\recon2.txt');
  sl.Free;
  Result := 0;
end;

end.
