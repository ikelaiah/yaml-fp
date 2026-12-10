{ YAML.Resolver.pas
  Tag resolution (YAML 1.2.2 chapter 10): decides whether a scalar is null,
  a boolean, an integer, a float or a string, and converts scalar text to
  Pascal values.

  Schemas:
    Core      null Null NULL ~ (empty)  true True TRUE false False FALSE
              12 -3 +7 0o17 0x1F  1.5 -.5 1e3 .inf -.Inf .nan
    JSON      null  true false  -12  1.5e3; any other plain scalar is an error
    Failsafe  every scalar is a string
  Quoted and block scalars are strings unless tagged. Explicit standard tags
  (!!null, !!bool, !!int, !!float, !!str) decide the kind in every schema;
  other tags give strings.
}
unit YAML.Resolver;

{$mode objfpc}{$H+}{$J-}

interface

uses
  YAML.Types;

{ Decides what a scalar holds
  @param AValue The scalar text
  @param AStyle How the scalar was written
  @param ATag The explicit tag in full form, '!' for the non-specific tag, or ''
  @param ASchema The schema
  @param AKind Receives the kind
  @returns False when the JSON schema rejects an untagged plain scalar }
function ResolveYAMLScalar(const AValue: string; AStyle: TYAMLScalarStyle; const ATag: string;
  ASchema: TYAMLSchema; out AKind: TYAMLScalarKind): Boolean;

{ Converts integer text: decimal with optional sign, 0o octal, 0x hexadecimal
  @param AText The text
  @param AValue Receives the value
  @returns False if the text is not an integer or does not fit in Int64 }
function YAMLTextToInteger(const AText: string; out AValue: Int64): Boolean;

{ Converts float text, including .inf, -.inf and .nan, locale-independently
  @param AText The text
  @param AValue Receives the value
  @returns False if the text is not a Core-schema float or decimal integer }
function YAMLTextToFloat(const AText: string; out AValue: Double): Boolean;

{ Converts true/True/TRUE/false/False/FALSE
  @param AText The text
  @param AValue Receives the value
  @returns False for any other text }
function YAMLTextToBoolean(const AText: string; out AValue: Boolean): Boolean;

implementation

uses
  SysUtils, Math;

function IsDigits(const AText: string; AFirst, ALast: Integer; const ADigits: TSysCharSet): Boolean;
var
  I: Integer;
begin
  if AFirst > ALast then
    Exit(False);
  for I := AFirst to ALast do
    if not (AText[I] in ADigits) then
      Exit(False);
  Result := True;
end;

function IsCoreNull(const AText: string): Boolean;
begin
  Result := (AText = '') or (AText = '~') or (AText = 'null') or (AText = 'Null') or (AText = 'NULL');
end;

function IsCoreBool(const AText: string): Boolean;
var
  Value: Boolean;
begin
  Result := YAMLTextToBoolean(AText, Value);
end;

{ [-+]?[0-9]+ | 0o[0-7]+ | 0x[0-9a-fA-F]+ }
function IsCoreInt(const AText: string): Boolean;
var
  Len: Integer;
begin
  Len := Length(AText);
  if Len = 0 then
    Exit(False);
  if (Len > 2) and (AText[1] = '0') and (AText[2] = 'o') then
    Exit(IsDigits(AText, 3, Len, ['0'..'7']));
  if (Len > 2) and (AText[1] = '0') and (AText[2] = 'x') then
    Exit(IsDigits(AText, 3, Len, ['0'..'9', 'a'..'f', 'A'..'F']));
  if AText[1] in ['-', '+'] then
    Result := IsDigits(AText, 2, Len, ['0'..'9'])
  else
    Result := IsDigits(AText, 1, Len, ['0'..'9']);
end;

function IsInfOrNaN(const AText: string): Boolean;
var
  S: string;
begin
  S := AText;
  if (S <> '') and (S[1] in ['-', '+']) then
    Delete(S, 1, 1);
  Result := (S = '.inf') or (S = '.Inf') or (S = '.INF')
    or (AText = '.nan') or (AText = '.NaN') or (AText = '.NAN');
end;

{ [-+]? ( \.[0-9]+ | [0-9]+ ( \.[0-9]* )? ) ( [eE] [-+]? [0-9]+ )? }
function IsCoreFloatNumber(const AText: string): Boolean;
var
  I, Len, Start: Integer;
begin
  Len := Length(AText);
  I := 1;
  if (I <= Len) and (AText[I] in ['-', '+']) then
    Inc(I);
  Start := I;
  while (I <= Len) and (AText[I] in ['0'..'9']) do
    Inc(I);
  if (I <= Len) and (AText[I] = '.') then
  begin
    Inc(I);
    if I - Start = 1 then
    begin
      { '.' first: at least one digit must follow }
      if not ((I <= Len) and (AText[I] in ['0'..'9'])) then
        Exit(False);
    end;
    while (I <= Len) and (AText[I] in ['0'..'9']) do
      Inc(I);
  end
  else if I = Start then
    Exit(False);
  if (I <= Len) and (AText[I] in ['e', 'E']) then
  begin
    Inc(I);
    if (I <= Len) and (AText[I] in ['-', '+']) then
      Inc(I);
    if not ((I <= Len) and (AText[I] in ['0'..'9'])) then
      Exit(False);
    while (I <= Len) and (AText[I] in ['0'..'9']) do
      Inc(I);
  end;
  Result := I > Len;
end;

{ -?(0|[1-9][0-9]*) }
function IsJSONInt(const AText: string): Boolean;
var
  I, Len: Integer;
