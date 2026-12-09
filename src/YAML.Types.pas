{ YAML.Types.pas
  Shared types for yaml-fp: input positions, scalar styles, exceptions and
  a text buffer. Node classes arrive with the composer (milestone M3).
}
unit YAML.Types;

{$mode objfpc}{$H+}{$J-}
{$modeswitch advancedrecords}

interface

uses
  SysUtils;

type
  { A position in the input.
    Line and Column count from 1; Column counts characters, not bytes.
    Offset counts bytes from 0 in the decoded UTF-8 text. }
  TYAMLMark = record
    Offset: SizeInt;
    Line: Integer;
    Column: Integer;
  end;

  { How a scalar is written }
  TYAMLScalarStyle = (
    yssPlain,         // value
    yssSingleQuoted,  // 'value'
    yssDoubleQuoted,  // "value"
    yssLiteral,       // |
    yssFolded         // >
  );

  { Growable UTF-8 text buffer used by the reader and scanner.
    Call Clear before first use. Never copy a buffer: pass it by var. }
  TYAMLTextBuffer = record
  private
    FData: string;
    FLength: SizeInt;
    procedure Grow(AExtra: SizeInt);
  public
    { Empties the buffer }
    procedure Clear;
    { Appends one byte }
    procedure Add(AChar: Char); overload;
    { Appends a string }
    procedure Add(const AText: string); overload;
    { Appends ACount bytes of ASource starting at the 1-based index AStart }
    procedure AddBytes(const ASource: string; AStart, ACount: SizeInt);
    { Appends a Unicode code point encoded as UTF-8 }
    procedure AddCodePoint(ACodePoint: Cardinal);
    { True when nothing has been added since Clear }
    function IsEmpty: Boolean; inline;
    { The buffer contents }
    function Text: string;
    { Number of bytes stored }
    property Length: SizeInt read FLength;
  end;

  { Base class of every yaml-fp exception.
    Also raised when a typed accessor meets a value of another type. }
  EYAMLException = class(Exception);

  { Raised for input that is not valid YAML.
    The message ends with the position, e.g.
    'mapping values are not allowed here at line 3, column 7'. }
  EYAMLParserException = class(EYAMLException)
  private
    FReason: string;
    FMark: TYAMLMark;
  public
    { @param AReason What is wrong, without the position
      @param AMark Where the problem was found }
    constructor Create(const AReason: string; const AMark: TYAMLMark);
    { What is wrong, without the position }
    property Reason: string read FReason;
    { Where the problem was found }
    property Mark: TYAMLMark read FMark;
    { 1-based line of the problem }
    property Line: Integer read FMark.Line;
    { 1-based column of the problem }
    property Column: Integer read FMark.Column;
  end;

  { Raised when a node tree or event stream cannot be written as YAML }
  EYAMLEmitterException = class(EYAMLException);

{ Builds a TYAMLMark
  @param ALine 1-based line
  @param AColumn 1-based column
  @param AOffset 0-based byte offset
  @returns The position record }
function YAMLMark(ALine, AColumn: Integer; AOffset: SizeInt = 0): TYAMLMark;

implementation

{ TYAMLTextBuffer }

procedure TYAMLTextBuffer.Grow(AExtra: SizeInt);
var
  NewSize: SizeInt;
begin
  if FLength + AExtra <= System.Length(FData) then
    Exit;
  NewSize := System.Length(FData) * 2;
  if NewSize < 64 then
    NewSize := 64;
  if NewSize < FLength + AExtra then
    NewSize := FLength + AExtra;
  SetLength(FData, NewSize);
end;

procedure TYAMLTextBuffer.Clear;
begin
  FLength := 0;
end;

procedure TYAMLTextBuffer.Add(AChar: Char);
begin
  Grow(1);
  Inc(FLength);
  FData[FLength] := AChar;
end;

procedure TYAMLTextBuffer.Add(const AText: string);
begin
  AddBytes(AText, 1, System.Length(AText));
end;

procedure TYAMLTextBuffer.AddBytes(const ASource: string; AStart, ACount: SizeInt);
begin
  if ACount <= 0 then
    Exit;
  Grow(ACount);
  Move(ASource[AStart], FData[FLength + 1], ACount);
  Inc(FLength, ACount);
end;

procedure TYAMLTextBuffer.AddCodePoint(ACodePoint: Cardinal);
begin
  if ACodePoint < $80 then
    Add(Chr(ACodePoint))
  else if ACodePoint < $800 then
  begin
    Add(Chr($C0 or (ACodePoint shr 6)));
    Add(Chr($80 or (ACodePoint and $3F)));
  end
  else if ACodePoint < $10000 then
  begin
    Add(Chr($E0 or (ACodePoint shr 12)));
    Add(Chr($80 or ((ACodePoint shr 6) and $3F)));
    Add(Chr($80 or (ACodePoint and $3F)));
  end
  else
  begin
    Add(Chr($F0 or (ACodePoint shr 18)));
    Add(Chr($80 or ((ACodePoint shr 12) and $3F)));
    Add(Chr($80 or ((ACodePoint shr 6) and $3F)));
    Add(Chr($80 or (ACodePoint and $3F)));
  end;
end;

function TYAMLTextBuffer.IsEmpty: Boolean;
begin
  Result := FLength = 0;
end;

function TYAMLTextBuffer.Text: string;
begin
  Result := Copy(FData, 1, FLength);
end;

{ Routines }

function YAMLMark(ALine, AColumn: Integer; AOffset: SizeInt): TYAMLMark;
begin
  Result.Offset := AOffset;
  Result.Line := ALine;
  Result.Column := AColumn;
end;

constructor EYAMLParserException.Create(const AReason: string; const AMark: TYAMLMark);
begin
  inherited CreateFmt('%s at line %d, column %d', [AReason, AMark.Line, AMark.Column]);
  FReason := AReason;
  FMark := AMark;
end;

end.
