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

{ Writes a float as the shortest text that reads back to the same value:
  100.0, 0.1, 1e-05, 1.5e+20, -0.0, .inf, -.inf, .nan. Locale-independent
  @param AValue The value
  @returns The text; a float in the Core schema, and in JSON unless infinite or NaN }
function YAMLFloatToText(AValue: Double): string;

{ Converts a YAML timestamp: 2001-12-14, 2001-12-14T21:59:43.10Z,
  2001-12-14 21:59:43.10 -5, 2001-12-14t21:59:43+05:30
  @param AText The text
  @param AValue Receives the time in UTC; a time without a zone is taken as UTC
  @returns False if the text is not a valid timestamp }
function YAMLTextToDateTime(const AText: string; out AValue: TDateTime): Boolean;

{ Writes a time as a UTC timestamp: 2001-12-14, 2001-12-14T21:59:43Z,
  2001-12-14T21:59:43.1Z. Midnight gives the date alone
  @param AValue The time, in UTC
  @returns The text }
function YAMLDateTimeToText(AValue: TDateTime): string;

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
      { Most plain scalars are words: only these characters start a null, boolean or number }
      if (AValue <> '') and not (AValue[1] in ['~', 'n', 'N', 't', 'T', 'f', 'F', '0'..'9',
        '+', '-', '.']) then
        Exit
      else if IsCoreNull(AValue) then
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

{ Float text conversions run with FPU exceptions masked. Where Str and Val
  work in 80-bit Extended (x87: Linux x86-64, 32-bit x86), a value beyond the
  Double range raises EOverflow, and x87 reports it at a later instruction.
  Masked, it becomes infinity, which the callers handle. }
function MaskFloatExceptions: TFPUExceptionMask;
begin
  Result := SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow,
    exUnderflow, exPrecision]);
end;

procedure RestoreFloatExceptions(AMask: TFPUExceptionMask);
begin
  ClearExceptions(False);  // drop pending flags so restoring the mask raises nothing
  SetExceptionMask(AMask);
end;

function YAMLTextToFloat(const AText: string; out AValue: Double): Boolean;
var
  S: string;
  Code: Integer;
  Mask: TFPUExceptionMask;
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
  Mask := MaskFloatExceptions;
  try
    Val(S, AValue, Code);
  finally
    RestoreFloatExceptions(Mask);
  end;
  Result := Code = 0;
end;

{ The shortest text for a finite, positive AValue: 1.5, 100.0, 1e-05.
  Call with FPU exceptions masked. }
function PositiveFloatText(AValue: Double): string;

  { AValue in exponent notation with APrecision significant digits (2 to 17) }
  function Scientific(APrecision: Integer): string;
  begin
    Str(AValue: APrecision + 7, Result);  // ' d.dddE+ddd'
    Result := Trim(Result);
  end;

  function ReadsBack(const AText: string): Boolean;
  var
    Back: Double;
    Code: Integer;
  begin
    Val(AText, Back, Code);
    Result := (Code = 0) and (Back = AValue);
  end;

var
  Precision, Exponent, P: Integer;
  Text, Digits: string;
  First: Char;
begin
  { The fewest significant digits that read back exactly }
  for Precision := 2 to 17 do
  begin
    Text := Scientific(Precision);
    if ReadsBack(Text) then
      Break;
  end;
  P := Pos('E', Text);
  Exponent := StrToInt(Copy(Text, P + 1, MaxInt));
  Digits := StringReplace(Copy(Text, 1, P - 1), '.', '', []);
  while (Length(Digits) > 1) and (Digits[Length(Digits)] = '0') do
    SetLength(Digits, Length(Digits) - 1);
  { Str gives at least two digits; one may be enough (5e-324) }
  if Length(Digits) = 2 then
  begin
    First := Digits[1];
    if Digits[2] >= '5' then
      Inc(First);
    if First > '9' then
    begin
      if ReadsBack('1E' + IntToStr(Exponent + 1)) then
      begin
        Digits := '1';
        Inc(Exponent);
      end;
    end
    else if ReadsBack(First + 'E' + IntToStr(Exponent)) then
      Digits := First;
  end;

  { Positional notation for everyday magnitudes, exponent notation beyond }
  if (Exponent >= -4) and (Exponent < 16) then
  begin
    if Exponent < 0 then
      Result := '0.' + StringOfChar('0', -Exponent - 1) + Digits
    else if Length(Digits) > Exponent + 1 then
      Result := Copy(Digits, 1, Exponent + 1) + '.' + Copy(Digits, Exponent + 2, MaxInt)
    else
      Result := Digits + StringOfChar('0', Exponent + 1 - Length(Digits)) + '.0';
  end
  else
  begin
    Result := Digits[1];
    if Length(Digits) > 1 then
      Result := Result + '.' + Copy(Digits, 2, MaxInt);
    if Exponent < 0 then
      Result := Result + 'e-'
    else
      Result := Result + 'e+';
    Result := Result + Format('%.2d', [Abs(Exponent)]);
  end;
