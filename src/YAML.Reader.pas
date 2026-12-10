{ YAML.Reader.pas
  Turns raw input bytes into validated UTF-8 text for the scanner.

  - Detects UTF-8, UTF-16LE/BE and UTF-32LE/BE from a byte order mark, or
    from the null-byte pattern of the first characters (YAML 1.2.2, 5.2).
  - Removes a leading byte order mark.
  - Rejects malformed input: invalid UTF-8, unpaired UTF-16 surrogates,
    truncated code units, C0 control characters other than tab, LF and CR,
    and the non-characters U+FFFE and U+FFFF.

  Strings are byte strings holding UTF-8; no code page conversion is done.
}
unit YAML.Reader;

{$mode objfpc}{$H+}{$J-}
{$modeswitch advancedrecords}

interface

uses
  SysUtils, Classes, YAML.Types;

type
  { Character encodings YAML input may use }
  TYAMLEncoding = (yeUTF8, yeUTF16LE, yeUTF16BE, yeUTF32LE, yeUTF32BE);

{ Detects the encoding of YAML input
  @param AData The raw input bytes
  @param ABOMLength Receives the length in bytes of the byte order mark, or 0
  @returns The detected encoding; UTF-8 when nothing else matches }
function DetectYAMLEncoding(const AData: RawByteString; out ABOMLength: Integer): TYAMLEncoding;

{ Converts raw YAML input to validated UTF-8 without a byte order mark
  @param AData The raw input bytes in any supported encoding
  @returns The text as UTF-8
  @raises EYAMLParserException if the input is malformed or holds a forbidden character }
function DecodeYAMLInput(const AData: RawByteString): string;

{ Reads the rest of a stream and decodes it with DecodeYAMLInput
  @param AStream The stream to read from its current position
  @returns The text as UTF-8
  @raises EYAMLParserException if the input is malformed }
function ReadYAMLStream(AStream: TStream): string;

{ Reads a file and decodes it with DecodeYAMLInput
  @param AFileName The file to read
  @returns The text as UTF-8
  @raises EYAMLParserException if the input is malformed
  @raises EFOpenError if the file cannot be opened }
function ReadYAMLFile(const AFileName: string): string;

implementation

type
  { Tracks line and column while decoding, for error positions }
  TPositionTracker = record
    Line: Integer;
    Column: Integer;
    PrevCR: Boolean;
    procedure Init;
    procedure Advance(ACodePoint: Cardinal);
    function Mark(AOffset: SizeInt): TYAMLMark;
  end;

procedure TPositionTracker.Init;
begin
  Line := 1;
  Column := 1;
  PrevCR := False;
end;

procedure TPositionTracker.Advance(ACodePoint: Cardinal);
begin
  if ACodePoint = 13 then
  begin
    Inc(Line);
    Column := 1;
    PrevCR := True;
  end
  else if ACodePoint = 10 then
  begin
    if not PrevCR then
      Inc(Line);
    Column := 1;
    PrevCR := False;
  end
  else
  begin
    Inc(Column);
    PrevCR := False;
  end;
end;

function TPositionTracker.Mark(AOffset: SizeInt): TYAMLMark;
begin
  Result := YAMLMark(Line, Column, AOffset);
end;

procedure Fail(const AReason: string; const AMark: TYAMLMark);
begin
  raise EYAMLParserException.Create(AReason, AMark);
end;

{ False for characters YAML never allows in a stream }
function IsAllowed(ACodePoint: Cardinal): Boolean; inline;
begin
  Result := ((ACodePoint >= $20) or (ACodePoint in [9, 10, 13]))
    and (ACodePoint <> $FFFE) and (ACodePoint <> $FFFF);
end;

{ Rejects characters YAML never allows in a stream }
procedure CheckAllowed(ACodePoint: Cardinal; const AMark: TYAMLMark);
begin
  if ((ACodePoint < $20) and not (ACodePoint in [9, 10, 13])) then
    Fail(Format('control character U+%.4X is not allowed', [ACodePoint]), AMark);
  if (ACodePoint = $FFFE) or (ACodePoint = $FFFF) then
    Fail(Format('non-character U+%.4X is not allowed', [ACodePoint]), AMark);