begin
  Len := Length(AText);
  I := 1;
  if (I <= Len) and (AText[I] = '-') then
    Inc(I);
  if I > Len then
    Exit(False);
  if AText[I] = '0' then
    Exit(I = Len);
  Result := IsDigits(AText, I, Len, ['0'..'9']);
end;

{ -?(0|[1-9][0-9]*)(\.[0-9]*)?([eE][-+]?[0-9]+)? }
function IsJSONFloat(const AText: string): Boolean;
var
  I, Len: Integer;
begin
  Len := Length(AText);
  I := 1;
  if (I <= Len) and (AText[I] = '-') then
    Inc(I);
  if I > Len then
    Exit(False);
  if AText[I] = '0' then
    Inc(I)
  else if AText[I] in ['1'..'9'] then
    while (I <= Len) and (AText[I] in ['0'..'9']) do
      Inc(I)
  else
    Exit(False);
  if (I <= Len) and (AText[I] = '.') then
  begin
    Inc(I);
    while (I <= Len) and (AText[I] in ['0'..'9']) do
      Inc(I);
  end;
  if (I <= Len) and (AText[I] in ['e', 'E']) then
  begin
    Inc(I);
    if (I <= Len) and (AText[I] in ['-', '+']) then
      Inc(I);
    if not ((I <= Len) and (AText[I] in ['0'..'9'])) then
      Exit(False);
    while (I <= Len) and (AText[I] in ['0'..'9']) do
      Inc(I);
  end;
  Result := I > Len;
end;

function ResolveYAMLScalar(const AValue: string; AStyle: TYAMLScalarStyle; const ATag: string;
  ASchema: TYAMLSchema; out AKind: TYAMLScalarKind): Boolean;
begin
  Result := True;
  AKind := yskString;
  if ATag <> '' then
  begin
    if ATag = YAMLTagNull then
      AKind := yskNull
    else if ATag = YAMLTagBool then
      AKind := yskBoolean
    else if ATag = YAMLTagInt then
      AKind := yskInteger
    else if ATag = YAMLTagFloat then
      AKind := yskFloat;
    Exit;
  end;
  if AStyle <> yssPlain then
    Exit;
  case ASchema of
    ysCore:
      if IsCoreNull(AValue) then
        AKind := yskNull
      else if IsCoreBool(AValue) then
        AKind := yskBoolean
      else if IsCoreInt(AValue) then
        AKind := yskInteger
      else if IsCoreFloatNumber(AValue) or IsInfOrNaN(AValue) then
        AKind := yskFloat;
    ysJSON:
      if AValue = 'null' then
        AKind := yskNull
      else if (AValue = 'true') or (AValue = 'false') then
        AKind := yskBoolean
      else if IsJSONInt(AValue) then
        AKind := yskInteger
      else if IsJSONFloat(AValue) then
        AKind := yskFloat
      else
        Result := False;
    ysFailsafe: ;
  end;
end;

function YAMLTextToInteger(const AText: string; out AValue: Int64): Boolean;
var
  I, Len, Base, Digit: Integer;
  Negative: Boolean;
  Acc, Limit: QWord;
begin
  AValue := 0;
  Result := False;
  Len := Length(AText);
  if Len = 0 then
    Exit;
  I := 1;
  Base := 10;
  Negative := False;
  if (Len > 2) and (AText[1] = '0') and (AText[2] = 'o') then
  begin
    Base := 8;
    I := 3;
  end
  else if (Len > 2) and (AText[1] = '0') and (AText[2] = 'x') then
  begin
    Base := 16;
    I := 3;
  end
  else if AText[1] in ['-', '+'] then
  begin
    Negative := AText[1] = '-';
    I := 2;
    if Len = 1 then
      Exit;
  end;
  if Negative then
    Limit := QWord(High(Int64)) + 1
  else
    Limit := QWord(High(Int64));
  Acc := 0;
  while I <= Len do
  begin
    case AText[I] of
      '0'..'9': Digit := Ord(AText[I]) - Ord('0');
      'a'..'f': Digit := Ord(AText[I]) - Ord('a') + 10;
      'A'..'F': Digit := Ord(AText[I]) - Ord('A') + 10;
    else
      Exit;
    end;
    if Digit >= Base then
      Exit;
    if Acc > (Limit - QWord(Digit)) div QWord(Base) then
      Exit;
    Acc := Acc * QWord(Base) + QWord(Digit);
    Inc(I);
  end;
  if Negative then
  begin
    if Acc = 0 then
      AValue := 0
    else
      AValue := -Int64(Acc - 1) - 1;
  end
  else
    AValue := Int64(Acc);
  Result := True;
end;

function YAMLTextToFloat(const AText: string; out AValue: Double): Boolean;
var
  S: string;
  Code: Integer;
begin
  AValue := 0;
  if (AText = '.nan') or (AText = '.NaN') or (AText = '.NAN') then
  begin
    AValue := NaN;
    Exit(True);
  end;
  if IsInfOrNaN(AText) then
  begin
    if AText[1] = '-' then
      AValue := NegInfinity
    else
      AValue := Infinity;
    Exit(True);
  end;
  if not IsCoreFloatNumber(AText) then
    Exit(False);
  S := AText;
  Val(S, AValue, Code);
  Result := Code = 0;
end;

function YAMLTextToBoolean(const AText: string; out AValue: Boolean): Boolean;
begin
  Result := True;
  if (AText = 'true') or (AText = 'True') or (AText = 'TRUE') then
    AValue := True
  else if (AText = 'false') or (AText = 'False') or (AText = 'FALSE') then
    AValue := False
  else
  begin
    AValue := False;
    Result := False;
  end;
end;

end.