end;

function YAMLFloatToText(AValue: Double): string;
var
  Negative: Boolean;
  Mask: TFPUExceptionMask;
begin
  if IsNan(AValue) then
    Exit('.nan');
  if IsInfinite(AValue) then
    if AValue > 0 then
      Exit('.inf')
    else
      Exit('-.inf');
  Negative := (PQWord(@AValue)^ shr 63) = 1;  // the sign bit, so -0.0 keeps its sign
  AValue := Abs(AValue);
  if AValue = 0 then
    if Negative then
      Exit('-0.0')
    else
      Exit('0.0');

  Mask := MaskFloatExceptions;
  try
    Result := PositiveFloatText(AValue);
  finally
    RestoreFloatExceptions(Mask);
  end;
  if Negative then
    Result := '-' + Result;
end;

function YAMLTextToDateTime(const AText: string; out AValue: TDateTime): Boolean;
var
  P, Len: Integer;

  { Reads AMin to AMax digits }
  function Number(AMin, AMax: Integer; out ANumber: Integer): Boolean;
  var
    Count: Integer;
  begin
    ANumber := 0;
    Count := 0;
    while (P <= Len) and (Count < AMax) and (AText[P] in ['0'..'9']) do
    begin
      ANumber := ANumber * 10 + Ord(AText[P]) - Ord('0');
      Inc(P);
      Inc(Count);
    end;
    Result := Count >= AMin;
  end;

  function Take(AChar: Char): Boolean;
  begin
    Result := (P <= Len) and (AText[P] = AChar);
    if Result then
      Inc(P);
  end;

  procedure SkipBlanks;
  begin
    while (P <= Len) and (AText[P] in [' ', #9]) do
      Inc(P);
  end;

var
  Year, Month, Day, Hour, Minute, Second, ZoneHour, ZoneMinute, Start: Integer;
  Fraction, Scale: Double;
  Date, Time: TDateTime;
  ZoneSign: Integer;
begin
  AValue := 0;
  Result := False;
  Len := Length(AText);
  P := 1;
  if not (Number(4, 4, Year) and Take('-')) then
    Exit;
  Start := P;
  if not (Number(1, 2, Month) and Take('-') and Number(1, 2, Day)) then
    Exit;
  if P > Len then
  begin
    { A date alone needs two-digit month and day }
    if (P - Start <> 5) or not TryEncodeDate(Year, Month, Day, Date) then
      Exit;
    AValue := Date;
    Exit(True);
  end;

  if AText[P] in ['T', 't'] then
    Inc(P)
  else if AText[P] in [' ', #9] then
    SkipBlanks
  else
    Exit;
  if not (Number(1, 2, Hour) and Take(':') and Number(2, 2, Minute) and Take(':') and
    Number(2, 2, Second)) then
    Exit;
  Fraction := 0;
  if Take('.') then
  begin
    Scale := 0.1;
    while (P <= Len) and (AText[P] in ['0'..'9']) do
    begin
      Fraction := Fraction + (Ord(AText[P]) - Ord('0')) * Scale;
      Scale := Scale / 10;
      Inc(P);
    end;
  end;

  ZoneSign := 0;
  ZoneHour := 0;
  ZoneMinute := 0;
  SkipBlanks;
  if Take('Z') then
  else if (P <= Len) and (AText[P] in ['+', '-']) then
  begin
    if AText[P] = '-' then
      ZoneSign := -1
    else
      ZoneSign := 1;
    Inc(P);
    if not Number(1, 2, ZoneHour) then
      Exit;
    if Take(':') and not Number(2, 2, ZoneMinute) then
      Exit;
  end;
  if (P <= Len) or (ZoneMinute > 59) or not TryEncodeDate(Year, Month, Day, Date) or
    not TryEncodeTime(Hour, Minute, Second, 0, Time) then
    Exit;
  AValue := Date + Time + Fraction / SecsPerDay -
    ZoneSign * (ZoneHour * 60 + ZoneMinute) / MinsPerDay;
  Result := True;
end;

function YAMLDateTimeToText(AValue: TDateTime): string;
var
  Year, Month, Day, Hour, Minute, Second, Milli: Word;
begin
  DecodeDate(AValue, Year, Month, Day);
  DecodeTime(AValue, Hour, Minute, Second, Milli);
  Result := Format('%.4d-%.2d-%.2d', [Year, Month, Day]);
  if (Hour = 0) and (Minute = 0) and (Second = 0) and (Milli = 0) then
    Exit;
  Result := Result + Format('T%.2d:%.2d:%.2d', [Hour, Minute, Second]);
  if Milli > 0 then
  begin
    Result := Result + Format('.%.3d', [Milli]);
    while Result[Length(Result)] = '0' do
      SetLength(Result, Length(Result) - 1);
  end;
  Result := Result + 'Z';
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