end;

function ByteAt(const AData: RawByteString; AIndex: Integer): Integer; inline;
begin
  if AIndex <= Length(AData) then
    Result := Ord(AData[AIndex])
  else
    Result := -1;
end;

function DetectYAMLEncoding(const AData: RawByteString; out ABOMLength: Integer): TYAMLEncoding;
var
  B0, B1, B2, B3: Integer;
begin
  B0 := ByteAt(AData, 1);
  B1 := ByteAt(AData, 2);
  B2 := ByteAt(AData, 3);
  B3 := ByteAt(AData, 4);
  ABOMLength := 0;

  if (B0 = 0) and (B1 = 0) and (B2 = $FE) and (B3 = $FF) then
  begin
    ABOMLength := 4;
    Exit(yeUTF32BE);
  end;
  if (B0 = $FF) and (B1 = $FE) and (B2 = 0) and (B3 = 0) then
  begin
    ABOMLength := 4;
    Exit(yeUTF32LE);
  end;
  if (B0 = $FE) and (B1 = $FF) then
  begin
    ABOMLength := 2;
    Exit(yeUTF16BE);
  end;
  if (B0 = $FF) and (B1 = $FE) then
  begin
    ABOMLength := 2;
    Exit(yeUTF16LE);
  end;
  if (B0 = $EF) and (B1 = $BB) and (B2 = $BF) then
  begin
    ABOMLength := 3;
    Exit(yeUTF8);
  end;

  { No byte order mark: the first character is ASCII, so its null bytes
    reveal the encoding. }
  if (B0 = 0) and (B1 = 0) and (B2 = 0) and (B3 >= 0) then
    Exit(yeUTF32BE);
  if (B0 > 0) and (B1 = 0) and (B2 = 0) and (B3 = 0) then
    Exit(yeUTF32LE);
  if (B0 = 0) and (B1 >= 0) then
    Exit(yeUTF16BE);
  if (B0 > 0) and (B1 = 0) then
    Exit(yeUTF16LE);
  Result := yeUTF8;
end;

{ Validates UTF-8 input; returns it without the byte order mark }
function DecodeUTF8(const AData: RawByteString; ABOMLength: Integer): string;
var
  Tracker: TPositionTracker;
  I, N, Len, K, B, C: Integer;
  CP: Cardinal;
  Valid: Boolean;
begin
  Tracker.Init;
  N := Length(AData);
  I := ABOMLength + 1;
  while I <= N do
  begin
    B := Ord(AData[I]);
    { Fast path: printable ASCII }
    if (B >= $20) and (B < $7F) then
    begin
      Inc(Tracker.Column);
      Tracker.PrevCR := False;
      Inc(I);
      Continue;
    end;
    Valid := True;
    if B < $80 then
    begin
      CP := B;
      Len := 1;
    end
    else if (B >= $C2) and (B <= $DF) then
    begin
      CP := B and $1F;
      Len := 2;
    end
    else if (B >= $E0) and (B <= $EF) then
    begin
      CP := B and $0F;
      Len := 3;
    end
    else if (B >= $F0) and (B <= $F4) then
    begin
      CP := B and $07;
      Len := 4;
    end
    else
    begin
      CP := 0;
      Len := 1;
      Valid := False;
    end;

    if Valid and (I + Len - 1 > N) then
      Valid := False;
    if Valid then
      for K := 1 to Len - 1 do
      begin
        C := Ord(AData[I + K]);
        if (C and $C0) <> $80 then
        begin
          Valid := False;
          Break;
        end;
        CP := (CP shl 6) or Cardinal(C and $3F);
      end;
    if Valid then
      case Len of
        3: Valid := (CP >= $800) and not ((CP >= $D800) and (CP <= $DFFF));
        4: Valid := (CP >= $10000) and (CP <= $10FFFF);
      end;

    if not Valid then
      Fail('invalid UTF-8 byte sequence', Tracker.Mark(I - 1 - ABOMLength));
    if not IsAllowed(CP) then
      CheckAllowed(CP, Tracker.Mark(I - 1 - ABOMLength));
    Tracker.Advance(CP);
    Inc(I, Len);
  end;

  Result := '';
  SetLength(Result, N - ABOMLength);
  if N > ABOMLength then
    Move(AData[ABOMLength + 1], Result[1], N - ABOMLength);
