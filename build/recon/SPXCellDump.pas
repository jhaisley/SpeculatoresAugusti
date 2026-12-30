{
  Dump the placed objects around a point in an exterior worldspace, as the load order resolves them,
  for build/render_cell.py. Written to build/out/cell/refs.tsv and build/out/cell/land.tsv.

  The area: the grid cells the square of side 2*RADIUS around (CX, CY) touches in WastelandNV, objects
  within RADIUS of it (terrain covers the whole square), plus the
  persistent objects in the same radius. Each object is the winning override; deleted and initially
  disabled objects and actors are left out. Run by build/render_cell.sh, which sets CX/CY/RADIUS by
  rewriting the constants below.
}
unit SPXCellDump;

const
  CX = -76300.0;
  CY = 2100.0;
  RADIUS = 2500.0;
  WRLDID = $000DA726;        // WastelandNV
  WORLDPERSIST = $000846EA;  // its persistent cell
  OUTDIR = 'D:\dev\fnv\SpeculatoresAugusti\build\out\cell\';

var
  refs, land, seen, markers: TStringList;
  curGrid: string;   // XCLC of the grid cell being dumped, for its LAND

function VanillaFile: IInterface;
var
  i: integer;
begin
  Result := nil;
  for i := 0 to FileCount - 1 do
    if SameText(GetFileName(FileByIndex(i)), 'FalloutNV.esm') then Result := FileByIndex(i);
end;

function F(v: double): string;
begin
  Result := Format('%.4f', [v]);
end;

// alternate textures on a base model: "3D name|3D index|diffuse;..."
function AltTextures(base: IInterface): string;
var
  arr, e, txst: IInterface;
  i: integer;
  path: string;
begin
  Result := '';
  arr := ElementByPath(base, 'Model\MODS');
  if not Assigned(arr) then Exit;
  for i := 0 to ElementCount(arr) - 1 do begin
    e := ElementByIndex(arr, i);
    txst := WinningOverride(LinksTo(ElementByPath(e, 'New Texture')));
    if not Assigned(txst) then Continue;
    path := GetElementEditValues(txst, 'Textures (RGB/A)\TX00 - Base Image / Transparency');
    if Result <> '' then Result := Result + ';';
    Result := Result + GetElementEditValues(e, '3D Name') + '|' + GetElementEditValues(e, '3D Index') + '|' + path;
  end;
end;

procedure DumpRef(ref: IInterface);
var
  w, base: IInterface;
  x, y, z, scale: double;
  model, key: string;
