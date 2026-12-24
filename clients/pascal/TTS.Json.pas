unit TTS.Json;
{ ============================================================================
  TTS.Json - the only place in the TTS Pascal bridge that touches JSON
  internals (non-mutating lookups, fresh-root parsing, UTF-8 bytes on wire).
  Same conventions as CTranslate2.Json / Laya.Json.
  ============================================================================ }
{$IFDEF FPC}
  {$MODE DELPHI}
{$ENDIF FPC}

interface

uses
  SysUtils, Classes,
  Z.Core, Z.PascalStrings, Z.UPascalStrings, Z.Json, Z.UnicodeMixedLib, Z.ListEngine,
  TTS.Types;

function TTSParseBytes(const buff: TBytes): TZ_JsonObject;
function TTSParseText(const s: TPascalString): TZ_JsonObject;
function TTSJsonBytes(root: TZ_JsonObject): TBytes;

function TTSGetS(root: TZ_JsonObject; const Name: string): TPascalString; overload;
function TTSGetS(root: TZ_JsonObject; const Name: string; const Def: TPascalString): TPascalString; overload;
function TTSGetF(root: TZ_JsonObject; const Name: string; Def: Double = 0): Double;
function TTSGetI(root: TZ_JsonObject; const Name: string; Def: Integer = 0): Integer;
function TTSGetI64(root: TZ_JsonObject; const Name: string; Def: Int64 = 0): Int64;
function TTSGetB(root: TZ_JsonObject; const Name: string; Def: Boolean = False): Boolean;

function TTSObj(root: TZ_JsonObject; const Name: string): TZ_JsonObject;
function TTSArr(root: TZ_JsonObject; const Name: string): TZ_JsonArray;
function TTSGetStrArray(root: TZ_JsonObject; const Name: string): TTTSStringArray;

function TTSNewObject: TZ_JsonObject;
procedure TTSSetS(root: TZ_JsonObject; const Name: string; const Value: TPascalString); overload;
procedure TTSSetS(root: TZ_JsonObject; const Name: string; const Value: string); overload;
procedure TTSSetF(root: TZ_JsonObject; const Name: string; Value: Double);
procedure TTSSetI(root: TZ_JsonObject; const Name: string; Value: Integer);

implementation

function TTSParseBytes(const buff: TBytes): TZ_JsonObject;
begin
  Result := nil;
  if Length(buff) = 0 then
    Exit;
  Result := TZ_JsonObject.Create;
  try
    Result.Parae(buff);
    if Result.Count < 0 then
      FreeAndNil(Result);
  except
    FreeAndNil(Result);
  end;
end;

function TTSParseText(const s: TPascalString): TZ_JsonObject;
begin
  Result := TTSParseBytes(s.Bytes);
end;

function TTSJsonBytes(root: TZ_JsonObject): TBytes;
var
  js: TZ_JsonString;
begin
  Result := nil;
  if root = nil then
    Exit;
  js := root.ToJSONString(False);
  Result := js.Bytes;
end;

function TTSGetS(root: TZ_JsonObject; const Name: string): TPascalString;
begin
  Result := TTSGetS(root, Name, '');
end;

function TTSGetS(root: TZ_JsonObject; const Name: string; const Def: TPascalString): TPascalString;
begin
  if (root <> nil) and root.Exists(Name) then
    Result := root.S[Name]
  else
    Result := Def;
end;

function TTSGetF(root: TZ_JsonObject; const Name: string; Def: Double): Double;
begin
  if (root <> nil) and root.Exists(Name) then
    Result := root.F[Name]
  else
    Result := Def;
end;

function TTSGetI(root: TZ_JsonObject; const Name: string; Def: Integer): Integer;
begin
  if (root <> nil) and root.Exists(Name) then
    Result := root.I[Name]
  else
    Result := Def;
end;

function TTSGetI64(root: TZ_JsonObject; const Name: string; Def: Int64): Int64;
begin
  if (root <> nil) and root.Exists(Name) then
    Result := root.L[Name]
  else
    Result := Def;
end;

function TTSGetB(root: TZ_JsonObject; const Name: string; Def: Boolean): Boolean;
begin
  if (root <> nil) and root.Exists(Name) then
    Result := root.B[Name]
  else
    Result := Def;
end;

function TTSObj(root: TZ_JsonObject; const Name: string): TZ_JsonObject;
begin
  Result := nil;
  if (root = nil) or (not root.Exists(Name)) then
    Exit;
  try
    Result := root.O[Name];
  except
    Result := nil;
  end;
end;

function TTSArr(root: TZ_JsonObject; const Name: string): TZ_JsonArray;
begin
  Result := nil;
  if (root = nil) or (not root.Exists(Name)) then
    Exit;
  try
    Result := root.A[Name];
  except
    Result := nil;
  end;
end;

function TTSGetStrArray(root: TZ_JsonObject; const Name: string): TTTSStringArray;
var
  arr: TZ_JsonArray;
  i: Integer;
begin
  Result := nil;
  arr := TTSArr(root, Name);
  if arr = nil then
    Exit;
  SetLength(Result, arr.Count);
  for i := 0 to arr.Count - 1 do
    Result[i] := TPascalString(arr.S[i]);
end;

function TTSNewObject: TZ_JsonObject;
begin
  Result := TZ_JsonObject.Create;
end;

procedure TTSSetS(root: TZ_JsonObject; const Name: string; const Value: TPascalString);
begin
  if root <> nil then
    root.S[Name] := Value.Text;
end;

procedure TTSSetS(root: TZ_JsonObject; const Name: string; const Value: string);
begin
  if root <> nil then
    root.S[Name] := Value;
end;

procedure TTSSetF(root: TZ_JsonObject; const Name: string; Value: Double);
begin
  if root <> nil then
    root.F[Name] := Value;
end;

procedure TTSSetI(root: TZ_JsonObject; const Name: string; Value: Integer);
begin
  if root <> nil then
    root.I[Name] := Value;
end;

end.