end;

{ Converts UTF-16 or UTF-32 input to UTF-8 }
function DecodeWide(const AData: RawByteString; AEncoding: TYAMLEncoding;
  ABOMLength: Integer): string;
var
  Buffer: TYAMLTextBuffer;
  Tracker: TPositionTracker;
  I, N, UnitSize: Integer;
  CP, Low: Cardinal;

  function ReadUnit(AIndex: Integer): Cardinal;
  begin
    case AEncoding of
      yeUTF16LE: Result := Ord(AData[AIndex]) or (Cardinal(Ord(AData[AIndex + 1])) shl 8);
      yeUTF16BE: Result := (Cardinal(Ord(AData[AIndex])) shl 8) or Ord(AData[AIndex + 1]);
      yeUTF32LE: Result := Ord(AData[AIndex]) or (Cardinal(Ord(AData[AIndex + 1])) shl 8)
        or (Cardinal(Ord(AData[AIndex + 2])) shl 16) or (Cardinal(Ord(AData[AIndex + 3])) shl 24);
    else
      Result := (Cardinal(Ord(AData[AIndex])) shl 24) or (Cardinal(Ord(AData[AIndex + 1])) shl 16)
        or (Cardinal(Ord(AData[AIndex + 2])) shl 8) or Ord(AData[AIndex + 3]);
    end;
  end;

begin
  Buffer.Clear;
  Tracker.Init;
  if AEncoding in [yeUTF16LE, yeUTF16BE] then
    UnitSize := 2
  else
    UnitSize := 4;
  N := Length(AData);
  I := ABOMLength + 1;
  while I <= N do
  begin
    if I + UnitSize - 1 > N then
      Fail('truncated character at end of input', Tracker.Mark(Buffer.Length));
    CP := ReadUnit(I);
    Inc(I, UnitSize);
    if UnitSize = 2 then
    begin
      if (CP >= $D800) and (CP <= $DBFF) then
      begin
        if I + 1 > N then
          Fail('unpaired UTF-16 surrogate', Tracker.Mark(Buffer.Length));
        Low := ReadUnit(I);
        if (Low < $DC00) or (Low > $DFFF) then
          Fail('unpaired UTF-16 surrogate', Tracker.Mark(Buffer.Length));
        Inc(I, 2);
        CP := $10000 + ((CP - $D800) shl 10) + (Low - $DC00);
      end
      else if (CP >= $DC00) and (CP <= $DFFF) then
        Fail('unpaired UTF-16 surrogate', Tracker.Mark(Buffer.Length));
    end
    else if (CP > $10FFFF) or ((CP >= $D800) and (CP <= $DFFF)) then
      Fail('invalid UTF-32 code point', Tracker.Mark(Buffer.Length));

    CheckAllowed(CP, Tracker.Mark(Buffer.Length));
    Tracker.Advance(CP);
    Buffer.AddCodePoint(CP);
  end;
  Result := Buffer.Text;
end;

function DecodeYAMLInput(const AData: RawByteString): string;
var
  Encoding: TYAMLEncoding;
  BOMLength: Integer;
begin
  Encoding := DetectYAMLEncoding(AData, BOMLength);
  if Encoding = yeUTF8 then
    Result := DecodeUTF8(AData, BOMLength)
  else
    Result := DecodeWide(AData, Encoding, BOMLength);
end;

function ReadYAMLStream(AStream: TStream): string;
const
  ChunkSize = 65536;
var
  Data: RawByteString;
  Total, Got: SizeInt;
begin
  Data := '';
  Total := 0;
  repeat
    SetLength(Data, Total + ChunkSize);
    Got := AStream.Read(Data[Total + 1], ChunkSize);
    Inc(Total, Got);
  until Got < ChunkSize;
  SetLength(Data, Total);
  Result := DecodeYAMLInput(Data);
end;

function ReadYAMLFile(const AFileName: string): string;
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    Result := ReadYAMLStream(Stream);
  finally
    Stream.Free;
  end;
end;

end.