begin
  w := WinningOverride(ref);
  key := IntToHex(GetLoadOrderFormID(w), 8);
  if seen.IndexOf(key) >= 0 then Exit;
  seen.Add(key);
  if Signature(w) <> 'REFR' then Exit;
  if GetIsDeleted(w) then Exit;
  x := GetElementNativeValues(w, 'DATA - Position/Rotation\Position\X');
  y := GetElementNativeValues(w, 'DATA - Position/Rotation\Position\Y');
  z := GetElementNativeValues(w, 'DATA - Position/Rotation\Position\Z');
  // named map markers anywhere in the worldspace (they are persistent): for labels and edge pointers.
  // Some start disabled (Goodsprings Cemetery) and are still real places, so they count.
  if Assigned(ElementByPath(w, 'Map Marker\FULL - Name')) then
    markers.Add(GetElementEditValues(w, 'Map Marker\FULL - Name') + #9 + F(x) + #9 + F(y));
  // disabled objects aren't in the world yet, except our own (the Quarry recon cache waits disabled)
  if GetIsInitiallyDisabled(w) and not SameText(GetFileName(GetFile(w)), 'SpeculatoresAugusti.esp') then Exit;
  if Sqrt(Sqr(x - CX) + Sqr(y - CY)) > RADIUS then Exit;
  base := WinningOverride(BaseRecord(w));
  if not Assigned(base) then Exit;
  model := GetElementEditValues(base, 'Model\MODL - Model FileName');
  if model = '' then model := GetElementEditValues(base, 'Male\World Model\MODL - Model FileName');
  if model = '' then Exit;   // markers, sounds, lights without a mesh
  scale := 1.0;
  if Assigned(ElementByPath(w, 'XSCL - Scale')) then scale := GetElementNativeValues(w, 'XSCL - Scale');
  refs.Add(key + #9 + EditorID(w) + #9 + Signature(base) + #9 + EditorID(base) + #9 + model + #9 +
    F(x) + #9 + F(y) + #9 + F(z) + #9 +
    F(GetElementNativeValues(w, 'DATA - Position/Rotation\Rotation\X')) + #9 +
    F(GetElementNativeValues(w, 'DATA - Position/Rotation\Rotation\Y')) + #9 +
    F(GetElementNativeValues(w, 'DATA - Position/Rotation\Rotation\Z')) + #9 +
    F(scale) + #9 + AltTextures(base) + #9 + GetFileName(GetFile(w)));
end;

procedure DumpGroup(g: IInterface);
var
  i: integer;
  e: IInterface;
begin
  for i := 0 to ElementCount(g) - 1 do begin
    e := ElementByIndex(g, i);
    if ElementType(e) = etGroupRecord then DumpGroup(e)
    else if ElementType(e) = etMainRecord then begin
      if Signature(e) = 'REFR' then DumpRef(e)
      else if Signature(e) = 'LAND' then
        if land.IndexOfName(IntToHex(GetLoadOrderFormID(e), 8)) < 0 then
          land.Values[IntToHex(GetLoadOrderFormID(e), 8)] := curGrid;
    end;
  end;
end;

// the cell in every file that has it: each file's child group holds the references it adds
procedure DumpCell(c: IInterface);
var
  m: IInterface;
  i: integer;
begin
  if not Assigned(c) then Exit;
  m := MasterOrSelf(c);
  curGrid := GetElementEditValues(m, 'XCLC\X') + #9 + GetElementEditValues(m, 'XCLC\Y');
  if Assigned(ChildGroup(m)) then DumpGroup(ChildGroup(m));
  for i := 0 to OverrideCount(m) - 1 do
    if Assigned(ChildGroup(OverrideByIndex(m, i))) then DumpGroup(ChildGroup(OverrideByIndex(m, i)));
end;

// exterior cells sit in block and sub-block groups under the worldspace; collect those in the grid
// range x0..x1, y0..y1 without walking into any cell's own children
procedure FindCells(g: IInterface; x0, x1, y0, y1: integer; found: TList);
var
  i, x, y: integer;
  e: IInterface;
begin
  for i := 0 to ElementCount(g) - 1 do begin
    e := ElementByIndex(g, i);
    if ElementType(e) = etGroupRecord then begin
      if (GroupType(e) = 4) or (GroupType(e) = 5) then FindCells(e, x0, x1, y0, y1, found);
    end else if Signature(e) = 'CELL' then begin
      if not Assigned(ElementByPath(e, 'XCLC')) then Continue;
      x := GetElementNativeValues(e, 'XCLC\X');
      y := GetElementNativeValues(e, 'XCLC\Y');
      if (x >= x0) and (x <= x1) and (y >= y0) and (y <= y1) then found.Add(TObject(e));
    end;
  end;
end;

function Initialize: integer;
var
  wrld, c, l, w: IInterface;
  i: integer;
  cells: TList;
  out: TStringList;
begin
  refs := TStringList.Create;
  land := TStringList.Create;
  seen := TStringList.Create;
  markers := TStringList.Create;
  markers.Add('name' + #9 + 'x' + #9 + 'y');
  seen.Sorted := True;
  refs.Add('formid' + #9 + 'edid' + #9 + 'base_sig' + #9 + 'base_edid' + #9 + 'model' + #9 + 'x' + #9 + 'y' + #9 + 'z' +
    #9 + 'rx' + #9 + 'ry' + #9 + 'rz' + #9 + 'scale' + #9 + 'alt_textures' + #9 + 'file');
  wrld := RecordByFormID(VanillaFile, WRLDID, True);
  // every grid cell (4096 units) the square around the radius touches
  cells := TList.Create;
  FindCells(ChildGroup(wrld), Floor((CX - RADIUS) / 4096), Floor((CX + RADIUS) / 4096),
    Floor((CY - RADIUS) / 4096), Floor((CY + RADIUS) / 4096), cells);
  AddMessage('cells found: ' + IntToStr(cells.Count));
  for i := 0 to cells.Count - 1 do DumpCell(ObjectToElement(cells[i]));
  cells.Free;
  DumpCell(RecordByFormID(VanillaFile, WORLDPERSIST, True));
  ForceDirectories(OUTDIR);
  refs.SaveToFile(OUTDIR + 'refs.tsv');
  markers.SaveToFile(OUTDIR + 'markers.tsv');
  // terrain: the winning LAND of each grid cell, by the file that holds it (render_cell.py parses it)
  out := TStringList.Create;
  out.Add('formid' + #9 + 'grid_x' + #9 + 'grid_y' + #9 + 'file');
  for i := 0 to land.Count - 1 do begin
    l := RecordByFormID(VanillaFile, StrToInt('$' + land.Names[i]), True);
    if not Assigned(l) then Continue;
    w := WinningOverride(l);
    out.Add(land.Names[i] + #9 + land.ValueFromIndex[i] + #9 + GetFileName(GetFile(w)));
  end;
  out.SaveToFile(OUTDIR + 'land.tsv');
  AddMessage('cell dump: ' + IntToStr(refs.Count - 1) + ' objects, ' + IntToStr(out.Count - 1) + ' land records');
  out.Free;
  refs.Free; land.Free; seen.Free; markers.Free;
  Result := 0;
end;

end.
